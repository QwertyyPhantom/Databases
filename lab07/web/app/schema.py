"""Колекції з валідацією $jsonSchema та індекси (крок 2–3 і 5 завдання)."""
from pymongo import ASCENDING, DESCENDING, GEOSPHERE, TEXT

from .db import db

STR = {"bsonType": "string"}
DATE = {"bsonType": "date"}
NUM = {"bsonType": ["int", "long", "double"], "minimum": 0}

USERS = {
    "bsonType": "object",
    "required": ["username", "email", "password_hash", "role", "profile", "statistics", "created_at", "status"],
    "properties": {
        "username": {"bsonType": "string", "pattern": "^[a-z0-9_]{3,30}$", "description": "3–30 латинських літер, цифр, _"},
        "email": {"bsonType": "string", "pattern": r"^[^@\s]+@[^@\s]+\.[a-z]{2,}$"},
        "password_hash": STR,
        "role": {"enum": ["admin", "author", "reader"]},
        "profile": {"bsonType": "object", "required": ["full_name"], "properties": {
            "full_name": {"bsonType": "string", "minLength": 3}, "bio": STR, "city": STR, "avatar_url": STR}},
        "statistics": {"bsonType": "object", "properties": {"posts_count": NUM, "comments_count": NUM}},
        "created_at": DATE, "last_login": DATE,
        "status": {"enum": ["active", "suspended", "deleted"]},
    },
}

COMMENT = {
    "bsonType": "object",
    "required": ["comment_id", "author", "text", "created_at", "status"],
    "properties": {
        "comment_id": {"bsonType": "objectId"},
        "parent_id": {"bsonType": ["objectId", "null"], "description": "відповідь на інший коментар (дерево)"},
        "author": {"bsonType": "object", "required": ["user_id", "username"]},
        "text": {"bsonType": "string", "minLength": 2, "maxLength": 2000},
        "created_at": DATE,
        "status": {"enum": ["pending", "approved", "rejected"]},
        "likes": NUM,
    },
}

POSTS = {
    "bsonType": "object",
    "required": ["title", "slug", "content", "author", "category", "tags", "status", "comments", "statistics", "created_at"],
    "properties": {
        "title": {"bsonType": "string", "minLength": 3, "maxLength": 200},
        "slug": {"bsonType": "string", "pattern": "^[a-z0-9-]+$"},
        "content": {"bsonType": "string", "minLength": 20},
        "excerpt": {"bsonType": "string", "maxLength": 400},
        "author": {"bsonType": "object", "required": ["user_id", "username"]},
        "category": {"bsonType": "object", "required": ["category_id", "name"]},
        "tags": {"bsonType": "array", "maxItems": 10, "uniqueItems": True, "items": STR},
        "status": {"enum": ["draft", "published", "archived"]},
        "comments": {"bsonType": "array", "items": COMMENT},
        "statistics": {"bsonType": "object", "required": ["views", "likes", "dislikes", "comments_count"],
                       "properties": {"views": NUM, "likes": NUM, "dislikes": NUM, "comments_count": NUM}},
        "location": {"bsonType": "object", "required": ["type", "coordinates"], "properties": {
            "type": {"enum": ["Point"]}, "coordinates": {"bsonType": "array", "minItems": 2, "maxItems": 2}}},
        "version": {"bsonType": "int", "minimum": 1},
        "created_at": DATE, "updated_at": DATE, "published_at": DATE,
    },
}

CATEGORIES = {
    "bsonType": "object",
    "required": ["kind", "name", "slug", "created_at"],
    "properties": {
        "kind": {"enum": ["category", "tag"], "description": "у колекції зберігаються і категорії, і теги"},
        "name": {"bsonType": "string", "minLength": 2, "maxLength": 50},
        "slug": {"bsonType": "string", "pattern": "^[a-z0-9-]+$"},
        "description": STR,
        "parent_id": {"bsonType": ["objectId", "null"]},
        "statistics": {"bsonType": "object", "properties": {"posts_count": NUM}},
        "created_at": DATE,
    },
}

SCHEMAS = {"users": USERS, "posts": POSTS, "categories": CATEGORIES}


def create_collections():
    existing = set(db.list_collection_names())
    for name, schema in SCHEMAS.items():
        if name in existing:
            db.command("collMod", name, validator={"$jsonSchema": schema}, validationLevel="strict", validationAction="error")
        else:
            db.create_collection(name, validator={"$jsonSchema": schema}, validationLevel="strict", validationAction="error")
    for name in ("post_versions", "notifications", "post_views_daily"):
        if name not in existing:
            db.create_collection(name)


def create_indexes():
    db.users.create_index("username", unique=True, name="ux_users_username")
    db.users.create_index("email", unique=True, name="ux_users_email")
    db.categories.create_index([("kind", ASCENDING), ("slug", ASCENDING)], unique=True, name="ux_categories_kind_slug")
    p = db.posts
    p.create_index("slug", unique=True, name="ux_posts_slug")
    # стрічка: опубліковані пости, нові спочатку
    p.create_index([("status", ASCENDING), ("published_at", DESCENDING)], name="ix_posts_status_published")
    # пости автора і пости категорії (ESR: рівність → сортування за датою)
    p.create_index([("author.user_id", ASCENDING), ("published_at", DESCENDING)], name="ix_posts_author_date")
    p.create_index([("category.category_id", ASCENDING), ("published_at", DESCENDING)], name="ix_posts_category_date")
    p.create_index("tags", name="ix_posts_tags")                                         # multikey
    p.create_index([("statistics.views", DESCENDING)], name="ix_posts_views")           # популярні
    p.create_index([("title", TEXT), ("excerpt", TEXT), ("content", TEXT), ("tags", TEXT)],
                   weights={"title": 10, "tags": 5, "excerpt": 3, "content": 1},
                   default_language="none", name="txt_posts")
    p.create_index([("location", GEOSPHERE)], name="geo_posts_location", sparse=True)
    p.create_index("comments.status", name="ix_posts_comment_status")                 # черга модерації
    db.post_versions.create_index([("post_id", ASCENDING), ("version", DESCENDING)], unique=True, name="ux_versions")
    db.notifications.create_index([("user_id", ASCENDING), ("read", ASCENDING), ("created_at", DESCENDING)], name="ix_notif_user")
    db.post_views_daily.create_index([("post_id", ASCENDING), ("day", ASCENDING)], unique=True, name="ux_views_bucket")
