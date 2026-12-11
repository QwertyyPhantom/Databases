# Звіт з лабораторної роботи 7. Повний цикл розробки NoSQL застосунку з інтеграцією

**Виконав:** Козачук Максим
**Група:** ІПЗ-31
**Варіант:** «Журнал АвтоДрайв» — блог СТО з порадами майстрів (продовження теми СТО «АвтоДрайв»)
**Рівень:** 3

## Мета роботи

Застосувати знання NoSQL для створення повноцінного вебзастосунку: спроєктувати документну схему для реальної предметної області, інтегрувати MongoDB з вебтехнологіями, проаналізувати й оптимізувати продуктивність документо-орієнтованої системи.

## Предметна область і середовище

Блог-система з методички реалізована як журнал автосервісу «АвтоДрайв». Ролі користувачів:
- **автори** — майстри СТО, публікують поради з догляду за автомобілем;
- **читачі** — клієнти, коментують, відповідають одне одному й оцінюють статті;
- **адміністратори** — модерують коментарі.

| Компонент | Технологія |
|---|---|
| База даних | MongoDB 8.0, набір реплік з одного вузла `rs7` (потрібен для багатодокументних транзакцій) |
| Вебзастосунок і REST API | Python 3.12, FastAPI, PyMongo; сторінки — HTML + JavaScript (fetch до API), Chart.js, Leaflet |
| Порівняння | PostgreSQL 17 з еквівалентною реляційною схемою |
| Розгортання | Docker Compose; на комп'ютері потрібен лише Docker, однаково працює на Windows, macOS і Linux |

```bash
docker compose up -d --build
docker compose exec web python -m app.seed      # колекції з валідацією, індекси, тестові дані
# вебзастосунок: http://localhost:8001   (демо-вхід: hnatiuk / drive2026 — автор, moder_levchuk — адміністратор, m_shevchuk — читач)
# документація API: http://localhost:8001/docs
```

```yaml
# ЛР7 — «Журнал АвтоДрайв»: блог СТО на MongoDB з вебзастосунком (FastAPI) і порівнянням з PostgreSQL
#   mongo     — MongoDB 8 в режимі набору реплік з одного вузла (потрібен для транзакцій при версіонуванні постів)
#   postgres  — реляційна копія тієї самої схеми для порівняльних тестів продуктивності
#   web       — вебзастосунок і REST API: http://localhost:8001  (документація API: http://localhost:8001/docs)
# Запуск:  docker compose up -d --build
#          docker compose exec web python -m app.seed        # колекції з валідацією, індекси і тестові дані
services:
  mongo:
    image: mongo:8.0
    container_name: lab7_mongo
    command: ["mongod", "--replSet", "rs7", "--bind_ip_all"]
    environment:
      TZ: Europe/Kyiv
    ports:
      - "27021:27017"            # Compass: mongodb://localhost:27021/?directConnection=true
    volumes:
      - mongo7:/data/db
      - ./mongo:/mongo:ro,z      # скрипти mongosh для демонстрації запитів
    healthcheck:
      # перша перевірка ініціалізує набір реплік, наступні лише переконуються, що вузол основний
      test: ["CMD", "mongosh", "--quiet", "--eval",
             "try { rs.status().ok } catch (e) { rs.initiate({ _id: 'rs7', members: [{ _id: 0, host: 'mongo:27017' }] }).ok }; db.hello().isWritablePrimary || quit(1)"]
      interval: 5s
      retries: 30
    restart: unless-stopped

  postgres:
    image: postgres:17-alpine
    container_name: lab7_pg
    environment:
      POSTGRES_DB: blog
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres        # навчальний пароль
      TZ: Europe/Kyiv
    ports:
      - "5437:5432"
    volumes:
      - pg7:/var/lib/postgresql/data
      - ./postgres:/docker-entrypoint-initdb.d:ro,z    # реляційна схема блогу
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "postgres", "-d", "blog"]
      interval: 3s
      retries: 30
    restart: unless-stopped

  web:
    build: ./web
    container_name: lab7_web
    depends_on:
      mongo: { condition: service_healthy }
      postgres: { condition: service_healthy }
    environment:
      MONGO_URL: mongodb://mongo:27017/?replicaSet=rs7
      MONGO_DB: autodrive_blog
      PG_URL: postgresql://postgres:postgres@postgres:5432/blog
      SECRET_KEY: change-me-in-production
      TZ: Europe/Kyiv
    ports:
      - "8001:8000"
    volumes:
      - ./compare:/srv/compare:z         # скрипт порівняння і його результати
      - ./docs:/srv/docs:z
    restart: unless-stopped

volumes:
  mongo7:
  pg7:
```

| Частина | Де лежить |
|---|---|
| Схема і валідація | `web/app/schema.py` |
| Генерація даних | `web/app/seed.py` |
| REST API | `web/app/api.py` |
| Сторінки | `web/app/main.py`, `templates/`, `static/app.js` |
| Кеш | `web/app/cache.py` |
| Скрипти mongosh | `mongo/` |
| Порівняння з PostgreSQL | `compare/`, `postgres/` |

![Контейнери і генерація даних](screenshots/t01_seed.png)

---

## Рівень 1

### Крок 1. Проєктування схеми

Повний опис полів, проєктних рішень та індексів — у [`docs/schema.md`](docs/schema.md). Основні рішення:

- **Коментарі вбудовані в пост.** Вони завжди читаються разом з ним і їх небагато. Відповіді на коментарі зберігаються в тому самому масиві з посиланням `parent_id`, тому глибина дерева не обмежена.
- **Знімок автора й рубрики в пості** (`author.username`, `author.full_name`, `category.name`). Стрічка й картка поста отримують усе одним запитом без `$lookup`.
- **Категорії й теги в одній колекції `categories`.** Вони розрізняються полем `kind`. Рубрики мають ієрархію: «Двигун», «Гальма», «Ходова», «Електрика» і «Кузов» входять до «Ремонт».
- **Лічильники в `statistics`.** Перегляди, лайки, дизлайки й коментарі змінюються атомарно через `$inc`, і за ними можна сортувати.

```
# Документна схема «Журналу АвтоДрайв»

Блог СТО «АвтоДрайв»: майстри (автори) публікують поради з догляду за автомобілем, клієнти (читачі) коментують і оцінюють їх, адміністратори модерують коментарі.

## Колекції

| Колекція | Призначення | Документів |
|---|---|---|
| `users` | користувачі з ролями `admin`, `author`, `reader` | 20 |
| `posts` | статті з вбудованими коментарями, тегами, статистикою, геолокацією | 60 |
| `categories` | рубрики (`kind: "category"`, 10, з ієрархією через `parent_id`) і теги (`kind: "tag"`, 30) | 40 |
| `post_versions` | попередні версії відредагованих постів | за потреби |
| `notifications` | сповіщення авторам про коментарі й відповіді | за потреби |
| `post_views_daily` | перегляди поста за день (патерн Bucket) | ≈1200 |

## users

```javascript
{
  _id: ObjectId,
  username: "hnatiuk",                       // унікальний, ^[a-z0-9_]{3,30}$
  email: "hnatiuk@autodrive.ua",             // унікальний
  password_hash: "pbkdf2$100000$…",
  role: "author",                            // admin | author | reader
  profile: { full_name: "Микола Гнатюк", bio: "Майстер гальмівних систем і ходової", city: "Луцьк" },
  statistics: { posts_count: 11, comments_count: 4 },   // денормалізовані лічильники
  created_at: ISODate, last_login: ISODate,
  status: "active"                           // active | suspended | deleted
}
```

## posts

```javascript
{
  _id: ObjectId,
  title: "Скрип гальм: коли це нормально, а коли час на СТО",   // 3–200 символів
  slug: "skryp-halm-koly-tse-normalno-a-koly-chas-na-sto",       // унікальний, транслітерація заголовка
  excerpt: "…", content: "…",
  author:   { user_id: ObjectId, username: "hnatiuk", full_name: "Микола Гнатюк" },   // знімок даних автора
  category: { category_id: ObjectId, name: "Гальма" },
  tags: ["колодки", "безпека"],                 // multikey-індекс, пошук $all / $in
  status: "published",                          // draft | published | archived
  comments: [{                                  // вбудовані коментарі
    comment_id: ObjectId,
    parent_id: ObjectId | null,                 // відповідь на коментар → дерево довільної глибини
    author: { user_id: ObjectId, username: "kravchuk_t" },
    text: "…", created_at: ISODate,
    status: "approved",                         // pending | approved | rejected (модерація)
    likes: 3
  }],
  voters: [{ user_id: ObjectId, value: 1 }],    // хто як голосував: один голос на користувача
  statistics: { views: 842, likes: 9, dislikes: 1, comments_count: 6 },
  location: { type: "Point", coordinates: [25.374, 50.7425] },   // необов'язково, індекс 2dsphere
  place_name: "Луцьк, вул. Рівненська",
  version: 3,                                   // номер поточної версії (оптимістичне блокування)
  created_at: ISODate, updated_at: ISODate, published_at: ISODate
}
```

## categories

```javascript
{ _id: ObjectId, kind: "category", name: "Гальма", slug: "halma", description: "…",
  parent_id: ObjectId,                          // «Гальма» входить до рубрики «Ремонт»
  statistics: { posts_count: 6 }, created_at: ISODate }
{ _id: ObjectId, kind: "tag", name: "колодки", slug: "kolodky", created_at: ISODate }
```

## Допоміжні колекції

```javascript
// post_versions — знімок поста перед кожним редагуванням
{ post_id: ObjectId, version: 2, title, excerpt, content, category, tags, status, saved_at: ISODate, replaced_by: "hnatiuk" }
// notifications
{ user_id: ObjectId, type: "comment" | "reply" | "moderation", post_id, post_slug, post_title, text, read: false, created_at }
// post_views_daily — патерн Bucket: один документ на пост і день замість документа на кожен перегляд
{ post_id: ObjectId, day: "2026-12-09", views: 37 }
```

## Проєктні рішення

| Рішення | Чому |
|---|---|
| Коментарі вбудовані в пост | читаються завжди разом з постом; на пост їх десятки, а не тисячі (до ліміту документа 16 МБ далеко) |
| Відповіді — плаский масив з `parent_id` | одне оновлення `$push` для будь-якої глибини; дерево будується рекурсивно під час читання |
| Знімок автора й рубрики в пості | стрічка й картка поста без `$lookup`; ціна — оновити копії при перейменуванні (виміряно в порівнянні) |
| Категорії й теги в одній колекції | однакова структура (назва, slug), різниця лише в полі `kind`; унікальність `(kind, slug)` |
| Лічильники в `statistics` | швидке сортування за популярністю й рейтингом; змінюються атомарно через `$inc` |
| Перегляди по днях окремо | історія для графіків не роздуває документ поста (патерн Bucket) |
| Версії в окремій колекції | історія може бути довгою, а пост лишається компактним |

## Індекси

| Індекс | Запит |
|---|---|
| `ux_posts_slug` (унікальний) | відкриття поста за адресою `/p/<slug>` |
| `ix_posts_status_published` {status, published_at ↓} | стрічка, пагінація |
| `ix_posts_author_date` {author.user_id, published_at ↓} | пости автора |
| `ix_posts_category_date` {category.category_id, published_at ↓} | пости рубрики |
| `ix_posts_tags` (multikey) | пошук за тегами |
| `ix_posts_views` | популярні пости |
| `txt_posts` (text, ваги: title 10, tags 5, excerpt 3, content 1) | повнотекстовий пошук |
| `geo_posts_location` (2dsphere, sparse) | пости поблизу точки |
| `ix_posts_comment_status` | черга модерації |
| `ux_users_username`, `ux_users_email`, `ux_categories_kind_slug`, `ux_versions`, `ix_notif_user`, `ux_views_bucket` | унікальність і службові запити |
```

### Крок 2. Колекції з валідацією

Колекції `users`, `posts` і `categories` створено з валідатором `$jsonSchema` (`validationLevel: strict`, `validationAction: error`). Правила:

| Що перевіряється | Правило |
|---|---|
| Поля | обов'язкові поля і типи |
| `username` | шаблон `^[a-z0-9_]{3,30}$` |
| Email | формат |
| Ролі, статуси постів і коментарів | перелік допустимих значень (`enum`) |
| Заголовок | 3–200 символів |
| `slug` | лише латиниця, цифри й дефіс |
| Теги | масив до 10 унікальних значень |
| Лічильники | невід'ємні числа |
| Коментар | структура кожного елемента масиву |
| Геоточка | GeoJSON `Point` |

Скрипт `01_schema.js` показує правила і спроби вставити некоректні документи. Усі відхилено з назвою порушеного правила.

```python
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
```

```javascript
// Перевірка схеми: колекції, правила $jsonSchema, спроби вставити некоректні документи
const c = db.getCollectionInfos({ name: { $in: ['users', 'posts', 'categories'] } });
print('=== Колекції з валідацією ===');
c.forEach(x => {
  const s = x.options.validator.$jsonSchema;
  print(x.name.padEnd(11) + ' обов’язкові: ' + s.required.join(', '));
});
print('\n=== Документів ===');
['users', 'posts', 'categories', 'post_versions', 'notifications', 'post_views_daily'].forEach(n =>
  print(n.padEnd(18) + String(db[n].countDocuments()).padStart(6)));
print('коментарів у постах:' + String(db.posts.aggregate([{ $project: { n: { $size: '$comments' } } }, { $group: { _id: null, s: { $sum: '$n' } } }]).next().s).padStart(5));

function tryInsert(label, coll, doc) {
  try { db[coll].insertOne(doc); print('✔ ' + label); }
  catch (e) {
    const d = e.errInfo && e.errInfo.details && e.errInfo.details.schemaRulesNotSatisfied[0];
    const f = d && d.propertiesNotSatisfied ? d.propertiesNotSatisfied[0] : d;
    print('✘ ' + label + ' — ' + (f ? (f.propertyName || '') + ' ' + JSON.stringify(f.details ? f.details[0].operatorName : f.missingProperties) : e.message.slice(0, 80)));
  }
}
print('\n=== Валідація ===');
const u = db.users.findOne({ role: 'author' });
const base = { slug: 'test-post', content: 'Текст тестового поста достатньої довжини', author: { user_id: u._id, username: u.username },
  category: { category_id: ObjectId(), name: 'Двигун' }, tags: [], status: 'published', comments: [],
  statistics: { views: 0, likes: 0, dislikes: 0, comments_count: 0 }, created_at: new Date() };
tryInsert('заголовок з 2 символів', 'posts', { ...base, title: 'ОК' });
tryInsert('невідомий статус', 'posts', { ...base, title: 'Тест', status: 'hidden' });
tryInsert('slug з кирилицею', 'posts', { ...base, title: 'Тест', slug: 'тест' });
tryInsert('коментар зі статусом spam', 'posts', { ...base, title: 'Тест',
  comments: [{ comment_id: ObjectId(), author: { user_id: u._id, username: u.username }, text: 'спам', created_at: new Date(), status: 'spam' }] });
tryInsert('користувач з роллю guest', 'users', { username: 'guest1', email: 'g@x.ua', password_hash: 'x', role: 'guest',
  profile: { full_name: 'Гість' }, statistics: {}, created_at: new Date(), status: 'active' });
tryInsert('дубль логіна admin', 'users', { username: 'admin', email: 'a2@x.ua', password_hash: 'x', role: 'reader',
  profile: { full_name: 'Двійник' }, statistics: {}, created_at: new Date(), status: 'active' });
```

![Валідація](screenshots/t02_schema.png)

### Крок 3. Тестові дані

Скрипт `app.seed` (його код лежить у `web/app/seed.py`) створює дані, наведені нижче.

| Що | Кількість | Вимога |
|---|---|---|
| Користувачі | 20: 2 адміністратори, 8 авторів-майстрів, 10 читачів-клієнтів | 20 |
| Категорії | 10 | 10 |
| Теги | 30 | — |
| Пости | 60 у 10 рубриках, 2 — чернетки | ≥ 50 |
| Коментарі | 406, з них 137 відповідей у дереві до трьох рівнів | ≥ 200 |
| Документи переглядів по днях | ≈ 1200 | — |

Деталі генерації:
- **Пости.** Кожен має реальний заголовок на автомобільну тему. Перший абзац тексту відповідає рубриці. Автора вибрано за спеціалізацією, наприклад статті про гальма пише майстер гальмівних систем.
- **Коментарі.** Частина чекає модерації або відхилена.
- **Геоточки.** Пости рубрик «Поради водіям» і «Новини СТО», а також кожен четвертий пост інших рубрик мають прив'язку до місць у Луцьку й області.
- **Повторюваність.** Генератор працює зі сталим початковим значенням, тож результат однаковий після кожного запуску.

### Крок 4. Агрегаційні запити

Запити рівня 1 (`02_aggregations.js`, вони ж використовуються в API для аналітики):
- **топ-10 авторів** за кількістю постів, з переглядами і середньою кількістю переглядів на пост;
- **популярні рубрики** за кількістю постів, переглядами й лайками;
- **статистика коментарів:** усього, за статусами, відповіді, середня й максимальна кількість на пост;
- **найактивніші коментатори** (`$unwind` масиву коментарів).

```javascript
// Агрегаційні запити рівня 1: топ авторів, популярні рубрики, статистика коментарів
const pub = { $match: { status: 'published' } };
const show = (title, rows) => { print('\n=== ' + title + ' ==='); rows.forEach(r => print('  ' + Object.values(r).join('  |  '))); };

show('Топ-10 авторів за кількістю постів (логін | ім’я | постів | переглядів | сер. переглядів)', db.posts.aggregate([
  pub, { $group: { _id: '$author.username', name: { $first: '$author.full_name' }, posts: { $sum: 1 }, views: { $sum: '$statistics.views' } } },
  { $sort: { posts: -1, views: -1 } }, { $limit: 10 },
  { $project: { _id: 1, name: 1, posts: 1, views: 1, avg: { $round: [{ $divide: ['$views', '$posts'] }, 0] } } }]).toArray());

show('Популярні рубрики (рубрика | постів | переглядів | лайків)', db.posts.aggregate([
  pub, { $group: { _id: '$category.name', posts: { $sum: 1 }, views: { $sum: '$statistics.views' }, likes: { $sum: '$statistics.likes' } } },
  { $sort: { posts: -1, views: -1 } }]).toArray());

print('\n=== Статистика коментарів ===');
const cs = db.posts.aggregate([
  pub, { $project: { c: '$comments', n: { $size: '$comments' } } },
  { $group: { _id: null, total: { $sum: '$n' }, avg: { $avg: '$n' }, max: { $max: '$n' }, all: { $push: '$c' } } },
  { $project: { _id: 0, total: 1, avg: { $round: ['$avg', 2] }, max: 1, flat: { $reduce: { input: '$all', initialValue: [], in: { $concatArrays: ['$$value', '$$this'] } } } } },
  { $project: { total: 1,
      approved: { $size: { $filter: { input: '$flat', cond: { $eq: ['$$this.status', 'approved'] } } } },
      pending: { $size: { $filter: { input: '$flat', cond: { $eq: ['$$this.status', 'pending'] } } } },
      rejected: { $size: { $filter: { input: '$flat', cond: { $eq: ['$$this.status', 'rejected'] } } } },
      replies: { $size: { $filter: { input: '$flat', cond: { $ne: ['$$this.parent_id', null] } } } }, avg: 1, max: 1 } }]).next();
print('  усього ' + cs.total + ', схвалено ' + cs.approved + ', на модерації ' + cs.pending + ', відхилено ' + cs.rejected +
      ', відповідей на коментарі ' + cs.replies + ', у середньому на пост ' + cs.avg + ', максимум ' + cs.max);

show('Найактивніші коментатори ($unwind коментарів)', db.posts.aggregate([
  { $unwind: '$comments' }, { $group: { _id: '$comments.author.username', comments: { $sum: 1 } } },
  { $sort: { comments: -1 } }, { $limit: 5 }]).toArray());
```

![Агрегації](screenshots/t03_aggregations.png)

### Крок 5. Індекси

Для запитів «пости автора», «пости рубрики» і «стрічка за датою» створено складені індекси за правилом «рівність → сортування». Поле фільтра стоїть першим, дата — другою, тому результат уже впорядкований і сортування в пам'яті не потрібне.

Плани виконання підтверджують, що кожен запит переглядає рівно стільки документів, скільки повертає (IXSCAN). Для порівняння, запит за лайками без індексу читає всі 60 документів (COLLSCAN).

```javascript
// Індекси для пошуку постів за автором, рубрикою і датою; перевірка планів виконання
print('=== Індекси колекції posts ===');
db.posts.getIndexes().forEach(i => print('  ' + i.name.padEnd(28) + JSON.stringify(i.key).slice(0, 70)));
const author = db.users.findOne({ username: 'danyliuk' })._id;
const cat = db.categories.findOne({ name: 'Гальма' })._id;
const plan = (label, cur) => {
  const e = cur.explain('executionStats'), s = e.executionStats, st = [];
  (function w(p) { if (!p) return; st.push(p.stage + (p.indexName ? '(' + p.indexName + ')' : '')); w(p.inputStage); })(s.executionStages);
  print('\n' + label + '\n  план: ' + st.join(' ← ') + '\n  повернуто ' + s.nReturned + ', переглянуто документів ' + s.totalDocsExamined +
        ' з ' + db.posts.countDocuments() + ', ключів ' + s.totalKeysExamined);
};
print('\n=== Плани запитів ===');
plan('1. Пости автора, нові спочатку', db.posts.find({ 'author.user_id': author }).sort({ published_at: -1 }));
plan('2. Пости рубрики «Гальма», нові спочатку', db.posts.find({ 'category.category_id': cat }).sort({ published_at: -1 }));
plan('3. Опубліковані за листопад 2026 (стрічка)', db.posts.find({ status: 'published', published_at: { $gte: ISODate('2026-11-01'), $lt: ISODate('2026-12-01') } }).sort({ published_at: -1 }));
plan('4. Пости з тегом «зима» (multikey)', db.posts.find({ tags: 'зима' }));
plan('5. Без підходящого індексу — пошук за кількістю лайків', db.posts.find({ 'statistics.likes': { $gt: 10 } }));
```

![Індекси і плани](screenshots/t04_indexes.png)

### Крок 6. HTML-інтерфейс з JavaScript

Сторінки віддаються сервером як каркас, а дані завантажуються з REST API у JavaScript (`static/app.js`, `fetch`):
- **стрічка постів** з картками, рубриками, тегами, статистикою і місцем;
- **сторінка поста** з повним текстом, автором, реакціями і деревом коментарів.

```javascript
// Клієнтська частина «Журналу АвтоДрайв»: сторінки отримують дані з REST API через fetch і будують HTML.

const $ = (s, el = document) => el.querySelector(s);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtDate = iso => iso ? new Date(iso).toLocaleDateString('uk-UA', { day: 'numeric', month: 'long', year: 'numeric' }) : '';
const fmtTime = iso => iso ? new Date(iso).toLocaleString('uk-UA', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }) : '';

async function api(path, opts = {}) {
    const r = await fetch('/api' + path, { headers: { 'Content-Type': 'application/json' }, ...opts,
                                           body: opts.body ? JSON.stringify(opts.body) : undefined });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(typeof data.detail === 'string' ? data.detail : (data.detail || []).map(d => d.msg).join('; ') || r.statusText);
    return { data, cache: r.headers.get('X-Cache') };
}

// ------------------------------------------------------------------ стрічка
const feed = { page: 1, tags: new Set() };

function card(p) {
    const s = p.statistics;
    return `<a class="card" href="/p/${p.slug}">
        <span class="cat">${esc(p.category.name)}</span>
        <h2>${esc(p.title)}</h2>
        <p>${esc(p.excerpt)}</p>
        <div class="tags">${p.tags.map(t => `<span>#${esc(t)}</span>`).join('')}</div>
        <div class="meta"><span>${esc(p.author.full_name || p.author.username)}</span><span>${fmtDate(p.published_at)}</span></div>
        <div class="meta stat"><span>👁 ${s.views}</span><span>👍 ${s.likes}</span><span>💬 ${s.comments_count}</span>
            ${p.place_name ? `<span>📍 ${esc(p.place_name)}</span>` : ''}${p.score ? `<span>релевантність ${p.score.toFixed(1)}</span>` : ''}</div>
    </a>`;
}

async function loadFeed() {
    const f = new FormData($('#filters'));
    const params = new URLSearchParams({ page: feed.page, size: 9, q: f.get('q').trim(), category: f.get('category'),
        sort: f.get('sort'), tags: [...feed.tags].join(','), mode: document.querySelector('input[name=mode]:checked').value });
    const { data } = await api('/posts?' + params);
    $('#feed').innerHTML = data.items.map(card).join('') || '<p class="muted">Нічого не знайдено</p>';
    $('#summary').textContent = `Знайдено постів: ${data.total} · сторінка ${data.page} з ${Math.max(data.pages, 1)}`;
    $('#pager').innerHTML = Array.from({ length: data.pages }, (_, i) =>
        `<button class="${i + 1 === data.page ? 'on' : ''}" data-p="${i + 1}">${i + 1}</button>`).join('');
    $('#active-tags').innerHTML = [...feed.tags].map(t => `<button class="chip on" data-tag="${esc(t)}">#${esc(t)} ✕</button>`).join('');
}

async function initFeed() {
    $('#filters').addEventListener('submit', e => { e.preventDefault(); feed.page = 1; loadFeed(); });
    $('#pager').addEventListener('click', e => { if (e.target.dataset.p) { feed.page = +e.target.dataset.p; loadFeed(); scrollTo(0, 0); } });
    document.querySelectorAll('input[name=mode]').forEach(r => r.addEventListener('change', () => { feed.page = 1; loadFeed(); }));
    const toggleTag = t => { feed.tags.has(t) ? feed.tags.delete(t) : feed.tags.add(t); feed.page = 1; loadFeed(); renderTags(); };
    let allTags = [];
    const renderTags = () => $('#tags').innerHTML = allTags.map(t =>
        `<button class="chip ${feed.tags.has(t.tag) ? 'on' : ''}" data-tag="${esc(t.tag)}">#${esc(t.tag)} <small>${t.posts}</small></button>`).join('');
    document.body.addEventListener('click', e => { const t = e.target.closest('[data-tag]'); if (t) toggleTag(t.dataset.tag); });
    allTags = (await api('/tags')).data; renderTags();
    const pop = await api('/posts/popular');
    $('#popular').innerHTML = pop.data.map(p => `<li><a href="/p/${p.slug}">${esc(p.title)}</a> <small>${p.statistics.views}</small></li>`).join('');
    $('#cache').textContent = 'кеш: ' + pop.cache;
    loadFeed();
}

// ------------------------------------------------------------------ сторінка поста
function commentHtml(c) {
    const pending = c.status !== 'approved' ? `<span class="badge">${c.status === 'pending' ? 'на модерації' : 'відхилено'}</span>` : '';
    return `<div class="comment" style="--d:${Math.min(c.depth, 4)}">
        <div class="chead"><b>${esc(c.author.username)}</b><small>${fmtTime(c.created_at)}</small>${pending}</div>
        <p>${esc(c.text)}</p>
        ${window.ME ? `<button class="link reply" data-id="${c.comment_id}">Відповісти</button>` : ''}
        <div class="reply-box"></div>
        ${c.replies.map(commentHtml).join('')}
    </div>`;
}

async function initPost(slug) {
    const load = async () => {
        const { data: p } = await api('/posts/' + slug);
        const staff = window.ME && (window.ME.role === 'admin' || window.ME.id === p.author.user_id);
        const prof = p.author_profile.profile;
        $('#post').innerHTML = `
            <span class="cat">${esc(p.category.name)}</span>${p.status !== 'published' ? `<span class="badge">${p.status}</span>` : ''}
            <h1>${esc(p.title)}</h1>
            <div class="meta"><span>✍ ${esc(prof.full_name)} — ${esc(prof.bio || '')}</span><span>${fmtDate(p.published_at)}</span>
                <span>версія ${p.version}</span>${p.place_name ? `<span>📍 ${esc(p.place_name)}</span>` : ''}</div>
            <div class="content">${p.content.split('\n\n').map(par => `<p>${esc(par)}</p>`).join('')}</div>
            <div class="tags">${p.tags.map(t => `<a href="/?tag=${encodeURIComponent(t)}">#${esc(t)}</a>`).join('')}</div>
            <div class="reactions">
                <button class="vote ${p.my_vote === 1 ? 'on' : ''}" data-v="1">👍 <b id="likes">${p.statistics.likes}</b></button>
                <button class="vote ${p.my_vote === -1 ? 'on' : ''}" data-v="-1">👎 <b id="dislikes">${p.statistics.dislikes}</b></button>
                <span class="muted">👁 <b id="views">${p.statistics.views}</b> переглядів</span>
                ${staff ? `<a class="btn ghost small" href="/edit/${slug}">Редагувати</a><a class="btn ghost small" href="/history/${slug}">Історія змін</a>` : ''}
            </div>`;
        $('#ccount').textContent = `(${p.statistics.comments_count})`;
        $('#comments').innerHTML = p.comments.map(commentHtml).join('') || '<p class="muted">Ще немає коментарів</p>';
    };
    await load();
    api(`/posts/${slug}/view`, { method: 'POST' }).then(r => $('#views').textContent = r.data.views);

    $('#post').addEventListener('click', async e => {
        const b = e.target.closest('.vote'); if (!b) return;
        if (!window.ME) return location.href = '/login?next=/p/' + slug;
        const { data } = await api(`/posts/${slug}/reactions`, { method: 'POST', body: { value: +b.dataset.v } });
        $('#likes').textContent = data.likes; $('#dislikes').textContent = data.dislikes;
        document.querySelectorAll('.vote').forEach(x => x.classList.toggle('on', +x.dataset.v === data.my_vote));
    });
    const send = async (text, parent_id, box) => {
        try {
            const { data } = await api(`/posts/${slug}/comments`, { method: 'POST', body: { text, parent_id } });
            await load();
            flash(data.status === 'pending' ? 'Коментар надіслано на модерацію' : 'Коментар опубліковано');
        } catch (err) { box.insertAdjacentHTML('beforeend', `<div class="msg error">${esc(err.message)}</div>`); }
    };
    $('#comment-form').addEventListener('submit', e => {
        e.preventDefault(); const t = e.target.text;
        if (!checkField(t)) return;
        send(t.value.trim(), null, e.target); t.value = '';
    });
    $('#comments').addEventListener('click', e => {
        const b = e.target.closest('.reply'); if (!b) return;
        const box = b.nextElementSibling;
        box.innerHTML = `<form class="cform"><textarea rows="2" required minlength="2" placeholder="Ваша відповідь…"></textarea><button>Відповісти</button></form>`;
        box.querySelector('form').addEventListener('submit', ev => {
            ev.preventDefault(); const t = ev.target.querySelector('textarea');
            if (checkField(t)) send(t.value.trim(), b.dataset.id, box);
        });
    });
}

function flash(text, kind = 'ok') {
    const d = document.createElement('div'); d.className = 'toast ' + kind; d.textContent = text;
    document.body.append(d); setTimeout(() => d.remove(), 3500);
}

// ------------------------------------------------------------------ валідація форм на клієнті
function checkField(el) {
    const v = el.value.trim(); let msg = '';
    if (el.required && !v) msg = "Обов'язкове поле";
    else if (v && el.minLength > 0 && v.length < el.minLength) msg = `Щонайменше ${el.minLength} символів`;
    else if (v && el.type === 'number' && ((el.min !== '' && +v < +el.min) || (el.max !== '' && +v > +el.max))) msg = `Від ${el.min} до ${el.max}`;
    let box = el.parentElement.querySelector('.err');
    if (!box) { box = document.createElement('div'); box.className = 'err'; el.after(box); }
    box.textContent = msg; el.classList.toggle('bad', !!msg);
    return !msg;
}

function initEditor() {
    const form = $('#editor');
    form.querySelectorAll('input, textarea, select').forEach(el => el.addEventListener('blur', () => checkField(el)));
    form.addEventListener('submit', async e => {
        e.preventDefault();
        const fields = [...form.querySelectorAll('input:not([type=hidden]), textarea, select')];
        const tags = form.tags.value.split(',').map(t => t.trim()).filter(Boolean);
        let ok = fields.map(checkField).every(Boolean);
        if (tags.length > 10) { ok = false; form.tags.nextElementSibling.textContent = 'Не більше 10 тегів'; }
        if ((form.lng.value === '') !== (form.lat.value === '')) { ok = false; form.lat.nextElementSibling.textContent = 'Вкажіть обидві координати'; }
        if (!ok) return;
        const body = { title: form.title.value.trim(), content: form.content.value.trim(), excerpt: form.excerpt.value.trim(),
                       category: form.category.value, status: form.status.value, tags, place_name: form.place_name.value.trim(),
                       lng: form.lng.value === '' ? null : +form.lng.value, lat: form.lat.value === '' ? null : +form.lat.value };
        const slug = form.dataset.slug;
        try {
            const { data } = await api(slug ? '/posts/' + slug : '/posts', { method: slug ? 'PUT' : 'POST', body });
            location.href = '/p/' + data.slug;
        } catch (err) { const m = $('#form-error'); m.hidden = false; m.textContent = err.message; }
    });
}

// ------------------------------------------------------------------ історія версій
async function initHistory(slug) {
    const { data } = await api(`/posts/${slug}/versions`);
    const cur = data.current;
    const row = (v, current) => `<tr><td><b>v${v.version}</b>${current ? ' <span class="badge ok">поточна</span>' : ''}</td>
        <td>${esc(v.title)}</td><td>${v.content.length} симв.</td><td>${esc((v.tags || []).join(', '))}</td>
        <td>${fmtTime(current ? v.updated_at : v.saved_at)}</td><td>${esc(current ? v.updated_by : v.replaced_by)}</td>
        <td>${current ? '' : `<button class="ghost small" data-v="${v.version}">Відновити</button>`}</td></tr>`;
    $('#history').innerHTML = `<p><a href="/p/${slug}">← до поста</a></p>
        <table class="grid"><tr><th>Версія</th><th>Заголовок</th><th>Обсяг</th><th>Теги</th><th>Час</th><th>Змінив</th><th></th></tr>
        ${row(cur, true)}${data.versions.map(v => row(v, false)).join('')}</table>
        <p class="muted small">Для попередніх версій показано, хто і коли замінив цю версію новою. Відновлення теж створює нову версію.</p>`;
    $('#history').addEventListener('click', async e => {
        const v = e.target.dataset.v; if (!v) return;
        try { await api(`/posts/${slug}/versions/${v}/restore`, { method: 'POST' }); location.reload(); }
        catch (err) { flash(err.message, 'error'); }
    });
}

// ------------------------------------------------------------------ модерація і сповіщення
async function initModeration() {
    const load = async () => {
        const { data } = await api('/moderation');
        $('#queue').innerHTML = data.map(r => `<div class="box mod">
            <div><a href="/p/${r.slug}">${esc(r.title)}</a><div class="muted small">${esc(r.comment.author.username)} · ${fmtTime(r.comment.created_at)}</div>
            <p>${esc(r.comment.text)}</p></div>
            <div class="actions"><button data-p="${r.post_id}" data-c="${r.comment.comment_id}" data-s="approved">Схвалити</button>
            <button class="danger" data-p="${r.post_id}" data-c="${r.comment.comment_id}" data-s="rejected">Відхилити</button></div></div>`).join('')
            || '<p class="muted">Черга порожня 🎉</p>';
    };
    $('#queue').addEventListener('click', async e => {
        const b = e.target.closest('button'); if (!b) return;
        await api(`/moderation/${b.dataset.p}/${b.dataset.c}`, { method: 'POST', body: { status: b.dataset.s } });
        flash(b.dataset.s === 'approved' ? 'Коментар схвалено, автор поста отримав сповіщення' : 'Коментар відхилено');
        load();
    });
    load();
}

async function initNotifications() {
    const icon = { comment: '💬', reply: '↩', moderation: '🛡' };
    const load = async () => {
        const { data } = await api('/notifications');
        $('#notes').innerHTML = data.map(n => `<a class="note ${n.read ? '' : 'new'}" href="/p/${n.post_slug}">
            <span>${icon[n.type] || '•'}</span><div><b>${esc(n.post_title)}</b><p>${esc(n.text)}</p></div><small>${fmtTime(n.created_at)}</small></a>`).join('')
            || '<p class="muted">Сповіщень немає</p>';
    };
    $('#readall').addEventListener('click', async () => { await api('/notifications/read', { method: 'POST' }); load(); });
    load();
}

// ------------------------------------------------------------------ мапа (Leaflet) і геопошук
function initMap(points) {
    const map = L.map('map').setView([50.79, 25.35], 10);
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 18, attribution: '© OpenStreetMap' }).addTo(map);
    points.forEach(p => L.marker([p.location.coordinates[1], p.location.coordinates[0]]).addTo(map)
        .bindPopup(`<a href="/p/${p.slug}">${esc(p.title)}</a><br><small>${esc(p.place_name || '')}</small>`));
    let circle;
    const search = async (lat, lng) => {
        const km = +$('#radius').value || 5;
        if (circle) circle.remove();
        circle = L.circle([lat, lng], { radius: km * 1000, color: '#e8590c' }).addTo(map);
        const { data } = await api(`/geo?lng=${lng.toFixed(4)}&lat=${lat.toFixed(4)}&km=${km}`);
        $('#near').innerHTML = `<p class="small muted">Точка ${lat.toFixed(4)}, ${lng.toFixed(4)} · знайдено ${data.length}</p>` +
            data.map(p => `<div class="near"><a href="/p/${p.slug}">${esc(p.title)}</a><small>${p.km} км · ${esc(p.place_name || '')}</small></div>`).join('');
    };
    map.on('click', e => search(e.latlng.lat, e.latlng.lng));
    window.geoSearch = search;
}

// ------------------------------------------------------------------ аналітика (Chart.js)
async function initAnalytics() {
    const { data, cache } = await api('/stats/overview');
    $('#cache').textContent = 'дані з кешу: ' + cache;
    const t = data.totals, c = data.comments;
    $('#kpis').innerHTML = [['Постів', t.posts], ['Переглядів', t.views.toLocaleString('uk-UA')], ['Лайків', t.likes],
        ['Коментарів', t.comments], ['Сер. коментарів на пост', c.avg], ['Користувачів', t.users]]
        .map(([k, v]) => `<div class="kpi"><b>${v}</b><span>${k}</span></div>`).join('');
    const pal = ['#e8590c', '#1c7ed6', '#2f9e44', '#f59f00', '#7048e8', '#0c8599', '#d6336c', '#495057', '#74b816', '#ae3ec9'];
    // Chart.js доповнює переданий об'єкт налаштувань, тому кожен графік отримує власну копію
    const opt = () => ({ plugins: { legend: { display: false } }, maintainAspectRatio: false });
    new Chart($('#c_views'), { type: 'line', data: { labels: data.views_by_month.map(r => r.month),
        datasets: [{ data: data.views_by_month.map(r => r.views), borderColor: '#e8590c', backgroundColor: '#e8590c22', fill: true, tension: .3 }] }, options: opt() });
    new Chart($('#c_cats'), { type: 'doughnut', data: { labels: data.categories.map(r => r.category),
        datasets: [{ data: data.categories.map(r => r.posts), backgroundColor: pal }] }, options: { ...opt(), plugins: { legend: { position: 'right' } } } });
    new Chart($('#c_authors'), { type: 'bar', data: { labels: data.top_authors.map(r => r.name),
        datasets: [{ data: data.top_authors.map(r => r.posts), backgroundColor: '#1c7ed6' }] }, options: { ...opt(), indexAxis: 'y' } });
    new Chart($('#c_comments'), { type: 'bar', data: { labels: ['схвалено', 'на модерації', 'відповіді', 'макс. на пост'],
        datasets: [{ data: [c.approved, c.pending, c.replies, c.max], backgroundColor: ['#2f9e44', '#f59f00', '#7048e8', '#495057'] }] }, options: opt() });
    $('#authors').innerHTML = '<tr><th>Автор</th><th>Логін</th><th>Постів</th><th>Переглядів</th><th>Сер. переглядів</th><th>Лайків</th></tr>' +
        data.top_authors.map(a => `<tr><td>${esc(a.name)}</td><td>${esc(a.username)}</td><td>${a.posts}</td><td>${a.views}</td><td>${a.avg_views}</td><td>${a.likes}</td></tr>`).join('');
}

// тег з адресного рядка (?tag=…) — перехід з поста на стрічку
if (location.pathname === '/' && new URLSearchParams(location.search).get('tag')) feed.tags.add(new URLSearchParams(location.search).get('tag'));
```

![Стрічка постів](screenshots/w01_feed.png)

![Сторінка поста](screenshots/w06_post.png)

---

## Рівень 2

### Теги і пошук за кількома тегами

У бічній панелі можна вибрати кілька тегів і режим пошуку:

| Режим | Оператор | Результат для тегів «зима» і «ТО» |
|---|---|---|
| «усі вибрані» | `$all` | 2 пости |
| «будь-який» | `$in` | 20 постів |

Пошук використовує multikey-індекс `ix_posts_tags`.

![Пошук за двома тегами: $all](screenshots/w02_tags_all.png)

![Пошук за двома тегами: $in](screenshots/w03_tags_any.png)

### Повнотекстовий пошук

Text-індекс `txt_posts` охоплює заголовок (вага 10), теги (5), короткий опис (3) і текст (1). Результати можна впорядкувати за релевантністю `textScore`. Для запиту «акумулятор морозами» першими йдуть статті, де слова є в заголовку.

![Повнотекстовий пошук](screenshots/w04_search.png)

### Рейтинги: лайки і дизлайки

Кожен користувач має один голос на пост. Масив `voters` зберігає, хто як голосував. Повторне натискання знімає голос, а голос протилежного знаку змінює попередній. Лічильники `statistics.likes` і `statistics.dislikes` змінюються через `$inc`. Голосувати без входу не можна: API повертає «Потрібно увійти» (скрін нижче, у розділі REST API).

Вхід — за логіном і паролем (хеш PBKDF2). На сторінці входу перелічено демо-облікові записи всіх трьох ролей.

![Вхід](screenshots/w07_login.png)

### Пагінація через агрегаційний конвеєр

`GET /api/posts` виконує один конвеєр:
1. `$match` за фільтрами;
2. `$sort`;
3. `$facet`, у якому паралельно працюють дві гілки: `items` (`$skip` + `$limit`) і `total` (`$count`).

Тобто один запит повертає і сторінку, і загальну кількість для перемикача сторінок. Для стабільного порядку додано другий ключ сортування `_id`.

![Сторінка 3 стрічки](screenshots/w05_page3.png)

### Статистика переглядів

Відкриття поста викликає `POST /api/posts/{slug}/view`:
- у пості атомарно збільшується лічильник: `find_one_and_update` з `$inc` повертає нове значення;
- у колекції `post_views_daily` інкрементується документ-кошик поста за поточний день (`upsert`).

Патерн Bucket дає історію переглядів для графіків, не роздуваючи документ поста.

```javascript
// Рівень 2–3 у mongosh: теги ($all / $in), текстовий пошук, пагінація через $facet, перегляди (Bucket), вкладені коментарі
print('=== Теги: обидва «зима» і «ТО» ($all) проти будь-якого ($in) ===');
print('  $all: ' + db.posts.countDocuments({ tags: { $all: ['зима', 'ТО'] } }) + ' постів;  $in: ' + db.posts.countDocuments({ tags: { $in: ['зима', 'ТО'] } }) + ' постів');

print('\n=== Повнотекстовий пошук «акумулятор мороз» з рейтингом ===');
db.posts.find({ $text: { $search: 'акумулятор морозами' } }, { title: 1, score: { $meta: 'textScore' } })
  .sort({ score: { $meta: 'textScore' } }).limit(4).forEach(p => print('  ' + p.score.toFixed(2) + '  ' + p.title));

print('\n=== Пагінація: сторінка 2 по 5 постів, один запит повертає і сторінку, і загальну кількість ($facet) ===');
const r = db.posts.aggregate([{ $match: { status: 'published' } }, { $sort: { published_at: -1 } },
  { $facet: { items: [{ $skip: 5 }, { $limit: 5 }, { $project: { _id: 0, title: 1 } }], total: [{ $count: 'n' }] } }]).next();
print('  усього ' + r.total[0].n + ', сторінок ' + Math.ceil(r.total[0].n / 5));
r.items.forEach((p, i) => print('  ' + (6 + i) + '. ' + p.title));

print('\n=== Перегляди: лічильник у пості ($inc) + документ-кошик на день (патерн Bucket) ===');
const p = db.posts.findOne({ status: 'published' }, { slug: 1, 'statistics.views': 1 });
db.posts.updateOne({ _id: p._id }, { $inc: { 'statistics.views': 1 } });
db.post_views_daily.updateOne({ post_id: p._id, day: new Date().toISOString().slice(0, 10) }, { $inc: { views: 1 } }, { upsert: true });
print('  ' + p.slug + ': було ' + p.statistics.views + ', стало ' + db.posts.findOne({ _id: p._id }).statistics.views);
print('  кошиків по днях для цього поста: ' + db.post_views_daily.countDocuments({ post_id: p._id }) + ', останні:');
db.post_views_daily.find({ post_id: p._id }).sort({ day: -1 }).limit(3).forEach(b => print('    ' + b.day + ' — ' + b.views));

print('\n=== Вкладені коментарі: дерево з плаского масиву (parent_id), рекурсивний обхід ===');
const post = db.posts.aggregate([{ $match: { status: 'published' } },
  { $addFields: { r: { $size: { $filter: { input: '$comments', cond: { $ne: ['$$this.parent_id', null] } } } } } },
  { $sort: { r: -1 } }, { $limit: 1 }]).next();
const tree = (parent, depth) => post.comments.filter(c => String(c.parent_id) === String(parent) && c.status === 'approved')
  .forEach(c => { print('  ' + '    '.repeat(depth) + '└ ' + c.author.username + ': ' + c.text); tree(c.comment_id, depth + 1); });
print('  «' + post.title + '»'); tree(null, 0);
```

![Теги, пошук, пагінація, перегляди, дерево коментарів у mongosh](screenshots/t05_features.png)

### Модерація коментарів

Статуси коментаря: `pending` → `approved` або `rejected`.
- Коментарі читачів потрапляють у чергу модерації. Автори та адміністратори публікують одразу.
- Адміністратор бачить чергу: `$unwind` коментарів і фільтр за статусом, підтриманий індексом `ix_posts_comment_status`.
- Рішення змінює статус потрібного елемента масиву оператором `$[c]` з `arrayFilters`.

Нижче показано сценарій:
1. Читачка Марина Шевчук ставить лайк і залишає коментар, який іде на модерацію.
2. Модератор Оксана Левчук схвалює коментар.

![Коментар читача на модерації](screenshots/w08_reader_comment.png)

![Черга модерації](screenshots/w09_moderation.png)

![Коментар схвалено](screenshots/w10_moderation_done.png)

### Вебформа додавання постів

Форма доступна авторам і адміністраторам. JavaScript перевіряє введення до відправлення:
- довжину заголовка й тексту;
- обрану рубрику;
- кількість тегів;
- те, що обидві координати вказані разом.

Сервер повторно перевіряє дані моделлю Pydantic, а MongoDB — валідатором схеми.

![Помилки у формі](screenshots/w13_new_post_errors.png)

![Новий пост з геолокацією](screenshots/w14_new_post_created.png)

---

## Рівень 3

### Версіонування постів

Під час кожного редагування в одній багатодокументній транзакції відбувається таке:
1. поточна версія копіюється в `post_versions`;
2. пост оновлюється, а `version` збільшується.

Умова `{version: поточна}` захищає від одночасного редагування: якщо пост щойно змінив хтось інший, транзакція скасовується разом зі знімком. Сторінка «Історія змін» показує всі версії, і будь-яку з них можна відновити. Відновлення теж стає новою версією.

На скріні — дві правки нового поста: зміна дати акції, потім додавання тегу.

![Історія редагувань](screenshots/w15_history.png)

### Вкладені коментарі

Відповідь зберігає `parent_id` коментаря, на який відповідає. Функція `comment_tree` в API та обхід у mongosh рекурсивно будують дерево довільної глибини. На сторінці кожен рівень має відступ і кнопку «Відповісти». На скріні майстер Гнатюк відповідає на питання читачки.

![Дерево відповідей](screenshots/w12_reply_tree.png)

### Сповіщення авторам

Сповіщення створюються, коли коментар опубліковано або схвалено:
- автор поста отримує сповіщення про новий коментар;
- автор батьківського коментаря отримує сповіщення про відповідь;
- автор відхиленого коментаря отримує сповіщення про рішення модератора.

У шапці сайту показано лічильник непрочитаних.

![Сповіщення автора](screenshots/w11_notifications.png)

### Геолокація постів

Пости можна прив'язати до точки GeoJSON: місце події, ділянка дороги, філія СТО. Як працює пошук:
- індекс `2dsphere` (sparse, бо не всі пости мають координати);
- запит `$geoNear` у `GET /api/geo` повертає пости в заданому радіусі з відстанню.

На сторінці «Мапа» (Leaflet + OpenStreetMap) клік по мапі запускає пошук.

![Мапа і пошук поблизу](screenshots/w16_map.png)

### Аналітична панель

Дані для панелі формує одна функція агрегацій `compute_overview`, вона кешується. Графіки Chart.js:
- перегляди по місяцях (з кошиків `post_views_daily`);
- пости за рубриками;
- топ-10 авторів;
- статистика коментарів.

![Аналітика](screenshots/w17_analytics.png)

### REST API

| Метод | Шлях | Опис |
|---|---|---|
| GET | `/api/posts?page=&size=&q=&tags=&mode=&category=&author=&sort=` | стрічка з фільтрами та пагінацією |
| GET | `/api/posts/popular` | популярні (кеш) |
| GET | `/api/posts/{slug}` | пост з деревом коментарів |
| POST | `/api/posts` | створити пост |
| PUT | `/api/posts/{slug}` | редагувати пост (з версіонуванням) |
| POST | `/api/posts/{slug}/view` | перегляд |
| POST | `/api/posts/{slug}/reactions` | лайк або дизлайк |
| POST | `/api/posts/{slug}/comments` | коментар або відповідь |
| GET | `/api/posts/{slug}/versions` | історія версій |
| POST | `/api/posts/{slug}/versions/{v}/restore` | відновити версію |
| GET | `/api/moderation` | черга модерації |
| POST | `/api/moderation/{post}/{comment}` | рішення модератора |
| GET | `/api/notifications` | мої сповіщення |
| POST | `/api/notifications/read` | позначити прочитаними |
| GET | `/api/categories`, `/api/tags` | довідники |
| GET | `/api/geo` | пошук за координатами |
| GET | `/api/stats/overview` | статистика |
| GET, DELETE | `/api/cache` | стан кешу і скидання |

Автентифікація — cookie-сесія після входу. Права перевіряють залежності FastAPI: гість читає; читач коментує й оцінює; автор пише пости; адміністратор модерує. Документацію генерує FastAPI (`/docs`).

```python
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
```

![Виклики API з терміналу](screenshots/t06_api.png)

![Swagger](screenshots/w18_swagger.png)

### Кешування популярних запитів

`cache.py` — кеш у пам'яті застосунку з часом життя (TTL). Кешуються:
- статистика (60 с);
- популярні пости (60 с);
- список тегів (120 с).

Заголовок `X-Cache: HIT/MISS` показує джерело відповіді. Будь-яка зміна, що впливає на результат (новий пост, редагування, лайк, коментар, модерація), скидає відповідні ключі. Тому користувач не бачить застарілих даних довше, ніж до наступної зміни.

Вимірювання (`compare/cache_bench.py`):

| Запит | Без кешу | З кешем | Прискорення |
|---|---|---|---|
| `/stats/overview` (5 агрегацій) | 20,5 мс | 2,5 мс | у 8 разів |
| `/posts/popular` (простий запит з індексом) | 3,5 мс | 2,9 мс | майже немає |

Отже, кешувати варто важкі агрегації, а прості запити з індексом і так швидкі.

```python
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
```

![Кешування](screenshots/t07_cache.png)

### Порівняльний аналіз з реляційною схемою

Реляційна схема (6 таблиць) — у `postgres/01_schema.sql`. Скрипт `compare/benchmark.py` копіює дані з MongoDB у PostgreSQL і вимірює шість однакових операцій. Повний аналіз — у [`docs/comparison.md`](docs/comparison.md).

```sql
-- Реляційна схема того самого блогу (для порівняльного аналізу, рівень 3).
-- Дані завантажує compare/benchmark.py з MongoDB, тому обидві бази містять однаковий набір.
CREATE TABLE users (
    user_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    mongo_id      CHAR(24)     NOT NULL UNIQUE,
    username      VARCHAR(30)  NOT NULL UNIQUE,
    email         VARCHAR(100) NOT NULL UNIQUE,
    role          VARCHAR(10)  NOT NULL CHECK (role IN ('admin', 'author', 'reader')),
    full_name     VARCHAR(100) NOT NULL,
    created_at    TIMESTAMPTZ  NOT NULL
);
CREATE TABLE categories (
    category_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        VARCHAR(50) NOT NULL UNIQUE,
    parent_id   INT REFERENCES categories(category_id)
);
CREATE TABLE posts (
    post_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    slug         VARCHAR(200) NOT NULL UNIQUE,
    title        VARCHAR(200) NOT NULL,
    excerpt      TEXT,
    content      TEXT         NOT NULL,
    author_id    INT          NOT NULL REFERENCES users(user_id),
    category_id  INT          NOT NULL REFERENCES categories(category_id),
    status       VARCHAR(10)  NOT NULL CHECK (status IN ('draft', 'published', 'archived')),
    views        INT          NOT NULL DEFAULT 0,
    likes        INT          NOT NULL DEFAULT 0,
    dislikes     INT          NOT NULL DEFAULT 0,
    published_at TIMESTAMPTZ
);
CREATE TABLE tags (
    tag_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name   VARCHAR(50) NOT NULL UNIQUE
);
CREATE TABLE post_tags (
    post_id INT REFERENCES posts(post_id) ON DELETE CASCADE,
    tag_id  INT REFERENCES tags(tag_id),
    PRIMARY KEY (post_id, tag_id)
);
CREATE TABLE comments (
    comment_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    post_id    INT         NOT NULL REFERENCES posts(post_id) ON DELETE CASCADE,
    parent_id  INT         REFERENCES comments(comment_id),
    user_id    INT         NOT NULL REFERENCES users(user_id),
    text       TEXT        NOT NULL,
    status     VARCHAR(10) NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
    created_at TIMESTAMPTZ NOT NULL
);
-- індекси під ті самі запити, що й у MongoDB
CREATE INDEX ix_posts_status_published ON posts (status, published_at DESC);
CREATE INDEX ix_posts_author ON posts (author_id);
CREATE INDEX ix_posts_category ON posts (category_id);
CREATE INDEX ix_post_tags_tag ON post_tags (tag_id);
CREATE INDEX ix_comments_post ON comments (post_id, created_at);
```

```python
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
```

```
# Порівняння документної і реляційної моделі блогу

Та сама предметна область реалізована двічі:
- **MongoDB:** 3 основні колекції (`web/app/schema.py`).
- **PostgreSQL:** 6 таблиць (`postgres/01_schema.sql`).

Скрипт `compare/benchmark.py` копіює дані з MongoDB у PostgreSQL, тож обидві бази містять однаковий набір: 60 постів, 406 коментарів, 20 користувачів. Потім скрипт виконує однакові за змістом операції по 300 разів після прогріву. Обидві СУБД працюють у контейнерах на тому самому комп'ютері, а запити надходять з того самого контейнера застосунку.

## Структура

| Що зберігаємо | PostgreSQL | MongoDB |
|---|---|---|
| Користувачі | `users` | `users` |
| Рубрики і теги | `categories`, `tags` | `categories` (поле `kind`) |
| Пост | `posts` | `posts` |
| Теги поста | `post_tags` (зв'язок M:N) | масив `tags` у пості |
| Коментарі і відповіді | `comments` (FK `post_id`, `parent_id`) | масив `comments` у пості (`parent_id`) |
| Автор і рубрика поста | FK `author_id`, `category_id` | знімок `{user_id, username, full_name}` |
| Кількість об'єктів | 6 таблиць | 3 колекції |

## Результати вимірювань

| Операція | MongoDB, мс | PostgreSQL, мс | Швидше |
|---|---|---|---|
| Картка поста з коментарями | 1,00 | 0,46 | PostgreSQL у 2,2 раза |
| Сторінка стрічки (пагінація) | 1,65 | 1,10 | PostgreSQL у 1,5 раза |
| Пошук за двома тегами | 1,02 | 0,33 | PostgreSQL у 3,1 раза |
| Топ-10 авторів (агрегація) | 2,29 | 0,20 | PostgreSQL у 11,7 раза |
| Додавання коментаря | 13,2 | 10,6 | PostgreSQL у 1,2 раза |
| Зміна імені автора | 26,3 | 10,1 | PostgreSQL у 2,6 раза |

Розмір даних з індексами: MongoDB — 3,3 МБ, PostgreSQL — 0,5 МБ.

![Результати](../screenshots/t08_benchmark.png)

## Аналіз

**Читання.** Очікувалось, що MongoDB швидше віддасть картку поста, бо вона зберігається одним документом без JOIN. Насправді на цьому обсязі PostgreSQL виявився швидшим. Причини такі:
- MongoDB повертає й розбирає весь документ разом з усіма коментарями. Це десятки вкладених об'єктів у форматі BSON, які драйвер перетворює на структури Python.
- PostgreSQL з індексами за `slug` і `post_id` вибирає лише потрібні рядки.
- Уся база поміщається в пам'ять, тому JOIN нічого не коштує.

Перевага вбудовування проявляється тоді, коли таблиць більше, вони великі й лежать на диску, і кожен JOIN означає додаткове читання сторінок. Друга умова — коли застосунку потрібен саме цілий документ, наприклад для мобільного клієнта чи кешу.

**Агрегація.** На цій операції різниця найбільша: 11,7 раза. `GROUP BY` у PostgreSQL працює над вузькими рядками таблиці `posts`, а конвеєр MongoDB мусить читати повні документи з коментарями. Для частих звітів у MongoDB потрібні або попередньо пораховані лічильники, або кеш. Обидва засоби є в застосунку: поле `statistics` і кешування статистики, яке прискорює її у 8 разів.

**Запис.**
- **Додавання коментаря.** Час в обох СУБД визначає надійність запису на диск. PostgreSQL чекає запису WAL під час `COMMIT`. MongoDB у наборі реплік за замовчуванням чекає підтвердження `w: majority` і запису в журнал. Тому обидва значення близько 10–13 мс.
- **Зміна імені автора.** Тут видно ціну денормалізації. У PostgreSQL це один `UPDATE` рядка `users`. У MongoDB ім'я скопійоване в кожен пост автора, тож потрібні `update_one` для користувача і `update_many` для постів, тобто два записи з очікуванням журналу.

**Обсяг.** MongoDB займає більше місця з таких причин:
- назви полів повторюються в кожному документі;
- дані автора й рубрики дублюються;
- `WiredTiger` резервує місце під оновлення;
- після кількох повторних генерацій даних у файлах лишається вільне місце, яке не повертається одразу.

## Узагальнення

| Критерій | PostgreSQL | MongoDB |
|---|---|---|
| Кількість об'єктів | 6 таблиць | 3 колекції |
| Типові запити | JOIN 3–4 таблиць | один документ; `$lookup` майже не потрібен |
| Читання (виміряно) | швидше на малому обсязі в пам'яті | вигідне для цілих документів і великих розподілених даних |
| Агрегація (виміряно) | швидша на порядок | потребує лічильників або кешу |
| Запис нового запису | ~10 мс (WAL) | ~13 мс (журнал, `w: majority`) |
| Зміна дубльованих даних | одне оновлення | оновлення всіх копій |
| Гнучкість схеми | міграції `ALTER TABLE` | нові поля (наприклад, геолокація) без міграцій; контроль — `$jsonSchema` |
| Цілісність | FK, CHECK, UNIQUE | валідатор і унікальні індекси; посилання перевіряє застосунок |
| Масштабування | вертикальне, репліки для читання | вбудовані реплікація і шардинг |
| Транзакції | завжди ACID | атомарність одного документа; багатодокументні транзакції в наборі реплік (використано при версіонуванні) |

**Висновок.** Для невеликого блогу СТО обидві моделі дають відгук у межах одиниць мілісекунд, і користувач різниці не помітить.

Документна модель виграла в зручності розробки:
- пост із коментарями, тегами, голосами й геолокацією — один об'єкт, однаковий у базі, API та JavaScript;
- нове поле не потребує міграції.

Реляційна модель виграла у швидкості звітів і в простоті оновлення даних, що повторюються.

Тому під час проєктування документної схеми треба наперед визначити основні сценарії читання і лише під них дублювати дані. Важкі звіти слід перераховувати заздалегідь або кешувати.
```

---

## Висновки

1. **Схема.** Документну схему спроєктовано під основні сценарії читання блогу. Пост разом з коментарями, тегами, голосами й геоточкою — один документ, тож стрічка, картка поста й більшість операцій API працюють з однією колекцією і без `$lookup`. Цілісність забезпечують:
   - валідатор `$jsonSchema`;
   - унікальні індекси;
   - перевірки в API.
2. **Функціональність.** Реалізовано всі три рівні:
   - пошук за тегами (`$all` / `$in`), повнотекстовий пошук, пагінацію через `$facet`;
   - рейтинги, перегляди з патерном Bucket, модерацію, форму додавання постів;
   - версіонування з транзакцією, дерево відповідей, сповіщення, геопошук, аналітичну панель, REST API і кеш.
3. **Порівняння з PostgreSQL.** Вимірювання не підтвердили поширену думку, що документна модель завжди швидша. На невеликому обсязі в пам'яті PostgreSQL швидше читав (у 1,5–3 рази) і особливо агрегував (у 11,7 раза). Оновлення продубльованого імені автора в MongoDB коштує вдвічі більше. Перевага MongoDB в цьому проєкті — зручність розробки:
   - структура даних однакова в базі, API та JavaScript;
   - нові поля додаються без міграцій;
   - реплікація і шардинг вбудовані.

   Проблему повільних агрегацій розв'язують попередньо пораховані лічильники й кеш, який прискорив статистику у 8 разів.

## Відповіді на контрольні запитання

1. **Принципи проєктування документної схеми.**
   - Відштовхуватися від запитів застосунку, а не від сутностей: дані, які читаються разом, зберігати разом.
   - Враховувати співвідношення читань і записів.
   - Не допускати безмежного росту масивів, бо документ обмежений 16 МБ.
   - Дублювати лише стабільні дані, що потрібні для читання.
   - Задати валідацію схеми та індекси під кожен частий запит.
   - Використовувати патерни: Subset, Bucket, Computed, Extended Reference.
2. **Вбудовування чи посилання.**
   - **Вбудовувати** варто, коли дані належать одному батьківському документу й читаються з ним, їх обмежена кількість і вони рідко змінюються окремо. Приклади: коментарі поста, теги, координати.
   - **Посилання** потрібні для незалежних сутностей зі своїм життєвим циклом (користувач, рубрика), для зв'язків «багато до багатьох», для даних, що часто оновлюються або необмежено ростуть (журнали, версії).
   - **Поширений компроміс** — посилання плюс знімок потрібних полів, як `author` у пості.
3. **Денормалізація.**
   - **Переваги:** читання одним запитом без об'єднань, атомарність змін в одному документі, простіший код.
   - **Недоліки:** більший обсяг; оновлення копій зачіпає багато документів (виміряно: у 2,6 раза повільніше); ризик розбіжностей між копіями; складніша логіка запису.
4. **Пагінація для великих обсягів.**
   - `$skip` + `$limit` підходить для перших сторінок: у роботі разом із `$facet` для загальної кількості.
   - Для глибоких сторінок `$skip` повільний, бо сервер усе одно проходить пропущені документи. Тоді краще пагінація курсором (keyset): `find({ published_at: { $lt: остання_дата } }).sort({ published_at: -1 }).limit(n)` з індексом за полем сортування.
   - Загальну кількість можна рахувати рідше або приблизно (`estimatedDocumentCount`).
5. **Патерн Bucket.** Замість документа на кожну подію події групуються в документи-«кошики» за інтервалом часу або кількістю. У роботі це один документ на пост і день із лічильником переглядів. Патерн зменшує кількість документів та індексів і прискорює агрегацію за періодами. Застосовується для часових рядів, переглядів, показників датчиків, журналів.
6. **Консистентність при денормалізації.**
   - Оновлювати копії одразу разом з оригіналом через `update_many`, а за потреби — в одній транзакції.
   - Робити фонові узгоджувальні задачі.
   - Використовувати Change Streams для реакції на зміни оригіналу.
   - Дублювати лише незмінні або рідко змінювані поля (`user_id`, `username`).
   - Зберігати знімок як історичний факт там, де зміни не потрібні (ім'я автора на момент публікації).
7. **Індексування для блогу.**
   - Складені індекси «поле фільтра + дата» для стрічки, постів автора й рубрики.
   - Унікальний індекс на `slug`.
   - Multikey на тегах.
   - Text-індекс з вагами для пошуку.
   - Індекс на лічильнику переглядів для популярного.
   - 2dsphere для геопошуку.
   - Індекс на статусі коментарів для модерації.

   Перевіряти використання індексів через `explain('executionStats')`.
8. **Вертикальне і горизонтальне масштабування.**
   - **Вертикальне:** потужніший сервер (CPU, RAM, швидші диски). Просте, але обмежене й дороге.
   - **Горизонтальне:** більше серверів. Реплікація збільшує доступність і масштабує читання, шардинг розподіляє дані й запис між вузлами. MongoDB підтримує шардинг вбудовано, а для PostgreSQL потрібне секціонування або розширення.
9. **Транзакції в MongoDB.** Операція з одним документом атомарна завжди. Багатодокументні транзакції (`session.start_transaction()`) доступні в наборі реплік або шардованому кластері. Тому в роботі MongoDB запущено як набір реплік з одного вузла. Обмеження:
   - тривалість за замовчуванням до 60 секунд;
   - додаткове навантаження і можливі конфлікти записів (`WriteConflict`, повтор транзакції);
   - розмір змін в одній транзакції обмежений, а DDL-операції всередині неї мають обмеження;
   - більша затримка, ніж в одиничних операцій.

   Тому схему проєктують так, щоб транзакції були винятком.
10. **Метрики для порівняння СУБД.**
    - Затримка операцій: середня та перцентилі p95/p99.
    - Пропускна здатність (операцій за секунду).
    - Кількість переглянутих документів або рядків і ключів (`explain`).
    - Обсяг даних та індексів на диску.
    - Використання пам'яті та кешу.
    - Час запису з урахуванням рівня надійності (WAL, `writeConcern`).
    - Масштабованість під навантаженням.

    Порівнювати треба на однакових даних і однакових за змістом операціях, як у `compare/benchmark.py`.
