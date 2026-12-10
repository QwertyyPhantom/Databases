"""Серверна валідація даних форм. Ті самі правила дублюються в static/app.js (клієнтська валідація)
і в обмеженнях CHECK бази даних — три рівні захисту."""
import re
from datetime import date

PHONE = re.compile(r"^\+380\d{9}$")
EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$")
VIN = re.compile(r"^[A-HJ-NPR-Z0-9]{17}$")
PLATE = re.compile(r"^[A-ZА-ЯІЇЄ]{2}\d{4}[A-ZА-ЯІЇЄ]{2}$")
USERNAME = re.compile(r"^[a-z0-9_]{3,30}$")


def as_int(value, name, errors, lo=None, hi=None, required=True):
    if value in (None, ""):
        if required:
            errors[name] = "Обов'язкове поле"
        return None
    try:
        n = int(value)
    except ValueError:
        errors[name] = "Має бути ціле число"
        return None
    if (lo is not None and n < lo) or (hi is not None and n > hi):
        errors[name] = f"Допустимо від {lo} до {hi}"
    return n


def as_money(value, name, errors):
    try:
        n = round(float(str(value).replace(",", ".")), 2)
        if n <= 0:
            raise ValueError
        return n
    except ValueError:
        errors[name] = "Має бути додатне число"
        return None


def client(form):
    e, d = {}, {}
    d["full_name"] = form.get("full_name", "").strip()
    if len(d["full_name"]) < 5:
        e["full_name"] = "Щонайменше 5 символів"
    d["phone"] = form.get("phone", "").strip()
    if not PHONE.match(d["phone"]):
        e["phone"] = "Формат +380XXXXXXXXX"
    d["email"] = form.get("email", "").strip() or None
    if d["email"] and not EMAIL.match(d["email"]):
        e["email"] = "Неправильний email"
    d["discount_pct"] = as_int(form.get("discount_pct", "0"), "discount_pct", e, 0, 20)
    return d, e


def car(form):
    e, d = {}, {}
    d["client_id"] = as_int(form.get("client_id"), "client_id", e)
    d["vin"] = form.get("vin", "").strip().upper()
    if not VIN.match(d["vin"]):
        e["vin"] = "17 символів: латинські літери (без I, O, Q) і цифри"
    d["plate"] = form.get("plate", "").strip().upper().replace(" ", "")
    if not PLATE.match(d["plate"]):
        e["plate"] = "Формат АА1234АА"
    d["make"] = form.get("make", "").strip()
    d["model"] = form.get("model", "").strip()
    for f in ("make", "model"):
        if not d[f]:
            e[f] = "Обов'язкове поле"
    d["year"] = as_int(form.get("year"), "year", e, 1980, date.today().year + 1)
    d["mileage_km"] = as_int(form.get("mileage_km", "0"), "mileage_km", e, 0, 2_000_000)
    return d, e


def part(form):
    e, d = {}, {}
    d["sku"] = form.get("sku", "").strip().upper()
    if not re.match(r"^[A-Z0-9-]{3,20}$", d["sku"]):
        e["sku"] = "3–20 символів: латиниця, цифри, дефіс"
    d["name"] = form.get("name", "").strip()
    d["brand"] = form.get("brand", "").strip()
    for f in ("name", "brand"):
        if not d[f]:
            e[f] = "Обов'язкове поле"
    d["unit_price"] = as_money(form.get("unit_price"), "unit_price", e)
    d["stock_qty"] = as_int(form.get("stock_qty", "0"), "stock_qty", e, 0, 100000)
    d["min_qty"] = as_int(form.get("min_qty", "2"), "min_qty", e, 0, 1000)
    return d, e


def service(form):
    e, d = {}, {}
    d["name"] = form.get("name", "").strip()
    d["category"] = form.get("category", "").strip()
    for f in ("name", "category"):
        if not d[f]:
            e[f] = "Обов'язкове поле"
    try:
        d["norm_hours"] = round(float(form.get("norm_hours", "").replace(",", ".")), 2)
        if not 0 < d["norm_hours"] <= 40:
            raise ValueError
    except ValueError:
        e["norm_hours"] = "Від 0.1 до 40 годин"
    d["hour_price"] = as_money(form.get("hour_price"), "hour_price", e)
    return d, e
