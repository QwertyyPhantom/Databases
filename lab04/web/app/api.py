"""REST API для інтеграції з іншими системами. Автентифікація — заголовок X-API-Key
(ключ є на сторінці «Профіль»). Інтерактивна документація: /docs"""
from datetime import datetime
from decimal import Decimal

import psycopg
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field

from .auth import api_require, api_user
from .db import execute, fetch, fetch_one

api = APIRouter(prefix="/api/v1", tags=["API"])
STAFF = ("admin", "manager")


class ClientIn(BaseModel):
    full_name: str = Field(min_length=5, max_length=100, examples=["Петро Іваненко"])
    phone: str = Field(pattern=r"^\+380\d{9}$", examples=["+380671231234"])
    email: str | None = Field(default=None, pattern=r"^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$")
    discount_pct: int = Field(default=0, ge=0, le=20)


class OrderIn(BaseModel):
    car_id: int
    complaint: str = Field(min_length=3, examples=["Стук у підвісці"])


class ServiceIn(BaseModel):
    service_id: int
    mechanic_id: int
    hours: Decimal | None = Field(default=None, gt=0, le=40)


class CloseIn(BaseModel):
    method: str = Field(default="card", pattern="^(cash|card|transfer)$")


def guard(fn, *args):
    try:
        return fn(*args)
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, "Запис з такими унікальними даними вже існує")
    except psycopg.errors.ForeignKeyViolation:
        raise HTTPException(409, "Порушено зв'язок з іншими даними")
    except psycopg.Error as e:
        raise HTTPException(400, e.diag.message_primary or str(e))


@api.get("/me", summary="Поточний користувач API")
def me(user=Depends(api_user)):
    return user


@api.get("/clients", summary="Клієнти з пошуком")
def clients(q: str = "", limit: int = Query(50, le=200), user=Depends(api_user)):
    return fetch("""SELECT client_id, full_name, phone, email, discount_pct FROM clients
                    WHERE full_name ILIKE %(q)s OR phone LIKE %(q)s ORDER BY full_name LIMIT %(l)s""",
                 {"q": f"%{q}%", "l": limit})


@api.get("/clients/{client_id}", summary="Клієнт з автомобілями")
def client(client_id: int, user=Depends(api_user)):
    c = fetch_one("SELECT * FROM clients WHERE client_id = %s", (client_id,))
    if not c:
        raise HTTPException(404, "Клієнта не знайдено")
    c["cars"] = fetch("SELECT car_id, plate, make, model, year, mileage_km FROM cars WHERE client_id = %s", (client_id,))
    return c


@api.post("/clients", status_code=201, summary="Створити клієнта")
def client_create(body: ClientIn, user=Depends(api_require(*STAFF))):
    return guard(lambda: execute("""INSERT INTO clients (full_name, phone, email, discount_pct)
                                    VALUES (%(full_name)s, %(phone)s, %(email)s, %(discount_pct)s) RETURNING *""",
                                 body.model_dump(), user["username"]))


@api.get("/orders", summary="Наряди з фільтрами")
def orders(status: str | None = None, date_from: datetime | None = None, plate: str | None = None,
           user=Depends(api_user)):
    return fetch("""SELECT order_id, opened_at, closed_at, status, client, plate, car, total_amount, paid
                    FROM v_orders
                    WHERE (%(s)s::text IS NULL OR status = %(s)s)
                      AND (%(d)s::timestamptz IS NULL OR opened_at >= %(d)s)
                      AND (%(p)s::text IS NULL OR plate ILIKE %(p)s)
                    ORDER BY opened_at DESC""", {"s": status, "d": date_from, "p": f"%{plate}%" if plate else None})


@api.get("/orders/{order_id}", summary="Наряд з роботами і запчастинами")
def order(order_id: int, user=Depends(api_user)):
    o = fetch_one("SELECT * FROM v_orders WHERE order_id = %s", (order_id,))
    if not o:
        raise HTTPException(404, "Наряд не знайдено")
    o["services"] = fetch("""SELECT s.name, os.hours, os.price, os.mechanic_id FROM order_services os
                             JOIN services s USING (service_id) WHERE order_id = %s""", (order_id,))
    o["parts"] = fetch("""SELECT p.sku, p.name, op.qty, op.unit_price FROM order_parts op
                          JOIN parts p USING (part_id) WHERE order_id = %s""", (order_id,))
    return o


@api.post("/orders", status_code=201, summary="Відкрити наряд (функція create_order)")
def order_create(body: OrderIn, user=Depends(api_require(*STAFF))):
    row = guard(lambda: fetch_one("SELECT create_order(%s, %s, NULL) AS order_id", (body.car_id, body.complaint),
                                  user["username"]))
    return row


@api.post("/orders/{order_id}/services", summary="Додати роботу (процедура add_service)")
def order_add_service(order_id: int, body: ServiceIn, user=Depends(api_require(*STAFF))):
    guard(lambda: execute("CALL add_service(%s::int, %s::int, %s::int, %s::numeric)", (order_id, body.service_id, body.mechanic_id, body.hours),
                          user["username"]))
    return order(order_id, user)


@api.post("/orders/{order_id}/close", summary="Закрити наряд і прийняти оплату (функція close_order)")
def order_close(order_id: int, body: CloseIn, user=Depends(api_require(*STAFF))):
    return guard(lambda: fetch_one("SELECT close_order(%s, %s) AS paid", (order_id, body.method), user["username"]))


@api.get("/parts/low-stock", summary="Запчастини, які треба дозамовити")
def low_stock(user=Depends(api_user)):
    return fetch("SELECT * FROM v_low_stock ORDER BY to_order DESC")


@api.get("/stats/revenue", summary="Виручка по місяцях")
def revenue(user=Depends(api_require(*STAFF))):
    return fetch("""SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month, COUNT(*) AS payments, SUM(amount) AS revenue
                    FROM payments GROUP BY 1 ORDER BY 1""")
