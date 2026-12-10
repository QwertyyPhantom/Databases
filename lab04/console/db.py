"""Підключення до PostgreSQL і допоміжні функції для консольного застосунку."""
import os

import psycopg
from psycopg.rows import dict_row

DSN = os.environ.get("DATABASE_URL", "postgresql://postgres:postgres@localhost:5434/sto")


def connect():
    conn = psycopg.connect(DSN, row_factory=dict_row, autocommit=True)
    # ім'я «користувача» для журналу змін (тригер trg_audit)
    conn.execute("SELECT set_config('app.user', 'console', false)")
    return conn


def fetch(conn, sql, params=()):
    return conn.execute(sql, params).fetchall()


def fetch_one(conn, sql, params=()):
    return conn.execute(sql, params).fetchone()


def table(rows, columns=None):
    """Друкує список словників як текстову таблицю."""
    if not rows:
        print("  (немає записів)")
        return
    columns = columns or list(rows[0].keys())
    data = [["" if r[c] is None else str(r[c]) for c in columns] for r in rows]
    widths = [min(max(len(c), *(len(row[i]) for row in data)), 40) for i, c in enumerate(columns)]
    line = "+".join("-" * (w + 2) for w in widths)
    print(" " + " | ".join(c.ljust(w) for c, w in zip(columns, widths)))
    print("-" + line)
    for row in data:
        print(" " + " | ".join(v[:w].ljust(w) for v, w in zip(row, widths)))
    print(f"  ({len(rows)} записів)")
