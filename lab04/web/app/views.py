"""HTML-сторінки вебзастосунку."""
import json
import os
import secrets
from datetime import date, datetime

import psycopg
from fastapi import APIRouter, Depends, Request
from fastapi.responses import FileResponse, RedirectResponse, Response
from fastapi.templating import Jinja2Templates

from . import reports, validation
from .auth import ROLES, current_user, hash_password, require, verify_password
from .db import execute, fetch, fetch_one, log_event

router = APIRouter()
templates = Jinja2Templates(directory=os.path.join(os.path.dirname(__file__), "templates"))
templates.env.globals["ROLES"] = ROLES
STATUSES = {"new": "новий", "in_progress": "у роботі", "waiting_parts": "чекає запчастин",
            "done": "виконано", "cancelled": "скасовано"}
templates.env.globals["STATUSES"] = STATUSES
templates.env.filters["js"] = lambda v: json.dumps(v, ensure_ascii=False, default=str)
BACKUP_DIR = "/backups"
STAFF = ("admin", "manager")


def render(request, template, **ctx):
    ctx["user"] = request.session.get("user")
    ctx["messages"] = request.session.pop("messages", [])
    return templates.TemplateResponse(request, template, ctx)


def flash(request, text, kind="ok"):
    request.session.setdefault("messages", []).append([kind, text])


def go(url):
    return RedirectResponse(url, status_code=303)


def db_error(e: psycopg.Error) -> str:
    """Зрозуміле повідомлення про помилку бази даних."""
    if isinstance(e, psycopg.errors.UniqueViolation):
        return "Такий запис уже існує (унікальне значення повторюється)"
    if isinstance(e, psycopg.errors.ForeignKeyViolation):
        return "Запис пов'язаний з іншими даними — операцію заборонено"
    if isinstance(e, psycopg.errors.CheckViolation):
        return f"Дані не пройшли перевірку бази ({e.diag.constraint_name})"
    return e.diag.message_primary or str(e)


# ------------------------------------------------------------------ вхід, реєстрація, профіль
@router.get("/login")
def login_form(request: Request):
    return render(request, "login.html")


@router.post("/login")
async def login(request: Request):
    form = await request.form()
    username = form.get("username", "").strip().lower()
    row = fetch_one("SELECT user_id, username, role, password_hash FROM users WHERE username = %s", (username,))
    if not row or not verify_password(form.get("password", ""), row["password_hash"]):
        log_event(username or "?", "LOGIN_FAIL")
        return render(request, "login.html", error="Невірний логін або пароль", username=username)
    request.session["user"] = {"id": row["user_id"], "username": row["username"], "role": row["role"]}
    log_event(row["username"], "LOGIN")
    return go("/")


@router.get("/register")
def register_form(request: Request):
    return render(request, "register.html", form={}, errors={})


@router.post("/register")
async def register(request: Request):
    form = dict(await request.form())
    errors = {}
    username = form.get("username", "").strip().lower()
    if not validation.USERNAME.match(username):
        errors["username"] = "3–30 символів: латиниця в нижньому регістрі, цифри, _"
    if len(form.get("password", "")) < 8:
        errors["password"] = "Щонайменше 8 символів"
    elif form.get("password") != form.get("password2"):
        errors["password2"] = "Паролі не збігаються"
    if not errors:
        try:
            # нові користувачі отримують найменші права; роль змінює адміністратор
            execute("INSERT INTO users (username, password_hash, role, api_token) VALUES (%s, %s, 'mechanic', %s)",
                    (username, hash_password(form["password"]), secrets.token_hex(16)), username)
            log_event(username, "REGISTER")
            flash(request, "Обліковий запис створено, увійдіть")
            return go("/login")
        except psycopg.errors.UniqueViolation:
            errors["username"] = "Такий логін уже зайнятий"
    return render(request, "register.html", form=form, errors=errors)


@router.get("/logout")
def logout(request: Request):
    user = request.session.get("user")
    if user:
        log_event(user["username"], "LOGOUT")
    request.session.clear()
    return go("/login")


@router.get("/profile")
def profile(request: Request, user=Depends(current_user)):
    row = fetch_one("SELECT u.*, e.full_name FROM users u LEFT JOIN employees e USING (employee_id) WHERE user_id = %s",
                    (user["id"],))
    return render(request, "profile.html", me=row)


@router.post("/profile/token")
def new_token(request: Request, user=Depends(current_user)):
    execute("UPDATE users SET api_token = %s WHERE user_id = %s", (secrets.token_hex(16), user["id"]), user["username"])
    flash(request, "Створено новий ключ API")
    return go("/profile")


# ------------------------------------------------------------------ головна: показники і графіки
@router.get("/")
def dashboard(request: Request, user=Depends(current_user)):
    kpi = fetch_one("""
        SELECT (SELECT COUNT(*) FROM repair_orders WHERE status IN ('new','in_progress','waiting_parts')) AS open_orders,
               (SELECT COALESCE(SUM(amount), 0) FROM payments
                 WHERE paid_at >= date_trunc('year', now()))                                   AS revenue_year,
               (SELECT COUNT(*) FROM clients)                                                  AS clients,
               (SELECT COUNT(*) FROM v_low_stock)                                              AS low_stock""")
    charts = {
        "revenue": fetch("""SELECT to_char(date_trunc('month', paid_at), 'MM.YYYY') AS label, SUM(amount)::float AS value
                            FROM payments GROUP BY date_trunc('month', paid_at) ORDER BY date_trunc('month', paid_at)"""),
        "status": fetch("SELECT status AS label, COUNT(*) AS value FROM repair_orders GROUP BY status ORDER BY 2 DESC"),
        "category": fetch("""SELECT s.category AS label, SUM(os.price)::float AS value
                             FROM order_services os JOIN services s USING (service_id) GROUP BY 1 ORDER BY 2 DESC"""),
        "mechanics": fetch("SELECT full_name AS label, hours::float AS value FROM v_mechanic_load ORDER BY hours DESC"),
    }
    for row in charts["status"]:
        row["label"] = STATUSES[row["label"]]
    recent = fetch("SELECT * FROM v_orders ORDER BY opened_at DESC LIMIT 6")
    return render(request, "dashboard.html", kpi=kpi, charts=json.dumps(charts, ensure_ascii=False), recent=recent)


# ------------------------------------------------------------------ універсальний CRUD довідників
ENTITIES = {
    "clients": dict(title="Клієнти", one="клієнта", pk="client_id", validate=validation.client,
                    fields=[("full_name", "ПІБ / назва", "text"), ("phone", "Телефон", "tel"), ("email", "Email", "email"),
                            ("discount_pct", "Знижка, %", "number")],
                    list_sql="""SELECT c.client_id AS id, c.full_name, c.phone, c.email, c.discount_pct,
                                       COUNT(DISTINCT a.car_id) AS cars, COUNT(o.order_id) AS orders
                                FROM clients c LEFT JOIN cars a USING (client_id) LEFT JOIN repair_orders o USING (car_id)
                                WHERE c.full_name ILIKE %(q)s OR c.phone LIKE %(q)s OR COALESCE(c.email, '') ILIKE %(q)s
                                GROUP BY c.client_id""",
                    columns=[("id", "№"), ("full_name", "ПІБ / назва"), ("phone", "Телефон"), ("email", "Email"),
                             ("discount_pct", "Знижка, %"), ("cars", "Авто"), ("orders", "Нарядів")],
                    roles=STAFF),
    "cars": dict(title="Автомобілі", one="автомобіль", pk="car_id", validate=validation.car,
                 fields=[("client_id", "Власник", "client"), ("plate", "Держномер", "text"), ("vin", "VIN", "text"),
                         ("make", "Марка", "text"), ("model", "Модель", "text"), ("year", "Рік", "number"),
                         ("mileage_km", "Пробіг, км", "number")],
                 list_sql="""SELECT a.car_id AS id, a.plate, a.make || ' ' || a.model AS car, a.year, a.mileage_km,
                                    a.vin, c.full_name AS owner
                             FROM cars a JOIN clients c USING (client_id)
                             WHERE a.plate ILIKE %(q)s OR a.vin ILIKE %(q)s OR a.make ILIKE %(q)s OR c.full_name ILIKE %(q)s""",
                 columns=[("id", "№"), ("plate", "Номер"), ("car", "Авто"), ("year", "Рік"), ("mileage_km", "Пробіг"),
                          ("vin", "VIN"), ("owner", "Власник")],
                 roles=STAFF),
    "parts": dict(title="Склад запчастин", one="запчастину", pk="part_id", validate=validation.part,
                  fields=[("sku", "Артикул", "text"), ("name", "Назва", "text"), ("brand", "Бренд", "text"),
                          ("unit_price", "Ціна, грн", "money"), ("stock_qty", "Залишок", "number"), ("min_qty", "Мінімум", "number")],
                  list_sql="""SELECT part_id AS id, sku, name, brand, unit_price, stock_qty, min_qty,
                                     stock_qty <= min_qty AS low
                              FROM parts WHERE name ILIKE %(q)s OR sku ILIKE %(q)s OR brand ILIKE %(q)s""",
                  columns=[("id", "№"), ("sku", "Артикул"), ("name", "Назва"), ("brand", "Бренд"), ("unit_price", "Ціна"),
                           ("stock_qty", "Залишок"), ("min_qty", "Мінімум")],
                  roles=STAFF),
    "services": dict(title="Каталог робіт", one="роботу", pk="service_id", validate=validation.service,
                     fields=[("name", "Назва", "text"), ("category", "Категорія", "text"), ("norm_hours", "Норма, год", "money"),
                             ("hour_price", "Ціна нормо-години", "money")],
                     list_sql="""SELECT service_id AS id, name, category, norm_hours, hour_price,
                                        ROUND(norm_hours * hour_price, 2) AS price
                                 FROM services WHERE name ILIKE %(q)s OR category ILIKE %(q)s""",
                     columns=[("id", "№"), ("name", "Робота"), ("category", "Категорія"), ("norm_hours", "Норма, год"),
                              ("hour_price", "Ціна години"), ("price", "Вартість")],
                     roles=STAFF),
}


def entity(name):
    if name not in ENTITIES:
        raise LookupError
    return ENTITIES[name]


@router.get("/list/{name}")
def entity_list(request: Request, name: str, q: str = "", sort: str = "id", dir: str = "asc", page: int = 1,
                user=Depends(current_user)):
    e = entity(name)
    cols = [c for c, _ in e["columns"]]
    sort = sort if sort in cols else "id"                   # сортування лише за відомими стовпцями
    direction = "DESC" if dir == "desc" else "ASC"
    size = 15
    rows = fetch(f"SELECT * FROM ({e['list_sql']}) t ORDER BY {sort} {direction} NULLS LAST LIMIT {size + 1} OFFSET %(off)s",
                 {"q": f"%{q}%", "off": (max(page, 1) - 1) * size})
    return render(request, "list.html", name=name, e=e, rows=rows[:size], has_next=len(rows) > size,
                  q=q, sort=sort, dir=dir, page=page, can_edit=user["role"] in e["roles"])


def entity_form_page(request, name, row, errors, item_id=None):
    clients = fetch("SELECT client_id, full_name FROM clients ORDER BY full_name") if name == "cars" else []
    return render(request, "form.html", name=name, e=ENTITIES[name], row=row, errors=errors, item_id=item_id,
                  clients=clients)


@router.get("/list/{name}/new")
def entity_new(request: Request, name: str, user=Depends(require(*STAFF))):
    entity(name)
    return entity_form_page(request, name, {}, {})


@router.get("/list/{name}/{item_id}/edit")
def entity_edit(request: Request, name: str, item_id: int, user=Depends(require(*STAFF))):
    e = entity(name)
    row = fetch_one(f"SELECT * FROM {name} WHERE {e['pk']} = %s", (item_id,))
    if not row:
        flash(request, "Запис не знайдено", "error")
        return go(f"/list/{name}")
    return entity_form_page(request, name, row, {}, item_id)


@router.post("/list/{name}/save")
async def entity_save(request: Request, name: str, user=Depends(require(*STAFF))):
    e = entity(name)
    form = dict(await request.form())
    data, errors = e["validate"](form)
    item_id = form.get("item_id") or None
    if not errors:
        cols = list(data)
        try:
            if item_id:
                sets = ", ".join(f"{c} = %({c})s" for c in cols)
                execute(f"UPDATE {name} SET {sets} WHERE {e['pk']} = %(pk)s", {**data, "pk": int(item_id)}, user["username"])
                flash(request, f"Зміни збережено")
            else:
                execute(f"INSERT INTO {name} ({', '.join(cols)}) VALUES ({', '.join('%(' + c + ')s' for c in cols)})",
                        data, user["username"])
                flash(request, f"Додано {e['one']}")
            return go(f"/list/{name}")
        except psycopg.Error as ex:
            errors["_"] = db_error(ex)
    return entity_form_page(request, name, form, errors, item_id)


@router.post("/list/{name}/{item_id}/delete")
def entity_delete(request: Request, name: str, item_id: int, user=Depends(require(*STAFF))):
    e = entity(name)
    try:
        n = execute(f"DELETE FROM {name} WHERE {e['pk']} = %s", (item_id,), user["username"])
        flash(request, "Запис видалено" if n else "Запис не знайдено", "ok" if n else "error")
    except psycopg.Error as ex:
        flash(request, db_error(ex), "error")
    return go(f"/list/{name}")


@router.post("/list/parts/{item_id}/receive")
async def part_receive(request: Request, item_id: int, user=Depends(require(*STAFF))):
    qty = (await request.form()).get("qty", "0")
    try:
        execute("CALL receive_parts(%s, %s, NULL)", (item_id, int(qty)), user["username"])
        flash(request, f"Оприбутковано {qty} шт.")
    except (psycopg.Error, ValueError) as ex:
        flash(request, db_error(ex) if isinstance(ex, psycopg.Error) else "Невірна кількість", "error")
    return go("/list/parts")


# ------------------------------------------------------------------ наряди: пошук, фільтри, сортування
ORDER_SORT = {"order_id": "order_id", "opened_at": "opened_at", "client": "client", "total": "total_amount", "status": "status"}


@router.get("/orders")
def orders(request: Request, q: str = "", status: str = "", date_from: str = "", date_to: str = "",
           mechanic: str = "", sort: str = "opened_at", dir: str = "desc", user=Depends(current_user)):
    where, params = ["TRUE"], {}
    if q:
        where.append("(client ILIKE %(q)s OR plate ILIKE %(q)s OR car ILIKE %(q)s OR complaint ILIKE %(q)s)")
        params["q"] = f"%{q}%"
    if status == "open":
        where.append("status IN ('new', 'in_progress', 'waiting_parts')")
    elif status in STATUSES:
        where.append("status = %(status)s")
        params["status"] = status
    if date_from:
        where.append("opened_at >= %(df)s::date")
        params["df"] = date_from
    if date_to:
        where.append("opened_at < %(dt)s::date + 1")
        params["dt"] = date_to
    if mechanic.isdigit():
        where.append("order_id IN (SELECT order_id FROM order_services WHERE mechanic_id = %(m)s)")
        params["m"] = int(mechanic)
    order_by = ORDER_SORT.get(sort, "opened_at") + (" DESC" if dir == "desc" else " ASC")
    rows = fetch(f"SELECT * FROM v_orders WHERE {' AND '.join(where)} ORDER BY {order_by}", params)
    mechanics = fetch("SELECT employee_id, full_name FROM employees WHERE position <> 'manager' ORDER BY full_name")
    total = sum(r["total_amount"] for r in rows)
    return render(request, "orders.html", rows=rows, q=q, status=status, date_from=date_from, date_to=date_to,
                  mechanic=mechanic, mechanics=mechanics, sort=sort, dir=dir, total=total)


@router.get("/orders/new")
def order_new(request: Request, user=Depends(require(*STAFF))):
    cars = fetch("""SELECT a.car_id, a.plate, a.make || ' ' || a.model AS car, c.full_name FROM cars a
                    JOIN clients c USING (client_id) ORDER BY c.full_name""")
    return render(request, "order_new.html", cars=cars, errors={})


@router.post("/orders/new")
async def order_create(request: Request, user=Depends(require(*STAFF))):
    form = await request.form()
    try:
        manager = fetch_one("SELECT employee_id FROM users WHERE user_id = %s", (user["id"],))["employee_id"]
        oid = fetch_one("SELECT create_order(%s, %s, %s) AS id",
                        (int(form["car_id"]), form.get("complaint", "").strip() or "Огляд", manager), user["username"])["id"]
        flash(request, f"Відкрито наряд № {oid}")
        return go(f"/orders/{oid}")
    except (psycopg.Error, ValueError, KeyError) as ex:
        flash(request, db_error(ex) if isinstance(ex, psycopg.Error) else "Оберіть автомобіль", "error")
        return go("/orders/new")


@router.get("/orders/{oid}")
def order_view(request: Request, oid: int, user=Depends(current_user)):
    o = fetch_one("SELECT * FROM v_orders WHERE order_id = %s", (oid,))
    if not o:
        flash(request, "Наряд не знайдено", "error")
        return go("/orders")
    works = fetch("""SELECT os.*, s.name, e.full_name AS mechanic FROM order_services os JOIN services s USING (service_id)
                     JOIN employees e ON e.employee_id = os.mechanic_id WHERE order_id = %s""", (oid,))
    parts = fetch("""SELECT op.*, p.name, p.sku FROM order_parts op JOIN parts p USING (part_id) WHERE order_id = %s""", (oid,))
    payments = fetch("SELECT * FROM payments WHERE order_id = %s ORDER BY paid_at", (oid,))
    history = fetch("""SELECT at, username, action, table_name, details FROM audit_log
                       WHERE (table_name = 'repair_orders' AND record_id = %(id)s)
                          OR (table_name IN ('order_services', 'order_parts', 'payments') AND details ->> 'order_id' = %(id)s)
                       ORDER BY at DESC LIMIT 12""", {"id": str(oid)})
    return render(request, "order.html", o=o, works=works, parts=parts, payments=payments, history=history,
                  services=fetch("SELECT * FROM services ORDER BY name"),
                  stock=fetch("SELECT * FROM parts WHERE stock_qty > 0 ORDER BY name"),
                  mechanics=fetch("SELECT * FROM employees WHERE position <> 'manager' AND is_active ORDER BY full_name"))


@router.post("/orders/{oid}/action")
async def order_action(request: Request, oid: int, user=Depends(current_user)):
    form = await request.form()
    action, u = form.get("action"), user["username"]
    staff = user["role"] in STAFF
    try:
        if action == "service" and staff:
            hours = form.get("hours") or None
            execute("CALL add_service(%s::int, %s::int, %s::int, %s::numeric)",
                    (oid, int(form["service_id"]), int(form["mechanic_id"]), float(hours) if hours else None), u)
            flash(request, "Роботу додано")
        elif action == "part" and staff:
            execute("CALL add_part(%s, %s, %s)", (oid, int(form["part_id"]), int(form["qty"])), u)
            flash(request, "Запчастину додано і списано зі складу")
        elif action == "remove_part" and staff:
            execute("DELETE FROM order_parts WHERE order_id = %s AND part_id = %s", (oid, int(form["part_id"])), u)
            flash(request, "Запчастину прибрано, залишок повернуто на склад")
        elif action == "status" and form.get("status") in ("in_progress", "waiting_parts"):
            execute("UPDATE repair_orders SET status = %s WHERE order_id = %s AND status NOT IN ('done', 'cancelled')",
                    (form["status"], oid), u)
            flash(request, f"Статус: {STATUSES[form['status']]}")
        elif action == "close" and staff:
            s = fetch_one("SELECT close_order(%s, %s) AS s", (oid, form.get("method", "card")), u)["s"]
            flash(request, f"Наряд закрито, оплачено {s} грн")
        elif action == "cancel" and staff:
            execute("CALL cancel_order(%s)", (oid,), u)
            flash(request, "Наряд скасовано, запчастини повернуто на склад")
        else:
            flash(request, "Недостатньо прав для цієї дії", "error")
    except psycopg.Error as ex:
        flash(request, db_error(ex), "error")
    except (ValueError, KeyError):
        flash(request, "Заповніть усі поля форми", "error")
    return go(f"/orders/{oid}")


@router.get("/orders/{oid}/pdf")
def order_pdf(oid: int, user=Depends(current_user)):
    data = reports.order_pdf(oid)
    log_event(user["username"], "EXPORT", {"report": "order_pdf", "order_id": oid})
    return Response(data, media_type="application/pdf",
                    headers={"Content-Disposition": f'inline; filename="order_{oid}.pdf"'})


# ------------------------------------------------------------------ звіти
@router.get("/reports")
def reports_page(request: Request, date_from: str = "", date_to: str = "", user=Depends(require(*STAFF))):
    date_from = date_from or date(date.today().year, 1, 1).isoformat()
    date_to = date_to or date.today().isoformat()
    summary = reports.period_summary(date_from, date_to)
    return render(request, "reports.html", date_from=date_from, date_to=date_to, s=summary)


@router.get("/reports/excel")
def report_excel(date_from: str, date_to: str, user=Depends(require(*STAFF))):
    log_event(user["username"], "EXPORT", {"report": "excel", "from": date_from, "to": date_to})
    return Response(reports.excel(date_from, date_to),
                    media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                    headers={"Content-Disposition": f'attachment; filename="sto_{date_from}_{date_to}.xlsx"'})


@router.get("/reports/pdf")
def report_pdf(date_from: str, date_to: str, user=Depends(require(*STAFF))):
    log_event(user["username"], "EXPORT", {"report": "pdf", "from": date_from, "to": date_to})
    return Response(reports.period_pdf(date_from, date_to), media_type="application/pdf",
                    headers={"Content-Disposition": f'inline; filename="sto_{date_from}_{date_to}.pdf"'})


# ------------------------------------------------------------------ адміністрування
@router.get("/admin/users")
def admin_users(request: Request, user=Depends(require("admin"))):
    rows = fetch("""SELECT u.user_id, u.username, u.role, u.created_at, e.full_name,
                           (SELECT MAX(at) FROM audit_log a WHERE a.username = u.username AND a.action = 'LOGIN') AS last_login
                    FROM users u LEFT JOIN employees e USING (employee_id) ORDER BY u.role, u.username""")
    return render(request, "users.html", rows=rows)


@router.post("/admin/users/{uid}/role")
async def admin_set_role(request: Request, uid: int, user=Depends(require("admin"))):
    role = (await request.form()).get("role")
    if role in ROLES and uid != user["id"]:
        execute("UPDATE users SET role = %s WHERE user_id = %s", (role, uid), user["username"])
        flash(request, "Роль змінено")
    else:
        flash(request, "Не можна змінити власну роль", "error")
    return go("/admin/users")


@router.get("/admin/audit")
def admin_audit(request: Request, who: str = "", table: str = "", action: str = "", user=Depends(require("admin"))):
    where, p = ["TRUE"], {}
    if who:
        where.append("username = %(who)s"); p["who"] = who
    if table:
        where.append("table_name = %(t)s"); p["t"] = table
    if action:
        where.append("action = %(a)s"); p["a"] = action
    rows = fetch(f"SELECT * FROM audit_log WHERE {' AND '.join(where)} ORDER BY log_id DESC LIMIT 100", p)
    return render(request, "audit.html", rows=rows, who=who, table=table, action=action,
                  users=[r["username"] for r in fetch("SELECT DISTINCT username FROM audit_log ORDER BY 1")],
                  tables=[r["table_name"] for r in fetch("SELECT DISTINCT table_name FROM audit_log ORDER BY 1")])


def backup_files():
    if not os.path.isdir(BACKUP_DIR):
        return []
    files = [f for f in os.listdir(BACKUP_DIR) if f.endswith(".dump")]
    return sorted(({"name": f, "size": os.path.getsize(os.path.join(BACKUP_DIR, f)),
                    "time": datetime.fromtimestamp(os.path.getmtime(os.path.join(BACKUP_DIR, f)))} for f in files),
                  key=lambda x: x["time"], reverse=True)


@router.get("/admin/backups")
def admin_backups(request: Request, user=Depends(require("admin"))):
    pending = os.path.exists(os.path.join(BACKUP_DIR, ".request"))
    return render(request, "backups.html", files=backup_files(), pending=pending)


@router.post("/admin/backups")
def admin_backup_now(request: Request, user=Depends(require("admin"))):
    # контейнер backup перевіряє цей файл кожні 5 секунд і робить копію
    with open(os.path.join(BACKUP_DIR, ".request"), "w") as f:
        f.write(user["username"])
    log_event(user["username"], "BACKUP_REQUEST")
    flash(request, "Запит на резервне копіювання надіслано — копія з'явиться за кілька секунд")
    return go("/admin/backups")


@router.get("/admin/backups/{name}")
def admin_backup_download(name: str, user=Depends(require("admin"))):
    if name not in {f["name"] for f in backup_files()}:
        return Response("Не знайдено", status_code=404)
    log_event(user["username"], "BACKUP_DOWNLOAD", {"file": name})
    return FileResponse(os.path.join(BACKUP_DIR, name), filename=name)
