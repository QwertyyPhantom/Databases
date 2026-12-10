"""Точка входу вебзастосунку СТО «АвтоДрайв» (FastAPI)."""
import os
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles
from starlette.middleware.sessions import SessionMiddleware

from .api import api
from .auth import Forbidden, LoginRequired
from .db import pool
from .views import render, router


@asynccontextmanager
async def lifespan(app):
    pool.open(wait=True)
    yield
    pool.close()


app = FastAPI(title="СТО «АвтоДрайв» API", version="1.0",
              description="REST API інформаційної системи автосервісу. Авторизація — заголовок **X-API-Key**.",
              lifespan=lifespan)
app.add_middleware(SessionMiddleware, secret_key=os.environ.get("SECRET_KEY", "dev-secret"), max_age=8 * 3600)
app.mount("/static", StaticFiles(directory=os.path.join(os.path.dirname(__file__), "static")), name="static")
app.include_router(router, include_in_schema=False)   # HTML-сторінки не показуємо в документації API
app.include_router(api)


@app.exception_handler(LoginRequired)
def need_login(request: Request, exc):
    return RedirectResponse("/login", status_code=303)


@app.exception_handler(Forbidden)
def forbidden(request: Request, exc):
    response = render(request, "error.html", code=403, text="Недостатньо прав для цієї сторінки")
    response.status_code = 403
    return response


@app.exception_handler(LookupError)
def not_found(request: Request, exc):
    response = render(request, "error.html", code=404, text="Сторінку не знайдено")
    response.status_code = 404
    return response
