"""«Журнал АвтоДрайв» — блог СТО на MongoDB. Сторінки (HTML + JavaScript) і REST API."""
import os

from fastapi import FastAPI, Request
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from starlette.middleware.sessions import SessionMiddleware

from .api import api, get_post
from .auth import current_user, verify_password
from .db import db, now

app = FastAPI(title="Журнал АвтоДрайв — REST API", version="1.0",
              description="Блог СТО «АвтоДрайв» на MongoDB. Запити зі зміною даних потребують входу (cookie-сесія).")
app.add_middleware(SessionMiddleware, secret_key=os.environ.get("SECRET_KEY", "dev"), max_age=7 * 24 * 3600)
HERE = os.path.dirname(__file__)
app.mount("/static", StaticFiles(directory=os.path.join(HERE, "static")), name="static")
app.include_router(api)
tpl = Jinja2Templates(directory=os.path.join(HERE, "templates"))
ROLES = {"admin": "адміністратор", "author": "автор", "reader": "читач"}


def page(request, name, **ctx):
    u = current_user(request)
    unread = db.notifications.count_documents({"user_id": u["_id"], "read": False}) if u else 0
    return tpl.TemplateResponse(request, name, {"user": u, "roles": ROLES, "unread": unread, **ctx})


@app.get("/", include_in_schema=False)
def index(request: Request):
    cats = list(db.categories.find({"kind": "category"}, {"name": 1}).sort("name", 1))
    return page(request, "index.html", categories=cats)


@app.get("/p/{slug}", include_in_schema=False)
def post_page(request: Request, slug: str):
    return page(request, "post.html", slug=slug)


@app.get("/new", include_in_schema=False)
@app.get("/edit/{slug}", include_in_schema=False)
def editor(request: Request, slug: str = ""):
    u = current_user(request)
    if not u or u["role"] not in ("admin", "author"):
        return RedirectResponse("/login?next=/new", 303)
    post = get_post(slug) if slug else None
    cats = list(db.categories.find({"kind": "category"}, {"name": 1}).sort("name", 1))
    tags = [t["name"] for t in db.categories.find({"kind": "tag"}).sort("name", 1)]
    return page(request, "editor.html", post=post, categories=cats, all_tags=tags)


@app.get("/history/{slug}", include_in_schema=False)
def history(request: Request, slug: str):
    return page(request, "history.html", slug=slug)


@app.get("/moderation", include_in_schema=False)
def moderation(request: Request):
    return page(request, "moderation.html")


@app.get("/notifications", include_in_schema=False)
def notifications(request: Request):
    return page(request, "notifications.html")


@app.get("/map", include_in_schema=False)
def geo_map(request: Request):
    points = list(db.posts.find({"status": "published", "location": {"$exists": True}},
                                {"_id": 0, "title": 1, "slug": 1, "place_name": 1, "location": 1, "category.name": 1}))
    return page(request, "map.html", points=points)


@app.get("/analytics", include_in_schema=False)
def analytics(request: Request):
    return page(request, "analytics.html")


@app.get("/login", include_in_schema=False)
def login_form(request: Request, next: str = "/"):
    demo = list(db.users.find({}, {"username": 1, "role": 1, "profile.full_name": 1}).sort([("role", 1), ("username", 1)]))
    return page(request, "login.html", next=next, demo=demo)


@app.post("/login", include_in_schema=False)
async def login(request: Request):
    form = await request.form()
    u = db.users.find_one({"username": form.get("username", "").strip().lower(), "status": "active"})
    if not u or not verify_password(form.get("password", ""), u["password_hash"]):
        demo = list(db.users.find({}, {"username": 1, "role": 1, "profile.full_name": 1}).sort([("role", 1), ("username", 1)]))
        return page(request, "login.html", next=form.get("next", "/"), demo=demo, error="Невірний логін або пароль")
    db.users.update_one({"_id": u["_id"]}, {"$set": {"last_login": now()}})
    request.session["uid"] = str(u["_id"])
    return RedirectResponse(form.get("next") or "/", 303)


@app.get("/logout", include_in_schema=False)
def logout(request: Request):
    request.session.clear()
    return RedirectResponse("/", 303)
