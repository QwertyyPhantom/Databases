"""Кешування популярних запитів у пам'яті застосунку (рівень 3).
Результат зберігається на TTL секунд; будь-яка зміна постів скидає кеш, тому дані не застарівають."""
import threading
import time

_store: dict = {}
_lock = threading.Lock()
stats = {"hits": 0, "misses": 0, "invalidations": 0}


def cached(key: str, ttl: int, compute):
    """Повертає (значення, 'HIT' | 'MISS')."""
    now = time.monotonic()
    with _lock:
        item = _store.get(key)
        if item and item[0] > now:
            stats["hits"] += 1
            return item[1], "HIT"
    value = compute()
    with _lock:
        _store[key] = (now + ttl, value)
        stats["misses"] += 1
    return value, "MISS"


def invalidate(prefix: str = ""):
    with _lock:
        for k in [k for k in _store if k.startswith(prefix)]:
            del _store[k]
        stats["invalidations"] += 1


def info():
    with _lock:
        return {**stats, "keys": sorted(_store), "size": len(_store)}
