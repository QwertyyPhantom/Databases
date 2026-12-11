"""REST API «Журналу АвтоДрайв». Документація: /docs"""
from datetime import timedelta

from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from pydantic import BaseModel, Field
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError, WriteError

from . import cache
from .auth import current_user, need_role, need_user
from .db import client, db, jsonable, now, oid, slugify

api = APIRouter(prefix="/api", tags=["REST API"])
STAFF = ("admin", "author")
CARD = {"title": 1, "slug": 1, "excerpt": 1, "author": 1, "category": 1, "tags": 1, "statistics": 1,
        "published_at": 1, "place_name": 1}


# ---------------------------------------------------------------- допоміжне
def comment_tree(comments, parent=None, depth=0):
    """Рекурсивно будує дерево відповідей з плаского масиву коментарів (поле parent_id)."""
    out = []
    for c in sorted((c for c in comments if c.get("parent_id") == parent), key=lambda c: c["created_at"]):
        out.append({**c, "depth": depth, "replies": comment_tree(comments, c["comment_id"], depth + 1)})
    return out


def notify(user_id, kind, post, text):
    db.notifications.insert_one({"user_id": user_id, "type": kind, "post_id": post["_id"], "post_slug": post["slug"],
                                 "post_title": post["title"], "text": text, "read": False, "created_at": now()})


def on_comment_approved(post, c):
    """Сповіщення: автору поста — про новий коментар, автору батьківського коментаря — про відповідь."""
    if c["author"]["user_id"] != post["author"]["user_id"]:
        notify(post["author"]["user_id"], "comment", post, f"{c['author']['username']} прокоментував(-ла): «{c['text'][:80]}»")
    if c.get("parent_id"):
        parent = next((x for x in post["comments"] if x["comment_id"] == c["parent_id"]), None)
        if parent and parent["author"]["user_id"] != c["author"]["user_id"]:
            notify(parent["author"]["user_id"], "reply", post, f"{c['author']['username']} відповів(-ла) на ваш коментар")


def get_post(slug):
    p = db.posts.find_one({"slug": slug})
    if not p:
        raise HTTPException(404, "Пост не знайдено")
    return p


# ---------------------------------------------------------------- стрічка: фільтри, теги, пошук, пагінація
@api.get("/posts", summary="Стрічка постів: пагінація через агрегаційний конвеєр ($facet)")
def list_posts(response: Response, page: int = Query(1, ge=1), size: int = Query(9, ge=1, le=50), q: str = "",
               tags: str = "", mode: str = Query("all", pattern="^(all|any)$"), category: str = "", author: str = "",
               sort: str = Query("new", pattern="^(new|popular|rating|relevance)$")):
    match = {"status": "published"}
    if q:
        match["$text"] = {"$search": q}
    tag_list = [t for t in tags.split(",") if t]
    if tag_list:
        match["tags"] = {"$all" if mode == "all" else "$in": tag_list}
    if category:
        match["category.name"] = category
    if author:
        match["author.username"] = author
    order = {"new": {"published_at": -1}, "popular": {"statistics.views": -1}, "rating": {"statistics.likes": -1},
             "relevance": {"score": {"$meta": "textScore"}}}[sort if (sort != "relevance" or q) else "new"]
    pipeline = [{"$match": match}]
    if q:
        pipeline.append({"$addFields": {"score": {"$meta": "textScore"}}})
    pipeline += [
        {"$sort": {**order, "_id": 1}},
        {"$facet": {
            "items": [{"$skip": (page - 1) * size}, {"$limit": size}, {"$project": {**CARD, **({"score": 1} if q else {})}}],
            "total": [{"$count": "n"}]}},
        {"$project": {"items": 1, "total": {"$ifNull": [{"$first": "$total.n"}, 0]}}}]
    res = next(db.posts.aggregate(pipeline))
    total = res["total"]
    return jsonable({"page": page, "size": size, "total": total, "pages": (total + size - 1) // size, "items": res["items"]})


@api.get("/posts/popular", summary="10 найпопулярніших постів (кешується на 60 с)")
def popular(response: Response):
    data, state = cache.cached("posts:popular", 60, lambda: jsonable(list(
        db.posts.find({"status": "published"}, {"title": 1, "slug": 1, "statistics": 1}).sort("statistics.views", -1).limit(10))))
    response.headers["X-Cache"] = state
    return data


@api.get("/posts/{slug}", summary="Пост з деревом схвалених коментарів")
def post_detail(slug: str, request: Request):
    p = get_post(slug)
    u = current_user(request)
    if p["status"] != "published" and not (u and (u["role"] == "admin" or u["_id"] == p["author"]["user_id"])):
        raise HTTPException(404, "Пост не знайдено")
    visible = [c for c in p["comments"] if c["status"] == "approved" or (u and c["author"]["user_id"] == u["_id"])]
    p["comments"] = comment_tree(visible)
    p["my_vote"] = next((v["value"] for v in p.pop("voters", []) if u and v["user_id"] == u["_id"]), 0)
    author = db.users.find_one({"_id": p["author"]["user_id"]}, {"profile": 1, "statistics": 1, "role": 1})
    p["author_profile"] = author
    return jsonable(p)


@api.post("/posts/{slug}/view", summary="Зарахувати перегляд ($inc + документ-кошик за день)")
def add_view(slug: str):
    p = db.posts.find_one_and_update({"slug": slug, "status": "published"}, {"$inc": {"statistics.views": 1}},
                                     projection={"statistics.views": 1}, return_document=ReturnDocument.AFTER)
    if not p:
        raise HTTPException(404, "Пост не знайдено")
    db.post_views_daily.update_one({"post_id": p["_id"], "day": now().strftime("%Y-%m-%d")}, {"$inc": {"views": 1}}, upsert=True)
    return {"views": p["statistics"]["views"]}


class Vote(BaseModel):
    value: int = Field(description="1 — подобається, -1 — не подобається; повторне натискання скасовує голос")


@api.post("/posts/{slug}/reactions", summary="Лайк / дизлайк (один голос на користувача)")
def react(slug: str, vote: Vote, user=Depends(need_user)):
    if vote.value not in (1, -1):
        raise HTTPException(422, "value має бути 1 або -1")
    p = db.posts.find_one({"slug": slug}, {"voters": 1})
    if not p:
        raise HTTPException(404, "Пост не знайдено")
    old = next((v["value"] for v in p.get("voters", []) if v["user_id"] == user["_id"]), 0)
    field = {1: "statistics.likes", -1: "statistics.dislikes"}
    inc = {}
    if old:
        inc[field[old]] = -1
    new = 0 if old == vote.value else vote.value
    if new:
        inc[field[new]] = inc.get(field[new], 0) + 1
    db.posts.update_one({"_id": p["_id"]}, {"$pull": {"voters": {"user_id": user["_id"]}}})
    upd = {"$inc": inc} if inc else {}
    if new:
        upd["$push"] = {"voters": {"user_id": user["_id"], "value": new}}
    if upd:
        db.posts.update_one({"_id": p["_id"]}, upd)
    cache.invalidate("posts:")
    s = db.posts.find_one({"_id": p["_id"]}, {"statistics": 1})["statistics"]
    return {"my_vote": new, "likes": s["likes"], "dislikes": s["dislikes"]}


# ---------------------------------------------------------------- створення і редагування з версіонуванням
class PostIn(BaseModel):
    title: str = Field(min_length=3, max_length=200)
    content: str = Field(min_length=20)
    excerpt: str = Field(default="", max_length=400)
    category: str
    tags: list[str] = Field(default=[], max_length=10)
    status: str = Field(default="published", pattern="^(draft|published|archived)$")
    lng: float | None = None
    lat: float | None = None
    place_name: str = ""


def post_fields(body: PostIn):
    cat = db.categories.find_one({"kind": "category", "name": body.category})
    if not cat:
        raise HTTPException(422, "Невідома категорія")
    tags = list(dict.fromkeys(t.strip() for t in body.tags if t.strip()))
    fields = {"title": body.title.strip(), "content": body.content.strip(),
              "excerpt": (body.excerpt.strip() or body.content.strip()[:180]),
              "category": {"category_id": cat["_id"], "name": cat["name"]}, "tags": tags, "status": body.status}
    if body.lng is not None and body.lat is not None:
        fields["location"] = {"type": "Point", "coordinates": [body.lng, body.lat]}
        fields["place_name"] = body.place_name.strip()
    return fields


@api.post("/posts", status_code=201, summary="Створити пост (автор, адміністратор)")
def create_post(body: PostIn, user=Depends(need_role(*STAFF))):
    doc = {**post_fields(body), "slug": slugify(body.title),
           "author": {"user_id": user["_id"], "username": user["username"], "full_name": user["profile"]["full_name"]},
           "comments": [], "voters": [], "statistics": {"views": 0, "likes": 0, "dislikes": 0, "comments_count": 0},
           "version": 1, "created_at": now(), "updated_at": now()}
    if doc["status"] == "published":
        doc["published_at"] = now()
    try:
        db.posts.insert_one(doc)
    except DuplicateKeyError:
        raise HTTPException(409, "Пост з такою назвою вже існує")
    except WriteError as e:
        raise HTTPException(422, "Документ не пройшов валідацію схеми: " + str(e.details.get("errmsg", e)))
    db.users.update_one({"_id": user["_id"]}, {"$inc": {"statistics.posts_count": 1}})
    db.categories.update_one({"_id": doc["category"]["category_id"]}, {"$inc": {"statistics.posts_count": 1}})
    cache.invalidate()
    return {"slug": doc["slug"]}


@api.put("/posts/{slug}", summary="Редагувати пост: попередня версія зберігається в post_versions (транзакція)")
def edit_post(slug: str, body: PostIn, user=Depends(need_role(*STAFF))):
    p = get_post(slug)
    if user["role"] != "admin" and p["author"]["user_id"] != user["_id"]:
        raise HTTPException(403, "Редагувати можна лише власні пости")
    fields = post_fields(body)
    with client.start_session() as s, s.start_transaction():
        # знімок поточної версії і оновлення поста — разом або нічого (багатодокументна транзакція)
        db.post_versions.insert_one({"post_id": p["_id"], "version": p.get("version", 1),
                                     "title": p["title"], "excerpt": p.get("excerpt", ""), "content": p["content"],
                                     "category": p["category"], "tags": p["tags"], "status": p["status"],
                                     "saved_at": now(), "replaced_by": user["username"]}, session=s)
        extra = {"published_at": now()} if fields["status"] == "published" and not p.get("published_at") else {}
        r = db.posts.update_one({"_id": p["_id"], "version": p.get("version", 1)},
                                {"$set": {**fields, **extra, "updated_at": now(), "updated_by": user["username"]},
                                 "$inc": {"version": 1}}, session=s)
        if r.modified_count != 1:   # виняток усередині блоку скасовує транзакцію разом зі знімком версії
            raise HTTPException(409, "Пост щойно змінив інший користувач — оновіть сторінку")
    cache.invalidate()
    return {"slug": slug, "version": p.get("version", 1) + 1}


@api.get("/posts/{slug}/versions", summary="Історія редагувань поста")
def versions(slug: str):
    p = get_post(slug)
    rows = list(db.post_versions.find({"post_id": p["_id"]}).sort("version", -1))
    return jsonable({"current": {"version": p.get("version", 1), "title": p["title"], "content": p["content"],
                                 "excerpt": p.get("excerpt", ""), "tags": p["tags"], "updated_at": p.get("updated_at"),
                                 "updated_by": p.get("updated_by", p["author"]["username"])}, "versions": rows})


@api.post("/posts/{slug}/versions/{version}/restore", summary="Відновити попередню версію (теж стає новою версією)")
def restore(slug: str, version: int, user=Depends(need_role(*STAFF))):
    p = get_post(slug)
    v = db.post_versions.find_one({"post_id": p["_id"], "version": version})
    if not v:
        raise HTTPException(404, "Версію не знайдено")
    body = PostIn(title=v["title"], content=v["content"], excerpt=v.get("excerpt", ""), category=v["category"]["name"],
                  tags=v["tags"], status=v["status"])
    return edit_post(slug, body, user)


# ---------------------------------------------------------------- коментарі, модерація, сповіщення
class CommentIn(BaseModel):
    text: str = Field(min_length=2, max_length=2000)
    parent_id: str | None = None


@api.post("/posts/{slug}/comments", status_code=201, summary="Додати коментар або відповідь")
def add_comment(slug: str, body: CommentIn, user=Depends(need_user)):
    p = get_post(slug)
    parent = oid(body.parent_id) if body.parent_id else None
    if body.parent_id and not any(c["comment_id"] == parent for c in p["comments"]):
        raise HTTPException(404, "Коментар, на який ви відповідаєте, не знайдено")
    # коментарі читачів проходять модерацію, авторів і адміністраторів — публікуються одразу
    status = "approved" if user["role"] in STAFF else "pending"
    c = {"comment_id": ObjectId(), "parent_id": parent, "author": {"user_id": user["_id"], "username": user["username"]},
         "text": body.text.strip(), "created_at": now(), "status": status, "likes": 0}
    db.posts.update_one({"_id": p["_id"]}, {"$push": {"comments": c},
                                            "$inc": {"statistics.comments_count": 1 if status == "approved" else 0}})
    db.users.update_one({"_id": user["_id"]}, {"$inc": {"statistics.comments_count": 1}})
    if status == "approved":
        on_comment_approved(p, c)
    cache.invalidate("stats:")
    return {"status": status, "comment_id": str(c["comment_id"])}


@api.get("/moderation", summary="Черга коментарів на модерацію (адміністратор)")
def moderation_queue(user=Depends(need_role("admin"))):
    return jsonable(list(db.posts.aggregate([
        {"$match": {"comments.status": "pending"}},
        {"$unwind": "$comments"}, {"$match": {"comments.status": "pending"}},
        {"$project": {"_id": 0, "post_id": "$_id", "slug": 1, "title": 1, "comment": "$comments"}},
        {"$sort": {"comment.created_at": 1}}])))


class Decision(BaseModel):
    status: str = Field(pattern="^(approved|rejected)$")


@api.post("/moderation/{post_id}/{comment_id}", summary="Схвалити або відхилити коментар")
def moderate(post_id: str, comment_id: str, body: Decision, user=Depends(need_role("admin"))):
    pid, cid = oid(post_id), oid(comment_id)
    p = db.posts.find_one({"_id": pid, "comments.comment_id": cid})
    if not p:
        raise HTTPException(404, "Коментар не знайдено")
    c = next(x for x in p["comments"] if x["comment_id"] == cid)
    # оператор $[c] з arrayFilters змінює статус саме цього елемента масиву
    db.posts.update_one({"_id": pid}, {"$set": {"comments.$[c].status": body.status, "comments.$[c].moderated_by": user["username"]},
                                       "$inc": {"statistics.comments_count": 1 if body.status == "approved" and c["status"] != "approved" else 0}},
                        array_filters=[{"c.comment_id": cid}])
    if body.status == "approved":
        on_comment_approved(p, c)
    else:
        notify(c["author"]["user_id"], "moderation", p, "Ваш коментар відхилено модератором")
    cache.invalidate("stats:")
    return {"status": body.status}


@api.get("/notifications", summary="Мої сповіщення")
def my_notifications(user=Depends(need_user)):
    return jsonable(list(db.notifications.find({"user_id": user["_id"]}).sort("created_at", -1).limit(50)))


@api.post("/notifications/read", summary="Позначити всі сповіщення прочитаними")
def read_all(user=Depends(need_user)):
    return {"updated": db.notifications.update_many({"user_id": user["_id"], "read": False}, {"$set": {"read": True}}).modified_count}


# ---------------------------------------------------------------- довідники, геопошук, статистика
@api.get("/categories", summary="Категорії з кількістю постів")
def categories():
    return jsonable(list(db.categories.find({"kind": "category"}).sort("name", 1)))


@api.get("/tags", summary="Теги з кількістю постів")
def tags():
    data, _ = cache.cached("stats:tags", 120, lambda: list(db.posts.aggregate([
        {"$match": {"status": "published"}}, {"$unwind": "$tags"},
        {"$group": {"_id": "$tags", "posts": {"$sum": 1}}}, {"$sort": {"posts": -1, "_id": 1}},
        {"$project": {"_id": 0, "tag": "$_id", "posts": 1}}])))
    return data


@api.get("/geo", summary="Пости поблизу точки ($geoNear), відстань у км")
def near(lng: float, lat: float, km: float = Query(10, gt=0, le=200)):
    return jsonable(list(db.posts.aggregate([
        {"$geoNear": {"near": {"type": "Point", "coordinates": [lng, lat]}, "distanceField": "dist",
                      "maxDistance": km * 1000, "query": {"status": "published"}, "spherical": True}},
        {"$project": {"title": 1, "slug": 1, "place_name": 1, "location": 1, "category": "$category.name",
                      "km": {"$round": [{"$divide": ["$dist", 1000]}, 2]}}}])))


def compute_overview():
    pub = {"$match": {"status": "published"}}
    totals = next(db.posts.aggregate([pub, {"$group": {"_id": None, "posts": {"$sum": 1}, "views": {"$sum": "$statistics.views"},
                                                       "likes": {"$sum": "$statistics.likes"},
                                                       "comments": {"$sum": {"$size": "$comments"}}}}]))
    return jsonable({
        "totals": {k: totals[k] for k in ("posts", "views", "likes", "comments")} | {"users": db.users.count_documents({})},
        "top_authors": list(db.posts.aggregate([
            pub, {"$group": {"_id": "$author.username", "name": {"$first": "$author.full_name"}, "posts": {"$sum": 1},
                             "views": {"$sum": "$statistics.views"}, "likes": {"$sum": "$statistics.likes"}}},
            {"$sort": {"posts": -1, "views": -1}}, {"$limit": 10},
            {"$project": {"_id": 0, "username": "$_id", "name": 1, "posts": 1, "views": 1, "likes": 1,
                          "avg_views": {"$round": [{"$divide": ["$views", "$posts"]}, 0]}}}])),
        "categories": list(db.posts.aggregate([
            pub, {"$group": {"_id": "$category.name", "posts": {"$sum": 1}, "views": {"$sum": "$statistics.views"}}},
            {"$sort": {"posts": -1, "views": -1}}, {"$project": {"_id": 0, "category": "$_id", "posts": 1, "views": 1}}])),
        "comments": next(db.posts.aggregate([
            pub, {"$project": {"n": {"$size": "$comments"},
                               "approved": {"$size": {"$filter": {"input": "$comments", "cond": {"$eq": ["$$this.status", "approved"]}}}},
                               "pending": {"$size": {"$filter": {"input": "$comments", "cond": {"$eq": ["$$this.status", "pending"]}}}},
                               "replies": {"$size": {"$filter": {"input": "$comments", "cond": {"$ne": ["$$this.parent_id", None]}}}}}},
            {"$group": {"_id": None, "total": {"$sum": "$n"}, "approved": {"$sum": "$approved"}, "pending": {"$sum": "$pending"},
                        "replies": {"$sum": "$replies"}, "avg": {"$avg": "$n"}, "max": {"$max": "$n"}}},
            {"$project": {"_id": 0, "total": 1, "approved": 1, "pending": 1, "replies": 1, "max": 1, "avg": {"$round": ["$avg", 2]}}}])),
        "views_by_month": list(db.post_views_daily.aggregate([
            {"$group": {"_id": {"$substrCP": ["$day", 0, 7]}, "views": {"$sum": "$views"}}}, {"$sort": {"_id": 1}},
            {"$project": {"_id": 0, "month": "$_id", "views": 1}}])),
        "top_posts": list(db.posts.find({"status": "published"}, {"_id": 0, "title": 1, "slug": 1, "statistics": 1})
                          .sort("statistics.views", -1).limit(5)),
    })


@api.get("/stats/overview", summary="Статистика для аналітичної панелі (кешується на 60 с)")
def overview(response: Response):
    data, state = cache.cached("stats:overview", 60, compute_overview)
    response.headers["X-Cache"] = state
    return data


@api.get("/cache", summary="Стан кешу: влучання, промахи, ключі")
def cache_info():
    return cache.info()


@api.delete("/cache", summary="Скинути кеш (адміністратор або службовий виклик з самого сервера)")
def cache_clear(request: Request):
    u = current_user(request)
    if not (u and u["role"] == "admin") and request.client.host not in ("127.0.0.1", "::1"):
        raise HTTPException(403, "Недостатньо прав")
    cache.invalidate()
    return cache.info()
