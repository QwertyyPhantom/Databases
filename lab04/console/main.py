"""Консольний застосунок СТО «АвтоДрайв»: CRUD для клієнтів, автомобілів, нарядів і складу.
Запуск:  docker compose run --rm console
"""
import re

import psycopg

from db import connect, fetch, fetch_one, table


def ask(prompt, default=None, pattern=None, required=True, cast=str):
    """Запит значення з перевіркою формату; Enter — значення за замовчуванням."""
    while True:
        suffix = f" [{default}]" if default not in (None, "") else ""
        value = input(f"  {prompt}{suffix}: ").strip()
        if not value and default is not None:
            value = str(default)
        if not value and not required:
            return None
        if not value:
            print("  ! Поле обов'язкове")
            continue
        if pattern and not re.fullmatch(pattern, value):
            print("  ! Неправильний формат")
            continue
        try:
            return cast(value)
        except ValueError:
            print("  ! Очікується число")


def run(conn, action, *args):
    """Виконує дію і показує зрозуміле повідомлення замість трасування помилки."""
    try:
        return action(conn, *args)
    except psycopg.errors.UniqueViolation:
        print("  ! Такий запис уже існує (телефон, email, VIN або номер мають бути унікальні)")
    except psycopg.errors.ForeignKeyViolation:
        print("  ! Запис пов'язаний з іншими даними, операцію заборонено")
    except psycopg.errors.CheckViolation as e:
        print(f"  ! Дані не пройшли перевірку: {e.diag.constraint_name}")
    except psycopg.errors.RaiseException as e:
        print(f"  ! {e.diag.message_primary}")
    except psycopg.Error as e:
        print(f"  ! Помилка бази даних: {e.diag.message_primary or e}")


# ------------------------------------------------------------------ клієнти
def clients_list(conn):
    q = input("  Пошук за ПІБ або телефоном (Enter — усі): ").strip()
    rows = fetch(conn, """
        SELECT c.client_id AS id, c.full_name AS "ПІБ", c.phone AS "телефон", c.email,
               c.discount_pct AS "знижка, %%", COUNT(a.car_id) AS "авто"
        FROM clients c LEFT JOIN cars a USING (client_id)
        WHERE c.full_name ILIKE %(q)s OR c.phone LIKE %(q)s
        GROUP BY c.client_id ORDER BY c.full_name""", {"q": f"%{q}%"})
    table(rows)


def client_add(conn):
    name = ask("ПІБ або назва організації")
    phone = ask("Телефон (+380XXXXXXXXX)", pattern=r"\+380\d{9}")
    email = ask("Email", required=False, pattern=r"[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}")
    discount = ask("Знижка, %", default=0, cast=int)
    row = fetch_one(conn, """INSERT INTO clients (full_name, phone, email, discount_pct)
                             VALUES (%s, %s, %s, %s) RETURNING client_id""", (name, phone, email, discount))
    print(f"  + Додано клієнта № {row['client_id']}")


def client_edit(conn):
    cid = ask("Номер клієнта", cast=int)
    c = fetch_one(conn, "SELECT * FROM clients WHERE client_id = %s", (cid,))
    if not c:
        print("  ! Клієнта не знайдено")
        return
    name = ask("ПІБ", default=c["full_name"])
    phone = ask("Телефон", default=c["phone"], pattern=r"\+380\d{9}")
    email = ask("Email", default=c["email"] or "", required=False)
    discount = ask("Знижка, %", default=c["discount_pct"], cast=int)
    conn.execute("""UPDATE clients SET full_name = %s, phone = %s, email = %s, discount_pct = %s
                    WHERE client_id = %s""", (name, phone, email or None, discount, cid))
    print("  * Дані клієнта оновлено")


def client_delete(conn):
    cid = ask("Номер клієнта", cast=int)
    if input("  Видалити клієнта? (так/ні): ").strip().lower() != "так":
        return
    n = conn.execute("DELETE FROM clients WHERE client_id = %s", (cid,)).rowcount
    print("  - Клієнта видалено" if n else "  ! Клієнта не знайдено")


# ------------------------------------------------------------------ автомобілі
def cars_list(conn):
    rows = fetch(conn, """SELECT a.car_id AS id, a.plate AS "номер", a.make || ' ' || a.model AS "авто",
                                 a.year AS "рік", a.mileage_km AS "пробіг", c.full_name AS "власник"
                          FROM cars a JOIN clients c USING (client_id) ORDER BY c.full_name, a.plate""")
    table(rows)


def car_add(conn):
    cid = ask("Номер клієнта-власника", cast=int)
    vin = ask("VIN (17 символів)", pattern=r"[A-HJ-NPR-Z0-9]{17}").upper()
    plate = ask("Держномер (AC1234BK)", pattern=r"[A-ZА-ЯІЇЄ]{2}\d{4}[A-ZА-ЯІЇЄ]{2}").upper()
    make = ask("Марка")
    model = ask("Модель")
    year = ask("Рік випуску", cast=int)
    mileage = ask("Пробіг, км", default=0, cast=int)
    row = fetch_one(conn, """INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
                             VALUES (%s, %s, %s, %s, %s, %s, %s) RETURNING car_id""",
                    (cid, vin, plate, make, model, year, mileage))
    print(f"  + Додано автомобіль № {row['car_id']}")


def car_delete(conn):
    car = ask("Номер автомобіля", cast=int)
    n = conn.execute("DELETE FROM cars WHERE car_id = %s", (car,)).rowcount
    print("  - Автомобіль видалено" if n else "  ! Автомобіль не знайдено")


# ------------------------------------------------------------------ наряди
def orders_list(conn):
    status = input("  Статус (new / in_progress / waiting_parts / done / cancelled, Enter — відкриті): ").strip()
    where = "status = %s" if status else "status IN ('new', 'in_progress', 'waiting_parts')"
    rows = fetch(conn, f"""SELECT order_id AS "№", opened_at::date AS "відкрито", status AS "статус",
                                  client AS "клієнт", plate AS "номер", total_amount AS "сума"
                           FROM v_orders WHERE {where} ORDER BY opened_at DESC""", (status,) if status else ())
    table(rows)


def order_show(conn):
    oid = ask("Номер наряду", cast=int)
    o = fetch_one(conn, "SELECT * FROM v_orders WHERE order_id = %s", (oid,))
    if not o:
        print("  ! Наряд не знайдено")
        return
    print(f"\n  Наряд № {o['order_id']} [{o['status']}]  {o['client']}, {o['car']} {o['plate']}")
    print(f"  Скарга: {o['complaint']}")
    print("\n  Роботи:")
    table(fetch(conn, """SELECT s.name AS "робота", e.full_name AS "виконавець", os.hours AS "год", os.price AS "сума"
                         FROM order_services os JOIN services s USING (service_id)
                         JOIN employees e ON e.employee_id = os.mechanic_id WHERE os.order_id = %s""", (oid,)))
    print("\n  Запчастини:")
    table(fetch(conn, """SELECT p.name AS "запчастина", op.qty AS "к-сть", op.unit_price AS "ціна",
                                op.qty * op.unit_price AS "сума"
                         FROM order_parts op JOIN parts p USING (part_id) WHERE op.order_id = %s""", (oid,)))
    print(f"\n  Разом: {o['total_amount']} грн, знижка {o['discount_pct']} %, сплачено {o['paid']} грн")


def order_create(conn):
    car = ask("Номер автомобіля", cast=int)
    complaint = ask("Скарга клієнта")
    oid = fetch_one(conn, "SELECT create_order(%s, %s, NULL) AS id", (car, complaint))["id"]
    print(f"  + Відкрито наряд № {oid}")


def order_add_service(conn):
    table(fetch(conn, "SELECT service_id AS id, name AS \"робота\", norm_hours AS \"норма, год\", hour_price AS \"ціна год\" FROM services ORDER BY 1"))
    oid = ask("Номер наряду", cast=int)
    sid = ask("Номер роботи", cast=int)
    mech = ask("Номер працівника-виконавця", cast=int)
    hours = ask("Години (Enter — за нормативом)", required=False, cast=float)
    conn.execute("CALL add_service(%s, %s, %s, %s)", (oid, sid, mech, hours))
    print("  + Роботу додано, суму наряду перераховано")


def order_add_part(conn):
    oid = ask("Номер наряду", cast=int)
    pid = ask("Номер запчастини", cast=int)
    qty = ask("Кількість", cast=int)
    conn.execute("CALL add_part(%s, %s, %s)", (oid, pid, qty))
    print("  + Запчастину додано і списано зі складу")


def order_close(conn):
    oid = ask("Номер наряду", cast=int)
    method = ask("Спосіб оплати (cash / card / transfer)", default="card", pattern=r"cash|card|transfer")
    total = fetch_one(conn, "SELECT close_order(%s, %s) AS s", (oid, method))["s"]
    print(f"  * Наряд закрито, отримано оплату {total} грн")


# ------------------------------------------------------------------ склад
def parts_list(conn):
    table(fetch(conn, """SELECT part_id AS id, sku, name AS "назва", brand AS "бренд", unit_price AS "ціна",
                                stock_qty AS "залишок", CASE WHEN stock_qty <= min_qty THEN 'дозамовити' ELSE '' END AS "!"
                         FROM parts ORDER BY name"""))


def parts_receive(conn):
    pid = ask("Номер запчастини", cast=int)
    qty = ask("Кількість", cast=int)
    conn.execute("CALL receive_parts(%s, %s, NULL)", (pid, qty))
    print("  + Надходження оприбутковано")


def report_revenue(conn):
    table(fetch(conn, """SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS "місяць", COUNT(*) AS "оплат",
                                SUM(amount) AS "виручка", ROUND(AVG(amount), 2) AS "середній чек"
                         FROM payments GROUP BY 1 ORDER BY 1"""))


MENU = {
    "1": ("Клієнти: список і пошук", clients_list), "2": ("Клієнти: додати", client_add),
    "3": ("Клієнти: змінити", client_edit), "4": ("Клієнти: видалити", client_delete),
    "5": ("Автомобілі: список", cars_list), "6": ("Автомобілі: додати", car_add), "7": ("Автомобілі: видалити", car_delete),
    "8": ("Наряди: список", orders_list), "9": ("Наряди: переглянути", order_show), "10": ("Наряди: відкрити новий", order_create),
    "11": ("Наряди: додати роботу", order_add_service), "12": ("Наряди: додати запчастину", order_add_part),
    "13": ("Наряди: закрити й оплатити", order_close),
    "14": ("Склад: залишки", parts_list), "15": ("Склад: надходження", parts_receive), "16": ("Звіт: виручка по місяцях", report_revenue),
}


def main():
    conn = connect()
    version = fetch_one(conn, "SELECT current_database() AS db, split_part(version(), ' ', 2) AS v")
    print(f"СТО «АвтоДрайв» — консоль. Підключено до бази {version['db']} (PostgreSQL {version['v']})")
    while True:
        items = [f"{k:>2}. {title}" for k, (title, _) in MENU.items()] + [" 0. Вихід"]
        half = (len(items) + 1) // 2                       # меню у дві колонки
        print()
        for left, right in zip(items[:half], items[half:] + [""]):
            print(f" {left:<36}{right}")
        choice = input("Ваш вибір: ").strip()
        if choice == "0":
            break
        if choice in MENU:
            print(f"\n--- {MENU[choice][0]} ---")
            run(conn, MENU[choice][1])
    conn.close()
    print("До побачення!")


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        print("\nДо побачення!")
