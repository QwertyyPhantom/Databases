"""Підключення до MongoDB і спільні допоміжні функції."""
import os
import re
from datetime import datetime, timezone

from bson import ObjectId
from pymongo import MongoClient

client = MongoClient(os.environ.get("MONGO_URL", "mongodb://localhost:27017/?replicaSet=rs7"), tz_aware=True)
db = client[os.environ.get("MONGO_DB", "autodrive_blog")]

TRANSLIT = dict(zip("абвгґдеєжзиіїйклмнопрстуфхцчшщьюя",
                    ["a", "b", "v", "h", "g", "d", "e", "ie", "zh", "z", "y", "i", "i", "i", "k", "l", "m", "n", "o", "p",
                     "r", "s", "t", "u", "f", "kh", "ts", "ch", "sh", "shch", "", "iu", "ia"]))


def now():
    return datetime.now(timezone.utc)


def slugify(text: str) -> str:
    """URL-ідентифікатор з українського заголовка: транслітерація + дефіси."""
    s = "".join(TRANSLIT.get(ch, ch) for ch in text.lower())
    return re.sub(r"[^a-z0-9]+", "-", s).strip("-")[:80]


def oid(value):
    try:
        return ObjectId(value)
    except Exception:
        return None


def jsonable(doc):
    """ObjectId і дати → рядки, щоб документ можна було віддати в JSON."""
    if isinstance(doc, list):
        return [jsonable(d) for d in doc]
    if isinstance(doc, dict):
        return {k: jsonable(v) for k, v in doc.items()}
    if isinstance(doc, ObjectId):
        return str(doc)
    if isinstance(doc, datetime):
        return doc.isoformat()
    return doc
