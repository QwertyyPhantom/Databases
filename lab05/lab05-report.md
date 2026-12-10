# Звіт з лабораторної роботи 5. Керування БД, оптимізація продуктивності та автоматизація

**Виконав:** Козачук Максим
**Група:** ІПЗ-31
**Варіант:** Інформаційна система автосервісу (СТО «АвтоДрайв»)
**Рівень:** 3

## Мета роботи

Навчитися аналізувати та оптимізувати продуктивність бази даних за допомогою індексів і планів виконання запитів. Опанувати автоматизацію через тригери та представлення, а також базове адміністрування СУБД: керування правами доступу, резервне копіювання, обслуговування і моніторинг.

## Середовище

Роботу виконано на базі даних СТО «АвтоДрайв» з лабораторної роботи 4. Використано PostgreSQL 17 у Docker-контейнері з розширенням `pg_stat_statements` для моніторингу запитів.

| Папка | Вміст |
|---|---|
| `database/` | схема, процедури, бізнес-тригери і тестові дані з ЛР4; виконуються автоматично під час першого запуску |
| `sql/` | кроки лабораторної (`01_…`–`15_…`) і три досліджувані запити `q1`–`q3` |
| `scripts/` | резервне копіювання, обслуговування, моніторинг |

Із ЛР4 свідомо не перенесено індекси та журнал аудиту, бо їх створення — частина цієї роботи. На старті в базі є лише первинні ключі та обмеження UNIQUE.

```bash
docker compose up -d
docker compose exec db psql -U postgres -d sto -f /sql/01_bulk_data.sql   # і далі за номерами
```

```yaml
# ЛР5 — керування БД СТО «АвтоДрайв», оптимізація й автоматизація (PostgreSQL 17)
# Запуск:   docker compose up -d
# Консоль:  docker compose exec db psql -U postgres -d sto
# Кроки:    docker compose exec db psql -U postgres -d sto -f /sql/01_bulk_data.sql   (і далі за номерами)
services:
  db:
    image: postgres:17-alpine
    container_name: lab5_db
    # pg_stat_statements збирає статистику виконання запитів (рівень 3, моніторинг)
    command: ["postgres", "-c", "shared_preload_libraries=pg_stat_statements", "-c", "pg_stat_statements.track=all"]
    environment:
      POSTGRES_DB: sto
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres          # навчальний пароль
      TZ: Europe/Kyiv
      PGTZ: Europe/Kyiv
    ports:
      - "5435:5432"
    volumes:
      - pgdata5:/var/lib/postgresql/data
      - ./database:/docker-entrypoint-initdb.d:ro,z   # схема і дані з ЛР4
      - ./sql:/sql:ro,z                                # кроки лабораторної
      - ./backups:/backups:z                           # резервні копії pg_dump
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "postgres", "-d", "sto"]
      interval: 3s
      retries: 30
    restart: unless-stopped

volumes:
  pgdata5:
```

## Крок 1. Підготовка: великий обсяг даних

На 15 тестових нарядах з ЛР4 будь-який запит виконується за частки мілісекунди. Тому скрипт `01_bulk_data.sql` згенерував правдоподібні дані за три роки роботи сервісу:

| Таблиця | Записів |
|---|---|
| `clients` | 30 тис. |
| `cars` | 40 тис. |
| `repair_orders` | 200 тис. |
| `order_services` (роботи в нарядах) | 392 тис. |
| `payments` | 195 тис. |

Деталі генерації:

- Значення формуються функцією `generate_series` і масивами довідникових значень: імена, марки, скарги клієнтів.
- Виконавець роботи вибирається через `hashint4`, щоб навантаження між майстрами розподілилось рівномірно.
- На час вставки бізнес-тригери вимкнено командою `SET session_replication_role = replica`, а суми нарядів пораховано одним `UPDATE`.

```sql
-- Крок 1. Підготовка: наповнення бази великим обсягом даних, щоб різниця з індексами була помітною.
-- Генеруються 30 000 клієнтів, 40 000 авто, 200 000 нарядів за 3 роки, роботи в нарядах та оплати.
-- Бізнес-тригери на час генерації вимкнено (session_replication_role = replica), суми розраховуються одним UPDATE.
\set QUIET on
\timing on
SET session_replication_role = replica;

INSERT INTO clients (full_name, phone, email, discount_pct, created_at)
SELECT (ARRAY['Олександр','Ірина','Сергій','Наталія','Віталій','Оксана','Богдан','Юлія','Тарас','Марія'])[1 + g % 10] || ' ' ||
       (ARRAY['Мельник','Шевчук','Бойко','Коваленко','Ткачук','Кравчук','Олійник','Савчук','Лисенко','Гнатюк','Поліщук'])[1 + g % 11],
       '+38067' || lpad(g::text, 7, '0'),
       CASE WHEN g % 3 = 0 THEN 'client' || g || '@mail.ua' END,
       (ARRAY[0, 0, 0, 0, 5, 10])[1 + g % 6],
       now() - (g % 1500) * INTERVAL '1 day'
FROM generate_series(1, 30000) g;

INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
SELECT 13 + (g * 7919) % 30000,
       'XTA' || lpad(g::text, 14, '0'),
       (ARRAY['AC','AA','BC','BK','AI','KA'])[1 + g % 6] || lpad((g % 10000)::text, 4, '0') ||
       (ARRAY['AB','BC','CE','EH','HK','KM','MO','OP','PT','TX','XA','IA'])[1 + (g / 10000) % 12],
       (ARRAY['Toyota','Volkswagen','Skoda','Renault','Hyundai','Kia','Ford','Nissan','BMW','Mazda'])[1 + g % 10],
       (ARRAY['Corolla','Passat','Octavia','Megane','Tucson','Sportage','Focus','Qashqai','X5','6'])[1 + g % 10],
       1998 + g % 28, (g * 37) % 320000
FROM generate_series(1, 40000) g;

INSERT INTO repair_orders (car_id, manager_id, opened_at, closed_at, status, complaint, mileage_in)
SELECT 15 + (g::bigint * 104729) % 39990, 1 + g % 2, ts,
       CASE WHEN g > 199400 THEN NULL WHEN g % 50 = 0 THEN ts + INTERVAL '2 hours' ELSE ts + INTERVAL '1 day' END,
       CASE WHEN g > 199400 THEN (ARRAY['new','in_progress','waiting_parts'])[1 + g % 3]
            WHEN g % 50 = 0 THEN 'cancelled' ELSE 'done' END,
       (ARRAY['Планове ТО','Стук у підвісці','Скрип гальм','Не заводиться','Горить Check Engine','Заміна шин',
              'Не працює кондиціонер','Вібрація керма'])[1 + g % 8],
       (g * 13) % 300000
FROM generate_series(1, 200000) g, LATERAL (SELECT now() - INTERVAL '3 years' + g * INTERVAL '473 seconds' AS ts) t;

-- 1–2 роботи на наряд; виконавці — працівники 3–10 (не менеджери)
INSERT INTO order_services (order_id, service_id, mechanic_id, hours, price)
SELECT o.order_id, s.service_id, 3 + abs(hashint4(o.order_id * 100 + s.service_id)) % 8, s.norm_hours, ROUND(s.norm_hours * s.hour_price, 2)
FROM repair_orders o
JOIN services s ON s.service_id IN (1 + o.order_id % 12, 1 + (o.order_id * 7 + 3) % 12)
WHERE o.order_id > 15 AND o.status <> 'cancelled';

UPDATE repair_orders o SET total_amount = w.total
FROM (SELECT order_id, SUM(price) AS total FROM order_services GROUP BY order_id) w
WHERE w.order_id = o.order_id AND o.order_id > 15;

INSERT INTO payments (order_id, paid_at, amount, method)
SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2),
       (ARRAY['card','cash','transfer','card'])[1 + o.order_id % 4]
FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id)
WHERE o.order_id > 15 AND o.status = 'done';

SET session_replication_role = DEFAULT;
ANALYZE;
\timing off
\set QUIET off
SELECT 'clients' AS "таблиця", COUNT(*) AS "записів", pg_size_pretty(pg_total_relation_size('clients')) AS "розмір" FROM clients
UNION ALL SELECT 'cars', COUNT(*), pg_size_pretty(pg_total_relation_size('cars')) FROM cars
UNION ALL SELECT 'repair_orders', COUNT(*), pg_size_pretty(pg_total_relation_size('repair_orders')) FROM repair_orders
UNION ALL SELECT 'order_services', COUNT(*), pg_size_pretty(pg_total_relation_size('order_services')) FROM order_services
UNION ALL SELECT 'payments', COUNT(*), pg_size_pretty(pg_total_relation_size('payments')) FROM payments;

\echo '=== Наявні індекси (лише первинні ключі та UNIQUE зі схеми) ==='
SELECT tablename AS "таблиця", indexname AS "індекс" FROM pg_indexes
WHERE schemaname = 'public' AND tablename IN ('cars', 'repair_orders', 'order_services', 'payments')
ORDER BY 1, 2;
```

![Наповнення бази](screenshots/01_bulk_data.png)

## Рівень 1

### Крок 2. Аналіз продуктивності трьох складних запитів

Для аналізу вибрано три запити, які СТО виконує щодня:

| Запит | Що повертає | Таблиці |
|---|---|---|
| `q1` | історія обслуговування всіх авто клієнта | 4 таблиці |
| `q2` | виручка за минулий місяць у розрізі марок | оплати, наряди, авто |
| `q3` | роботи конкретного майстра за останні 30 днів | роботи, наряди, довідник робіт |

Кожен запит виконується з `EXPLAIN (ANALYZE, COSTS OFF)`. Ключ `ANALYZE` справді виконує запит і показує фактичний час та кількість рядків на кожному вузлі плану.

```sql
-- Складний запит 1 (використовується в кроках 2 і 3)
\pset pager off
\echo '--- Запит 1. Історія обслуговування всіх авто клієнта № 777 (наряди, роботи, сума) ---'
EXPLAIN (ANALYZE, BUFFERS OFF, COSTS OFF)
SELECT a.plate, o.order_id, o.opened_at::date, o.status, COUNT(os.service_id) AS works, o.total_amount
FROM clients c
JOIN cars a           ON a.client_id = c.client_id
JOIN repair_orders o  ON o.car_id = a.car_id
LEFT JOIN order_services os ON os.order_id = o.order_id
WHERE c.client_id = 777
GROUP BY a.plate, o.order_id
ORDER BY o.opened_at DESC;
```

![Запит 1 до оптимізації](screenshots/02_q1_before.png)

План запиту 1 до оптимізації:

- Таблиця `repair_orders` (200 тис. рядків) читається паралельним послідовним скануванням (`Parallel Seq Scan`), хоча потрібні лише 5 нарядів.
- Таблиця `cars` теж читається повністю (`Rows Removed by Filter: 40013`), щоб знайти одне авто клієнта.

Причина: PostgreSQL не створює індекси для зовнішніх ключів автоматично.

```sql
-- Складний запит 2 (використовується в кроках 2 і 3)
\pset pager off
\echo '--- Запит 2. Виручка за минулий місяць у розрізі марок авто ---'
EXPLAIN (ANALYZE, BUFFERS OFF, COSTS OFF)
SELECT a.make, COUNT(*) AS payments, SUM(p.amount) AS revenue
FROM payments p
JOIN repair_orders o ON o.order_id = p.order_id
JOIN cars a          ON a.car_id = o.car_id
WHERE p.paid_at >= date_trunc('month', now()) - INTERVAL '1 month'
  AND p.paid_at <  date_trunc('month', now())
GROUP BY a.make
ORDER BY revenue DESC;
```

![Запит 2 до оптимізації](screenshots/02_q2_before.png)

У запиті 2 найдорожча операція — `Seq Scan on payments`. З 195 тис. оплат фільтр за датою відкинув 190 тис. (`Rows Removed by Filter: 63351` у кожному з трьох процесів).

```sql
-- Складний запит 3 (використовується в кроках 2 і 3)
\pset pager off
\echo '--- Запит 3. Роботи майстра № 5 за останні 30 днів ---'
EXPLAIN (ANALYZE, BUFFERS OFF, COSTS OFF)
SELECT o.order_id, o.opened_at::date, s.name, os.hours, os.price
FROM order_services os
JOIN repair_orders o ON o.order_id = os.order_id
JOIN services s      ON s.service_id = os.service_id
WHERE os.mechanic_id = 5
  AND o.opened_at >= now() - INTERVAL '30 days'
ORDER BY o.opened_at DESC;
```

![Запит 3 до оптимізації](screenshots/02_q3_before.png)

У запиті 3 повністю читаються обидві великі таблиці. Із `repair_orders` для умови «останні 30 днів» відкинуто 97 тис. рядків у кожному з двох процесів.

### Крок 3. Індекси та повторний аналіз

```sql
-- Крок 3. Індекси для найповільніших місць, знайдених у кроці 2, і повторний аналіз тих самих запитів
\pset pager off
-- Запит 1: з'єднання cars → repair_orders виконувалось послідовним скануванням 200 тис. нарядів
CREATE INDEX idx_repair_orders_car   ON repair_orders (car_id);
-- Запит 1: пошук авто клієнта (PostgreSQL не створює індекси для зовнішніх ключів автоматично)
CREATE INDEX idx_cars_client         ON cars (client_id);
-- Запит 2: діапазон дат оплат
CREATE INDEX idx_payments_paid_at    ON payments (paid_at);
-- Запит 3: відбір нарядів за останні 30 днів (діапазон дат) — далі роботи беруться за первинним ключем order_services
CREATE INDEX idx_repair_orders_opened ON repair_orders (opened_at);
ANALYZE cars; ANALYZE repair_orders; ANALYZE payments; ANALYZE order_services;

SELECT indexrelname AS "індекс", relname AS "таблиця", pg_size_pretty(pg_relation_size(indexrelid)) AS "розмір"
FROM pg_stat_user_indexes WHERE indexrelname LIKE 'idx_%' ORDER BY 1;

-- далі ті самі запити q1–q3 виконуються повторно
```

![Створені індекси](screenshots/03_indexes.png)

![Запит 1 після](screenshots/03_q1_after.png)

![Запит 2 після](screenshots/03_q2_after.png)

![Запит 3 після](screenshots/03_q3_after.png)

| Запит | До, мс | Після, мс | Прискорення | Що змінилось у плані |
|---|---|---|---|---|
| 1. Історія клієнта | 29,0 | 0,68 | ≈ 43× | Seq Scan → Index Scan `idx_cars_client` + Bitmap Index Scan `idx_repair_orders_car` |
| 2. Виручка за місяць | 85,8 | 42,8 | ≈ 2× | Seq Scan payments → Bitmap Index Scan `idx_payments_paid_at` |
| 3. Роботи майстра | 60,9 | 32,1 | ≈ 1,9× | Seq Scan repair_orders → Bitmap Index Scan `idx_repair_orders_opened` |

Чому прискорення різне:

- **Запит 1.** Найбільший виграш, бо результат — це кілька рядків із сотень тисяч. Індекс дає змогу прочитати лише їх.
- **Запити 2 і 3.** Відібрано тисячі рядків, і планувальник вирішив, що для з'єднання з великою таблицею вигідніший hash join з послідовним читанням другої таблиці. Тому індекс прискорив лише фільтрацію за датою.

Подальше прискорення запиту 2 дало б матеріалізоване представлення з готовими підсумками (крок 11).

### Крок 4. Представлення

| Представлення | Що містить |
|---|---|
| `v_car_service_card` | картка авто: власник, кількість візитів, останній візит, загальні витрати (три таблиці й агрегація) |
| `v_open_orders_queue` | черга незакритих нарядів із часом очікування та списком майстрів |

```sql
-- Крок 4. Представлення для часто використовуваних запитів
\set QUIET on
\pset pager off
-- 1) Картка автомобіля: власник, кількість ремонтів, дата останнього візиту, загальні витрати
CREATE OR REPLACE VIEW v_car_service_card AS
SELECT a.car_id, a.plate, a.make || ' ' || a.model AS car, a.year, a.mileage_km,
       c.full_name AS owner, c.phone,
       COUNT(o.order_id)                                   AS visits,
       MAX(o.opened_at)::date                              AS last_visit,
       COALESCE(SUM(o.total_amount) FILTER (WHERE o.status = 'done'), 0) AS spent
FROM cars a
JOIN clients c USING (client_id)
LEFT JOIN repair_orders o ON o.car_id = a.car_id
GROUP BY a.car_id, c.client_id;

-- 2) Робоча черга: незакриті наряди з тривалістю очікування і призначеними майстрами
CREATE OR REPLACE VIEW v_open_orders_queue AS
SELECT o.order_id, o.status, o.opened_at::timestamp(0) AS opened_at,
       date_part('day', now() - o.opened_at)::int AS days_waiting,
       a.plate, a.make || ' ' || a.model AS car, o.complaint,
       (SELECT string_agg(DISTINCT e.full_name, ', ') FROM order_services os
          JOIN employees e ON e.employee_id = os.mechanic_id WHERE os.order_id = o.order_id) AS mechanics
FROM repair_orders o JOIN cars a USING (car_id)
WHERE o.status IN ('new', 'in_progress', 'waiting_parts');

\set QUIET off
\echo '=== Картка авто AC1234BK (одним рядком замість JOIN трьох таблиць) ==='
SELECT * FROM v_car_service_card WHERE plate = 'AC1234BK';
\echo '=== Найдовше очікують ==='
SELECT order_id, status, opened_at, days_waiting, plate, car, mechanics FROM v_open_orders_queue
ORDER BY days_waiting DESC, order_id LIMIT 8;
\echo '=== Розподіл черги за статусами ==='
SELECT status, COUNT(*) FROM v_open_orders_queue GROUP BY status ORDER BY 2 DESC;
```

![Представлення](screenshots/04_views.png)

### Крок 5. Тригер логування

Тригер `trg_part_price_log` записує історію цін запчастин: нову позицію (INSERT) і кожну зміну ціни (UPDATE) з відсотком зміни та ім'ям користувача. Завдяки `UPDATE OF unit_price` тригер не спрацьовує, коли змінюється лише залишок на складі. Це видно на скріні: після оновлення `stock_qty` нового запису в журналі немає.

```sql
-- Крок 5. Тригер логування: історія змін цін на запчастини (INSERT і UPDATE ціни)
\pset pager off
CREATE TABLE part_price_log (
    log_id     SERIAL PRIMARY KEY,
    part_id    INTEGER       NOT NULL,
    sku        VARCHAR(20)   NOT NULL,
    operation  VARCHAR(6)    NOT NULL,
    old_price  NUMERIC(10,2),
    new_price  NUMERIC(10,2) NOT NULL,
    change_pct NUMERIC(6,1),
    changed_by TEXT          NOT NULL DEFAULT current_user,
    changed_at TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION log_part_price() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO part_price_log (part_id, sku, operation, old_price, new_price, change_pct)
    VALUES (NEW.part_id, NEW.sku, TG_OP,
            CASE WHEN TG_OP = 'UPDATE' THEN OLD.unit_price END, NEW.unit_price,
            CASE WHEN TG_OP = 'UPDATE' THEN ROUND(100.0 * (NEW.unit_price - OLD.unit_price) / OLD.unit_price, 1) END);
    RETURN NEW;
END $$;

-- UPDATE OF unit_price: тригер спрацьовує лише тоді, коли в команді змінюється ціна
CREATE TRIGGER trg_part_price_log
AFTER INSERT OR UPDATE OF unit_price ON parts
FOR EACH ROW EXECUTE FUNCTION log_part_price();

INSERT INTO parts (sku, name, brand, unit_price, stock_qty, min_qty) VALUES ('CF-220', 'Фільтр салону', 'Mann', 390, 10, 3);
UPDATE parts SET unit_price = unit_price * 1.08 WHERE brand = 'Bosch';          -- подорожчання постачальника
UPDATE parts SET stock_qty = stock_qty + 5 WHERE sku = 'CF-220';                -- ціна не змінилась — запису немає
UPDATE parts SET unit_price = 360 WHERE sku = 'CF-220';                         -- знижка

SELECT log_id, sku, operation, old_price, new_price, change_pct AS "зміна, %", changed_by, changed_at::time(0)
FROM part_price_log ORDER BY log_id;
```

![Тригер логування](screenshots/05_log_trigger.png)

### Крок 6. Користувач з обмеженими правами

Користувач `reception` (адміністратор приймання) має такі права:

| Об'єкт | Права |
|---|---|
| `clients`, `cars` | читання, додавання, зміна; видалення заборонене |
| `repair_orders` | читання лише п'яти стовпців, без суми наряду (права на рівні стовпців) |
| `payments`, `parts` | доступу немає |

Перевірка виконана від його імені через `SET ROLE`. Функція `has_any_column_privilege` показує права на окремі стовпці, яких не видно у `has_table_privilege`.

```sql
-- Крок 6. Користувач з обмеженими правами: адміністратор приймання (рецепція)
\pset pager off
DO $$ BEGIN                                   -- для повторного запуску скрипту
    IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'reception') THEN DROP OWNED BY reception; DROP ROLE reception; END IF;
END $$;
CREATE USER reception WITH PASSWORD 'reception_2026';
GRANT CONNECT ON DATABASE sto TO reception;
GRANT USAGE ON SCHEMA public TO reception;
GRANT SELECT, INSERT, UPDATE ON clients, cars TO reception;                 -- реєстрація клієнтів і авто
GRANT SELECT (order_id, car_id, status, opened_at, complaint) ON repair_orders TO reception;  -- лише окремі стовпці
GRANT SELECT ON v_open_orders_queue TO reception;
GRANT USAGE ON SEQUENCE clients_client_id_seq, cars_car_id_seq TO reception;

\echo '=== Матриця прав reception ==='
SELECT t AS "таблиця",
       has_table_privilege('reception', t, 'SELECT') AS "select",
       has_any_column_privilege('reception', t, 'SELECT') AS "select стовпців",
       has_table_privilege('reception', t, 'INSERT') AS "insert",
       has_table_privilege('reception', t, 'UPDATE') AS "update",
       has_table_privilege('reception', t, 'DELETE') AS "delete"
FROM unnest(ARRAY['clients', 'cars', 'repair_orders', 'payments', 'parts']) t;

\echo '=== Перевірка від імені reception ==='
SET ROLE reception;
SELECT current_user;
INSERT INTO clients (full_name, phone) VALUES ('Ганна Литвин', '+380501230099') RETURNING client_id, full_name;
SELECT order_id, status, opened_at::date FROM repair_orders WHERE status = 'new' ORDER BY order_id LIMIT 2;
SELECT total_amount FROM repair_orders LIMIT 1;            -- стовпця з сумою немає в дозволених
SELECT * FROM payments LIMIT 1;                            -- фінанси закриті
DELETE FROM clients WHERE phone = '+380501230099';         -- видаляти не можна
RESET ROLE;
DELETE FROM clients WHERE phone = '+380501230099';
```

![Права користувача](screenshots/06_user.png)

## Рівень 2

### Крок 7. Оновлюване представлення з правилом (RULE)

Представлення `v_car_owners` поєднує `cars` і `clients`. PostgreSQL не може автоматично оновлювати представлення з JOIN.

Правило `DO INSTEAD` замінює `UPDATE` представлення двома командами:

- пробіг записується в `cars`;
- телефон записується в `clients`.

Зміна марки правилом не передбачена, тому вона ігнорується: `UPDATE 1` повертається, але дані не змінюються. Це показує, що через представлення можна змінювати лише дозволені поля.

```sql
-- Крок 7 (рівень 2). Представлення з двох таблиць, яке можна оновлювати завдяки правилу (RULE)
\set QUIET on
\pset pager off
CREATE OR REPLACE VIEW v_car_owners AS
SELECT a.car_id, a.plate, a.make, a.model, a.mileage_km, c.client_id, c.full_name AS owner, c.phone
FROM cars a JOIN clients c USING (client_id);

-- Представлення з JOIN PostgreSQL не оновлює автоматично. Правило описує, що робити з UPDATE:
-- пробіг змінюється в cars, телефон — у clients; інші стовпці змінювати через представлення не можна.
CREATE OR REPLACE RULE v_car_owners_update AS
ON UPDATE TO v_car_owners
DO INSTEAD (
    UPDATE cars    SET mileage_km = NEW.mileage_km WHERE car_id = OLD.car_id;
    UPDATE clients SET phone = NEW.phone           WHERE client_id = OLD.client_id
);

\set QUIET off
\echo '=== До оновлення ==='
SELECT car_id, plate, make, mileage_km, owner, phone FROM v_car_owners WHERE plate = 'AC0011AA';
-- менеджер приймання вносить новий пробіг і новий номер телефону власника однією командою
UPDATE v_car_owners SET mileage_km = 168500, phone = '+380931112233' WHERE plate = 'AC0011AA';
\echo '=== Після оновлення через представлення ==='
SELECT car_id, plate, make, mileage_km, owner, phone FROM v_car_owners WHERE plate = 'AC0011AA';
\echo '=== Зміни потрапили в базові таблиці ==='
SELECT 'cars' AS "таблиця", mileage_km::text AS "значення" FROM cars WHERE plate = 'AC0011AA'
UNION ALL
SELECT 'clients', phone FROM clients WHERE client_id = (SELECT client_id FROM cars WHERE plate = 'AC0011AA');
\echo '=== Спроба змінити стовпець, який правило не обробляє: марка не змінюється ==='
UPDATE v_car_owners SET make = 'Lada' WHERE plate = 'AC0011AA';
SELECT plate, make FROM v_car_owners WHERE plate = 'AC0011AA';
```

![Правило оновлення](screenshots/07_rule_view.png)

### Крок 8. Тригер валідації

**Тригер `trg_validate_car`** (BEFORE INSERT/UPDATE на `cars`):

- Спершу нормалізує введення: прибирає пробіли й дефіси в номері та VIN, переводить їх у верхній регістр, а марку пише з великої літери. Тому «ac 7171-km» зберігся як `AC7171KM`.
- Потім відхиляє некоректні значення, викликаючи `RAISE EXCEPTION`:
  - рік випуску в майбутньому;
  - VIN із літерами I, O, Q;
  - зменшення пробігу.

**Тригер `trg_validate_payment`** забороняє оплату скасованого наряду та переплату.

```sql
-- Крок 8 (рівень 2). Тригер валідації BEFORE INSERT/UPDATE: нормалізує дані та відхиляє некоректні значення
\set QUIET on
\pset pager off
CREATE OR REPLACE FUNCTION validate_car() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- нормалізація: номер і VIN без пробілів і дефісів, у верхньому регістрі; марка з великої літери
    NEW.plate := upper(regexp_replace(NEW.plate, '[\s-]', '', 'g'));
    NEW.vin   := upper(regexp_replace(NEW.vin,   '[\s-]', '', 'g'));
    NEW.make  := initcap(trim(NEW.make));

    IF NEW.year > EXTRACT(YEAR FROM now()) THEN
        RAISE EXCEPTION 'Рік випуску % ще не настав', NEW.year USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.vin ~ '[IOQ]' THEN
        RAISE EXCEPTION 'VIN % містить заборонені літери I, O або Q', NEW.vin
              USING ERRCODE = 'check_violation', HINT = 'Ймовірно, замість цифр 1 і 0 введено літери';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.mileage_km < OLD.mileage_km THEN
        RAISE EXCEPTION 'Пробіг не може зменшитись: було %, введено %', OLD.mileage_km, NEW.mileage_km
              USING ERRCODE = 'check_violation', HINT = 'Скручування пробігу або помилка введення';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_validate_car BEFORE INSERT OR UPDATE ON cars
FOR EACH ROW EXECUTE FUNCTION validate_car();

-- Друга перевірка: оплата не може перевищувати суму наряду і не приймається за скасований наряд
CREATE OR REPLACE FUNCTION validate_payment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE o repair_orders; v_paid NUMERIC;
BEGIN
    SELECT * INTO o FROM repair_orders WHERE order_id = NEW.order_id;
    IF o.status = 'cancelled' THEN
        RAISE EXCEPTION 'Наряд № % скасовано — оплата неможлива', NEW.order_id;
    END IF;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments WHERE order_id = NEW.order_id;
    IF v_paid + NEW.amount > o.total_amount THEN
        RAISE EXCEPTION 'Переплата за наряд № %: сума % грн, уже сплачено %, внесено %',
              NEW.order_id, o.total_amount, v_paid, NEW.amount;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_validate_payment BEFORE INSERT ON payments
FOR EACH ROW EXECUTE FUNCTION validate_payment();

\set QUIET off
\echo '=== 1. Коректні дані з «брудним» форматом: тригер нормалізує ==='
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES (5, 'wf0xxxgcdx1234567', 'ac 7171-km', '  ford ', 'Kuga', 2019, 87000)
RETURNING car_id, vin, plate, make;
\echo '=== 2. Некоректні дані: тригер відхиляє ==='
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES (5, 'WF0XXXGCDX7654321', 'AC7272KM', 'Ford', 'Kuga', 2031, 0);
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES (5, 'WF0OOOGCDX7654321', 'AC7272KM', 'Ford', 'Kuga', 2020, 0);
UPDATE cars SET mileage_km = 50000 WHERE plate = 'AC7171KM';
INSERT INTO payments (order_id, amount, method) VALUES (15, 100, 'cash');
INSERT INTO payments (order_id, amount, method) VALUES (13, 99999, 'card');
\echo '=== Авто AC7171KM залишилось з коректним пробігом ==='
SELECT plate, mileage_km FROM cars WHERE plate = 'AC7171KM';
```

![Валідація](screenshots/08_validation_trigger.png)

### Крок 9. Система аудиту

Таблиця `audit_log` зберігає:

- тип операції;
- назву таблиці;
- ідентифікатор запису;
- час;
- користувача;
- старі й нові значення у форматі `jsonb`.

Одна функція `audit_changes()` обслуговує чотири таблиці. Назву стовпця первинного ключа вона отримує аргументом тригера `TG_ARGV[0]`, тож не прив'язана до конкретного ключа. Функція має атрибут `SECURITY DEFINER`, тому записує в журнал навіть тоді, коли користувач сам не має прав на `audit_log`.

На скріні показано повний цикл: створення клієнта, авто і наряду, зміна клієнта, скасування і видалення наряду. Для UPDATE окремим запитом виведено лише поля, які змінились.

```sql
-- Крок 9 (рівень 2). Повноцінний журнал змін audit_log для INSERT, UPDATE і DELETE кількох таблиць
\set QUIET on
\pset pager off
CREATE TABLE audit_log (
    audit_id   BIGSERIAL PRIMARY KEY,
    operation  VARCHAR(6)  NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    table_name TEXT        NOT NULL,
    record_id  TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed_by TEXT        NOT NULL DEFAULT current_user,
    old_values JSONB,                 -- рядок до зміни (UPDATE, DELETE)
    new_values JSONB                  -- рядок після зміни (INSERT, UPDATE)
);
CREATE INDEX idx_audit_table_record ON audit_log (table_name, record_id);

-- Універсальна функція: назва стовпця первинного ключа передається аргументом тригера (TG_ARGV[0]),
-- тому одна функція обслуговує таблиці з різними ключами (client_id, car_id, order_id ...)
CREATE OR REPLACE FUNCTION audit_changes() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE v_old JSONB; v_new JSONB;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_old := to_jsonb(OLD); END IF;
    IF TG_OP <> 'DELETE' THEN v_new := to_jsonb(NEW); END IF;
    IF TG_OP = 'UPDATE' AND v_old = v_new THEN RETURN NULL; END IF;     -- нічого не змінилось
    INSERT INTO audit_log (operation, table_name, record_id, changed_by, old_values, new_values)
    VALUES (TG_OP, TG_TABLE_NAME, COALESCE(v_new, v_old) ->> TG_ARGV[0], session_user, v_old, v_new);
    RETURN NULL;
END $$;

CREATE TRIGGER trg_audit_clients AFTER INSERT OR UPDATE OR DELETE ON clients
    FOR EACH ROW EXECUTE FUNCTION audit_changes('client_id');
CREATE TRIGGER trg_audit_cars AFTER INSERT OR UPDATE OR DELETE ON cars
    FOR EACH ROW EXECUTE FUNCTION audit_changes('car_id');
CREATE TRIGGER trg_audit_orders AFTER INSERT OR UPDATE OR DELETE ON repair_orders
    FOR EACH ROW EXECUTE FUNCTION audit_changes('order_id');
CREATE TRIGGER trg_audit_payments AFTER INSERT OR UPDATE OR DELETE ON payments
    FOR EACH ROW EXECUTE FUNCTION audit_changes('payment_id');

-- Демонстрація: повний цикл — новий клієнт, авто, наряд, зміна, видалення
INSERT INTO clients (full_name, phone, email) VALUES ('Роман Дячук', '+380661234321', 'r.diachuk@ukr.net');
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES ((SELECT client_id FROM clients WHERE phone = '+380661234321'), 'TMBJJ7NE1J0123456', 'AC5151AM', 'Skoda', 'Octavia', 2018, 141000);
SELECT create_order((SELECT car_id FROM cars WHERE plate = 'AC5151AM'), 'Заміна ременя ГРМ', 1) AS order_id \gset
UPDATE clients SET email = 'roman.diachuk@gmail.com', discount_pct = 5 WHERE phone = '+380661234321';
CALL cancel_order(:order_id);
DELETE FROM repair_orders WHERE order_id = :order_id;

\set QUIET off
\echo '=== Журнал: тип операції, таблиця, час, користувач ==='
SELECT audit_id, operation, table_name, record_id, changed_at::time(0) AS "час", changed_by FROM audit_log ORDER BY audit_id;
\echo '=== UPDATE клієнта: лише змінені поля (старе → нове) ==='
SELECT key AS "поле", old_values -> key AS "було", new_values -> key AS "стало"
FROM audit_log, jsonb_object_keys(new_values) key
WHERE table_name = 'clients' AND operation = 'UPDATE' AND old_values -> key IS DISTINCT FROM new_values -> key;
\echo '=== DELETE: видалений наряд зберігся в журналі повністю ==='
SELECT jsonb_pretty(old_values) FROM audit_log WHERE table_name = 'repair_orders' AND operation = 'DELETE';
```

![Журнал аудиту](screenshots/09_audit.png)

### Крок 10. Часткові індекси

| Індекс | Що містить |
|---|---|
| `idx_orders_open_partial` | лише незакриті наряди (501 з 200 тис.) |
| `idx_orders_big_partial` | наряди дорожчі за 3000 грн |

Результати:

- Запит черги без часткового індексу використовував повний індекс `idx_repair_orders_opened` і відкинув 199 412 рядків: 112,3 мс. З частковим індексом той самий запит виконано за 0,26 мс.
- Частковий індекс займає 32 КБ, а повний на тому самому стовпці — 4408 КБ.
- Індекс застосовується лише тоді, коли умова запиту входить в умову індексу. Для `total_amount > 3100` це так, а для `> 1000` — ні.

```sql
-- Крок 10 (рівень 2). Часткові індекси для запитів з постійною умовою WHERE
\set QUIET on
\pset pager off
\set QUIET off
\echo '=== Запит черги відкритих нарядів БЕЗ часткового індексу ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF)
SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at LIMIT 20;

-- Відкритих нарядів лише ~0,3 %, тож індексувати всі 200 тис. рядків немає сенсу
CREATE INDEX idx_orders_open_partial ON repair_orders (opened_at)
WHERE status IN ('new', 'in_progress', 'waiting_parts');
-- Дорогі ремонти (понад 3000 грн, ~16 % нарядів) — для звіту менеджера про великі чеки
CREATE INDEX idx_orders_big_partial ON repair_orders (total_amount DESC)
WHERE total_amount > 3000;
ANALYZE repair_orders;

\echo '=== Той самий запит З частковим індексом ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF)
SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at LIMIT 20;

\echo '=== Великі чеки: індекс використовується, бо умова запиту входить в умову індексу ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF)
SELECT order_id, total_amount FROM repair_orders WHERE total_amount > 3100 ORDER BY total_amount DESC LIMIT 5;
\echo '=== А для total_amount > 1000 індекс непридатний (умова ширша за умову індексу) ==='
EXPLAIN (COSTS OFF) SELECT order_id FROM repair_orders WHERE total_amount > 1000 ORDER BY total_amount DESC LIMIT 5;

\echo '=== Розмір часткових індексів порівняно з повним індексом на тому самому стовпці (idx_repair_orders_opened з кроку 3) ==='
SELECT indexrelname AS "індекс", pg_size_pretty(pg_relation_size(indexrelid)) AS "розмір",
       (SELECT reltuples::bigint FROM pg_class WHERE oid = indexrelid) AS "рядків в індексі"
FROM pg_stat_user_indexes
WHERE indexrelname IN ('idx_orders_open_partial', 'idx_orders_big_partial', 'idx_repair_orders_opened') ORDER BY 2;
```

![Часткові індекси](screenshots/10_partial_indexes.png)

### Резервне копіювання та відновлення

Скрипт `backup.sh` створює дві копії:

- **custom-формат** (`-Fc`, стиснений): відновлюється командою `pg_restore`, можна вибрати окремі об'єкти й відновлювати в кілька потоків;
- **SQL** (`.sql.gz`): звичайний текстовий скрипт.

Скрипт `restore_check.sh` відновлює копію в нову базу `sto_restore` і порівнює кількість рядків з робочою базою. Усі значення збіглися.

```bash
#!/usr/bin/env bash
# Резервне копіювання БД sto двома способами: custom-формат (стиснений, для pg_restore) і звичайний SQL.
set -euo pipefail
cd "$(dirname "$0")/.."
stamp=$(date +%Y%m%d_%H%M)
docker compose exec -T db pg_dump -U postgres -d sto -Fc -f /backups/sto_$stamp.dump
docker compose exec -T db sh -c "pg_dump -U postgres -d sto --no-owner | gzip > /backups/sto_$stamp.sql.gz"
ls -lh backups/sto_$stamp.*
```

```bash
#!/usr/bin/env bash
# Відновлення копії в нову базу sto_restore і порівняння кількості рядків з робочою базою.
# Запуск: bash scripts/restore_check.sh backups/sto_YYYYMMDD_HHMM.dump
set -euo pipefail
cd "$(dirname "$0")/.."
file=$(basename "${1:?Вкажіть файл копії}")
docker compose exec -T db dropdb -U postgres --if-exists sto_restore
docker compose exec -T db createdb -U postgres sto_restore
docker compose exec -T db pg_restore -U postgres -d sto_restore --no-owner --jobs 2 "/backups/$file"
q="SELECT 'clients' t, COUNT(*) FROM clients UNION ALL SELECT 'cars', COUNT(*) FROM cars
   UNION ALL SELECT 'repair_orders', COUNT(*) FROM repair_orders UNION ALL SELECT 'payments', COUNT(*) FROM payments
   UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log"
for db in sto sto_restore; do
  echo "== $db"; docker compose exec -T db psql -U postgres -d $db -tAF ' = ' -c "$q"
done
```

![Резервна копія і перевірка відновлення](screenshots/10b_backup_restore.png)

## Рівень 3

### Крок 11. Матеріалізоване представлення з автоматичним оновленням

`mv_monthly_revenue` зберігає готові підсумки оплат по місяцях. Читання з нього заняло 1,6 мс, а та сама агрегація по таблиці оплат — 15 мс.

Як налаштовано оновлення:

- Унікальний індекс за місяцем дає змогу оновлювати представлення через `REFRESH … CONCURRENTLY`, тобто не блокуючи читачів.
- Тригер `FOR EACH STATEMENT` на `payments` запускає оновлення один раз на команду, а не на кожен рядок.

Після закриття наряду № 12 функцією `close_order` у поточному місяці стало на одну оплату більше без ручного оновлення.

```sql
-- Крок 11 (рівень 3). Матеріалізоване представлення з агрегатами та автоматичне оновлення тригером
\set QUIET on
\pset pager off
CREATE MATERIALIZED VIEW mv_monthly_revenue AS
SELECT date_trunc('month', p.paid_at)::date         AS month,
       COUNT(*)                                     AS payments,
       SUM(p.amount)                                AS revenue,
       ROUND(AVG(p.amount), 2)                      AS avg_check,
       COUNT(*) FILTER (WHERE p.method = 'cash')    AS cash_payments
FROM payments p
GROUP BY 1;
-- унікальний індекс потрібен для REFRESH ... CONCURRENTLY (оновлення без блокування читачів)
CREATE UNIQUE INDEX idx_mv_monthly_revenue ON mv_monthly_revenue (month);

\set QUIET off
\echo '=== Швидкість: агрегування 195 тис. оплат проти читання готового результату ==='
\timing on
SELECT date_trunc('month', paid_at)::date AS month, SUM(amount) FROM payments
WHERE paid_at >= date_trunc('month', now()) - INTERVAL '2 months' GROUP BY 1 ORDER BY 1;
SELECT month, revenue FROM mv_monthly_revenue WHERE month >= date_trunc('month', now()) - INTERVAL '2 months' ORDER BY 1;
\timing off

-- Тригер на рівні оператора (FOR EACH STATEMENT): одне оновлення на команду, а не на кожен рядок
CREATE OR REPLACE FUNCTION refresh_monthly_revenue() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_monthly_revenue;
    RETURN NULL;
END $$;
CREATE TRIGGER trg_refresh_monthly_revenue
AFTER INSERT OR UPDATE OR DELETE ON payments
FOR EACH STATEMENT EXECUTE FUNCTION refresh_monthly_revenue();

\echo '=== Поточний місяць до нової оплати ==='
SELECT * FROM mv_monthly_revenue WHERE month = date_trunc('month', now())::date;
-- закриваємо наряд № 12: функція close_order вставляє оплату → тригер оновлює представлення
SELECT close_order(12, 'cash') AS "сплачено";
\echo '=== Після оплати представлення оновилось автоматично ==='
SELECT * FROM mv_monthly_revenue WHERE month = date_trunc('month', now())::date;
```

![Матеріалізоване представлення](screenshots/11_matview.png)

### Крок 12. Каскадні тригери

Одна команда `INSERT` у `payments` запускає ланцюжок з чотирьох тригерів на трьох таблицях:

1. `trg_cascade_payment`: якщо оплата покриває суму наряду з урахуванням знижки, наряд закривається.
2. `trg_cascade_order_done`: наряд перейшов у `done`, тож сума додається до накопичень клієнта, а лічильник візитів збільшується.
3. `trg_cascade_loyalty` (BEFORE): накопичення перевищили 15 тис. грн, тому знижка зростає до 5 % (від 30 тис. — до 10 %).
4. `trg_cascade_notify`: знижка зросла, тож створюється сповіщення клієнту.

Кожна ланка виводить `NOTICE`, тому на скріні видно порядок спрацювання.

Цікавий момент: тригер 4 спершу не спрацьовував. Він був оголошений як `AFTER UPDATE OF discount_pct`, а умова `OF стовпець` перевіряє стовпці самої команди UPDATE. Знижку ж змінює BEFORE-тригер, а не команда. Тому тригер оголошено без `OF`, а саму перевірку перенесено в `WHEN (NEW.discount_pct > OLD.discount_pct)`.

```sql
-- Крок 12 (рівень 3). Каскадні тригери: оплата → закриття наряду → накопичення клієнта → знижка → сповіщення
\set QUIET on
\pset pager off
ALTER TABLE clients ADD COLUMN total_spent NUMERIC(12,2) NOT NULL DEFAULT 0,
                    ADD COLUMN visits      INTEGER       NOT NULL DEFAULT 0;
-- початкові значення з історії оплат (історичне заповнення — без тригерів аудиту)
SET session_replication_role = replica;
UPDATE clients c SET total_spent = s.sum, visits = s.cnt
FROM (SELECT a.client_id, SUM(p.amount) AS sum, COUNT(DISTINCT o.order_id) AS cnt
      FROM payments p JOIN repair_orders o USING (order_id) JOIN cars a USING (car_id) GROUP BY a.client_id) s
WHERE s.client_id = c.client_id;
SET session_replication_role = DEFAULT;

CREATE TABLE client_notifications (
    notification_id SERIAL PRIMARY KEY,
    client_id       INTEGER     NOT NULL REFERENCES clients(client_id),
    message         TEXT        NOT NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Рівень 1 каскаду: оплата повністю покриває суму наряду → наряд закривається
CREATE OR REPLACE FUNCTION cascade_payment_closes_order() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_paid NUMERIC; o repair_orders; v_disc SMALLINT;
BEGIN
    SELECT * INTO o FROM repair_orders WHERE order_id = NEW.order_id;
    SELECT c.discount_pct INTO v_disc FROM cars a JOIN clients c USING (client_id) WHERE a.car_id = o.car_id;
    SELECT SUM(amount) INTO v_paid FROM payments WHERE order_id = NEW.order_id;
    IF o.status NOT IN ('done', 'cancelled') AND v_paid >= ROUND(o.total_amount * (100 - v_disc) / 100, 2) THEN
        RAISE NOTICE '[1] Оплата % грн покриває наряд № % — закриваю наряд', v_paid, o.order_id;
        UPDATE repair_orders SET status = 'done', closed_at = now() WHERE order_id = o.order_id;
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER trg_cascade_payment AFTER INSERT ON payments
FOR EACH ROW EXECUTE FUNCTION cascade_payment_closes_order();

-- Рівень 2: наряд перейшов у статус done → оновлюються накопичення клієнта
CREATE OR REPLACE FUNCTION cascade_order_done() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_client INTEGER; v_paid NUMERIC;
BEGIN
    SELECT client_id INTO v_client FROM cars WHERE car_id = NEW.car_id;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments WHERE order_id = NEW.order_id;
    RAISE NOTICE '[2] Наряд № % виконано — додаю % грн до витрат клієнта № %', NEW.order_id, v_paid, v_client;
    UPDATE clients SET total_spent = total_spent + v_paid, visits = visits + 1 WHERE client_id = v_client;
    RETURN NULL;
END $$;
CREATE TRIGGER trg_cascade_order_done AFTER UPDATE OF status ON repair_orders
FOR EACH ROW WHEN (NEW.status = 'done' AND OLD.status <> 'done')
EXECUTE FUNCTION cascade_order_done();

-- Рівень 3: програма лояльності — знижка за сумою витрат (BEFORE: змінюємо рядок до запису)
CREATE OR REPLACE FUNCTION cascade_loyalty_discount() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_new SMALLINT;
BEGIN
    v_new := CASE WHEN NEW.total_spent >= 30000 THEN 10 WHEN NEW.total_spent >= 15000 THEN 5 ELSE 0 END;
    IF v_new > NEW.discount_pct THEN
        RAISE NOTICE '[3] Витрати клієнта % грн — знижку підвищено з % до % %%', NEW.total_spent, NEW.discount_pct, v_new;
        NEW.discount_pct := v_new;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER trg_cascade_loyalty BEFORE UPDATE OF total_spent ON clients
FOR EACH ROW EXECUTE FUNCTION cascade_loyalty_discount();

-- Рівень 4: знижка змінилась → сповіщення клієнту
CREATE OR REPLACE FUNCTION cascade_notify_client() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO client_notifications (client_id, message)
    VALUES (NEW.client_id, format('%s, дякуємо, що обираєте АвтоДрайв! Ваша постійна знижка тепер %s %%.',
                                  NEW.full_name, NEW.discount_pct));
    RAISE NOTICE '[4] Сповіщення для клієнта № % створено', NEW.client_id;
    RETURN NULL;
END $$;
-- без «OF discount_pct»: знижку змінює BEFORE-тригер, а не сама команда UPDATE, тому умову перевіряє WHEN
CREATE TRIGGER trg_cascade_notify AFTER UPDATE ON clients
FOR EACH ROW WHEN (NEW.discount_pct > OLD.discount_pct)
EXECUTE FUNCTION cascade_notify_client();

\set QUIET off
\echo '=== Клієнт наряду № 13 до оплати ==='
SELECT c.client_id, c.full_name, c.total_spent, c.visits, c.discount_pct, o.order_id, o.status, o.total_amount
FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 13;
-- щоб показати підвищення знижки, клієнт уже має близько 14 тис. грн витрат за минулі роки
UPDATE clients SET total_spent = 13800 WHERE client_id = (SELECT a.client_id FROM repair_orders o JOIN cars a USING (car_id) WHERE o.order_id = 13);

\echo '=== Одна команда INSERT у payments запускає весь ланцюжок ==='
INSERT INTO payments (order_id, amount, method) VALUES (13, 1500, 'card');

\echo '=== Результат каскаду ==='
SELECT c.client_id, c.full_name, c.total_spent, c.visits, c.discount_pct, o.order_id, o.status, o.closed_at::time(0)
FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 13;
SELECT * FROM client_notifications;
```

![Каскадні тригери](screenshots/12_cascade_triggers.png)

### Крок 13. Ієрархія ролей

| Роль | Права | Користувач |
|---|---|---|
| `sto_reader` | читання таблиць і представлень | `olha_viewer` — бухгалтер-аналітик |
| `sto_moderator` | усе від `sto_reader` + додавання і зміна клієнтів, авто, нарядів; лише додавання оплат; виклик `create_order`, `close_order` | `ivan_master` — майстер-приймальник |
| `sto_admin` | усе від `sto_moderator` + повні права на всі таблиці, `CREATE`, `CREATEROLE`, видача ролі модератора іншим (`WITH ADMIN OPTION`) | `petro_admin` — адміністратор БД |

Особливості налаштування:

- Групові ролі мають `NOLOGIN`: вони лише збирають права. Права успадковуються, бо одна роль входить до іншої (`GRANT sto_reader TO sto_moderator`).
- Ефективні права показано матрицею `\crosstabview` (R — читання, I — вставка, U — зміна, D — видалення).
- Перевірка через `SET ROLE` підтверджує: читач не може змінювати авто, модератор не може видаляти оплати, адміністратор видає і забирає роль.

```sql
-- Крок 13 (рівень 3). Ієрархія ролей: читач → модератор → адміністратор
\set QUIET on
\pset pager off
-- групові ролі без входу (NOLOGIN); права успадковуються знизу вгору через GRANT роль TO роль
CREATE ROLE sto_reader NOLOGIN;
GRANT CONNECT ON DATABASE sto TO sto_reader;
GRANT USAGE ON SCHEMA public TO sto_reader;
GRANT SELECT ON clients, cars, services, parts, repair_orders, order_services, order_parts,
                v_car_service_card, v_open_orders_queue, mv_monthly_revenue TO sto_reader;

CREATE ROLE sto_moderator NOLOGIN;
GRANT sto_reader TO sto_moderator;                                    -- усе, що може читач
GRANT INSERT, UPDATE ON clients, cars, repair_orders, order_services, order_parts TO sto_moderator;
GRANT SELECT, INSERT ON payments TO sto_moderator;                    -- приймає оплати, але не змінює їх
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO sto_moderator;
GRANT EXECUTE ON FUNCTION create_order(INTEGER, TEXT, INTEGER), close_order(INTEGER, VARCHAR) TO sto_moderator;

CREATE ROLE sto_admin NOLOGIN CREATEROLE;
GRANT sto_moderator TO sto_admin WITH ADMIN OPTION;                   -- може видавати роль модератора іншим
GRANT ALL ON ALL TABLES IN SCHEMA public TO sto_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO sto_admin;
GRANT CREATE ON SCHEMA public TO sto_admin;

-- облікові записи працівників
CREATE USER olha_viewer  WITH PASSWORD 'view_2026';   GRANT sto_reader    TO olha_viewer;   -- бухгалтер-аналітик
CREATE USER ivan_master  WITH PASSWORD 'master_2026'; GRANT sto_moderator TO ivan_master;   -- майстер-приймальник
CREATE USER petro_admin  WITH PASSWORD 'admin_2026';  GRANT sto_admin     TO petro_admin;   -- адміністратор БД

\set QUIET off
\echo '=== Дерево ролей ==='
SELECT r.rolname AS "користувач / роль", string_agg(g.rolname, ', ') AS "входить до"
FROM pg_roles r JOIN pg_auth_members m ON m.member = r.oid JOIN pg_roles g ON g.oid = m.roleid
WHERE r.rolname LIKE 'sto_%' OR r.rolname IN ('olha_viewer', 'ivan_master', 'petro_admin')
GROUP BY r.rolname ORDER BY 1;

\echo '=== Ефективні права (з урахуванням успадкування) ==='
SELECT u AS "користувач", t AS "таблиця",
       CASE WHEN has_table_privilege(u, t, 'SELECT') THEN 'R' ELSE '-' END ||
       CASE WHEN has_table_privilege(u, t, 'INSERT') THEN 'I' ELSE '-' END ||
       CASE WHEN has_table_privilege(u, t, 'UPDATE') THEN 'U' ELSE '-' END ||
       CASE WHEN has_table_privilege(u, t, 'DELETE') THEN 'D' ELSE '-' END AS "права"
FROM unnest(ARRAY['olha_viewer', 'ivan_master', 'petro_admin']) u,
     unnest(ARRAY['clients', 'repair_orders', 'payments', 'audit_log']) t
ORDER BY 1, 2 \crosstabview "користувач" "таблиця" "права"

\echo '=== Перевірка дій ==='
SET ROLE olha_viewer;
SELECT COUNT(*) AS "читач бачить наряди" FROM repair_orders;
UPDATE cars SET mileage_km = mileage_km WHERE car_id = 1;
SET ROLE ivan_master;
SELECT create_order(1, 'Діагностика підвіски', 1) AS "модератор відкрив наряд";
DELETE FROM payments WHERE payment_id = 1;
SET ROLE petro_admin;
SELECT COUNT(*) AS "адміністратор читає журнал" FROM audit_log;
GRANT sto_moderator TO olha_viewer;          -- адміністратор підвищує права бухгалтера
REVOKE sto_moderator FROM olha_viewer;
RESET ROLE;
```

![Ролі](screenshots/13_roles.png)

### Крок 14. Процедура обслуговування

Процедура `maintain_database(p_dead_ratio)` проходить по всіх таблицях і для кожної:

- оновлює статистику командою `ANALYZE`;
- якщо «мертвих» версій рядків більше за поріг (10 %), перебудовує індекси командою `REINDEX TABLE`;
- записує в `maintenance_log`, що зроблено, розмір індексів до і після та тривалість.

Перевірка: після двох масових оновлень таблиці `cars` її індекси розрослися до 11 МБ. Після перебудови вони займають 4,6 МБ.

`VACUUM` не можна виконати в процедурі, бо він не працює в транзакції. Тому повний цикл обслуговування запускає `scripts/maintenance.sh`: спочатку утиліта `vacuumdb`, потім процедура. Скрипт можна додати в cron.

```sql
-- Крок 14 (рівень 3). Збережена процедура автоматизованого обслуговування: статистика і перебудова індексів
\pset pager off
CREATE TABLE maintenance_log (
    log_id       SERIAL PRIMARY KEY,
    table_name   TEXT        NOT NULL,
    operation    TEXT        NOT NULL,
    dead_tuples  BIGINT,
    index_before TEXT,
    index_after  TEXT,
    duration_ms  NUMERIC(10,1),
    executed_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- p_dead_ratio — частка «мертвих» рядків, після якої індекси таблиці перебудовуються.
-- VACUUM всередині процедури виконати не можна (працює лише поза транзакцією) — його запускає scripts/maintenance.sh
CREATE OR REPLACE PROCEDURE maintain_database(p_dead_ratio NUMERIC DEFAULT 0.1)
LANGUAGE plpgsql AS $$
DECLARE
    t RECORD; v_start TIMESTAMPTZ; v_before BIGINT; v_op TEXT;
BEGIN
    FOR t IN SELECT relname, n_live_tup, n_dead_tup FROM pg_stat_user_tables WHERE schemaname = 'public' ORDER BY relname
    LOOP
        v_start := clock_timestamp();
        v_before := pg_indexes_size(t.relname::regclass);
        EXECUTE format('ANALYZE %I', t.relname);                         -- оновлення статистики планувальника
        v_op := 'ANALYZE';
        IF t.n_dead_tup > 1000 AND t.n_dead_tup > p_dead_ratio * GREATEST(t.n_live_tup, 1) THEN
            EXECUTE format('REINDEX TABLE %I', t.relname);               -- перебудова «роздутих» індексів
            v_op := 'ANALYZE + REINDEX';
        END IF;
        INSERT INTO maintenance_log (table_name, operation, dead_tuples, index_before, index_after, duration_ms)
        VALUES (t.relname, v_op, t.n_dead_tup, pg_size_pretty(v_before),
                pg_size_pretty(pg_indexes_size(t.relname::regclass)),
                EXTRACT(EPOCH FROM clock_timestamp() - v_start) * 1000);
    END LOOP;
    RAISE NOTICE 'Обслуговування завершено: оброблено % таблиць',
        (SELECT COUNT(*) FROM pg_stat_user_tables WHERE schemaname = 'public');
END $$;

-- імітуємо інтенсивну роботу: масове оновлення пробігу створює «мертві» версії рядків і роздуває індекси
SET session_replication_role = replica;                -- без тригерів аудиту для швидкості
UPDATE cars SET mileage_km = mileage_km + 1;
UPDATE cars SET mileage_km = mileage_km - 1;
SET session_replication_role = DEFAULT;
SELECT pg_stat_force_next_flush();
SELECT relname, n_live_tup, n_dead_tup, pg_size_pretty(pg_indexes_size(relid)) AS "індекси"
FROM pg_stat_user_tables WHERE relname = 'cars';

CALL maintain_database();
SELECT table_name, operation, dead_tuples, index_before, index_after, duration_ms
FROM maintenance_log WHERE dead_tuples > 0 OR operation LIKE '%REINDEX%' ORDER BY log_id;
```

![Процедура обслуговування](screenshots/14_maintenance.png)

```bash
#!/usr/bin/env bash
# Повне обслуговування: VACUUM (поза транзакцією, утиліта vacuumdb) + процедура maintain_database().
# Запуск: bash scripts/maintenance.sh   (можна додати в cron, наприклад щонеділі о 03:00)
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose exec -T db vacuumdb -U postgres -d sto --analyze-in-stages --quiet
docker compose exec -T db psql -U postgres -d sto -c "CALL maintain_database()"
```

![Скрипт обслуговування](screenshots/14b_maintenance_script.png)

### Крок 15. Моніторинг продуктивності

Скрипт `scripts/monitor.sh` формує звіт з п'яти розділів:

1. використання кожного індексу;
2. індекси, які жодного разу не використовувались (кандидати на видалення);
3. таблиці, що найчастіше читаються послідовним скануванням;
4. частка звернень до даних, обслужених з кешу;
5. найповільніші запити на читання за даними `pg_stat_statements`.

```sql
-- Крок 15 (рівень 3). Моніторинг продуктивності (запускається скриптом scripts/monitor.sh)
\pset pager off
\echo '======== 1. Використання індексів (скільки разів кожен індекс застосовувався) ========'
SELECT relname AS "таблиця", indexrelname AS "індекс", idx_scan AS "сканувань",
       idx_tup_fetch AS "рядків отримано", pg_size_pretty(pg_relation_size(indexrelid)) AS "розмір"
FROM pg_stat_user_indexes WHERE schemaname = 'public' AND relname NOT LIKE 'mv_%'
ORDER BY idx_scan DESC LIMIT 12;

\echo '======== 2. Індекси, які жодного разу не використовувались (кандидати на видалення) ========'
SELECT relname AS "таблиця", indexrelname AS "індекс", pg_size_pretty(pg_relation_size(i.indexrelid)) AS "розмір"
FROM pg_stat_user_indexes i JOIN pg_index x USING (indexrelid)
WHERE idx_scan = 0 AND NOT x.indisunique AND schemaname = 'public'
ORDER BY pg_relation_size(i.indexrelid) DESC;

\echo '======== 3. Таблиці, які частіше читаються послідовним скануванням ========'
SELECT relname AS "таблиця", seq_scan, idx_scan,
       ROUND(100.0 * idx_scan / NULLIF(seq_scan + idx_scan, 0), 1) AS "% через індекс", n_live_tup AS "рядків"
FROM pg_stat_user_tables WHERE n_live_tup > 1000 ORDER BY seq_scan DESC;

\echo '======== 4. Частка звернень, обслужених з кешу (норма > 99 %) ========'
SELECT datname, ROUND(100.0 * blks_hit / NULLIF(blks_hit + blks_read, 0), 2) AS "cache hit, %"
FROM pg_stat_database WHERE datname = current_database();

\echo '======== 5. П’ять найповільніших запитів на читання (середній час) (pg_stat_statements) ========'
SELECT calls AS "викликів", ROUND(mean_exec_time::numeric, 2) AS "сер., мс", ROUND(max_exec_time::numeric, 2) AS "макс., мс",
       left(regexp_replace(query, '\s+', ' ', 'g'), 70) AS "запит"
FROM pg_stat_statements
WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
  AND query ~* '^\s*(select|with)' AND query NOT ILIKE '%pg_stat%' AND query NOT ILIKE '%pg_catalog%'
ORDER BY mean_exec_time DESC LIMIT 5;
```

```bash
#!/usr/bin/env bash
# Моніторинг продуктивності БД СТО: використання індексів, послідовні сканування, кеш, повільні запити.
# Запуск з папки лабораторної:  bash scripts/monitor.sh
set -euo pipefail
cd "$(dirname "$0")/.."
echo "Звіт моніторингу БД sto — $(date '+%d.%m.%Y %H:%M:%S')"
docker compose exec -T db psql -U postgres -d sto -f /sql/15_monitoring.sql
```

![Моніторинг](screenshots/15_monitoring.png)

Що показав звіт:

- `payments` читається через індекс лише в 12,5 % звернень. Це очікувано, бо звіти по оплатах обробляють великі діапазони.
- Кеш обслуговує 99,7 % звернень.
- Невикористаних індексів немає: кожен створений індекс знадобився хоча б одному запиту.

## Висновки

1. **Індекси на зовнішніх ключах.** `EXPLAIN ANALYZE` показав головну проблему бази з ЛР4: зовнішні ключі не мали індексів. Через це кожне з'єднання з нарядами читало всі 200 тис. рядків. Індекси на `car_id` і `client_id` прискорили історію клієнта у 43 рази. Індекси на датах прискорили звітні запити приблизно вдвічі. Подальшу оптимізацію звітів дає матеріалізоване представлення, а не нові індекси.
2. **Часткові індекси** найкорисніші для невеликої підмножини даних з постійною умовою. Черга відкритих нарядів (0,25 % рядків) прискорилась у 400 разів, а індекс займає 32 КБ замість 4,4 МБ.
3. **Автоматизація в базі.** Тригери й представлення переносять правила в саму базу:
   - нормалізація і валідація введення;
   - журнал змін;
   - програма лояльності;
   - автоматичне оновлення підсумків.

   Ці правила виконуються незалежно від того, з якого застосунку прийшла зміна.
4. **Права доступу.** Ієрархія ролей і права на рівні стовпців дають кожному працівнику рівно стільки доступу, скільки потрібно для роботи.

Рекомендації:

- запускати `scripts/maintenance.sh` і `scripts/monitor.sh` за розкладом;
- періодично переглядати невикористані індекси;
- для великої бази налаштувати безперервне архівування WAL (point-in-time recovery).

## Відповіді на контрольні запитання

1. **EXPLAIN і EXPLAIN ANALYZE.**
   - `EXPLAIN` лише будує план і показує оцінки вартості та кількості рядків, не виконуючи запит. Це безпечно навіть для `DELETE` і швидко.
   - `EXPLAIN ANALYZE` реально виконує запит і додає фактичний час та кількість рядків кожного вузла. Тоді видно, де оцінки планувальника розходяться з дійсністю.
   - Для змінювальних запитів `ANALYZE` виконують у транзакції з `ROLLBACK`.
2. **Типи індексів.**
   - **B-tree** — за замовчуванням: рівність, діапазони, сортування (дати оплат, ключі).
   - **Hash** — лише рівність.
   - **GIN** — масиви, `jsonb`, повнотекстовий пошук, триграми для `ILIKE '%…%'`.
   - **GiST** — геометрія, діапазони, найближчі сусіди.
   - **SP-GiST** — нерівномірні структури (IP-адреси, префікси).
   - **BRIN** — дуже великі таблиці, де дані фізично впорядковані (журнали за часом). Індекс крихітний, але менш точний.
3. **Часткові індекси.** Це індекси лише на рядки, що задовольняють умову `WHERE`. Найбільший виграш вони дають, коли запити постійно звертаються до малої частини таблиці: незакриті наряди, активні записи, дорогі замовлення. Індекс менший, швидше оновлюється, і його частіше вдається тримати в пам'яті.
4. **VIEW і MATERIALIZED VIEW.**
   - Звичайне представлення — збережений запит, що виконується при кожному зверненні. Дані завжди актуальні (`v_open_orders_queue`).
   - Матеріалізоване зберігає результат фізично, тому читається миттєво. Його треба оновлювати (`REFRESH`), і між оновленнями дані можуть бути застарілими (`mv_monthly_revenue` для звітів).
5. **Тригери.** Тригер спрацьовує на подію (INSERT, UPDATE, DELETE, TRUNCATE) для кожного рядка або один раз на оператор.
   - `BEFORE` виконується до запису. Він може змінити `NEW` або скасувати операцію: валідація, нормалізація.
   - `AFTER` виконується після запису і бачить остаточні дані: журнал, каскадні дії.
   - `INSTEAD OF` (лише для представлень) замінює операцію власною логікою.
6. **Обмеження прав.**
   - **Навіщо:** принцип мінімальних привілеїв зменшує шкоду від помилок, зламаного облікового запису чи SQL-ін'єкції та захищає персональні й фінансові дані.
   - **Рівні гранулярності в PostgreSQL:** кластер (атрибути ролі), база (`CONNECT`, `CREATE`), схема, таблиця, стовпець (крок 6), рядок (Row Level Security), функція, послідовність.
7. **Логічне і фізичне резервне копіювання.**
   - **Логічне** (`pg_dump`) зберігає SQL-команди або дані в переносному форматі. Підходить для іншої версії PostgreSQL, вибіркового відновлення таблиць, невеликих баз. Повільне для великих баз, а відновлення без WAL — лише на момент копії.
   - **Фізичне** (`pg_basebackup`, копія каталогу даних + WAL) швидке, підтримує відновлення на будь-який момент. Проте копія прив'язана до версії й платформи і відновлюється лише цілий кластер.
8. **Каскадні тригери.** Тригер, який змінює дані в іншій таблиці, запускає тригери тієї таблиці, і так утворюється ланцюжок. Приклад з роботи: оплата → закриття наряду → накопичення клієнта → знижка → сповіщення. Такі ланцюжки потрібні, коли одна бізнес-подія має узгоджено змінити кілька таблиць.
9. **Вплив індексів на зміну даних.** Кожен INSERT, а також UPDATE і DELETE, що зачіпають індексовані стовпці, мусить оновити всі відповідні індекси. Надмірна індексація шкодить так:
   - сповільнює запис;
   - збільшує розмір бази і обсяг WAL;
   - витісняє корисні дані з кешу;
   - ускладнює вибір плану.

   Тому невикористані індекси видаляють (розділ 2 моніторингу).
10. **Point-in-time recovery.** Це відновлення бази на довільний момент у минулому, наприклад за хвилину до помилкового `DELETE`. Потрібні такі компоненти:
    - базова фізична копія (`pg_basebackup`);
    - безперервне архівування журналу транзакцій: `wal_level = replica`, `archive_mode = on`, `archive_command`;
    - під час відновлення — `restore_command` і цільовий момент `recovery_target_time`.

    PostgreSQL відтворює зміни з архіву WAL поверх базової копії до заданого моменту.
