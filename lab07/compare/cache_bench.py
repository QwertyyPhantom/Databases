"""Ефект кешування популярних запитів (рівень 3). Запуск: docker compose exec web python /srv/compare/cache_bench.py
Запити йдуть по HTTP до самого вебзастосунку; заголовок X-Cache показує, звідки взято відповідь."""
import json
import statistics
import time
import urllib.request

BASE = "http://localhost:8000/api"


def call(path, method="GET"):
    t = time.perf_counter()
    with urllib.request.urlopen(urllib.request.Request(BASE + path, method=method)) as r:
        body = r.read()
        return (time.perf_counter() - t) * 1000, r.headers.get("X-Cache"), body


call("/cache", "DELETE")                                   # чистий старт: кеш порожній
for path in ("/stats/overview", "/posts/popular"):
    first, state, _ = call(path)
    hits = [call(path) for _ in range(50)]
    mean_hit = statistics.mean(h[0] for h in hits)
    print(f"GET {path:17} перший: {first:6.2f} мс ({state})   наступні 50: {mean_hit:5.2f} мс ({hits[-1][1]})   "
          f"прискорення ×{first / mean_hit:.1f}")

print("\nСкидання після зміни даних: новий пост, лайк або коментар викликає cache.invalidate()")
call("/cache", "DELETE")
print(f"після скидання: {call('/stats/overview')[1]}, повторно: {call('/stats/overview')[1]}")
info = json.loads(call("/cache")[2])
print(f"\nСтатистика кешу: влучань {info['hits']}, промахів {info['misses']}, скидань {info['invalidations']}, ключі: {', '.join(info['keys'])}")
