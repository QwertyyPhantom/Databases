"""Аутентифікація: хешування паролів (PBKDF2-SHA256), сесії, перевірка ролей, ключі API."""
import hashlib
import hmac
import secrets

from fastapi import Depends, Header, HTTPException, Request

from .db import fetch_one

ROLES = {"admin": "адміністратор", "manager": "менеджер", "mechanic": "майстер"}
ITERATIONS = 120_000


def hash_password(password: str) -> str:
    salt = secrets.token_hex(8)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), ITERATIONS).hex()
    return f"pbkdf2_sha256${ITERATIONS}${salt}${digest}"


def verify_password(password: str, stored: str) -> bool:
    try:
        _, iterations, salt, digest = stored.split("$")
    except ValueError:
        return False
    check = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), int(iterations)).hex()
    return hmac.compare_digest(check, digest)          # порівняння за сталий час


class LoginRequired(Exception):
    pass


class Forbidden(Exception):
    pass


def current_user(request: Request) -> dict:
    user = request.session.get("user")
    if not user:
        raise LoginRequired()
    return user


def require(*roles):
    """Залежність FastAPI: пускає лише користувачів з указаними ролями."""
    def checker(user: dict = Depends(current_user)):
        if roles and user["role"] not in roles:
            raise Forbidden()
        return user
    return checker


def api_user(x_api_key: str = Header(..., description="Ключ API користувача (сторінка «Профіль»)")) -> dict:
    user = fetch_one("SELECT user_id, username, role FROM users WHERE api_token = %s", (x_api_key,))
    if not user:
        raise HTTPException(status_code=401, detail="Невірний ключ API")
    return user


def api_require(*roles):
    def checker(user: dict = Depends(api_user)):
        if roles and user["role"] not in roles:
            raise HTTPException(status_code=403, detail="Недостатньо прав")
        return user
    return checker
