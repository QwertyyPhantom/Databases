# Звіт з лабораторної роботи 4. Розробка реляційної бази даних з простою інтеграцією

**Виконав:** Козачук Максим
**Група:** ІПЗ-31
**Варіант:** Інформаційна система автосервісу (СТО «АвтоДрайв»)
**Рівень:** 3

## Мета роботи

Здобути практичні навички повного циклу розробки реляційної бази даних: аналіз предметної області, проєктування нормалізованої структури, реалізація в PostgreSQL та інтеграція з консольним і вебзастосунком.

## Середовище та запуск

| Компонент | Технологія |
|---|---|
| СУБД | PostgreSQL 17 (`postgres:17-alpine`) |
| Консольний застосунок | Python 3.12, psycopg 3 |
| Вебзастосунок | Python 3.12, FastAPI, Jinja2, psycopg 3 (пул з'єднань), Chart.js |
| Звіти | openpyxl (Excel), fpdf2 зі шрифтом DejaVu (PDF з кирилицею) |
| Розгортання | Docker Compose: 4 сервіси (`db`, `web`, `backup`, `console`) |

Усе працює в контейнерах, тому на комп'ютері потрібен лише Docker Desktop. Проєкт однаково запускається на Windows, Linux і macOS, зокрема на Mac з Apple Silicon: образи `postgres:17-alpine` і `python:3.12-slim` мультиархітектурні.

```bash
docker compose up -d --build              # база + вебзастосунок + резервне копіювання
# вебзастосунок:  http://localhost:8000    (admin / admin123, savchuk / manager123, hnatiuk / mechanic123)
# документація API:  http://localhost:8000/docs
docker compose run --rm console           # консольний застосунок
docker compose exec db psql -U postgres -d sto   # psql
```

Під час першого запуску контейнер `db` виконує файли з папки `database/` у порядку номерів:

| Файл | Вміст |
|---|---|
| `01_schema.sql` | таблиці, ключі, обмеження |
| `02_procedures.sql` | збережені функції та процедури |
| `03_triggers.sql` | тригери |
| `04_views.sql` | представлення |
| `05_indexes.sql` | індекси |
| `06_data.sql` | тестові дані |

Запити лежать у підпапці `database/queries/`. Вона не виконується автоматично, файли з неї запускають вручну.

```yaml
# ЛР4 — інформаційна система СТО «АвтоДрайв»
#   db       — PostgreSQL 17; при першому запуску виконує database/01…06 (схема, процедури, тригери, представлення, індекси, дані)
#   web      — вебзастосунок FastAPI: http://localhost:8000 (API-документація: http://localhost:8000/docs)
#   backup   — автоматичне резервне копіювання pg_dump у папку ./backups
#   console  — консольний застосунок (запуск: docker compose run --rm console)
# Усе працює в контейнерах: на комп'ютері потрібен лише Docker (Windows, macOS Intel/Apple Silicon, Linux).

services:
  db:
    image: postgres:17-alpine
    container_name: sto_db
    environment:
      POSTGRES_DB: sto
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres          # навчальний пароль
      TZ: Europe/Kyiv
      PGTZ: Europe/Kyiv
    ports:
      - "5434:5432"
    volumes:
      - pgdata:/var/lib/postgresql/data
      - ./database:/docker-entrypoint-initdb.d:ro,z
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "postgres", "-d", "sto"]
      interval: 3s
      retries: 30
    restart: unless-stopped

  web:
    build: ./web
    container_name: sto_web
    depends_on:
      db:
        condition: service_healthy
    environment:
      DATABASE_URL: postgresql://postgres:postgres@db:5432/sto
      SECRET_KEY: change-me-in-production
      TZ: Europe/Kyiv
    ports:
      - "8000:8000"
    volumes:
      - ./backups:/backups:z
    restart: unless-stopped

  # Резервна копія щодня о 02:00 і за запитом з вебзастосунку (файл /backups/.request).
  # Зберігаються 7 останніх копій.
  backup:
    image: postgres:17-alpine
    container_name: sto_backup
    depends_on:
      db:
        condition: service_healthy
    environment:
      PGPASSWORD: postgres
      TZ: Europe/Kyiv
    volumes:
      - ./backups:/backups:z
      - ./scripts/backup_loop.sh:/backup_loop.sh:ro,z
    command: ["sh", "/backup_loop.sh"]
    restart: unless-stopped

  console:
    build: ./console
    container_name: sto_console
    profiles: ["console"]                 # не стартує з docker compose up, лише docker compose run
    depends_on:
      db:
        condition: service_healthy
    environment:
      DATABASE_URL: postgresql://postgres:postgres@db:5432/sto
    stdin_open: true
    tty: true

volumes:
  pgdata:
```

![Запущені контейнери](screenshots/t01_compose.png)

---

## Рівень 1

### Крок 1. Аналіз предметної області

СТО «АвтоДрайв» — невеликий автосервіс із 10 працівниками: менеджери приймання, автослюсарі, автоелектрик і маляр. Система автоматизує основний цикл роботи сервісу.

1. **Клієнт і автомобіль.** Клієнт (фізична особа або організація) приїжджає на автомобілі. Авто однозначно визначає VIN, а також держномер. Постійним клієнтам і корпоративним автопаркам надається знижка до 20 %.
2. **Наряд-замовлення.**
   - Менеджер відкриває наряд і записує скаргу клієнта.
   - На одне авто може бути лише один незакритий наряд.
   - Наряд проходить статуси: `new` → `in_progress` (або `waiting_parts`, якщо чекає запчастин) → `done` або `cancelled`.
3. **Роботи.**
   - Роботи беруться з каталогу. Кожна має нормативний час і ціну нормо-години.
   - Для роботи в наряді призначається виконавець (майстер), а ціна фіксується на момент додавання.
4. **Склад.**
   - Запчастини, додані в наряд, автоматично списуються зі складу.
   - Якщо залишок падає до мінімального, позиція потрапляє в список на дозамовлення.
   - Під час скасування наряду запчастини повертаються на склад.
5. **Оплата.** Під час закриття наряду враховується знижка клієнта й автоматично створюється оплата: готівка, картка або переказ.
6. **Користувачі.** Працюють три ролі: адміністратор, менеджер і майстер. Усі зміни записуються в журнал разом з ім'ям того, хто їх зробив.

**Сутності:**
- клієнт, автомобіль, працівник;
- робота (каталог), запчастина (склад);
- наряд, робота в наряді, запчастина в наряді, оплата;
- користувач системи, запис журналу.

Разом 11 таблиць (вимога: щонайменше 5).

### Крок 2. Концептуальна модель (ER-діаграма)

![ER-діаграма](er_diagram.png)

Типи зв'язків:

| Тип | Зв'язки |
|---|---|
| 1:N | клієнт → авто, авто → наряди, наряд → оплати, працівник → наряди (як менеджер), працівник → роботи (як виконавець) |
| M:N | наряд ↔ роботи (через `order_services`), наряд ↔ запчастини (через `order_parts`) |
| 1:1 (необов'язковий) | працівник ↔ обліковий запис користувача |

### Крок 3. Логічне проєктування (3НФ)

Повний опис атрибутів, ключів, зв'язків і нормалізації — у файлі [`docs/logical_schema.md`](logical_schema.md). Коротко:

- **1НФ.** Роботи та запчастини наряду не зберігаються списком в одному полі, а винесені в окремі таблиці-зв'язки.
- **2НФ.** У таблицях зі складеним ключем `(order_id, service_id)` і `(order_id, part_id)` атрибути `hours`, `price`, `qty` залежать від усього ключа. Назва роботи чи запчастини зберігається лише в довіднику.
- **3НФ.** Немає транзитивних залежностей: наряд посилається на авто, а авто — на клієнта, тому ПІБ і телефон клієнта не дублюються.
- **Свідома денормалізація.**
  - Ціни в наряді фіксуються на момент продажу, щоб зміна прайсу не змінювала старі наряди.
  - `total_amount` тримає в актуальному стані тригер.

### Крок 4. Реалізація бази даних

Обмеження цілісності:

| Обмеження | Приклади |
|---|---|
| `NOT NULL` | обов'язкові поля |
| `UNIQUE` | телефон, email, VIN, держномер, артикул, логін |
| `CHECK` | формати телефону, VIN і номера (регулярні вирази); діапазони знижки, року, кількості; узгодженість статусу наряду з датою закриття |
| `FOREIGN KEY` | правила `RESTRICT`, `CASCADE` і `SET NULL` залежно від змісту зв'язку |

```sql
-- Система обліку автосервісу (СТО «АвтоДрайв»): фізична структура в 3НФ
CREATE EXTENSION IF NOT EXISTS pg_trgm;          -- швидкий пошук ILIKE '%текст%' (рівень 3, індекси)

-- Клієнти
CREATE TABLE clients (
    client_id    SERIAL PRIMARY KEY,
    full_name    VARCHAR(100) NOT NULL CHECK (length(trim(full_name)) >= 5),
    phone        VARCHAR(13)  NOT NULL UNIQUE CHECK (phone ~ '^\+380[0-9]{9}$'),
    email        VARCHAR(100) UNIQUE CHECK (email ~* '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$'),
    discount_pct SMALLINT     NOT NULL DEFAULT 0 CHECK (discount_pct BETWEEN 0 AND 20),
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Автомобілі клієнтів (у одного клієнта може бути кілька авто)
CREATE TABLE cars (
    car_id     SERIAL PRIMARY KEY,
    client_id  INTEGER     NOT NULL REFERENCES clients(client_id) ON DELETE RESTRICT,
    vin        CHAR(17)    NOT NULL UNIQUE CHECK (vin ~ '^[A-HJ-NPR-Z0-9]{17}$'),   -- без I, O, Q
    plate      VARCHAR(10) NOT NULL UNIQUE CHECK (plate ~ '^[A-ZА-ЯІЇЄ]{2}[0-9]{4}[A-ZА-ЯІЇЄ]{2}$'),
    make       VARCHAR(30) NOT NULL,
    model      VARCHAR(40) NOT NULL,
    year       SMALLINT    NOT NULL CHECK (year BETWEEN 1980 AND EXTRACT(YEAR FROM CURRENT_DATE) + 1),
    mileage_km INTEGER     NOT NULL DEFAULT 0 CHECK (mileage_km >= 0)
);

-- Працівники СТО
CREATE TABLE employees (
    employee_id SERIAL PRIMARY KEY,
    full_name   VARCHAR(100) NOT NULL,
    position    VARCHAR(20)  NOT NULL CHECK (position IN ('manager', 'mechanic', 'electrician', 'bodyman')),
    hourly_rate NUMERIC(8,2) NOT NULL CHECK (hourly_rate > 0),
    phone       VARCHAR(13)  UNIQUE CHECK (phone ~ '^\+380[0-9]{9}$'),
    hired_on    DATE         NOT NULL DEFAULT CURRENT_DATE,
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE
);

-- Каталог робіт: нормо-години і вартість нормо-години
CREATE TABLE services (
    service_id  SERIAL PRIMARY KEY,
    name        VARCHAR(80)  NOT NULL UNIQUE,
    category    VARCHAR(30)  NOT NULL,
    norm_hours  NUMERIC(4,2) NOT NULL CHECK (norm_hours > 0),
    hour_price  NUMERIC(8,2) NOT NULL CHECK (hour_price > 0)
);

-- Склад запчастин
CREATE TABLE parts (
    part_id    SERIAL PRIMARY KEY,
    sku        VARCHAR(20)  NOT NULL UNIQUE,
    name       VARCHAR(100) NOT NULL,
    brand      VARCHAR(40)  NOT NULL,
    unit_price NUMERIC(10,2) NOT NULL CHECK (unit_price > 0),
    stock_qty  INTEGER      NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
    min_qty    INTEGER      NOT NULL DEFAULT 2 CHECK (min_qty >= 0)
);

-- Замовлення-наряди на ремонт
CREATE TABLE repair_orders (
    order_id     SERIAL PRIMARY KEY,
    car_id       INTEGER      NOT NULL REFERENCES cars(car_id) ON DELETE RESTRICT,
    manager_id   INTEGER      REFERENCES employees(employee_id) ON DELETE SET NULL,
    opened_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    closed_at    TIMESTAMPTZ,
    status       VARCHAR(15)  NOT NULL DEFAULT 'new'
                 CHECK (status IN ('new', 'in_progress', 'waiting_parts', 'done', 'cancelled')),
    complaint    TEXT         NOT NULL,
    mileage_in   INTEGER      CHECK (mileage_in >= 0),
    total_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    CHECK (closed_at IS NULL OR closed_at >= opened_at),
    CHECK ((status IN ('done', 'cancelled')) = (closed_at IS NOT NULL))
);

-- Виконані роботи в наряді (М:N замовлення — роботи) з виконавцем
CREATE TABLE order_services (
    order_id    INTEGER      NOT NULL REFERENCES repair_orders(order_id) ON DELETE CASCADE,
    service_id  INTEGER      NOT NULL REFERENCES services(service_id)    ON DELETE RESTRICT,
    mechanic_id INTEGER      NOT NULL REFERENCES employees(employee_id)  ON DELETE RESTRICT,
    hours       NUMERIC(4,2) NOT NULL CHECK (hours > 0),
    price       NUMERIC(10,2) NOT NULL CHECK (price >= 0),
    PRIMARY KEY (order_id, service_id)
);

-- Використані запчастини (М:N замовлення — запчастини)
CREATE TABLE order_parts (
    order_id   INTEGER      NOT NULL REFERENCES repair_orders(order_id) ON DELETE CASCADE,
    part_id    INTEGER      NOT NULL REFERENCES parts(part_id)          ON DELETE RESTRICT,
    qty        INTEGER      NOT NULL CHECK (qty > 0),
    unit_price NUMERIC(10,2) NOT NULL CHECK (unit_price > 0),
    PRIMARY KEY (order_id, part_id)
);

-- Оплати
CREATE TABLE payments (
    payment_id SERIAL PRIMARY KEY,
    order_id   INTEGER      NOT NULL REFERENCES repair_orders(order_id) ON DELETE RESTRICT,
    paid_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    amount     NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    method     VARCHAR(10)  NOT NULL CHECK (method IN ('cash', 'card', 'transfer'))
);

-- Користувачі вебзастосунку (рівень 3: аутентифікація і ролі)
CREATE TABLE users (
    user_id       SERIAL PRIMARY KEY,
    username      VARCHAR(30)  NOT NULL UNIQUE CHECK (username ~ '^[a-z0-9_]{3,30}$'),
    password_hash VARCHAR(200) NOT NULL,
    role          VARCHAR(10)  NOT NULL DEFAULT 'mechanic' CHECK (role IN ('admin', 'manager', 'mechanic')),
    employee_id   INTEGER      UNIQUE REFERENCES employees(employee_id) ON DELETE SET NULL,
    api_token     CHAR(32)     UNIQUE,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Журнал усіх змін даних (рівень 3: логування)
CREATE TABLE audit_log (
    log_id     BIGSERIAL PRIMARY KEY,
    at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    username   TEXT        NOT NULL,
    action     VARCHAR(20) NOT NULL,
    table_name TEXT        NOT NULL,
    record_id  TEXT,
    details    JSONB
);
```

### Крок 5. Тестові дані

Скрипт `06_data.sql` наповнює базу правдоподібними даними, з якими працюють запити, звіти й графіки:

| Що | Кількість |
|---|---|
| Клієнти | 12, серед них 2 організації зі знижками |
| Автомобілі | 14 |
| Працівники | 10 |
| Роботи в каталозі | 12 |
| Запчастини | 15 |
| Наряди | 15 за червень–грудень 2026 у різних статусах |
| Користувачі | 10 |

Роботи й запчастини додаються в наряди через ті самі процедури, що й у застосунках. Завдяки цьому суми, залишки на складі й журнал одразу узгоджені.

### Крок 6. SQL-запити різної складності

| № | Тип запиту | Що повертає |
|---|---|---|
| 1 | фільтрація | старі авто з великим пробігом |
| 2 | JOIN чотирьох таблиць | відкриті наряди з клієнтом, авто і менеджером |
| 3 | агрегація `GROUP BY` + `HAVING` | кількість і сума нарядів клієнтів |
| 4 | корельований підзапит | запчастини, дорожчі за середню ціну свого бренду |
| 5 | `NOT EXISTS` | клієнти без жодного завершеного ремонту |

```sql
-- Запити до бази СТО (каталог queries/ не виконується при ініціалізації; запуск:
--   docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/queries.sql)
--   аналітика — у файлі analytics.sql

\echo '=== Рівень 1. Запит 1 (фільтрація): автомобілі старші за 10 років з пробігом понад 180 000 км ==='
SELECT plate, make, model, year, mileage_km
FROM cars
WHERE year <= EXTRACT(YEAR FROM CURRENT_DATE) - 10 AND mileage_km > 180000
ORDER BY mileage_km DESC;

\echo '=== Запит 2 (JOIN): відкриті наряди з клієнтом, авто і менеджером ==='
SELECT o.order_id, o.opened_at::date AS opened, o.status, c.full_name AS client, a.plate,
       a.make || ' ' || a.model AS car, e.full_name AS manager
FROM repair_orders o
JOIN cars a      ON a.car_id = o.car_id
JOIN clients c   ON c.client_id = a.client_id
LEFT JOIN employees e ON e.employee_id = o.manager_id
WHERE o.status IN ('new', 'in_progress', 'waiting_parts')
ORDER BY o.opened_at;

\echo '=== Запит 3 (агрегація): кількість і сума нарядів кожного клієнта ==='
SELECT c.full_name, COUNT(o.order_id) AS orders, COALESCE(SUM(o.total_amount), 0) AS total
FROM clients c
LEFT JOIN cars a          ON a.client_id = c.client_id
LEFT JOIN repair_orders o ON o.car_id = a.car_id AND o.status = 'done'
GROUP BY c.client_id
ORDER BY total DESC;

\echo '=== Запит 4 (підзапит): запчастини, дорожчі за середню ціну свого бренду ==='
SELECT sku, name, brand, unit_price
FROM parts p
WHERE unit_price > (SELECT AVG(unit_price) FROM parts p2 WHERE p2.brand = p.brand)
ORDER BY brand, unit_price DESC;

\echo '=== Запит 5 (NOT EXISTS): клієнти, які ще жодного разу не ремонтувалися ==='
SELECT c.full_name, c.phone
FROM clients c
WHERE NOT EXISTS (SELECT 1 FROM cars a JOIN repair_orders o ON o.car_id = a.car_id
                  WHERE a.client_id = c.client_id AND o.status = 'done');
```

![Результати запитів рівня 1](screenshots/t06_queries.png)

### Крок 7. Консольний застосунок

Консольний застосунок (`console/`) працює з базою через psycopg 3. Можливості:

- **Меню.** 16 пунктів у дві колонки.
- **CRUD.** Клієнти й автомобілі.
- **Робота з нарядами.** Відкриття наряду, додавання робіт і запчастин, закриття з оплатою — через збережені процедури.
- **Склад і звіт.** Перегляд складу, надходження запчастин, звіт про виручку.

Як застосунок обробляє введення й помилки:

- Кожне введення перевіряється регулярним виразом або перетворенням типу, а в разі помилки питання повторюється.
- Помилки бази перехоплюються. Порушення унікальності чи зовнішнього ключа користувач бачить зрозумілим повідомленням, а для решти помилок виводиться текст `RAISE EXCEPTION` із процедури.
- Під час підключення застосунок задає `app.user = 'console'`, тому зміни з консолі підписані в журналі.

```python
"""Консольний застосунок СТО «АвтоДрайв»: CRUD для клієнтів, автомобілів, нарядів і складу.
Запуск:  docker compose run --rm console
"""
import re

import psycopg

from db import connect, fetch, fetch_one, table


def ask(prompt, default=None, pattern=None, required=True, cast=str):
    """Запит значення з перевіркою формату; Enter — значення за замовчуванням."""
    while True:
        suffix = f" [{default}]" if default not in (None, "") else ""
        value = input(f"  {prompt}{suffix}: ").strip()
        if not value and default is not None:
            value = str(default)
        if not value and not required:
            return None
        if not value:
            print("  ! Поле обов'язкове")
            continue
        if pattern and not re.fullmatch(pattern, value):
            print("  ! Неправильний формат")
            continue
        try:
            return cast(value)
        except ValueError:
            print("  ! Очікується число")


def run(conn, action, *args):
    """Виконує дію і показує зрозуміле повідомлення замість трасування помилки."""
    try:
        return action(conn, *args)
    except psycopg.errors.UniqueViolation:
        print("  ! Такий запис уже існує (телефон, email, VIN або номер мають бути унікальні)")
    except psycopg.errors.ForeignKeyViolation:
        print("  ! Запис пов'язаний з іншими даними, операцію заборонено")
    except psycopg.errors.CheckViolation as e:
        print(f"  ! Дані не пройшли перевірку: {e.diag.constraint_name}")
    except psycopg.errors.RaiseException as e:
        print(f"  ! {e.diag.message_primary}")
    except psycopg.Error as e:
        print(f"  ! Помилка бази даних: {e.diag.message_primary or e}")


# ------------------------------------------------------------------ клієнти
def clients_list(conn):
    q = input("  Пошук за ПІБ або телефоном (Enter — усі): ").strip()
    rows = fetch(conn, """
        SELECT c.client_id AS id, c.full_name AS "ПІБ", c.phone AS "телефон", c.email,
               c.discount_pct AS "знижка, %%", COUNT(a.car_id) AS "авто"
        FROM clients c LEFT JOIN cars a USING (client_id)
        WHERE c.full_name ILIKE %(q)s OR c.phone LIKE %(q)s
        GROUP BY c.client_id ORDER BY c.full_name""", {"q": f"%{q}%"})
    table(rows)


def client_add(conn):
    name = ask("ПІБ або назва організації")
    phone = ask("Телефон (+380XXXXXXXXX)", pattern=r"\+380\d{9}")
    email = ask("Email", required=False, pattern=r"[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}")
    discount = ask("Знижка, %", default=0, cast=int)
    row = fetch_one(conn, """INSERT INTO clients (full_name, phone, email, discount_pct)
                             VALUES (%s, %s, %s, %s) RETURNING client_id""", (name, phone, email, discount))
    print(f"  + Додано клієнта № {row['client_id']}")


def client_edit(conn):
    cid = ask("Номер клієнта", cast=int)
    c = fetch_one(conn, "SELECT * FROM clients WHERE client_id = %s", (cid,))
    if not c:
        print("  ! Клієнта не знайдено")
        return
    name = ask("ПІБ", default=c["full_name"])
    phone = ask("Телефон", default=c["phone"], pattern=r"\+380\d{9}")
    email = ask("Email", default=c["email"] or "", required=False)
    discount = ask("Знижка, %", default=c["discount_pct"], cast=int)
    conn.execute("""UPDATE clients SET full_name = %s, phone = %s, email = %s, discount_pct = %s
                    WHERE client_id = %s""", (name, phone, email or None, discount, cid))
    print("  * Дані клієнта оновлено")


def client_delete(conn):
    cid = ask("Номер клієнта", cast=int)
    if input("  Видалити клієнта? (так/ні): ").strip().lower() != "так":
        return
    n = conn.execute("DELETE FROM clients WHERE client_id = %s", (cid,)).rowcount
    print("  - Клієнта видалено" if n else "  ! Клієнта не знайдено")


# ------------------------------------------------------------------ автомобілі
def cars_list(conn):
    rows = fetch(conn, """SELECT a.car_id AS id, a.plate AS "номер", a.make || ' ' || a.model AS "авто",
                                 a.year AS "рік", a.mileage_km AS "пробіг", c.full_name AS "власник"
                          FROM cars a JOIN clients c USING (client_id) ORDER BY c.full_name, a.plate""")
    table(rows)


def car_add(conn):
    cid = ask("Номер клієнта-власника", cast=int)
    vin = ask("VIN (17 символів)", pattern=r"[A-HJ-NPR-Z0-9]{17}").upper()
    plate = ask("Держномер (AC1234BK)", pattern=r"[A-ZА-ЯІЇЄ]{2}\d{4}[A-ZА-ЯІЇЄ]{2}").upper()
    make = ask("Марка")
    model = ask("Модель")
    year = ask("Рік випуску", cast=int)
    mileage = ask("Пробіг, км", default=0, cast=int)
    row = fetch_one(conn, """INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
                             VALUES (%s, %s, %s, %s, %s, %s, %s) RETURNING car_id""",
                    (cid, vin, plate, make, model, year, mileage))
    print(f"  + Додано автомобіль № {row['car_id']}")


def car_delete(conn):
    car = ask("Номер автомобіля", cast=int)
    n = conn.execute("DELETE FROM cars WHERE car_id = %s", (car,)).rowcount
    print("  - Автомобіль видалено" if n else "  ! Автомобіль не знайдено")


# ------------------------------------------------------------------ наряди
def orders_list(conn):
    status = input("  Статус (new / in_progress / waiting_parts / done / cancelled, Enter — відкриті): ").strip()
    where = "status = %s" if status else "status IN ('new', 'in_progress', 'waiting_parts')"
    rows = fetch(conn, f"""SELECT order_id AS "№", opened_at::date AS "відкрито", status AS "статус",
                                  client AS "клієнт", plate AS "номер", total_amount AS "сума"
                           FROM v_orders WHERE {where} ORDER BY opened_at DESC""", (status,) if status else ())
    table(rows)


def order_show(conn):
    oid = ask("Номер наряду", cast=int)
    o = fetch_one(conn, "SELECT * FROM v_orders WHERE order_id = %s", (oid,))
    if not o:
        print("  ! Наряд не знайдено")
        return
    print(f"\n  Наряд № {o['order_id']} [{o['status']}]  {o['client']}, {o['car']} {o['plate']}")
    print(f"  Скарга: {o['complaint']}")
    print("\n  Роботи:")
    table(fetch(conn, """SELECT s.name AS "робота", e.full_name AS "виконавець", os.hours AS "год", os.price AS "сума"
                         FROM order_services os JOIN services s USING (service_id)
                         JOIN employees e ON e.employee_id = os.mechanic_id WHERE os.order_id = %s""", (oid,)))
    print("\n  Запчастини:")
    table(fetch(conn, """SELECT p.name AS "запчастина", op.qty AS "к-сть", op.unit_price AS "ціна",
                                op.qty * op.unit_price AS "сума"
                         FROM order_parts op JOIN parts p USING (part_id) WHERE op.order_id = %s""", (oid,)))
    print(f"\n  Разом: {o['total_amount']} грн, знижка {o['discount_pct']} %, сплачено {o['paid']} грн")


def order_create(conn):
    car = ask("Номер автомобіля", cast=int)
    complaint = ask("Скарга клієнта")
    oid = fetch_one(conn, "SELECT create_order(%s, %s, NULL) AS id", (car, complaint))["id"]
    print(f"  + Відкрито наряд № {oid}")


def order_add_service(conn):
    table(fetch(conn, "SELECT service_id AS id, name AS \"робота\", norm_hours AS \"норма, год\", hour_price AS \"ціна год\" FROM services ORDER BY 1"))
    oid = ask("Номер наряду", cast=int)
    sid = ask("Номер роботи", cast=int)
    mech = ask("Номер працівника-виконавця", cast=int)
    hours = ask("Години (Enter — за нормативом)", required=False, cast=float)
    conn.execute("CALL add_service(%s, %s, %s, %s)", (oid, sid, mech, hours))
    print("  + Роботу додано, суму наряду перераховано")


def order_add_part(conn):
    oid = ask("Номер наряду", cast=int)
    pid = ask("Номер запчастини", cast=int)
    qty = ask("Кількість", cast=int)
    conn.execute("CALL add_part(%s, %s, %s)", (oid, pid, qty))
    print("  + Запчастину додано і списано зі складу")


def order_close(conn):
    oid = ask("Номер наряду", cast=int)
    method = ask("Спосіб оплати (cash / card / transfer)", default="card", pattern=r"cash|card|transfer")
    total = fetch_one(conn, "SELECT close_order(%s, %s) AS s", (oid, method))["s"]
    print(f"  * Наряд закрито, отримано оплату {total} грн")


# ------------------------------------------------------------------ склад
def parts_list(conn):
    table(fetch(conn, """SELECT part_id AS id, sku, name AS "назва", brand AS "бренд", unit_price AS "ціна",
                                stock_qty AS "залишок", CASE WHEN stock_qty <= min_qty THEN 'дозамовити' ELSE '' END AS "!"
                         FROM parts ORDER BY name"""))


def parts_receive(conn):
    pid = ask("Номер запчастини", cast=int)
    qty = ask("Кількість", cast=int)
    conn.execute("CALL receive_parts(%s, %s, NULL)", (pid, qty))
    print("  + Надходження оприбутковано")


def report_revenue(conn):
    table(fetch(conn, """SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS "місяць", COUNT(*) AS "оплат",
                                SUM(amount) AS "виручка", ROUND(AVG(amount), 2) AS "середній чек"
                         FROM payments GROUP BY 1 ORDER BY 1"""))


MENU = {
    "1": ("Клієнти: список і пошук", clients_list), "2": ("Клієнти: додати", client_add),
    "3": ("Клієнти: змінити", client_edit), "4": ("Клієнти: видалити", client_delete),
    "5": ("Автомобілі: список", cars_list), "6": ("Автомобілі: додати", car_add), "7": ("Автомобілі: видалити", car_delete),
    "8": ("Наряди: список", orders_list), "9": ("Наряди: переглянути", order_show), "10": ("Наряди: відкрити новий", order_create),
    "11": ("Наряди: додати роботу", order_add_service), "12": ("Наряди: додати запчастину", order_add_part),
    "13": ("Наряди: закрити й оплатити", order_close),
    "14": ("Склад: залишки", parts_list), "15": ("Склад: надходження", parts_receive), "16": ("Звіт: виручка по місяцях", report_revenue),
}


def main():
    conn = connect()
    version = fetch_one(conn, "SELECT current_database() AS db, split_part(version(), ' ', 2) AS v")
    print(f"СТО «АвтоДрайв» — консоль. Підключено до бази {version['db']} (PostgreSQL {version['v']})")
    while True:
        items = [f"{k:>2}. {title}" for k, (title, _) in MENU.items()] + [" 0. Вихід"]
        half = (len(items) + 1) // 2                       # меню у дві колонки
        print()
        for left, right in zip(items[:half], items[half:] + [""]):
            print(f" {left:<36}{right}")
        choice = input("Ваш вибір: ").strip()
        if choice == "0":
            break
        if choice in MENU:
            print(f"\n--- {MENU[choice][0]} ---")
            run(conn, MENU[choice][1])
    conn.close()
    print("До побачення!")


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        print("\nДо побачення!")
```

Підключення та список клієнтів:

![Консоль: список клієнтів](screenshots/t02_console_clients.png)

Додавання клієнта: неправильні телефон і email відхиляються до звернення до бази.

![Консоль: додавання з перевіркою](screenshots/t03_console_add_client.png)

Наряд: відкриття, дві роботи, запчастина. Спроба взяти 5 акумуляторів при залишку 3 зупиняється тригером складу.

![Консоль: наряд](screenshots/t04_console_order.png)

Закриття наряду: знижка клієнта 10 %, автоматична оплата. Далі звіт про виручку по місяцях.

![Консоль: закриття і звіт](screenshots/t05_console_close_report.png)

---

## Рівень 2

### Крок 8. Збережені функції та процедури

| Об'єкт | Призначення |
|---|---|
| `create_order(car, complaint, manager)` → `order_id` | відкриває наряд; перевіряє, що авто існує і не має іншого відкритого наряду |
| `add_service(order, service, mechanic, hours)` | додає роботу; ціна = години × ціна нормо-години; виконавцем не може бути менеджер; переводить наряд у статус `in_progress` |
| `add_part(order, part, qty)` | додає запчастину за поточною ціною, а повторне додавання збільшує кількість |
| `close_order(order, method)` → сума | закриває наряд; не дозволяє закрити наряд без робіт; застосовує знижку клієнта і створює оплату |
| `cancel_order(order)` | скасовує наряд і видаляє запчастини, а тригер повертає їх на склад |
| `receive_parts(part, qty, price)` | оприбутковує надходження на склад |

```sql
-- Збережені процедури і функції для складних операцій (рівень 2)

-- Відкрити наряд на ремонт; повертає номер наряду
CREATE OR REPLACE FUNCTION create_order(p_car_id INTEGER, p_complaint TEXT, p_manager_id INTEGER DEFAULT NULL)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE v_id INTEGER; v_open INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cars WHERE car_id = p_car_id) THEN
        RAISE EXCEPTION 'Автомобіль № % не знайдено', p_car_id USING ERRCODE = 'P0002';
    END IF;
    SELECT COUNT(*) INTO v_open FROM repair_orders
    WHERE car_id = p_car_id AND status IN ('new', 'in_progress', 'waiting_parts');
    IF v_open > 0 THEN
        RAISE EXCEPTION 'На цей автомобіль уже є відкритий наряд' USING HINT = 'Додайте роботи до наявного наряду';
    END IF;
    INSERT INTO repair_orders (car_id, manager_id, complaint, mileage_in)
    SELECT p_car_id, p_manager_id, p_complaint, mileage_km FROM cars WHERE car_id = p_car_id
    RETURNING order_id INTO v_id;
    RETURN v_id;
END $$;

-- Додати роботу: ціна = години × вартість нормо-години; якщо годин не вказано — береться норматив
CREATE OR REPLACE PROCEDURE add_service(p_order INTEGER, p_service INTEGER, p_mechanic INTEGER, p_hours NUMERIC DEFAULT NULL)
LANGUAGE plpgsql AS $$
DECLARE s services; v_pos TEXT;
BEGIN
    SELECT * INTO s FROM services WHERE service_id = p_service;
    IF NOT FOUND THEN RAISE EXCEPTION 'Роботу № % не знайдено', p_service; END IF;
    SELECT position INTO v_pos FROM employees WHERE employee_id = p_mechanic AND is_active;
    IF v_pos IS NULL OR v_pos = 'manager' THEN
        RAISE EXCEPTION 'Працівник № % не може виконувати роботи', p_mechanic;
    END IF;
    INSERT INTO order_services (order_id, service_id, mechanic_id, hours, price)
    VALUES (p_order, p_service, p_mechanic, COALESCE(p_hours, s.norm_hours),
            ROUND(COALESCE(p_hours, s.norm_hours) * s.hour_price, 2))
    ON CONFLICT (order_id, service_id) DO UPDATE
        SET hours = EXCLUDED.hours, price = EXCLUDED.price, mechanic_id = EXCLUDED.mechanic_id;
    UPDATE repair_orders SET status = 'in_progress' WHERE order_id = p_order AND status = 'new';
END $$;

-- Додати запчастину зі складу (наявність перевіряє тригер trg_part_stock)
CREATE OR REPLACE PROCEDURE add_part(p_order INTEGER, p_part INTEGER, p_qty INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO order_parts (order_id, part_id, qty, unit_price)
    SELECT p_order, part_id, p_qty, unit_price FROM parts WHERE part_id = p_part
    ON CONFLICT (order_id, part_id) DO UPDATE SET qty = order_parts.qty + EXCLUDED.qty;
    IF NOT FOUND THEN RAISE EXCEPTION 'Запчастину № % не знайдено', p_part; END IF;
END $$;

-- Закрити наряд і прийняти оплату з урахуванням знижки клієнта; повертає суму до сплати
CREATE OR REPLACE FUNCTION close_order(p_order INTEGER, p_method VARCHAR DEFAULT 'card')
RETURNS NUMERIC LANGUAGE plpgsql AS $$
DECLARE o repair_orders; v_discount SMALLINT; v_sum NUMERIC;
BEGIN
    SELECT * INTO o FROM repair_orders WHERE order_id = p_order FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Наряд № % не знайдено', p_order; END IF;
    IF o.status IN ('done', 'cancelled') THEN
        RAISE EXCEPTION 'Наряд № % уже закрито (%)', p_order, o.status;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM order_services WHERE order_id = p_order) THEN
        RAISE EXCEPTION 'У наряді немає жодної виконаної роботи';
    END IF;
    SELECT c.discount_pct INTO v_discount
    FROM cars a JOIN clients c USING (client_id) WHERE a.car_id = o.car_id;
    v_sum := ROUND(o.total_amount * (100 - v_discount) / 100, 2);

    UPDATE repair_orders SET status = 'done', closed_at = now() WHERE order_id = p_order;
    INSERT INTO payments (order_id, amount, method) VALUES (p_order, v_sum, p_method);
    UPDATE cars SET mileage_km = GREATEST(mileage_km, COALESCE(o.mileage_in, 0)) WHERE car_id = o.car_id;
    RETURN v_sum;
END $$;

-- Скасувати наряд: запчастини повертаються на склад (через тригер при видаленні рядків)
CREATE OR REPLACE PROCEDURE cancel_order(p_order INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM repair_orders WHERE order_id = p_order AND status NOT IN ('done', 'cancelled')) THEN
        RAISE EXCEPTION 'Наряд № % не можна скасувати', p_order;
    END IF;
    DELETE FROM order_parts WHERE order_id = p_order;
    DELETE FROM order_services WHERE order_id = p_order;
    UPDATE repair_orders SET status = 'cancelled', closed_at = now() WHERE order_id = p_order;
END $$;

-- Надходження запчастин на склад
CREATE OR REPLACE PROCEDURE receive_parts(p_part INTEGER, p_qty INTEGER, p_price NUMERIC DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_qty <= 0 THEN RAISE EXCEPTION 'Кількість має бути додатною'; END IF;
    UPDATE parts SET stock_qty = stock_qty + p_qty, unit_price = COALESCE(p_price, unit_price)
    WHERE part_id = p_part;
    IF NOT FOUND THEN RAISE EXCEPTION 'Запчастину № % не знайдено', p_part; END IF;
END $$;
```

### Крок 9. Тригери

| Тригер | Подія | Дія |
|---|---|---|
| `trg_order_total` | зміни в `order_services` / `order_parts` | перераховує `repair_orders.total_amount` |
| `trg_part_stock` | зміни в `order_parts` | списує або повертає запчастини на склад, а при нестачі скасовує операцію |
| `trg_closed_order_guard` | спроба змінити роботи чи запчастини | забороняє будь-які зміни в закритому або скасованому наряді |
| `trg_audit` | INSERT, UPDATE, DELETE у 10 таблицях | пише в `audit_log`, хто, коли і що змінив (для UPDATE лише змінені поля: `[старе, нове]`) |

Ім'я користувача тригер аудиту бере з параметра сеансу `app.user`. Вебзастосунок задає цей параметр перед кожним запитом, консоль — під час підключення.

```sql
-- Тригери для автоматизації (рівень 2) і журнал змін (рівень 3)

-- 1) Сума наряду перераховується при будь-якій зміні робіт або запчастин
CREATE OR REPLACE FUNCTION trg_order_total() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_order INTEGER := COALESCE(NEW.order_id, OLD.order_id);
BEGIN
    UPDATE repair_orders SET total_amount =
          COALESCE((SELECT SUM(price) FROM order_services WHERE order_id = v_order), 0)
        + COALESCE((SELECT SUM(qty * unit_price) FROM order_parts WHERE order_id = v_order), 0)
    WHERE order_id = v_order;
    RETURN NULL;
END $$;
CREATE TRIGGER order_total_services AFTER INSERT OR UPDATE OR DELETE ON order_services
    FOR EACH ROW EXECUTE FUNCTION trg_order_total();
CREATE TRIGGER order_total_parts AFTER INSERT OR UPDATE OR DELETE ON order_parts
    FOR EACH ROW EXECUTE FUNCTION trg_order_total();

-- 2) Склад: використання запчастини списує її, видалення з наряду повертає; нестача — помилка
CREATE OR REPLACE FUNCTION trg_part_stock() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_delta INTEGER; v_left INTEGER;
BEGIN
    v_delta := COALESCE(NEW.qty, 0) - COALESCE(OLD.qty, 0);
    UPDATE parts SET stock_qty = stock_qty - v_delta
    WHERE part_id = COALESCE(NEW.part_id, OLD.part_id) AND stock_qty - v_delta >= 0
    RETURNING stock_qty INTO v_left;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Недостатньо запчастини № % на складі', COALESCE(NEW.part_id, OLD.part_id)
            USING HINT = 'Оформіть надходження (receive_parts) або змініть статус на waiting_parts';
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER part_stock AFTER INSERT OR UPDATE OF qty OR DELETE ON order_parts
    FOR EACH ROW EXECUTE FUNCTION trg_part_stock();

-- 3) Закритий наряд змінювати не можна (роботи, запчастини)
CREATE OR REPLACE FUNCTION trg_closed_order_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM repair_orders
               WHERE order_id = COALESCE(NEW.order_id, OLD.order_id) AND status IN ('done', 'cancelled')
                 AND current_setting('app.allow_closed', true) IS DISTINCT FROM 'on') THEN
        RAISE EXCEPTION 'Наряд № % закрито, змінювати його не можна', COALESCE(NEW.order_id, OLD.order_id);
    END IF;
    RETURN COALESCE(NEW, OLD);
END $$;
CREATE TRIGGER closed_guard_services BEFORE INSERT OR UPDATE OR DELETE ON order_services
    FOR EACH ROW EXECUTE FUNCTION trg_closed_order_guard();
CREATE TRIGGER closed_guard_parts BEFORE INSERT OR UPDATE OR DELETE ON order_parts
    FOR EACH ROW EXECUTE FUNCTION trg_closed_order_guard();

-- 4) Журнал усіх змін даних. Ім'я користувача вебзастосунку передається змінною сеансу app.user
CREATE OR REPLACE FUNCTION trg_audit() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_old JSONB := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END;
        v_new JSONB := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END;
        v_id  TEXT;
BEGIN
    v_id := COALESCE(v_new, v_old) ->> (SELECT a.attname FROM pg_index i
                                       JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[0]
                                       WHERE i.indrelid = TG_RELID AND i.indisprimary);
    INSERT INTO audit_log (username, action, table_name, record_id, details)
    VALUES (COALESCE(NULLIF(current_setting('app.user', true), ''), current_user), TG_OP, TG_TABLE_NAME, v_id,
            CASE TG_OP WHEN 'UPDATE' THEN
                     (SELECT jsonb_object_agg(k, jsonb_build_array(v_old -> k, v_new -> k))
                      FROM jsonb_object_keys(v_new) k WHERE v_new -> k IS DISTINCT FROM v_old -> k)
                 WHEN 'INSERT' THEN v_new ELSE v_old END);
    RETURN NULL;
END $$;

DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['clients', 'cars', 'employees', 'services', 'parts', 'repair_orders',
                             'order_services', 'order_parts', 'payments', 'users'] LOOP
        EXECUTE format('CREATE TRIGGER audit_%1$s AFTER INSERT OR UPDATE OR DELETE ON %1$I
                        FOR EACH ROW EXECUTE FUNCTION trg_audit()', t);
    END LOOP;
END $$;
```

### Крок 10. Представлення

| Представлення | Що містить |
|---|---|
| `v_orders` | повна картка наряду: клієнт, авто, менеджер, суми робіт і запчастин, сплачено |
| `v_mechanic_load` | навантаження майстрів: наряди, години, сума робіт |
| `v_low_stock` | запчастини із залишком на рівні мінімуму або нижче, разом з кількістю до замовлення |

```sql
-- Представлення для спрощення доступу до даних (рівень 2)

-- Повна картка наряду: клієнт, авто, менеджер, суми робіт/запчастин, оплачено
CREATE OR REPLACE VIEW v_orders AS
SELECT o.order_id,
       o.opened_at,
       o.closed_at,
       o.status,
       c.client_id,
       c.full_name                                   AS client,
       c.phone                                       AS client_phone,
       a.car_id,
       a.plate,
       a.make || ' ' || a.model                      AS car,
       m.full_name                                   AS manager,
       o.complaint,
       COALESCE((SELECT SUM(price) FROM order_services s WHERE s.order_id = o.order_id), 0)          AS works_sum,
       COALESCE((SELECT SUM(qty * unit_price) FROM order_parts p WHERE p.order_id = o.order_id), 0) AS parts_sum,
       o.total_amount,
       c.discount_pct,
       COALESCE((SELECT SUM(amount) FROM payments pm WHERE pm.order_id = o.order_id), 0)           AS paid
FROM repair_orders o
JOIN cars a           ON a.car_id = o.car_id
JOIN clients c        ON c.client_id = a.client_id
LEFT JOIN employees m ON m.employee_id = o.manager_id;

-- Завантаженість і виробіток працівників за весь час
CREATE OR REPLACE VIEW v_mechanic_load AS
SELECT e.employee_id,
       e.full_name,
       e.position,
       COUNT(DISTINCT s.order_id)                 AS orders,
       COALESCE(SUM(s.hours), 0)                  AS hours,
       COALESCE(SUM(s.price), 0)                  AS works_sum,
       ROUND(COALESCE(SUM(s.hours), 0) * e.hourly_rate, 2) AS salary_part
FROM employees e
LEFT JOIN order_services s ON s.mechanic_id = e.employee_id
WHERE e.position <> 'manager'
GROUP BY e.employee_id;

-- Запчастини, які треба дозамовити
CREATE OR REPLACE VIEW v_low_stock AS
SELECT part_id, sku, name, brand, stock_qty, min_qty, min_qty * 2 - stock_qty AS to_order
FROM parts
WHERE stock_qty <= min_qty;
```

### Крок 11. Аналітичні запити

| № | Аналітика | Техніки SQL |
|---|---|---|
| 1 | виручка по місяцях з наростаючим підсумком і середнім чеком | віконна функція `SUM(SUM(amount)) OVER (ORDER BY …)` |
| 2 | популярність і дохідність категорій робіт | частка від загальної суми через `SUM() OVER ()` |
| 3 | ранг майстрів за виробітком | `RANK()` |
| 4 | середній чек і частка запчастин у вартості ремонту за марками авто | агрегати по представленню `v_orders`, `NULLIF` від ділення на нуль |

```sql
-- Аналітичні запити (рівень 2). Запуск:
--   docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/analytics.sql

\echo '=== Рівень 2. Аналітика 1: виручка по місяцях з наростаючим підсумком ==='
SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month,
       COUNT(*)                                          AS payments,
       SUM(amount)                                       AS revenue,
       ROUND(AVG(amount), 2)                             AS avg_check,
       SUM(SUM(amount)) OVER (ORDER BY date_trunc('month', paid_at)) AS running_total
FROM payments
GROUP BY date_trunc('month', paid_at)
ORDER BY 1;

\echo '=== Аналітика 2: популярність і дохідність категорій робіт ==='
SELECT s.category,
       COUNT(*)                            AS times_done,
       SUM(os.hours)                       AS hours,
       SUM(os.price)                       AS revenue,
       ROUND(100.0 * SUM(os.price) / SUM(SUM(os.price)) OVER (), 1) AS share_pct
FROM order_services os
JOIN services s USING (service_id)
GROUP BY s.category
ORDER BY revenue DESC;

\echo '=== Аналітика 3: внесок кожного майстра (з представлення v_mechanic_load) і ранг ==='
SELECT full_name, position, orders, hours, works_sum,
       RANK() OVER (ORDER BY works_sum DESC) AS place
FROM v_mechanic_load
ORDER BY place;

\echo '=== Аналітика 4: середній чек і частка запчастин у вартості ремонту за маркою авто ==='
SELECT split_part(car, ' ', 1) AS make,
       COUNT(*)                AS orders,
       ROUND(AVG(total_amount), 2) AS avg_total,
       ROUND(100.0 * SUM(parts_sum) / NULLIF(SUM(total_amount), 0), 1) AS parts_pct
FROM v_orders
WHERE status = 'done'
GROUP BY 1
ORDER BY avg_total DESC;
```

![Аналітичні запити](screenshots/t07_analytics.png)

### Крок 12. Вебзастосунок

Вебзастосунок (`web/`) написано на FastAPI з шаблонами Jinja2.

| Модуль | Призначення |
|---|---|
| `db.py` | пул з'єднань psycopg; кожен запит виконується від імені користувача (`SET app.user`) |
| `views.py` | HTML-сторінки |
| `api.py` | REST API |
| `reports.py` | Excel і PDF |
| `validation.py` | серверна перевірка форм |
| `auth.py` | паролі, сесії, ролі |

Як влаштовані сторінки:

- **Довідники.** Клієнти, автомобілі, склад і каталог робіт мають спільний обробник списку, форми й видалення. Він налаштовується описом сутності в словнику `ENTITIES`.
- **Наряди.** Мають окремі сторінки: список з фільтрами, створення, картка наряду з роботами, запчастинами, оплатою та історією змін.

```python
"""Пул з'єднань з PostgreSQL. Кожен запит веб-застосунку передає ім'я користувача в змінну сеансу
app.user — його записує в журнал тригер trg_audit."""
import os
from contextlib import contextmanager

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

pool = ConnectionPool(os.environ.get("DATABASE_URL", "postgresql://postgres:postgres@localhost:5434/sto"),
                      min_size=1, max_size=10, kwargs={"row_factory": dict_row, "autocommit": True}, open=False)


@contextmanager
def connection(username: str = "web"):
    with pool.connection() as conn:
        conn.execute("SELECT set_config('app.user', %s, false)", (username,))
        yield conn


def fetch(sql, params=(), user="web"):
    with connection(user) as conn:
        return conn.execute(sql, params).fetchall()


def fetch_one(sql, params=(), user="web"):
    with connection(user) as conn:
        return conn.execute(sql, params).fetchone()


def execute(sql, params=(), user="web"):
    with connection(user) as conn:
        cur = conn.execute(sql, params)
        return cur.fetchone() if cur.description else cur.rowcount


def log_event(user: str, action: str, details: dict | None = None):
    """Події, яких не видно тригерам (вхід, вихід, експорт звітів)."""
    from psycopg.types.json import Jsonb
    execute("INSERT INTO audit_log (username, action, table_name, details) VALUES (%s, %s, 'app', %s)",
            (user, action, Jsonb(details or {})), user)
```

Головна сторінка: показники та графіки.

![Головна](screenshots/w05_dashboard.png)

Список клієнтів, відсортований за знижкою (сортування кліком по заголовку стовпця):

![Клієнти](screenshots/w06_clients_sorted.png)

Пошук автомобілів:

![Пошук авто](screenshots/w07_cars_search.png)

Створення наряду через форму. На картці наряду видно додані роботи й запчастини. Спроба взяти 50 акумуляторів зупинена тригером складу, і застосунок показує повідомлення бази.

![Наряд у роботі](screenshots/w12_order_in_progress.png)

Склад після списання: позиції із залишком на мінімумі підсвічено. Кнопка «+ на склад» викликає процедуру `receive_parts`.

![Склад](screenshots/w13_parts_low_stock.png)

Закриття наряду: знижка 10 %, оплата створена автоматично. Історія наряду зібрана з журналу аудиту.

![Наряд закрито](screenshots/w14_order_closed.png)

Серверна валідація повторює ті самі правила, що й клієнтська. Тут форму відправлено в обхід JavaScript-перевірки, тож помилки знайшов сервер:

```python
"""Серверна валідація даних форм. Ті самі правила дублюються в static/app.js (клієнтська валідація)
і в обмеженнях CHECK бази даних — три рівні захисту."""
import re
from datetime import date

PHONE = re.compile(r"^\+380\d{9}$")
EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$")
VIN = re.compile(r"^[A-HJ-NPR-Z0-9]{17}$")
PLATE = re.compile(r"^[A-ZА-ЯІЇЄ]{2}\d{4}[A-ZА-ЯІЇЄ]{2}$")
USERNAME = re.compile(r"^[a-z0-9_]{3,30}$")


def as_int(value, name, errors, lo=None, hi=None, required=True):
    if value in (None, ""):
        if required:
            errors[name] = "Обов'язкове поле"
        return None
    try:
        n = int(value)
    except ValueError:
        errors[name] = "Має бути ціле число"
        return None
    if (lo is not None and n < lo) or (hi is not None and n > hi):
        errors[name] = f"Допустимо від {lo} до {hi}"
    return n


def as_money(value, name, errors):
    try:
        n = round(float(str(value).replace(",", ".")), 2)
        if n <= 0:
            raise ValueError
        return n
    except ValueError:
        errors[name] = "Має бути додатне число"
        return None


def client(form):
    e, d = {}, {}
    d["full_name"] = form.get("full_name", "").strip()
    if len(d["full_name"]) < 5:
        e["full_name"] = "Щонайменше 5 символів"
    d["phone"] = form.get("phone", "").strip()
    if not PHONE.match(d["phone"]):
        e["phone"] = "Формат +380XXXXXXXXX"
    d["email"] = form.get("email", "").strip() or None
    if d["email"] and not EMAIL.match(d["email"]):
        e["email"] = "Неправильний email"
    d["discount_pct"] = as_int(form.get("discount_pct", "0"), "discount_pct", e, 0, 20)
    return d, e


def car(form):
    e, d = {}, {}
    d["client_id"] = as_int(form.get("client_id"), "client_id", e)
    d["vin"] = form.get("vin", "").strip().upper()
    if not VIN.match(d["vin"]):
        e["vin"] = "17 символів: латинські літери (без I, O, Q) і цифри"
    d["plate"] = form.get("plate", "").strip().upper().replace(" ", "")
    if not PLATE.match(d["plate"]):
        e["plate"] = "Формат АА1234АА"
    d["make"] = form.get("make", "").strip()
    d["model"] = form.get("model", "").strip()
    for f in ("make", "model"):
        if not d[f]:
            e[f] = "Обов'язкове поле"
    d["year"] = as_int(form.get("year"), "year", e, 1980, date.today().year + 1)
    d["mileage_km"] = as_int(form.get("mileage_km", "0"), "mileage_km", e, 0, 2_000_000)
    return d, e


def part(form):
    e, d = {}, {}
    d["sku"] = form.get("sku", "").strip().upper()
    if not re.match(r"^[A-Z0-9-]{3,20}$", d["sku"]):
        e["sku"] = "3–20 символів: латиниця, цифри, дефіс"
    d["name"] = form.get("name", "").strip()
    d["brand"] = form.get("brand", "").strip()
    for f in ("name", "brand"):
        if not d[f]:
            e[f] = "Обов'язкове поле"
    d["unit_price"] = as_money(form.get("unit_price"), "unit_price", e)
    d["stock_qty"] = as_int(form.get("stock_qty", "0"), "stock_qty", e, 0, 100000)
    d["min_qty"] = as_int(form.get("min_qty", "2"), "min_qty", e, 0, 1000)
    return d, e


def service(form):
    e, d = {}, {}
    d["name"] = form.get("name", "").strip()
    d["category"] = form.get("category", "").strip()
    for f in ("name", "category"):
        if not d[f]:
            e[f] = "Обов'язкове поле"
    try:
        d["norm_hours"] = round(float(form.get("norm_hours", "").replace(",", ".")), 2)
        if not 0 < d["norm_hours"] <= 40:
            raise ValueError
    except ValueError:
        e["norm_hours"] = "Від 0.1 до 40 годин"
    d["hour_price"] = as_money(form.get("hour_price"), "hour_price", e)
    return d, e
```

![Серверна валідація](screenshots/w09_car_form_server_errors.png)

Після виправлення автомобіль збережено:

![Авто збережено](screenshots/w10_car_saved.png)

---

## Рівень 3

### Крок 13. Аутентифікація та ролі

Паролі зберігаються лише як хеш PBKDF2-SHA256 (120 000 ітерацій) з випадковою сіллю. Порівняння хешів виконує `hmac.compare_digest`. Сесія зберігається в підписаному cookie (`SessionMiddleware`, термін дії 8 годин).

Права ролей:

| Роль | Доступ |
|---|---|
| адміністратор | усе, включно з користувачами, журналом і резервними копіями |
| менеджер | клієнти, авто, наряди, склад, звіти |
| майстер | перегляд нарядів і зміна статусу (`у роботі` / `чекає запчастин`) |

Як ролі реалізовано в коді:

- Перевірку роблять залежності FastAPI `require(...)` для сторінок і `api_require(...)` для API.
- Новий користувач після реєстрації отримує найменші права, тобто роль майстра. Роль змінює адміністратор.

```python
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
```

| | |
|---|---|
| ![Вхід](screenshots/w01_login.png) | ![Невірний пароль](screenshots/w02_login_error.png) |
| ![Реєстрація: помилки](screenshots/w03_register_js_validation.png) | ![Реєстрація успішна](screenshots/w04_register_ok.png) |

Керування ролями (адміністратор):

![Користувачі](screenshots/w16_users.png)

Менеджер намагається відкрити сторінку адміністратора:

![403](screenshots/w21_manager_forbidden.png)

Майстер бачить скорочене меню, а в наряді немає кнопок редагування:

![Майстер](screenshots/w22_mechanic_order_view.png)

### Крок 14. Логування операцій

Журнал `audit_log` заповнюють два джерела:

| Джерело | Що записує |
|---|---|
| тригер `trg_audit` | усі зміни даних |
| вебзастосунок (`log_event`) | вхід, невдалий вхід, вихід, реєстрацію, експорт звітів, запити на резервне копіювання |

Сторінка «Журнал дій» має фільтри за користувачем, таблицею і типом дії.

![Журнал](screenshots/w17_audit.png)

![Журнал: зміни нарядів](screenshots/w18_audit_filtered.png)

### Крок 15. Звіти у PDF та Excel

На сторінці «Звіти» вибирається період і показується зведення.

**Excel** (`openpyxl`) містить три аркуші:
- «Наряди» з підсумковими формулами `SUM`;
- «Виручка по місяцях» зі стовпчиковою діаграмою;
- «Майстри».

**PDF** (`fpdf2`) формується у двох варіантах: звіт за період і друкована форма наряду з місцем для підписів. Шрифт DejaVu вбудовується в PDF, тому кирилиця відображається на будь-якому комп'ютері.

```python
"""Генерація звітів: Excel (openpyxl) і PDF (fpdf2 зі шрифтом DejaVu, що підтримує кирилицю)."""
from io import BytesIO

from fpdf import FPDF
from openpyxl import Workbook
from openpyxl.chart import BarChart, Reference
from openpyxl.styles import Alignment, Font, PatternFill

from .db import fetch, fetch_one

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_B = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
STATUS = {"new": "новий", "in_progress": "у роботі", "waiting_parts": "чекає запчастин", "done": "виконано", "cancelled": "скасовано"}


def period_summary(date_from, date_to):
    p = {"df": date_from, "dt": date_to}
    return {
        "totals": fetch_one("""SELECT COUNT(*) AS orders, COUNT(*) FILTER (WHERE status = 'done') AS done,
                                      COALESCE(SUM(total_amount) FILTER (WHERE status = 'done'), 0) AS turnover,
                                      COALESCE(SUM(paid), 0) AS paid, COALESCE(ROUND(AVG(total_amount) FILTER (WHERE status = 'done'), 2), 0) AS avg_check
                               FROM v_orders WHERE opened_at >= %(df)s::date AND opened_at < %(dt)s::date + 1""", p),
        "months": fetch("""SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month, COUNT(*) AS payments,
                                  SUM(amount) AS revenue
                           FROM payments WHERE paid_at >= %(df)s::date AND paid_at < %(dt)s::date + 1
                           GROUP BY 1 ORDER BY 1""", p),
        "mechanics": fetch("""SELECT e.full_name, COUNT(DISTINCT os.order_id) AS orders, SUM(os.hours) AS hours, SUM(os.price) AS works
                              FROM order_services os JOIN employees e ON e.employee_id = os.mechanic_id
                              JOIN repair_orders o USING (order_id)
                              WHERE o.opened_at >= %(df)s::date AND o.opened_at < %(dt)s::date + 1
                              GROUP BY e.full_name ORDER BY works DESC""", p),
        "orders": fetch("""SELECT order_id, opened_at, closed_at, status, client, plate, car, works_sum, parts_sum,
                                  total_amount, paid
                           FROM v_orders WHERE opened_at >= %(df)s::date AND opened_at < %(dt)s::date + 1
                           ORDER BY opened_at""", p),
    }


def excel(date_from, date_to) -> bytes:
    s = period_summary(date_from, date_to)
    wb = Workbook()
    head_font, head_fill = Font(bold=True, color="FFFFFF"), PatternFill("solid", fgColor="1F4E79")

    def sheet(ws, title, headers, rows, widths):
        ws.title = title
        ws.append(headers)
        for cell in ws[1]:
            cell.font, cell.fill, cell.alignment = head_font, head_fill, Alignment(horizontal="center")
        for r in rows:
            ws.append(r)
        for i, w in enumerate(widths, 1):
            ws.column_dimensions[chr(64 + i)].width = w
        ws.freeze_panes = "A2"
        # друк: альбомна орієнтація, усі стовпці на ширину сторінки
        ws.page_setup.orientation = "landscape"
        ws.sheet_properties.pageSetUpPr.fitToPage = True
        ws.page_setup.fitToWidth, ws.page_setup.fitToHeight = 1, 0

    sheet(wb.active, "Наряди", ["№", "Відкрито", "Закрито", "Статус", "Клієнт", "Номер", "Авто", "Роботи", "Запчастини", "Разом", "Сплачено"],
          [[o["order_id"], o["opened_at"].strftime("%d.%m.%Y"), o["closed_at"].strftime("%d.%m.%Y") if o["closed_at"] else "",
            STATUS[o["status"]], o["client"], o["plate"], o["car"], float(o["works_sum"]), float(o["parts_sum"]),
            float(o["total_amount"]), float(o["paid"])] for o in s["orders"]],
          [6, 12, 12, 16, 26, 11, 22, 11, 12, 11, 11])
    ws = wb.active
    ws.append([])
    ws.append(["", "", "", "", "Разом", "", "", f"=SUM(H2:H{len(s['orders']) + 1})", f"=SUM(I2:I{len(s['orders']) + 1})",
               f"=SUM(J2:J{len(s['orders']) + 1})", f"=SUM(K2:K{len(s['orders']) + 1})"])
    ws[ws.max_row][4].font = Font(bold=True)

    ws2 = wb.create_sheet()
    sheet(ws2, "Виручка по місяцях", ["Місяць", "Оплат", "Виручка, грн"],
          [[m["month"], m["payments"], float(m["revenue"])] for m in s["months"]], [12, 10, 16])
    if s["months"]:
        chart = BarChart()
        chart.title, chart.y_axis.title = "Виручка по місяцях", "грн"
        chart.add_data(Reference(ws2, min_col=3, min_row=1, max_row=len(s["months"]) + 1), titles_from_data=True)
        chart.set_categories(Reference(ws2, min_col=1, min_row=2, max_row=len(s["months"]) + 1))
        ws2.add_chart(chart, "E2")

    ws3 = wb.create_sheet()
    sheet(ws3, "Майстри", ["Працівник", "Нарядів", "Годин", "Робіт на суму, грн"],
          [[m["full_name"], m["orders"], float(m["hours"]), float(m["works"])] for m in s["mechanics"]], [24, 10, 10, 20])

    buf = BytesIO()
    wb.save(buf)
    return buf.getvalue()


class PDF(FPDF):
    def __init__(self, title):
        super().__init__()
        self.add_font("DejaVu", "", FONT)
        self.add_font("DejaVu", "B", FONT_B)
        self.doc_title = title
        self.set_auto_page_break(True, 15)
        self.add_page()

    def header(self):
        self.set_font("DejaVu", "B", 9)
        self.set_text_color(90)
        self.cell(0, 6, "СТО «АвтоДрайв» · м. Луцьк, вул. Рівненська, 76 · +380332000000", new_x="LMARGIN", new_y="NEXT")
        self.set_text_color(0)
        self.ln(2)

    def footer(self):
        self.set_y(-12)
        self.set_font("DejaVu", "", 8)
        self.cell(0, 6, f"Сторінка {self.page_no()}", align="C")

    def h1(self, text):
        self.set_font("DejaVu", "B", 15)
        self.multi_cell(0, 8, text, new_x="LMARGIN", new_y="NEXT")
        self.ln(2)

    def grid(self, headers, rows, widths, aligns=None):
        self.set_font("DejaVu", "B", 9)
        self.set_fill_color(31, 78, 121)
        self.set_text_color(255)
        for h, w in zip(headers, widths):
            self.cell(w, 7, h, border=1, fill=True, align="C")
        self.ln()
        self.set_text_color(0)
        self.set_font("DejaVu", "", 9)
        for i, row in enumerate(rows):
            self.set_fill_color(235, 241, 248) if i % 2 else self.set_fill_color(255, 255, 255)
            for j, (v, w) in enumerate(zip(row, widths)):
                self.cell(w, 6.5, str(v), border=1, fill=True, align=(aligns or "L" * len(widths))[j])
            self.ln()


def period_pdf(date_from, date_to) -> bytes:
    s = period_summary(date_from, date_to)
    t = s["totals"]
    pdf = PDF("Звіт")
    pdf.h1(f"Звіт про роботу СТО за період {date_from} — {date_to}")
    pdf.set_font("DejaVu", "", 11)
    for label, value in [("Нарядів відкрито", t["orders"]), ("Виконано", t["done"]),
                         ("Сума виконаних нарядів", f"{t['turnover']} грн"), ("Отримано оплат", f"{t['paid']} грн"),
                         ("Середній чек", f"{t['avg_check']} грн")]:
        pdf.cell(70, 7, label + ":")
        pdf.cell(0, 7, str(value), new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)
    pdf.set_font("DejaVu", "B", 12)
    pdf.cell(0, 8, "Виручка по місяцях", new_x="LMARGIN", new_y="NEXT")
    pdf.grid(["Місяць", "Оплат", "Виручка, грн"], [[m["month"], m["payments"], m["revenue"]] for m in s["months"]],
             [40, 30, 45], "LRR")
    pdf.ln(4)
    pdf.set_font("DejaVu", "B", 12)
    pdf.cell(0, 8, "Виробіток працівників", new_x="LMARGIN", new_y="NEXT")
    pdf.grid(["Працівник", "Нарядів", "Годин", "Роботи, грн"],
             [[m["full_name"], m["orders"], m["hours"], m["works"]] for m in s["mechanics"]], [60, 25, 25, 40], "LRRR")
    pdf.ln(4)
    pdf.set_font("DejaVu", "B", 12)
    pdf.cell(0, 8, "Наряди за період", new_x="LMARGIN", new_y="NEXT")
    pdf.grid(["№", "Дата", "Клієнт", "Номер", "Статус", "Сума, грн"],
             [[o["order_id"], o["opened_at"].strftime("%d.%m.%Y"), o["client"][:24], o["plate"], STATUS[o["status"]],
               o["total_amount"]] for o in s["orders"]], [10, 22, 55, 25, 35, 30], "RLLLLR")
    return bytes(pdf.output())


def order_pdf(order_id) -> bytes:
    o = fetch_one("SELECT * FROM v_orders WHERE order_id = %s", (order_id,))
    works = fetch("""SELECT s.name, e.full_name AS mech, os.hours, os.price FROM order_services os
                     JOIN services s USING (service_id) JOIN employees e ON e.employee_id = os.mechanic_id
                     WHERE order_id = %s""", (order_id,))
    parts = fetch("""SELECT p.sku, p.name, op.qty, op.unit_price, op.qty * op.unit_price AS sum FROM order_parts op
                     JOIN parts p USING (part_id) WHERE order_id = %s""", (order_id,))
    pdf = PDF("Наряд")
    pdf.h1(f"Наряд-замовлення № {o['order_id']}")
    pdf.set_font("DejaVu", "", 10)
    for label, value in [("Дата відкриття", o["opened_at"].strftime("%d.%m.%Y %H:%M")), ("Статус", STATUS[o["status"]]),
                         ("Клієнт", f"{o['client']}, {o['client_phone']}"), ("Автомобіль", f"{o['car']}, {o['plate']}"),
                         ("Менеджер", o["manager"] or "—"), ("Скарга", o["complaint"])]:
        pdf.cell(40, 6.5, label + ":")
        pdf.multi_cell(0, 6.5, str(value), new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)
    pdf.grid(["Виконані роботи", "Виконавець", "Год", "Сума, грн"],
             [[w["name"], w["mech"], w["hours"], w["price"]] for w in works], [80, 50, 20, 30], "LLRR")
    pdf.ln(3)
    pdf.grid(["Артикул", "Запчастина", "К-сть", "Ціна", "Сума, грн"],
             [[p["sku"], p["name"][:38], p["qty"], p["unit_price"], p["sum"]] for p in parts], [28, 82, 15, 25, 30], "LLRRR")
    pdf.ln(4)
    pdf.set_font("DejaVu", "B", 11)
    to_pay = round(float(o["total_amount"]) * (100 - o["discount_pct"]) / 100, 2)
    pdf.multi_cell(0, 7, f"Разом: {o['total_amount']} грн; знижка {o['discount_pct']} %; до сплати: {to_pay:.2f} грн; "
                         f"сплачено: {o['paid']} грн", new_x="LMARGIN", new_y="NEXT")
    pdf.ln(12)
    pdf.set_font("DejaVu", "", 10)
    pdf.cell(90, 6, "Менеджер ____________________")
    pdf.cell(0, 6, "Клієнт ____________________")
    return bytes(pdf.output())
```

![Звіти](screenshots/w15_reports.png)

![Excel-звіт: аркуш «Наряди»](screenshots/r01_excel.png)

![Excel-звіт: аркуш «Виручка по місяцях» з діаграмою](screenshots/r01b_excel_chart.png)

![PDF-звіт](screenshots/r02_pdf.png)

![PDF наряду](screenshots/r03_order_pdf.png)

### Крок 16. Пошук, фільтрація, сортування

Можливості списку нарядів:

- пошук за клієнтом, номером авто, маркою або текстом скарги;
- фільтри за статусом (або «лише відкриті»), виконавцем і періодом;
- сортування за номером, датою, клієнтом, статусом або сумою;
- підсумок за знайденими нарядами.

Довідники мають пошук, сортування за будь-яким стовпцем і посторінковий перегляд по 15 записів.

Безпека запитів:

- Усі значення передаються як параметри psycopg (`%(q)s`), тому SQL-ін'єкція неможлива.
- Назву стовпця для `ORDER BY` неможливо передати параметром, тому вона перевіряється за білим списком.

![Фільтр нарядів](screenshots/w11_orders_filtered.png)

### Крок 17. Графічна візуалізація

На головній сторінці Chart.js будує 4 графіки:

- виручка по місяцях;
- наряди за статусом;
- дохід за категоріями робіт;
- години майстрів.

Дані для графіків сервер формує SQL-запитами й передає на сторінку у форматі JSON. Бібліотека лежить у `static/`, тому графіки працюють без доступу до інтернету.

### Крок 18. REST API

API має префікс `/api/v1`, автентифікація — через заголовок `X-API-Key`. Ключ кожного користувача показано на сторінці «Профіль», і там його можна перевипустити. Права в API ті самі, що й у вебінтерфейсі. Вхідні дані перевіряють моделі Pydantic, а помилки бази повертаються як `400` або `409` з текстом повідомлення. Документацію FastAPI генерує автоматично (Swagger UI, `/docs`).

| Метод | Шлях | Опис |
|---|---|---|
| GET | `/api/v1/me` | поточний користувач |
| GET | `/api/v1/clients?q=` | клієнти з пошуком |
| GET | `/api/v1/clients/{id}` | клієнт з автомобілями |
| POST | `/api/v1/clients` | створити клієнта (менеджер, адміністратор) |
| GET | `/api/v1/orders?status=&date_from=&plate=` | наряди з фільтрами |
| GET | `/api/v1/orders/{id}` | наряд з роботами і запчастинами |
| POST | `/api/v1/orders` | відкрити наряд (`create_order`) |
| POST | `/api/v1/orders/{id}/services` | додати роботу (`add_service`) |
| POST | `/api/v1/orders/{id}/close` | закрити наряд (`close_order`) |
| GET | `/api/v1/parts/low-stock` | що дозамовити |
| GET | `/api/v1/stats/revenue` | виручка по місяцях |

```python
"""REST API для інтеграції з іншими системами. Автентифікація — заголовок X-API-Key
(ключ є на сторінці «Профіль»). Інтерактивна документація: /docs"""
from datetime import datetime
from decimal import Decimal

import psycopg
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field

from .auth import api_require, api_user
from .db import execute, fetch, fetch_one

api = APIRouter(prefix="/api/v1", tags=["API"])
STAFF = ("admin", "manager")


class ClientIn(BaseModel):
    full_name: str = Field(min_length=5, max_length=100, examples=["Петро Іваненко"])
    phone: str = Field(pattern=r"^\+380\d{9}$", examples=["+380671231234"])
    email: str | None = Field(default=None, pattern=r"^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$")
    discount_pct: int = Field(default=0, ge=0, le=20)


class OrderIn(BaseModel):
    car_id: int
    complaint: str = Field(min_length=3, examples=["Стук у підвісці"])


class ServiceIn(BaseModel):
    service_id: int
    mechanic_id: int
    hours: Decimal | None = Field(default=None, gt=0, le=40)


class CloseIn(BaseModel):
    method: str = Field(default="card", pattern="^(cash|card|transfer)$")


def guard(fn, *args):
    try:
        return fn(*args)
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, "Запис з такими унікальними даними вже існує")
    except psycopg.errors.ForeignKeyViolation:
        raise HTTPException(409, "Порушено зв'язок з іншими даними")
    except psycopg.Error as e:
        raise HTTPException(400, e.diag.message_primary or str(e))


@api.get("/me", summary="Поточний користувач API")
def me(user=Depends(api_user)):
    return user


@api.get("/clients", summary="Клієнти з пошуком")
def clients(q: str = "", limit: int = Query(50, le=200), user=Depends(api_user)):
    return fetch("""SELECT client_id, full_name, phone, email, discount_pct FROM clients
                    WHERE full_name ILIKE %(q)s OR phone LIKE %(q)s ORDER BY full_name LIMIT %(l)s""",
                 {"q": f"%{q}%", "l": limit})


@api.get("/clients/{client_id}", summary="Клієнт з автомобілями")
def client(client_id: int, user=Depends(api_user)):
    c = fetch_one("SELECT * FROM clients WHERE client_id = %s", (client_id,))
    if not c:
        raise HTTPException(404, "Клієнта не знайдено")
    c["cars"] = fetch("SELECT car_id, plate, make, model, year, mileage_km FROM cars WHERE client_id = %s", (client_id,))
    return c


@api.post("/clients", status_code=201, summary="Створити клієнта")
def client_create(body: ClientIn, user=Depends(api_require(*STAFF))):
    return guard(lambda: execute("""INSERT INTO clients (full_name, phone, email, discount_pct)
                                    VALUES (%(full_name)s, %(phone)s, %(email)s, %(discount_pct)s) RETURNING *""",
                                 body.model_dump(), user["username"]))


@api.get("/orders", summary="Наряди з фільтрами")
def orders(status: str | None = None, date_from: datetime | None = None, plate: str | None = None,
           user=Depends(api_user)):
    return fetch("""SELECT order_id, opened_at, closed_at, status, client, plate, car, total_amount, paid
                    FROM v_orders
                    WHERE (%(s)s::text IS NULL OR status = %(s)s)
                      AND (%(d)s::timestamptz IS NULL OR opened_at >= %(d)s)
                      AND (%(p)s::text IS NULL OR plate ILIKE %(p)s)
                    ORDER BY opened_at DESC""", {"s": status, "d": date_from, "p": f"%{plate}%" if plate else None})


@api.get("/orders/{order_id}", summary="Наряд з роботами і запчастинами")
def order(order_id: int, user=Depends(api_user)):
    o = fetch_one("SELECT * FROM v_orders WHERE order_id = %s", (order_id,))
    if not o:
        raise HTTPException(404, "Наряд не знайдено")
    o["services"] = fetch("""SELECT s.name, os.hours, os.price, os.mechanic_id FROM order_services os
                             JOIN services s USING (service_id) WHERE order_id = %s""", (order_id,))
    o["parts"] = fetch("""SELECT p.sku, p.name, op.qty, op.unit_price FROM order_parts op
                          JOIN parts p USING (part_id) WHERE order_id = %s""", (order_id,))
    return o


@api.post("/orders", status_code=201, summary="Відкрити наряд (функція create_order)")
def order_create(body: OrderIn, user=Depends(api_require(*STAFF))):
    row = guard(lambda: fetch_one("SELECT create_order(%s, %s, NULL) AS order_id", (body.car_id, body.complaint),
                                  user["username"]))
    return row


@api.post("/orders/{order_id}/services", summary="Додати роботу (процедура add_service)")
def order_add_service(order_id: int, body: ServiceIn, user=Depends(api_require(*STAFF))):
    guard(lambda: execute("CALL add_service(%s::int, %s::int, %s::int, %s::numeric)", (order_id, body.service_id, body.mechanic_id, body.hours),
                          user["username"]))
    return order(order_id, user)


@api.post("/orders/{order_id}/close", summary="Закрити наряд і прийняти оплату (функція close_order)")
def order_close(order_id: int, body: CloseIn, user=Depends(api_require(*STAFF))):
    return guard(lambda: fetch_one("SELECT close_order(%s, %s) AS paid", (order_id, body.method), user["username"]))


@api.get("/parts/low-stock", summary="Запчастини, які треба дозамовити")
def low_stock(user=Depends(api_user)):
    return fetch("SELECT * FROM v_low_stock ORDER BY to_order DESC")


@api.get("/stats/revenue", summary="Виручка по місяцях")
def revenue(user=Depends(api_require(*STAFF))):
    return fetch("""SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month, COUNT(*) AS payments, SUM(amount) AS revenue
                    FROM payments GROUP BY 1 ORDER BY 1""")
```

![Профіль і ключ API](screenshots/w20_profile.png)

![Swagger](screenshots/w23_swagger.png)

![Виклики API](screenshots/t10_api.png)

### Крок 19. Резервне копіювання

Резервні копії робить окремий контейнер `backup`:

- щодня о 02:00 він виконує `pg_dump -Fc` (стиснений формат для `pg_restore`) і зберігає 7 останніх копій;
- кожні 5 секунд перевіряє файл-запит `/backups/.request`, який створює кнопка «Створити копію зараз» на сторінці адміністратора;
- готові копії можна завантажити з тієї ж сторінки.

Для ручної роботи є два скрипти:

- `scripts/backup.sh` створює копію;
- `scripts/restore.sh` відновлює копію в окрему базу `sto_restore` і порівнює кількість записів з робочою базою.

```bash
#!/bin/sh
# Виконується в контейнері backup: копія щодня о 02:00 і за запитом (файл /backups/.request від вебзастосунку).
# Формат -Fc (custom) — стиснений, відновлюється командою pg_restore. Зберігаються 7 останніх копій.
make_backup() {
    f="/backups/sto_$(date +%Y%m%d_%H%M%S).dump"
    if pg_dump -h db -U postgres -d sto -Fc -f "$f"; then
        echo "$(date '+%F %T') створено $f ($(du -h "$f" | cut -f1))"
        ls -1t /backups/sto_*.dump | tail -n +8 | xargs -r rm -f        # ротація
    else
        echo "$(date '+%F %T') ПОМИЛКА резервного копіювання"
    fi
}
echo "Сервіс резервного копіювання запущено"
last_day=""
while true; do
    if [ -f /backups/.request ]; then
        echo "$(date '+%F %T') запит від $(cat /backups/.request)"
        rm -f /backups/.request
        make_backup
    fi
    if [ "$(date +%H)" = "02" ] && [ "$(date +%F)" != "$last_day" ]; then
        last_day=$(date +%F)
        make_backup
    fi
    sleep 5
done
```

```bash
#!/usr/bin/env bash
# Відновлення бази з копії:  bash scripts/restore.sh backups/sto_YYYYMMDD_HHMMSS.dump
# Відновлює в окрему базу sto_restore (поточна база не змінюється) і порівнює кількість записів.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f "${1:-}" ] || { echo "Вкажіть файл копії: bash scripts/restore.sh backups/<файл>.dump"; exit 1; }
docker compose exec -T db psql -U postgres -qc "DROP DATABASE IF EXISTS sto_restore" -c "CREATE DATABASE sto_restore"
docker compose exec -T db pg_restore -U postgres -d sto_restore --no-owner < "$1"
for db in sto sto_restore; do
  echo "== $db"
  docker compose exec -T db psql -U postgres -d "$db" -tAc \
    "SELECT string_agg(t || '=' || n, '  ') FROM (SELECT 'clients' t, COUNT(*) n FROM clients UNION ALL SELECT 'cars', COUNT(*) FROM cars
     UNION ALL SELECT 'orders', COUNT(*) FROM repair_orders UNION ALL SELECT 'payments', COUNT(*) FROM payments
     UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log) x"
done
echo "Щоб замінити робочу базу копією: docker compose exec db pg_restore -U postgres -d sto --clean --if-exists < $1"
```

![Резервні копії у вебзастосунку](screenshots/w19_backups.png)

![Копіювання і перевірка відновлення](screenshots/t09_backup_restore.png)

### Крок 20. Валідація на стороні клієнта

Файл `static/app.js` перевіряє форми до відправлення. Правила задаються атрибутами полів, а текст помилки — атрибутом `data-msg`:

| Атрибут | Що перевіряє |
|---|---|
| `required` | поле обов'язкове |
| `pattern` | формат телефону, VIN, номера, артикулу, логіна |
| `min` / `max` | діапазон числа |
| `minlength` | мінімальна довжина |
| `data-same` | збіг повтору пароля |

Як працює перевірка:

- Помилка з'являється під полем, щойно користувач виходить з нього, і зникає після виправлення.
- Під час відправлення перевіряються всі поля, а фокус переходить на перше неправильне.
- Поля VIN і номера автоматично переводяться у верхній регістр.

Сервер усе одно перевіряє ті самі правила, бо JavaScript можна вимкнути.

```javascript
// Клієнтська валідація форм і графіки головної сторінки.

// --- Валідація: правила беруться з атрибутів required / pattern / min / max / minlength,
//     текст помилки — з data-msg. Сервер повторно перевіряє ті самі правила.
function fieldError(input) {
    const v = input.value.trim();
    if (input.required && !v) return "Обов'язкове поле";
    if (!v) return "";
    if (input.pattern && !new RegExp("^(?:" + input.pattern + ")$").test(v)) return input.dataset.msg || "Неправильний формат";
    if (input.type === "email" && !/^[^@\s]+@[^@\s]+\.[a-zA-Z]{2,}$/.test(v)) return input.dataset.msg || "Неправильний email";
    if (input.type === "number") {
        const n = Number(v);
        if (Number.isNaN(n)) return "Має бути число";
        if (input.min !== "" && n < Number(input.min)) return input.dataset.msg || `Не менше ${input.min}`;
        if (input.max !== "" && n > Number(input.max)) return input.dataset.msg || `Не більше ${input.max}`;
    }
    if (input.minLength > 0 && v.length < input.minLength) return input.dataset.msg || `Щонайменше ${input.minLength} символів`;
    if (input.dataset.same) {
        const other = input.form.elements[input.dataset.same];
        if (other && other.value !== input.value) return input.dataset.msg || "Значення не збігаються";
    }
    return "";
}

function showError(input, text) {
    let box = input.parentElement.querySelector(".err.js");
    if (!box) {
        box = document.createElement("div");
        box.className = "err js";
        input.insertAdjacentElement("afterend", box);
    }
    box.textContent = text;
    box.hidden = !text;
    input.classList.toggle("bad", !!text);
}

document.querySelectorAll("form[data-validate]").forEach(form => {
    const inputs = form.querySelectorAll("input, select, textarea");
    inputs.forEach(input => {
        if ("upper" in input.dataset) input.addEventListener("input", () => { input.value = input.value.toUpperCase(); });
        input.addEventListener("blur", () => showError(input, fieldError(input)));
        input.addEventListener("input", () => { if (input.classList.contains("bad")) showError(input, fieldError(input)); });
    });
    form.addEventListener("submit", ev => {
        let first = null;
        inputs.forEach(input => {
            if (input.type === "hidden") return;
            const msg = fieldError(input);
            showError(input, msg);
            if (msg && !first) first = input;
        });
        if (first) { ev.preventDefault(); first.focus(); }
    });
});

// --- Підтвердження небезпечних дій
document.querySelectorAll("form[data-confirm]").forEach(f =>
    f.addEventListener("submit", ev => { if (!confirm(f.dataset.confirm)) ev.preventDefault(); }));

// --- Графіки (Chart.js)
function drawDashboard(d) {
    const palette = ["#1f6feb", "#2da44e", "#d29922", "#cf222e", "#8250df", "#0a7ea4", "#bf3989", "#57606a"];
    const opts = { plugins: { legend: { display: false } }, maintainAspectRatio: false };
    const make = (id, type, rows, extra = {}) => new Chart(document.getElementById(id), {
        type,
        data: { labels: rows.map(r => r.label),
                datasets: [{ data: rows.map(r => r.value), backgroundColor: type === "line" ? "#1f6feb33" : palette,
                             borderColor: "#1f6feb", fill: type === "line", tension: 0.3 }] },
        options: { ...opts, ...extra },
    });
    make("c_revenue", "line", d.revenue);
    make("c_status", "doughnut", d.status, { plugins: { legend: { position: "right" } } });
    make("c_category", "bar", d.category);
    make("c_mechanics", "bar", d.mechanics, { indexAxis: "y" });
}
```

![Клієнтська валідація](screenshots/w08_car_form_js_errors.png)

### Крок 21. Оптимізація: індекси

PostgreSQL не створює індекси для зовнішніх ключів автоматично, тому їх додано для всіх FK, за якими з'єднуються таблиці. Решта індексів підібрана під конкретні запити застосунку.

```sql
-- Індекси для продуктивності (рівень 3). Обґрунтування — у звіті, розділ «Оптимізація».

-- Зовнішні ключі, за якими часто з'єднуються таблиці (PostgreSQL не створює їх автоматично)
CREATE INDEX ix_cars_client        ON cars (client_id);
CREATE INDEX ix_orders_car         ON repair_orders (car_id);
CREATE INDEX ix_order_services_mech ON order_services (mechanic_id);
CREATE INDEX ix_order_parts_part   ON order_parts (part_id);
CREATE INDEX ix_payments_order     ON payments (order_id);

-- Список нарядів: фільтр за статусом + сортування за датою
CREATE INDEX ix_orders_status_opened ON repair_orders (status, opened_at DESC);
-- Звіти за період (виручка по місяцях)
CREATE INDEX ix_payments_paid_at ON payments (paid_at);
-- Лише відкриті наряди — частковий індекс менший за повний
CREATE INDEX ix_orders_open ON repair_orders (opened_at) WHERE status IN ('new', 'in_progress', 'waiting_parts');

-- Пошук за частиною ПІБ, номера авто, назви запчастини (ILIKE '%...%') — триграмні GIN-індекси
CREATE INDEX ix_clients_name_trgm ON clients USING gin (full_name gin_trgm_ops);
CREATE INDEX ix_cars_plate_trgm   ON cars    USING gin (plate gin_trgm_ops);
CREATE INDEX ix_parts_name_trgm   ON parts   USING gin (name gin_trgm_ops);

-- Журнал: перегляд за часом і за таблицею
CREATE INDEX ix_audit_at    ON audit_log (at DESC);
CREATE INDEX ix_audit_table ON audit_log (table_name, record_id);
```

Щоб перевірити ефект, скрипт `explain.sql` у транзакції додає 50 000 клієнтів і 200 000 нарядів, порівнює плани виконання з індексами і без них, а потім виконує `ROLLBACK`.

```sql
-- Перевірка ефективності індексів на великому обсязі даних.
-- Тестові записи додаються в транзакції і наприкінці відкочуються (ROLLBACK) — робоча база не змінюється.
-- Запуск: docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/explain.sql
\set QUIET on
\pset pager off
BEGIN;
SET LOCAL session_replication_role = replica;      -- тригери аудиту на час генерації вимкнено
INSERT INTO clients (full_name, phone, discount_pct)
SELECT 'Тестовий клієнт ' || g, '+38050' || lpad(g::text, 7, '0'), 0 FROM generate_series(1, 50000) g;
INSERT INTO repair_orders (car_id, opened_at, closed_at, status, complaint, total_amount)
SELECT 1 + g % 14, ts, CASE WHEN g % 400 = 0 THEN NULL ELSE ts + INTERVAL '3 hours' END,
       CASE WHEN g % 400 = 0 THEN 'in_progress' ELSE 'done' END, 'Тестовий наряд', 1000 + g % 5000
FROM generate_series(1, 200000) g, LATERAL (SELECT now() - g * INTERVAL '7 minutes' AS ts) t;
ANALYZE clients; ANALYZE repair_orders;
SELECT (SELECT COUNT(*) FROM clients) AS clients, (SELECT COUNT(*) FROM repair_orders) AS orders;

\echo '=== 1. Пошук клієнта за частиною імені (ILIKE) — триграмний GIN-індекс ix_clients_name_trgm ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT client_id, full_name FROM clients WHERE full_name ILIKE '%клієнт 4242%';
\echo '--- той самий запит без індексу (послідовне сканування) ---'
SET LOCAL enable_bitmapscan = off; SET LOCAL enable_indexscan = off;
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT client_id, full_name FROM clients WHERE full_name ILIKE '%клієнт 4242%';
RESET enable_bitmapscan; RESET enable_indexscan;

\echo '=== 2. Відкриті наряди, нові спочатку — частковий індекс ix_orders_open ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at DESC LIMIT 20;
\echo '--- без індексів ---'
SET LOCAL enable_bitmapscan = off; SET LOCAL enable_indexscan = off;
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at DESC LIMIT 20;
RESET enable_bitmapscan; RESET enable_indexscan;

\echo '=== 3. Наряди за тиждень (звіт за період) — індекс ix_orders_status_opened ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT COUNT(*), SUM(total_amount) FROM repair_orders
WHERE status = 'done' AND opened_at >= now() - INTERVAL '7 days';
ROLLBACK;
-- ROLLBACK не повертає лічильники SERIAL назад — вирівнюємо їх за фактичними даними
SELECT setval('clients_client_id_seq', (SELECT MAX(client_id) FROM clients)),
       setval('repair_orders_order_id_seq', (SELECT MAX(order_id) FROM repair_orders)) \g /dev/null
```

![EXPLAIN ANALYZE](screenshots/t08_explain.png)

| Запит | З індексом | Без індексу | Прискорення |
|---|---|---|---|
| пошук клієнта `ILIKE '%клієнт 4242%'` | Bitmap Index Scan по `ix_clients_name_trgm`, 3,4 мс | Seq Scan, 50 002 рядки відкинуто, 22,5 мс | ≈ 6,5× |
| 20 найновіших відкритих нарядів | Index Scan Backward по частковому `ix_orders_open`, 0,04 мс | Parallel Seq Scan + сортування, 11,4 мс | ≈ 270× |
| виручка за тиждень | Index Scan по `ix_orders_status_opened`, 0,5 мс | — | читаються лише потрібні рядки |

Частковий індекс `ix_orders_open` містить лише незакриті наряди (0,25 % таблиці), тому він маленький і майже не сповільнює вставку.

---

## Висновки

Під час роботи пройдено повний цикл розробки бази даних для автосервісу.

1. **Проєктування.** Предметну область проаналізовано і спроєктовано нормалізовану схему з 11 таблиць у 3НФ. Ціни в нарядах і підсумкову суму денормалізовано свідомо.
2. **Бізнес-правила в базі.** Головні правила виконує сама база: обмеження, тригери та збережені процедури. Тому консольний застосунок, вебзастосунок і API не можуть порушити облік. Наприклад, склад не піде в мінус, закритий наряд не зміниться, а знижка рахується однаково всюди.
3. **Застосунки.** Консольний застосунок і вебзастосунок працюють з базою через параметризовані запити, перевіряють введення на клієнті й на сервері та показують зрозумілі повідомлення про помилки.
4. **Можливості рівня 3.** Вебзастосунок має ролі, журнал дій, звіти в Excel і PDF, графіки, пошук із фільтрами, REST API з документацією та резервне копіювання з відновленням.
5. **Індекси.** `EXPLAIN ANALYZE` на 250 тис. записів показав, що доречно підібрані індекси (триграмний, частковий, складений) прискорюють типові запити в 6–270 разів.
6. **Розгортання.** Проєкт повністю працює в Docker Compose, тому однаково запускається на будь-якій ОС однією командою.

## Відповіді на контрольні запитання

1. **Етапи розробки БД.**
   1. Аналіз предметної області та вимог.
   2. Концептуальне проєктування: ER-модель.
   3. Логічне проєктування: таблиці, ключі, нормалізація.
   4. Фізичне проєктування: типи, індекси, СУБД.
   5. Реалізація: DDL і процедури.
   6. Наповнення та тестування.
   7. Супровід: резервні копії, оптимізація, зміни схеми.

2. **Концептуальна, логічна, фізична моделі.**
   - **Концептуальна** описує сутності та зв'язки предметної області без прив'язки до СУБД (ER-діаграма).
   - **Логічна** переводить їх у таблиці з атрибутами, первинними й зовнішніми ключами та нормалізацією, але ще без деталей конкретної СУБД.
   - **Фізична** — це реалізація в PostgreSQL: типи `NUMERIC(10,2)`, `TIMESTAMPTZ`, `jsonb`, індекси, табличні простори, параметри зберігання.

3. **Нормалізація.** Це розбиття таблиць, яке усуває надлишковість і аномалії вставки, оновлення та видалення.
   - **1НФ:** атомарні значення, немає повторюваних груп.
   - **2НФ:** 1НФ, і кожен неключовий атрибут повністю залежить від складеного ключа.
   - **3НФ:** 2НФ, і немає залежностей неключових атрибутів від інших неключових.
   - Приклад з роботи: якби назва роботи зберігалася в `order_services`, то перейменування роботи довелося б виконувати в сотнях рядків.

4. **Обмеження цілісності.**
   - **Сутнісна:** PK, `NOT NULL`, `UNIQUE`.
   - **Посилальна:** FK з правилами `RESTRICT`, `CASCADE` і `SET NULL`.
   - **Доменна:** типи та `CHECK`, наприклад формат VIN чи знижка 0–20 %.
   - **Бізнес-правила:** тригери, наприклад заборона змінювати закритий наряд.

5. **PK і FK.**
   - **Первинний ключ** унікально ідентифікує рядок і не може бути NULL: `repair_orders.order_id` або складений `(order_id, part_id)`.
   - **Зовнішній ключ** посилається на PK іншої таблиці, задає зв'язок і не дає створити «осиротілий» запис: `cars.client_id → clients.client_id`.

6. **Типи зв'язків.**
   - **1:1** — працівник і його обліковий запис (`users.employee_id UNIQUE`).
   - **1:N** — клієнт і його авто.
   - **M:N** — наряд і роботи. Такий зв'язок реалізується проміжною таблицею `order_services` зі складеним ключем.

7. **Збережені процедури.** Це код, який зберігається і виконується на сервері БД.
   - **Переваги:** бізнес-логіка в одному місці для всіх клієнтів (консоль, веб, API), менше обмінів по мережі, атомарність, можна давати права на процедуру, а не на таблиці.
   - **Недоліки:** важче тестувати й версіонувати, логіка прив'язана до конкретної СУБД.

8. **Тригери.** Це код, який автоматично виконується при INSERT, UPDATE або DELETE. У роботі тригери:
   - ведуть журнал змін (`trg_audit`);
   - підтримують похідні значення (`total_amount`);
   - синхронізують склад (`trg_part_stock`);
   - забороняють недопустимі зміни (`trg_closed_order_guard`).

9. **JOIN.**
   - `INNER JOIN` — лише рядки зі збігом.
   - `LEFT JOIN` — усі рядки лівої таблиці, навіть без пари. У роботі так показано клієнтів без авто з кількістю 0.
   - `RIGHT JOIN` — дзеркально до `LEFT JOIN`.
   - `FULL JOIN` — усі рядки з обох боків.
   - `CROSS JOIN` — декартів добуток.

10. **VIEW.** Це збережений запит, до якого звертаються як до таблиці.
    - **Коли доцільне:** щоб сховати складні JOIN (`v_orders` використовують і веб, і API, і звіти), обмежити доступ до стовпців і повторно використовувати бізнес-логіку (`v_low_stock`).
    - **Особливості:** звичайне представлення не зберігає дані, а матеріалізоване (`MATERIALIZED VIEW`) зберігає і потребує оновлення.

11. **Захист від SQL-ін'єкцій.**
    - Параметризовані запити: значення передаються окремо від тексту SQL (`%s` / `%(name)s` у psycopg), тому їх ніколи не буде виконано як код.
    - Ідентифікатори (назви стовпців для сортування) обираються з білого списку.
    - Користувач застосунку отримує мінімальні права.

12. **ORM чи «чистий» SQL.**
    - **ORM** (SQLAlchemy, Django ORM) пришвидшує типовий CRUD, менше залежить від конкретної СУБД і захищає від ін'єкцій «за замовчуванням». Проте ховає SQL і може генерувати неоптимальні запити (N+1).
    - **«Чистий» SQL** дає повний контроль, доступ до віконних функцій, процедур і CTE, а також прогнозовану продуктивність.
    - У роботі використано чистий SQL, бо важлива логіка винесена в процедури, тригери й аналітичні запити.

13. **Індекси.** B-дерево знаходить рядок за O(log n) замість повного перегляду таблиці, а також прискорює JOIN, `ORDER BY` і `LIMIT`. Для `ILIKE '%…%'` потрібен триграмний GIN-індекс, а для вибірки підмножини — частковий індекс.
    - **Коли індекси шкодять:** вони займають місце й сповільнюють INSERT і UPDATE. На малих таблицях і при низькій селективності планувальник однаково обере послідовне сканування.

14. **Транзакція та ACID.** Транзакція — це група операцій, яка виконується повністю або не виконується зовсім.
    - **Atomicity:** закриття наряду змінює статус і створює оплату атомарно.
    - **Consistency:** після транзакції всі обмеження виконуються.
    - **Isolation:** паралельні транзакції не бачать проміжних станів одна одної.
    - **Durability:** після `COMMIT` дані збережені навіть при збої, завдяки WAL.

15. **Оптимізація запитів.**
    - Аналізувати план через `EXPLAIN (ANALYZE)`.
    - Додавати індекси під фільтри, JOIN і сортування.
    - Вибирати лише потрібні стовпці, а не `SELECT *`.
    - Використовувати `LIMIT` і посторінковий вивід.
    - Уникати функцій над індексованим стовпцем у `WHERE`.
    - Оновлювати статистику (`ANALYZE`).
    - Застосовувати пул з'єднань (у вебзастосунку — `psycopg_pool`).
    - Для важкої аналітики — матеріалізовані представлення.

16. **Переваги Docker.**
    - Однакове середовище на будь-якій ОС, зокрема на Mac з Apple Silicon.
    - Швидкий запуск усього стеку однією командою, без встановлення PostgreSQL і Python на комп'ютер.
    - Ізоляція версій.
    - Легко відтворити «чистий» стан: `docker compose down -v && docker compose up -d`.
    - Конфігурація описана кодом у `docker-compose.yml`.

17. **Підключення до PostgreSQL у контейнері.**
    - **З іншого контейнера тієї ж мережі Compose:** за іменем сервісу, наприклад `postgresql://postgres:postgres@db:5432/sto` (так підключаються `web`, `backup` і `console`).
    - **З комп'ютера:** через прокинутий порт, `localhost:5434`.
    - **Готовність бази:** `healthcheck` з `pg_isready` і `depends_on: condition: service_healthy` гарантують, що застосунок стартує лише після того, як база готова приймати з'єднання.
