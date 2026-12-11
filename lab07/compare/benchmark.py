"""Порівняльні тести продуктивності MongoDB і PostgreSQL на однакових даних блогу (рівень 3).
Запуск: docker compose exec web python /srv/compare/benchmark.py
1) копіює дані з MongoDB у реляційну схему (6 таблиць);
2) виконує однакові за змістом операції N разів у кожній СУБД і порівнює середній час;
3) записує результати в docs/comparison_results.md."""
import os
import statistics
import time
from datetime import datetime

import psycopg
from bson import ObjectId
from pymongo import MongoClient

N = 300
mdb = MongoClient(os.environ["MONGO_URL"])[os.environ["MONGO_DB"]]
pg = psycopg.connect(os.environ["PG_URL"], autocommit=True)


def load():
    with pg.cursor() as c:
        c.execute("TRUNCATE comments, post_tags, tags, posts, categories, users RESTART IDENTITY CASCADE")
        uid, cid, tid, pid = {}, {}, {}, {}
        for u in mdb.users.find():
            c.execute("INSERT INTO users (mongo_id, username, email, role, full_name, created_at) VALUES (%s,%s,%s,%s,%s,%s) RETURNING user_id",
                      (str(u["_id"]), u["username"], u["email"], u["role"], u["profile"]["full_name"], u["created_at"]))
            uid[u["_id"]] = c.fetchone()[0]
        cats = list(mdb.categories.find({"kind": "category"}))
        for k in cats:
            c.execute("INSERT INTO categories (name) VALUES (%s) RETURNING category_id", (k["name"],))
            cid[k["_id"]] = c.fetchone()[0]
        for k in cats:
            if k.get("parent_id"):
                c.execute("UPDATE categories SET parent_id = %s WHERE category_id = %s", (cid[k["parent_id"]], cid[k["_id"]]))
        for t in mdb.categories.find({"kind": "tag"}):
            c.execute("INSERT INTO tags (name) VALUES (%s) RETURNING tag_id", (t["name"],))
            tid[t["name"]] = c.fetchone()[0]
        ncom = 0
        for p in mdb.posts.find():
            s = p["statistics"]
            c.execute("""INSERT INTO posts (slug, title, excerpt, content, author_id, category_id, status, views, likes, dislikes, published_at)
                         VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING post_id""",
                      (p["slug"], p["title"], p.get("excerpt"), p["content"], uid[p["author"]["user_id"]], cid[p["category"]["category_id"]],
                       p["status"], s["views"], s["likes"], s["dislikes"], p.get("published_at")))
            pid[p["_id"]] = post_id = c.fetchone()[0]
            for t in p["tags"]:
                if t not in tid:
                    c.execute("INSERT INTO tags (name) VALUES (%s) RETURNING tag_id", (t,)); tid[t] = c.fetchone()[0]
                c.execute("INSERT INTO post_tags VALUES (%s, %s)", (post_id, tid[t]))
            ids = {}
            for cm in sorted(p["comments"], key=lambda x: x["created_at"]):
                c.execute("INSERT INTO comments (post_id, parent_id, user_id, text, status, created_at) VALUES (%s,%s,%s,%s,%s,%s) RETURNING comment_id",
                          (post_id, ids.get(cm.get("parent_id")), uid[cm["author"]["user_id"]], cm["text"], cm["status"], cm["created_at"]))
                ids[cm["comment_id"]] = c.fetchone()[0]; ncom += 1
        c.execute("ANALYZE")
    return len(pid), ncom


def bench(fn):
    fn()                                                   # прогрів
    times = []
    for _ in range(N):
        t = time.perf_counter(); fn(); times.append((time.perf_counter() - t) * 1000)
    return statistics.mean(times), statistics.median(times)


slugs = [p["slug"] for p in mdb.posts.find({"status": "published"}, {"slug": 1})]
it = {"i": 0}
def next_slug():
    it["i"] = (it["i"] + 1) % len(slugs); return slugs[it["i"]]


def m_post():   # картка поста: автор, рубрика, теги, схвалені коментарі — один документ
    mdb.posts.find_one({"slug": next_slug()}, {"voters": 0})

def p_post():   # те саме в PostgreSQL: JOIN 4 таблиць + окремий запит коментарів
    with pg.cursor() as c:
        c.execute("""SELECT p.*, u.username, u.full_name, cat.name, ARRAY(SELECT t.name FROM post_tags pt JOIN tags t USING (tag_id)
                     WHERE pt.post_id = p.post_id) FROM posts p JOIN users u ON u.user_id = p.author_id
                     JOIN categories cat USING (category_id) WHERE p.slug = %s""", (next_slug(),))
        post = c.fetchone()
        c.execute("""SELECT c.comment_id, c.parent_id, u.username, c.text, c.created_at FROM comments c JOIN users u USING (user_id)
                     WHERE c.post_id = %s AND c.status = 'approved' ORDER BY c.created_at""", (post[0],))
        c.fetchall()

def m_feed():   # сторінка 3 стрічки (9 постів) + загальна кількість
    next(mdb.posts.aggregate([{"$match": {"status": "published"}}, {"$sort": {"published_at": -1}},
                              {"$facet": {"items": [{"$skip": 18}, {"$limit": 9}, {"$project": {"title": 1, "slug": 1, "author": 1, "tags": 1, "statistics": 1}}],
                                          "total": [{"$count": "n"}]}}]))

def p_feed():
    with pg.cursor() as c:
        c.execute("""SELECT p.title, p.slug, u.username, p.views, p.likes, ARRAY(SELECT t.name FROM post_tags pt JOIN tags t USING (tag_id)
                     WHERE pt.post_id = p.post_id), COUNT(*) OVER () FROM posts p JOIN users u ON u.user_id = p.author_id
                     WHERE p.status = 'published' ORDER BY p.published_at DESC OFFSET 18 LIMIT 9""")
        c.fetchall()

def m_tags():   # пости, що мають обидва теги
    list(mdb.posts.find({"status": "published", "tags": {"$all": ["зима", "ТО"]}}, {"title": 1}))

def p_tags():
    with pg.cursor() as c:
        c.execute("""SELECT p.title FROM posts p JOIN post_tags pt USING (post_id) JOIN tags t USING (tag_id)
                     WHERE p.status = 'published' AND t.name IN ('зима', 'ТО') GROUP BY p.post_id HAVING COUNT(*) = 2""")
        c.fetchall()

def m_top():    # топ-10 авторів
    list(mdb.posts.aggregate([{"$match": {"status": "published"}}, {"$group": {"_id": "$author.username", "n": {"$sum": 1}, "v": {"$sum": "$statistics.views"}}},
                              {"$sort": {"n": -1}}, {"$limit": 10}]))

def p_top():
    with pg.cursor() as c:
        c.execute("""SELECT u.username, COUNT(*), SUM(p.views) FROM posts p JOIN users u ON u.user_id = p.author_id
                     WHERE p.status = 'published' GROUP BY u.username ORDER BY 2 DESC LIMIT 10""")
        c.fetchall()

reader = mdb.users.find_one({"role": "reader"})
def m_comment():  # новий коментар: $push у масив + лічильник
    mdb.posts.update_one({"slug": next_slug()}, {"$push": {"comments": {"comment_id": ObjectId(), "parent_id": None,
        "author": {"user_id": reader["_id"], "username": reader["username"]}, "text": "Тестовий коментар", "created_at": datetime.now(),
        "status": "pending", "likes": 0}}})

def p_comment():
    with pg.cursor() as c:
        c.execute("""INSERT INTO comments (post_id, user_id, text, status, created_at)
                     SELECT post_id, (SELECT user_id FROM users WHERE username = %s), 'Тестовий коментар', 'pending', now()
                     FROM posts WHERE slug = %s""", (reader["username"], next_slug()))

names = ["Петро Данилюк", "Петро Данилюк (майстер)"]
def m_rename():   # зміна імені автора: у MongoDB ім'я продубльоване в кожному його пості
    it["i"] += 1; name = names[it["i"] % 2]       # щоразу нове значення, щоб запис справді відбувався
    mdb.users.update_one({"username": "danyliuk"}, {"$set": {"profile.full_name": name}})
    mdb.posts.update_many({"author.username": "danyliuk"}, {"$set": {"author.full_name": name}})

def p_rename():   # у PostgreSQL ім'я зберігається лише в users
    it["i"] += 1
    with pg.cursor() as c:
        c.execute("UPDATE users SET full_name = %s WHERE username = 'danyliuk'", (names[it["i"] % 2],))


TESTS = [("Картка поста з коментарями", m_post, p_post), ("Сторінка стрічки (пагінація)", m_feed, p_feed),
         ("Пошук за двома тегами", m_tags, p_tags), ("Топ-10 авторів (агрегація)", m_top, p_top),
         ("Додавання коментаря", m_comment, p_comment), ("Зміна імені автора (денормалізація)", m_rename, p_rename)]

if __name__ == "__main__":
    t0 = time.perf_counter()
    posts, comments = load()
    print(f"Завантажено в PostgreSQL: {posts} постів, {comments} коментарів за {time.perf_counter() - t0:.1f} с")
    mongo_size = mdb.command("dbstats")["dataSize"] + mdb.command("dbstats")["indexSize"]
    with pg.cursor() as c:
        c.execute("""SELECT SUM(pg_total_relation_size(c.oid)) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                     WHERE n.nspname = 'public' AND c.relkind = 'r'"""); pg_size = c.fetchone()[0]
    rows = []
    print(f"\n{'Операція':38} {'MongoDB, мс':>12} {'PostgreSQL, мс':>15}  Швидше")
    print("-" * 80)
    for name, mf, pf in TESTS:
        m, _ = bench(mf); p, _ = bench(pf)
        faster = f"MongoDB у {p / m:.1f} р." if m < p else f"PostgreSQL у {m / p:.1f} р."
        rows.append((name, m, p, faster))
        print(f"{name:38} {m:12.3f} {p:15.3f}  {faster}")
    mdb.users.update_one({"username": "danyliuk"}, {"$set": {"profile.full_name": names[0]}})
    mdb.posts.update_many({"author.username": "danyliuk"}, {"$set": {"author.full_name": names[0]}})
    # прибираємо тестові коментарі
    mdb.posts.update_many({}, {"$pull": {"comments": {"text": "Тестовий коментар"}}})
    with pg.cursor() as c:
        c.execute("DELETE FROM comments WHERE text = 'Тестовий коментар'")
    with open("/srv/docs/comparison_results.md", "w") as f:
        f.write(f"# Результати тестів продуктивності\n\nДата: {datetime.now():%d.%m.%Y %H:%M}. Дані: {posts} постів, {comments} коментарів, "
                f"20 користувачів. Кожна операція виконувалась {N} разів після прогріву; наведено середній час.\n\n"
                "| Операція | MongoDB, мс | PostgreSQL, мс | Швидше |\n|---|---|---|---|\n")
        for name, m, p, faster in rows:
            f.write(f"| {name} | {m:.3f} | {p:.3f} | {faster} |\n")
        f.write(f"\nРозмір даних з індексами: MongoDB — {mongo_size / 1024:.0f} КБ, PostgreSQL (6 таблиць з індексами) — {pg_size / 1024:.0f} КБ.\n")
    print(f"\nРозмір: MongoDB {mongo_size / 1024:.0f} КБ (дані + індекси), PostgreSQL {pg_size / 1024:.0f} КБ (6 таблиць з індексами)")
    print("Результати записано в docs/comparison_results.md")
