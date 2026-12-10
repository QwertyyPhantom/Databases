"""Пул з'єднань з PostgreSQL. Кожен запит веб-застосунку передає ім'я користувача в змінну сеансу
app.user — його записує в журнал тригер trg_audit."""
import os
from contextlib import contextmanager

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

pool = ConnectionPool(os.environ.get("DATABASE_URL", "postgresql://postgres:postgres@localhost:5434/sto"),
                      min_size=1, max_size=10, kwargs={"row_factory": dict_row, "autocommit": True}, open=False)


@contextmanager
def connection(username: str = "web"):
    with pool.connection() as conn:
        conn.execute("SELECT set_config('app.user', %s, false)", (username,))
        yield conn


def fetch(sql, params=(), user="web"):
    with connection(user) as conn:
        return conn.execute(sql, params).fetchall()


def fetch_one(sql, params=(), user="web"):
    with connection(user) as conn:
        return conn.execute(sql, params).fetchone()


def execute(sql, params=(), user="web"):
    with connection(user) as conn:
        cur = conn.execute(sql, params)
        return cur.fetchone() if cur.description else cur.rowcount


def log_event(user: str, action: str, details: dict | None = None):
    """Події, яких не видно тригерам (вхід, вихід, експорт звітів)."""
    from psycopg.types.json import Jsonb
    execute("INSERT INTO audit_log (username, action, table_name, details) VALUES (%s, %s, 'app', %s)",
            (user, action, Jsonb(details or {})), user)
