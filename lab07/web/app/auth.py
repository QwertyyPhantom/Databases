"""Паролі (PBKDF2) і поточний користувач із сесії."""
import hashlib
import hmac
import secrets

from fastapi import HTTPException, Request

from .db import db, oid

ITER = 100_000


def hash_password(password: str) -> str:
    salt = secrets.token_hex(8)
    return f"pbkdf2${ITER}${salt}${hashlib.pbkdf2_hmac('sha256', password.encode(), salt.encode(), ITER).hex()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        _, it, salt, digest = stored.split("$")
    except ValueError:
        return False
    check = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), int(it)).hex()
    return hmac.compare_digest(check, digest)


def current_user(request: Request):
    """Користувач із сесії або None (гість)."""
    uid = request.session.get("uid")
    if not uid:
        return None
    return db.users.find_one({"_id": oid(uid), "status": "active"}, {"password_hash": 0})


def need_user(request: Request):
    u = current_user(request)
    if not u:
        raise HTTPException(401, "Потрібно увійти")
    return u


def need_role(*roles):
    def dep(request: Request):
        u = need_user(request)
        if u["role"] not in roles:
            raise HTTPException(403, "Недостатньо прав")
        return u
    return dep
