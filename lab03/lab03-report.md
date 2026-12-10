# Звіт з лабораторної роботи 3. Модифікація даних та транзакції

**Виконав:** Козачук Максим
**Група:** ІПЗ-31
**Варіант:** Система управління бібліотекою
**Рівень:** 3

## Мета роботи

Здобути практичні навички безпечної модифікації даних у реляційних базах даних, опанувати механізми транзакцій для забезпечення цілісності даних, навчитися працювати з обмеженнями цілісності та каскадними операціями при зміні взаємопов'язаних записів.

## Середовище

PostgreSQL 17 у Docker-контейнері, консольний клієнт psql. Усі кроки оформлено як окремі SQL-файли в папці `sql/`, тому роботу можна повністю відтворити на Windows, macOS або Linux:

```bash
docker compose up -d                                              # PostgreSQL + планувальник
docker compose exec db psql -U postgres -d library_lab3 -f /sql/01_schema.sql
docker compose exec db psql -U postgres -d library_lab3 -f /sql/02_data.sql
# ... і так далі по порядку номерів файлів
```

```yaml
# ЛР3 — бібліотека: PostgreSQL 17 + планувальник відкладених операцій.
# Запуск:  docker compose up -d
# Консоль: docker compose exec db psql -U postgres -d library_lab3
services:
  db:
    image: postgres:17-alpine
    container_name: lab3_db
    environment:
      POSTGRES_DB: library_lab3
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres       # навчальний пароль
      TZ: Europe/Kyiv
      PGTZ: Europe/Kyiv
    ports:
      - "5433:5432"
    volumes:
      - pgdata:/var/lib/postgresql/data
      - ./sql:/sql:ro,z
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "postgres", "-d", "library_lab3"]
      interval: 3s
      retries: 20

  # Рівень 3, крок 2: кожні 15 секунд викликає процедуру, що виконує відкладені операції,
  # час яких настав (аналог cron усередині Docker, працює однаково на Windows, macOS і Linux).
  scheduler:
    image: postgres:17-alpine
    container_name: lab3_scheduler
    depends_on:
      db:
        condition: service_healthy
    environment:
      PGPASSWORD: postgres
    command: >
      sh -c 'while true; do
               psql -h db -U postgres -d library_lab3 -qtAc "CALL run_due_jobs()" 2>/dev/null;
               sleep 15;
             done'

volumes:
  pgdata:
```

Контейнер `scheduler` потрібен для рівня 3 (відкладені операції, крок 2).

## Виконання роботи

### Рівень 1. Базові операції модифікації

#### Крок 1. Створення структури бази даних

Чотири таблиці: автори, книги, читачі та видачі.

```sql
-- Рівень 1, крок 1. Структура бази даних бібліотеки з обмеженнями цілісності
DROP TABLE IF EXISTS loans, readers, books, authors CASCADE;

-- Автори
CREATE TABLE authors (
    author_id   SERIAL PRIMARY KEY,
    full_name   VARCHAR(100) NOT NULL,
    birth_year  SMALLINT CHECK (birth_year BETWEEN 1000 AND EXTRACT(YEAR FROM CURRENT_DATE)),
    country     VARCHAR(50)  NOT NULL DEFAULT 'Україна',
    CONSTRAINT uq_author UNIQUE (full_name, birth_year)          -- один автор не дублюється
);

-- Книги: кількість примірників і доступних примірників контролюється CHECK
CREATE TABLE books (
    book_id       SERIAL PRIMARY KEY,
    isbn          VARCHAR(17)  NOT NULL UNIQUE
                  CHECK (isbn ~ '^978-[0-9]{1,5}-[0-9]{1,7}-[0-9]{1,7}-[0-9X]$'),
    title         VARCHAR(200) NOT NULL,
    author_id     INTEGER      NOT NULL REFERENCES authors(author_id) ON DELETE RESTRICT,
    year_published SMALLINT    CHECK (year_published >= 1450),
    copies_total  SMALLINT     NOT NULL DEFAULT 1 CHECK (copies_total >= 0),
    copies_free   SMALLINT     NOT NULL DEFAULT 1 CHECK (copies_free >= 0),
    CONSTRAINT chk_free_le_total CHECK (copies_free <= copies_total)
);

-- Читачі: номер читацького квитка у форматі КЧ-0001
CREATE TABLE readers (
    reader_id   SERIAL PRIMARY KEY,
    card_no     VARCHAR(10)  NOT NULL UNIQUE CHECK (card_no ~ '^КЧ-[0-9]{4}$'),
    full_name   VARCHAR(100) NOT NULL,
    email       VARCHAR(100) UNIQUE CHECK (email LIKE '%_@_%._%'),
    phone       VARCHAR(13)  CHECK (phone ~ '^\+380[0-9]{9}$'),
    joined_on   DATE         NOT NULL DEFAULT CURRENT_DATE,
    status      VARCHAR(10)  NOT NULL DEFAULT 'active'
                CHECK (status IN ('active', 'blocked', 'left'))
);

-- Видачі книг
CREATE TABLE loans (
    loan_id     SERIAL PRIMARY KEY,
    book_id     INTEGER NOT NULL REFERENCES books(book_id)   ON DELETE RESTRICT,
    reader_id   INTEGER NOT NULL REFERENCES readers(reader_id) ON DELETE RESTRICT,
    issued_on   DATE    NOT NULL DEFAULT CURRENT_DATE,
    due_on      DATE    NOT NULL,
    returned_on DATE,
    CONSTRAINT chk_due    CHECK (due_on > issued_on AND due_on <= issued_on + 60),
    CONSTRAINT chk_return CHECK (returned_on IS NULL OR returned_on >= issued_on)
);

-- Один читач не може мати дві незакриті видачі однієї книги
CREATE UNIQUE INDEX uq_open_loan ON loans (book_id, reader_id) WHERE returned_on IS NULL;

\echo '--- Таблиці та їх обмеження ---'
SELECT conrelid::regclass AS "таблиця",
       contype           AS "тип",
       conname           AS "обмеження"
FROM pg_constraint
WHERE conrelid IN ('authors'::regclass, 'books'::regclass, 'readers'::regclass, 'loans'::regclass)
ORDER BY 1, 2, 3;
```

Обмеження цілісності:
- **PRIMARY KEY** (SERIAL) у кожній таблиці; природні унікальні ключі — `isbn` книги, `card_no` і `email` читача, пара «ім'я + рік народження» автора.
- **FOREIGN KEY** з `ON DELETE RESTRICT`: не можна видалити автора, в якого є книги, або книгу чи читача, що мають видачі, — історія видач не губиться.
- **CHECK**: формат ISBN і номера читацького квитка (регулярні вирази), формат телефону `+380XXXXXXXXX`, діапазон року, `copies_free <= copies_total`, строк повернення не раніше видачі і не довше 60 днів, статус читача лише з дозволеного списку.
- **NOT NULL** для обов'язкових полів і **DEFAULT** для дати реєстрації, статусу та кількості примірників.
- **Частковий унікальний індекс** `uq_open_loan`: читач не може одночасно мати дві незакриті видачі однієї книги, але може брати ту саму книгу повторно після повернення.

![Створення таблиць та перелік обмежень](screenshots/01_schema.png)

#### Крок 2. Додавання тестових даних та перевірка обмежень

```sql
-- Рівень 1, крок 2. Додавання тестових даних (з RETURNING — одразу видно присвоєні id)
INSERT INTO authors (full_name, birth_year) VALUES
    ('Ліна Костенко',           1930),
    ('Валер''ян Підмогильний',  1901),
    ('Ольга Кобилянська',       1863),
    ('Микола Хвильовий',        1893),
    ('Іван Багряний',           1906),
    ('Сергій Жадан',            1974),
    ('Марія Матіос',            1959),
    ('Андрій Курков',           1961)
RETURNING author_id, full_name;

INSERT INTO books (isbn, title, author_id, year_published, copies_total, copies_free) VALUES
    ('978-966-03-4567-1', 'Маруся Чурай',             1, 1979, 4, 4),
    ('978-966-03-1122-6', 'Берестечко',               1, 1999, 2, 2),
    ('978-617-585-001-3', 'Місто',                    2, 1928, 3, 3),
    ('978-966-10-2015-4', 'Земля',                    3, 1902, 2, 2),
    ('978-966-10-3001-9', 'Valse mélancolique',       3, 1898, 1, 1),
    ('978-966-14-6200-2', 'Я (Романтика)',            4, 1924, 2, 2),
    ('978-966-14-0900-7', 'Тигролови',                5, 1944, 3, 3),
    ('978-966-14-0911-3', 'Сад Гетсиманський',        5, 1950, 2, 2),
    ('978-617-614-210-4', 'Інтернат',                 6, 2017, 3, 3),
    ('978-617-614-111-4', 'Ворошиловград',            6, 2010, 2, 2),
    ('978-966-03-5112-2', 'Солодка Даруся',           7, 2004, 3, 3),
    ('978-617-12-7770-1', 'Сірі бджоли',              8, 2018, 2, 2)
RETURNING book_id, title, copies_total;

INSERT INTO readers (card_no, full_name, email, phone, joined_on) VALUES
    ('КЧ-0001', 'Максим Козачук',     'maksym.k@ukr.net',      '+380671112233', '2025-09-01'),
    ('КЧ-0002', 'Олена Ковальчук',    'olena.koval@gmail.com', '+380503334455', '2025-09-03'),
    ('КЧ-0003', 'Дмитро Савчук',      'd.savchuk@gmail.com',   '+380934445566', '2025-09-10'),
    ('КЧ-0004', 'Ірина Мельничук',    'iryna.m@ukr.net',       '+380665556677', '2025-10-02'),
    ('КЧ-0005', 'Андрій Ткачук',      'andrii.t@gmail.com',    '+380977778899', '2025-10-15'),
    ('КЧ-0006', 'Наталія Бондар',     'n.bondar@gmail.com',    NULL,            '2025-11-20'),
    ('КЧ-0007', 'Віталій Гнатюк',     NULL,                    '+380631231231', '2026-01-12'),
    ('КЧ-0008', 'Софія Литвинюк',     'sofia.lyt@ukr.net',     '+380671001001', '2026-02-05')
RETURNING reader_id, card_no, full_name;

-- Видачі: частина вже повернена, частина на руках; доступні примірники зменшуємо вручну
INSERT INTO loans (book_id, reader_id, issued_on, due_on, returned_on) VALUES
    (1,  1, '2026-10-01', '2026-10-22', '2026-10-20'),
    (3,  2, '2026-10-05', '2026-10-26', '2026-10-25'),
    (9,  3, '2026-11-02', '2026-11-23', NULL),
    (7,  4, '2026-11-10', '2026-12-01', NULL),
    (1,  5, '2026-11-15', '2026-12-06', NULL),
    (12, 1, '2026-11-20', '2026-12-11', NULL),
    (11, 2, '2026-11-25', '2026-12-16', NULL);

UPDATE books b
SET copies_free = b.copies_total - (SELECT COUNT(*) FROM loans l
                                    WHERE l.book_id = b.book_id AND l.returned_on IS NULL);

\echo '--- Кількість записів ---'
SELECT 'authors' AS "таблиця", COUNT(*) FROM authors UNION ALL
SELECT 'books',   COUNT(*) FROM books   UNION ALL
SELECT 'readers', COUNT(*) FROM readers UNION ALL
SELECT 'loans',   COUNT(*) FROM loans;
```

`RETURNING` одразу показує присвоєні ідентифікатори, тому не потрібен окремий SELECT. Кількість вільних примірників після вставки видач обчислено одним UPDATE з підзапитом.

![Вставка даних](screenshots/02_data.png)

Далі перевірено, що некоректні дані не потрапляють у базу: кожна з восьми помилкових вставок відхиляється СУБД із назвою порушеного обмеження, а коректна книга додається.

```sql
-- Рівень 1, крок 2 (продовження). Додавання записів з перевіркою обмежень:
-- коректний запис проходить, кожен некоректний зупиняє СУБД із поясненням, яке обмеження порушено.

\echo '1) Коректна книга'
INSERT INTO books (isbn, title, author_id, year_published, copies_total, copies_free)
VALUES ('978-966-03-7001-5', 'Гіацинтове сонце', 1, 2010, 2, 2)
RETURNING book_id, title;

\echo '2) Дублікат ISBN (UNIQUE)'
INSERT INTO books (isbn, title, author_id) VALUES ('978-966-03-4567-1', 'Копія', 1);

\echo '3) Неіснуючий автор (FOREIGN KEY)'
INSERT INTO books (isbn, title, author_id) VALUES ('978-966-03-7002-2', 'Без автора', 99);

\echo '4) Доступних примірників більше, ніж усього (CHECK chk_free_le_total)'
INSERT INTO books (isbn, title, author_id, copies_total, copies_free)
VALUES ('978-966-03-7003-9', 'Помилка в кількості', 1, 1, 3);

\echo '5) Неправильний формат читацького квитка (CHECK)'
INSERT INTO readers (card_no, full_name) VALUES ('12345', 'Тест Тестович');

\echo '6) Телефон не у форматі +380XXXXXXXXX (CHECK)'
INSERT INTO readers (card_no, full_name, phone) VALUES ('КЧ-0099', 'Тест Тестович', '067-111-22-33');

\echo '7) Строк повернення раніше видачі (CHECK chk_due)'
INSERT INTO loans (book_id, reader_id, issued_on, due_on) VALUES (2, 3, '2026-12-01', '2026-11-20');

\echo '8) Друга незакрита видача тієї ж книги тому самому читачу (частковий UNIQUE-індекс)'
INSERT INTO loans (book_id, reader_id, due_on) VALUES (9, 3, CURRENT_DATE + 14);

\echo '9) Порожня назва книги (NOT NULL)'
INSERT INTO books (isbn, title, author_id) VALUES ('978-966-03-7004-6', NULL, 1);
```

![Перевірка обмежень при вставці](screenshots/03_insert_checks.png)

#### Крок 3. Безпечне оновлення записів

```sql
-- Рівень 1, крок 3. Безпечне оновлення записів
-- Правило: спочатку SELECT з тією самою умовою WHERE, потім UPDATE і перевірка через RETURNING.

\echo '1) Які видачі прострочені на 01.12.2026? (перевірка перед оновленням)'
SELECT loan_id, book_id, reader_id, due_on
FROM loans
WHERE returned_on IS NULL AND due_on < DATE '2026-12-01';

\echo '2) Блокуємо читачів з простроченими видачами — лише тих, хто ще active'
UPDATE readers
SET status = 'blocked'
WHERE status = 'active'
  AND reader_id IN (SELECT reader_id FROM loans
                    WHERE returned_on IS NULL AND due_on < DATE '2026-12-01')
RETURNING reader_id, card_no, full_name, status;

\echo '3) Оновлення за первинним ключем: новий email однієї читачки'
UPDATE readers
SET email = 'n.bondar@ukr.net', phone = '+380952223344'
WHERE reader_id = 6
RETURNING reader_id, full_name, email, phone;

\echo '4) Закупили ще 2 примірники «Маруся Чурай»: збільшуємо обидва лічильники'
UPDATE books
SET copies_total = copies_total + 2,
    copies_free  = copies_free  + 2
WHERE isbn = '978-966-03-4567-1'
RETURNING book_id, title, copies_total, copies_free;

\echo '5) Оновлення, що порушує CHECK, не застосовується зовсім'
UPDATE books SET copies_free = copies_free + 10 WHERE book_id = 2;

\echo '6) Умова без збігів нічого не змінює (UPDATE 0) — це краще, ніж змінити зайве'
UPDATE readers SET status = 'left' WHERE card_no = 'КЧ-9999';
```

Правила безпечного оновлення, застосовані в роботі:
1. Спочатку виконується SELECT з тією самою умовою WHERE, щоб побачити, які рядки зміняться.
2. Умова максимально точна (первинний ключ, ISBN) або додатково обмежена поточним станом (`status = 'active'`), щоб повторний запуск нічого не зламав.
3. `RETURNING` показує фактично змінені рядки.
4. Оновлення, що порушує CHECK, не застосовується зовсім, а умова без збігів дає `UPDATE 0` замість зміни зайвих рядків.

![Безпечне оновлення](screenshots/04_update.png)

#### Крок 4. Прості транзакції

Видача книги — це дві зміни (новий рядок у `loans` і мінус один вільний примірник), які мають виконатися разом.

```sql
-- Рівень 1, крок 4. Проста транзакція: видача книги = 2 операції, які мають виконатися разом
-- (новий запис у loans + зменшення доступних примірників)

\echo 'До транзакції:'
SELECT book_id, title, copies_free FROM books WHERE book_id = 10;

BEGIN;
    INSERT INTO loans (book_id, reader_id, due_on)
    VALUES (10, 6, CURRENT_DATE + 21)
    RETURNING loan_id, book_id, reader_id, issued_on, due_on;

    UPDATE books SET copies_free = copies_free - 1
    WHERE book_id = 10
    RETURNING book_id, title, copies_free;
COMMIT;

\echo 'Після COMMIT обидві зміни збережено:'
SELECT l.loan_id, r.full_name, b.title, b.copies_free
FROM loans l
JOIN readers r USING (reader_id)
JOIN books   b USING (book_id)
WHERE l.book_id = 10 AND l.returned_on IS NULL;
```

![Транзакція видачі книги](screenshots/05_transaction.png)

#### Крок 5. Демонстрація ROLLBACK

У книги «Valse mélancolique» один примірник. Спроба видати його двом читачам в одній транзакції: друга зміна порушує `CHECK (copies_free >= 0)`, транзакція переходить у стан помилки (усі наступні команди ігноруються), і ROLLBACK скасовує навіть дві перші успішні команди. Також показано явний ROLLBACK без помилки — «передумали» видаляти дані.

```sql
-- Рівень 1, крок 5. ROLLBACK при помилці
-- «Valse mélancolique» має лише 1 примірник, і він вільний. Пробуємо видати його двом читачам в одній транзакції.

\echo 'Стан до транзакції:'
SELECT book_id, title, copies_free FROM books WHERE book_id = 5;
SELECT COUNT(*) AS "видач книги 5" FROM loans WHERE book_id = 5;

BEGIN;
    INSERT INTO loans (book_id, reader_id, due_on) VALUES (5, 7, CURRENT_DATE + 14);
    UPDATE books SET copies_free = copies_free - 1 WHERE book_id = 5;     -- 1 -> 0
    INSERT INTO loans (book_id, reader_id, due_on) VALUES (5, 8, CURRENT_DATE + 14);
    UPDATE books SET copies_free = copies_free - 1 WHERE book_id = 5;     -- 0 -> -1: порушення CHECK
    -- після помилки транзакція «зламана»: будь-яка команда відхиляється до ROLLBACK
    SELECT 'ця команда вже не виконається';
ROLLBACK;

\echo 'Після ROLLBACK скасовано ВСІ зміни, навіть дві успішні перші команди:'
SELECT book_id, title, copies_free FROM books WHERE book_id = 5;
SELECT COUNT(*) AS "видач книги 5" FROM loans WHERE book_id = 5;

\echo 'Явний ROLLBACK без помилки — «передумали» видавати книгу:'
BEGIN;
    DELETE FROM loans WHERE returned_on IS NOT NULL RETURNING loan_id;
ROLLBACK;
SELECT COUNT(*) AS "повернених видач (не видалено)" FROM loans WHERE returned_on IS NOT NULL;
```

![ROLLBACK при помилці](screenshots/06_rollback.png)

#### Крок 6. Безпечне видалення

```sql
-- Рівень 1, крок 6. Видалення записів з урахуванням зовнішніх ключів (ON DELETE RESTRICT)

\echo '1) Видалити автора, у якого є книги, не можна:'
DELETE FROM authors WHERE full_name = 'Ліна Костенко';

\echo '2) Видалити книгу, яку колись видавали, не можна (історія видач зберігається):'
DELETE FROM books WHERE book_id = 1;

\echo '3) Правильний порядок: додамо тестового читача і видалимо його — видач у нього немає'
INSERT INTO readers (card_no, full_name) VALUES ('КЧ-0099', 'Тимчасовий Читач');
SELECT r.reader_id, r.full_name,
       (SELECT COUNT(*) FROM loans l WHERE l.reader_id = r.reader_id) AS loans
FROM readers r WHERE card_no = 'КЧ-0099';
DELETE FROM readers WHERE card_no = 'КЧ-0099' RETURNING reader_id, full_name;

\echo '4) Видалення залежних записів у правильному порядку в одній транзакції:'
\echo '   спершу повернені видачі книги «Місто», потім сама книга'
BEGIN;
    DELETE FROM loans WHERE book_id = 3 AND returned_on IS NOT NULL RETURNING loan_id;
    DELETE FROM books WHERE book_id = 3 RETURNING book_id, title;
ROLLBACK;   -- книга ще потрібна для наступних кроків, тому лише демонструємо і скасовуємо

\echo '5) Безпечне видалення: «видалити ВСІХ» без WHERE ми не робимо; спочатку рахуємо'
SELECT COUNT(*) AS "читачів зі статусом left" FROM readers WHERE status = 'left';
DELETE FROM readers WHERE status = 'left';
```

`ON DELETE RESTRICT` не дає видалити автора з книгами та книгу з історією видач. Читача без видач видалено успішно. Видалення залежних даних у правильному порядку (спершу видачі, потім книга) показано всередині транзакції з ROLLBACK, щоб не втратити книгу для наступних кроків.

![Видалення з урахуванням зовнішніх ключів](screenshots/07_delete.png)

### Рівень 2. Розширена функціональність

#### Крок 1. Нові таблиці

Додано філії бібліотеки (на їхній код посилаються книги), жанри зі зв'язком «багато-до-багатьох», бронювання книг і єдину таблицю історії змін.

```sql
-- Рівень 2, крок 1. Нові таблиці: філії, жанри, бронювання книг, історія змін

-- Філії бібліотеки: код філії — природний ключ, на нього посилаються книги
CREATE TABLE branches (
    code    VARCHAR(10) PRIMARY KEY,
    name    VARCHAR(100) NOT NULL,
    address VARCHAR(150)
);
INSERT INTO branches VALUES
    ('ЦБ',   'Центральна бібліотека',  'вул. Лесі Українки, 1'),
    ('ФЛ-1', 'Філія №1 (Боголюби)',     'вул. Володимирська, 45'),
    ('ФЛ-2', 'Філія №2 (33-й мікрорайон)', 'просп. Молоді, 10');

ALTER TABLE books
    ADD COLUMN branch_code VARCHAR(10) DEFAULT 'ЦБ'
        REFERENCES branches(code) ON UPDATE CASCADE ON DELETE SET NULL;
UPDATE books SET branch_code = CASE WHEN book_id % 3 = 0 THEN 'ФЛ-1'
                                    WHEN book_id % 5 = 0 THEN 'ФЛ-2' ELSE 'ЦБ' END;

-- Жанри і зв'язок «багато-до-багатьох»: видалення жанру або книги прибирає зв'язки (CASCADE)
CREATE TABLE genres (
    genre_id SERIAL PRIMARY KEY,
    name     VARCHAR(40) NOT NULL UNIQUE
);
CREATE TABLE book_genres (
    book_id  INTEGER REFERENCES books(book_id)   ON DELETE CASCADE,
    genre_id INTEGER REFERENCES genres(genre_id) ON DELETE CASCADE,
    PRIMARY KEY (book_id, genre_id)
);
INSERT INTO genres (name) VALUES ('роман'), ('поезія'), ('повість'), ('новела'), ('сучасна проза');
INSERT INTO book_genres VALUES (1,2),(2,2),(3,1),(4,1),(5,3),(6,4),(7,1),(8,1),(9,1),(9,5),(10,5),(11,3),(12,5),(13,2);

-- Бронювання: черга читачів на книгу, якої зараз немає
CREATE TABLE book_holds (
    hold_id    SERIAL PRIMARY KEY,
    book_id    INTEGER NOT NULL REFERENCES books(book_id)     ON DELETE CASCADE,
    reader_id  INTEGER NOT NULL REFERENCES readers(reader_id) ON DELETE CASCADE,
    placed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT now() + INTERVAL '3 days',
    status     VARCHAR(10) NOT NULL DEFAULT 'waiting'
               CHECK (status IN ('waiting', 'ready', 'fulfilled', 'cancelled', 'expired')),
    CHECK (expires_at > placed_at)
);
CREATE UNIQUE INDEX uq_active_hold ON book_holds (book_id, reader_id)
    WHERE status IN ('waiting', 'ready');

INSERT INTO book_holds (book_id, reader_id, placed_at, expires_at) VALUES
    (7, 6, now() - INTERVAL '2 hours',  now() + INTERVAL '3 days'),     -- «Тигролови»: черга з двох
    (7, 8, now() - INTERVAL '1 hour',   now() + INTERVAL '3 days'),
    (9, 5, now() - INTERVAL '30 min',   now() + INTERVAL '3 days'),
    (12, 2, now() - INTERVAL '5 days',  now() - INTERVAL '2 days'),     -- вже прострочене бронювання
    (11, 4, now() - INTERVAL '10 min',  now() + INTERVAL '3 days');

-- Історія змін: одна таблиця для всіх таблиць, старий і новий стан рядка в jsonb
CREATE TABLE change_history (
    change_id    BIGSERIAL PRIMARY KEY,
    table_name   TEXT        NOT NULL,
    row_id       INTEGER     NOT NULL,
    operation    CHAR(1)     NOT NULL CHECK (operation IN ('I', 'U', 'D')),
    changed_at   TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    -- хто змінив: роль, встановлена SET ROLE, інакше користувач сеансу (працює і в SECURITY DEFINER)
    changed_by   TEXT        NOT NULL DEFAULT COALESCE(NULLIF(current_setting('role'), 'none'), session_user),
    changed_cols TEXT[],
    old_data     JSONB,
    new_data     JSONB
);
CREATE INDEX ix_history_row  ON change_history (table_name, row_id);
CREATE INDEX ix_history_time ON change_history (changed_at);

\echo '--- Нові таблиці ---'
SELECT table_name AS "таблиця",
       (SELECT COUNT(*) FROM information_schema.columns c WHERE c.table_name = t.table_name) AS "стовпців"
FROM information_schema.tables t
WHERE table_schema = 'public' AND table_name IN ('branches', 'genres', 'book_genres', 'book_holds', 'change_history')
ORDER BY 1;
SELECT h.hold_id, b.title, r.full_name, h.status, h.expires_at::date AS "до"
FROM book_holds h JOIN books b USING (book_id) JOIN readers r USING (reader_id)
ORDER BY h.hold_id;
```

Особливості:
- `book_holds` — черга бронювань зі статусами `waiting → ready → fulfilled / cancelled / expired`; частковий унікальний індекс не дозволяє читачу двічі стати в чергу на ту саму книгу.
- `change_history` зберігає старий і новий стан рядка в `jsonb` для **будь-якої** таблиці, а також список змінених стовпців, час і автора зміни. Автор визначається як роль, встановлена `SET ROLE`, або користувач сеансу.

![Нові таблиці та бронювання](screenshots/08_level2_tables.png)

#### Крок 2. Складна транзакція

Повернення книги з одночасною видачею першому читачу з черги бронювань: чотири зміни у трьох таблицях.

```sql
-- Рівень 2, крок 2. Складна транзакція з кількома модифікаціями:
-- Ірина повертає «Тигролови», книгу одразу отримує перша людина з черги бронювань.
-- 4 зміни у 3 таблицях мають статися разом або не статися взагалі.

\echo 'До транзакції:'
SELECT l.loan_id, r.full_name, b.title, b.copies_free
FROM loans l JOIN readers r USING (reader_id) JOIN books b USING (book_id)
WHERE l.book_id = 7 AND l.returned_on IS NULL;
SELECT hold_id, reader_id, status, placed_at::time(0) AS "час" FROM book_holds WHERE book_id = 7 ORDER BY placed_at;

BEGIN;
    -- 1. закриваємо видачу
    UPDATE loans SET returned_on = CURRENT_DATE
    WHERE book_id = 7 AND reader_id = 4 AND returned_on IS NULL
    RETURNING loan_id, returned_on;

    -- 2. примірник повернувся на полицю
    UPDATE books SET copies_free = copies_free + 1 WHERE book_id = 7;

    -- 3. перше бронювання в черзі виконується (FOR UPDATE: ніхто інший не візьме його паралельно)
    WITH next_hold AS (
        SELECT hold_id, reader_id FROM book_holds
        WHERE book_id = 7 AND status = 'waiting'
        ORDER BY placed_at
        LIMIT 1
        FOR UPDATE
    )
    UPDATE book_holds h SET status = 'fulfilled'
    FROM next_hold n WHERE h.hold_id = n.hold_id
    RETURNING h.hold_id, h.reader_id, h.status;

    -- 4. нова видача цьому читачу і мінус примірник
    INSERT INTO loans (book_id, reader_id, due_on)
    SELECT 7, reader_id, CURRENT_DATE + 21 FROM book_holds
    WHERE book_id = 7 AND status = 'fulfilled'
    RETURNING loan_id, reader_id, due_on;
    UPDATE books SET copies_free = copies_free - 1 WHERE book_id = 7
    RETURNING title, copies_free;
COMMIT;

\echo 'Після COMMIT:'
SELECT l.loan_id, r.full_name, l.issued_on, l.returned_on
FROM loans l JOIN readers r USING (reader_id)
WHERE l.book_id = 7 ORDER BY l.loan_id;
SELECT hold_id, reader_id, status FROM book_holds WHERE book_id = 7 ORDER BY placed_at;
```

`FOR UPDATE` у CTE блокує вибране бронювання до кінця транзакції, тож два бібліотекарі не видадуть ту саму книгу одному читачу двічі. Після COMMIT книга перейшла від Ірини до Наталії (першої в черзі), бронювання виконане, кількість вільних примірників не змінилася.

![Складна транзакція](screenshots/09_complex_transaction.png)

#### Крок 3. SAVEPOINT

Імпорт нових надходжень, у якому одна книга має неправильний ISBN.

```sql
-- Рівень 2, крок 3. SAVEPOINT: імпорт нових надходжень, де одна позиція з помилкою.
-- Без точок збереження помилка в одній книзі скасувала б увесь імпорт.

BEGIN;
    INSERT INTO books (isbn, title, author_id, year_published, copies_total, copies_free)
    VALUES ('978-617-614-300-2', 'Месопотамія', 6, 2014, 2, 2);
    SAVEPOINT after_book_1;

    INSERT INTO books (isbn, title, author_id, year_published, copies_total, copies_free)
    VALUES ('978-617-12-8000-4', 'Львівська гастроль Джимі Хендрікса', 8, 2012, 1, 1);
    SAVEPOINT after_book_2;

    -- помилка: неправильний ISBN (порушення CHECK)
    INSERT INTO books (isbn, title, author_id, year_published, copies_total, copies_free)
    VALUES ('966-ABC', 'Майже весь Хвильовий', 4, 2020, 1, 1);
    -- відкат лише до останньої вдалої книги, транзакція знову «жива»
    ROLLBACK TO SAVEPOINT after_book_2;

    INSERT INTO books (isbn, title, author_id, year_published, copies_total, copies_free)
    VALUES ('978-966-03-8110-6', 'Записки українського самашедшого', 1, 2010, 2, 2);
    SAVEPOINT after_book_3;

    -- передумали додавати книгу 3 — відкат на одну позицію назад
    ROLLBACK TO SAVEPOINT after_book_2;
    RELEASE SAVEPOINT after_book_1;            -- точка більше не потрібна

    SELECT isbn, title FROM books WHERE book_id > 13 ORDER BY book_id;
COMMIT;

\echo 'Після COMMIT збережено лише книги 1 і 2:'
SELECT book_id, title, copies_total FROM books WHERE book_id > 13 ORDER BY book_id;
```

Без точок збереження помилка в третій книзі «зламала» б усю транзакцію і всі надходження довелося б вносити знову. `ROLLBACK TO SAVEPOINT` скасовує лише частину після точки, а `RELEASE SAVEPOINT` звільняє непотрібну точку. У базі залишилися дві перші книги.

![SAVEPOINT](screenshots/10_savepoint.png)

#### Крок 4. Каскадні операції

```sql
-- Рівень 2, крок 4. Каскадні операції

\echo 'Дії зовнішніх ключів (a — NO ACTION, r — RESTRICT, c — CASCADE, n — SET NULL):'
SELECT conrelid::regclass AS "таблиця", conname AS "ключ",
       confrelid::regclass AS "посилається на",
       confupdtype AS "on update", confdeltype AS "on delete"
FROM pg_constraint
WHERE contype = 'f'
ORDER BY 1, 2;

\echo '1) ON UPDATE CASCADE: Центральна бібліотека змінює код з ЦБ на ЦБ-1'
SELECT branch_code, COUNT(*) FROM books GROUP BY branch_code ORDER BY 1;
UPDATE branches SET code = 'ЦБ-1' WHERE code = 'ЦБ';
SELECT branch_code, COUNT(*) FROM books GROUP BY branch_code ORDER BY 1;

\echo '2) ON DELETE SET NULL: філію №2 закрито — її книги лишаються, але без філії'
DELETE FROM branches WHERE code = 'ФЛ-2';
SELECT book_id, title, branch_code FROM books WHERE branch_code IS NULL;

\echo '3) ON DELETE CASCADE: жанр «новела» видалено — зникають лише зв''язки з книгами'
SELECT COUNT(*) AS "зв'язків до" FROM book_genres;
DELETE FROM genres WHERE name = 'новела';
SELECT COUNT(*) AS "зв'язків після" FROM book_genres;
SELECT COUNT(*) AS "книг (не змінилось)" FROM books;

\echo '4) ON DELETE CASCADE: читачка Софія вибула — її бронювання видаляються автоматично'
SELECT hold_id, book_id, status FROM book_holds WHERE reader_id = 8;
DELETE FROM readers WHERE card_no = 'КЧ-0008' RETURNING reader_id, full_name;
SELECT COUNT(*) AS "бронювань Софії" FROM book_holds WHERE reader_id = 8;
```

| Зв'язок | Дія | Що показано |
|---|---|---|
| books → branches | `ON UPDATE CASCADE` | зміна коду філії `ЦБ → ЦБ-1` автоматично оновила всі книги |
| books → branches | `ON DELETE SET NULL` | закриття філії залишило книги, але без філії |
| book_genres → genres | `ON DELETE CASCADE` | видалення жанру прибрало лише зв'язки, книги залишились |
| book_holds → readers | `ON DELETE CASCADE` | вибуття читачки автоматично видалило її бронювання |
| loans → books / readers | `ON DELETE RESTRICT` | історію видач видалити не можна (крок 6 рівня 1) |

![Каскадні операції](screenshots/11_cascade.png)

#### Крок 5. Тригери для історії змін

```sql
-- Рівень 2, крок 5. Тригери: автоматична історія змін і облік доступних примірників

-- 1) Універсальний тригер історії: працює для будь-якої таблиці, ім'я стовпця-ключа — аргумент тригера.
--    Для UPDATE записуються лише змінені стовпці.
-- SECURITY DEFINER: історію записує власник функції, тож користувачам не потрібні (і не надаються)
-- права на зміну change_history — підробити журнал вони не можуть
CREATE OR REPLACE FUNCTION trg_history() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    pk   TEXT := TG_ARGV[0];
    o    JSONB := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END;
    n    JSONB := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END;
    cols TEXT[];
BEGIN
    IF TG_OP = 'UPDATE' THEN
        SELECT array_agg(key ORDER BY key) INTO cols
        FROM jsonb_each(n) WHERE n -> key IS DISTINCT FROM o -> key;
        IF cols IS NULL THEN RETURN NEW; END IF;          -- нічого не змінилось — не пишемо
    END IF;
    INSERT INTO change_history (table_name, row_id, operation, changed_cols, old_data, new_data)
    VALUES (TG_TABLE_NAME, (COALESCE(n, o) ->> pk)::int, left(TG_OP, 1), cols, o, n);
    RETURN COALESCE(NEW, OLD);
END $$;

CREATE TRIGGER history_books   AFTER INSERT OR UPDATE OR DELETE ON books
    FOR EACH ROW EXECUTE FUNCTION trg_history('book_id');
CREATE TRIGGER history_readers AFTER INSERT OR UPDATE OR DELETE ON readers
    FOR EACH ROW EXECUTE FUNCTION trg_history('reader_id');
CREATE TRIGGER history_loans   AFTER INSERT OR UPDATE OR DELETE ON loans
    FOR EACH ROW EXECUTE FUNCTION trg_history('loan_id');
CREATE TRIGGER history_holds   AFTER INSERT OR UPDATE OR DELETE ON book_holds
    FOR EACH ROW EXECUTE FUNCTION trg_history('hold_id');

-- 2) Тригер примірників: видача зменшує copies_free, повернення збільшує.
--    Тепер ручні UPDATE books у транзакціях видачі більше не потрібні.
CREATE OR REPLACE FUNCTION trg_loan_copies() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.returned_on IS NULL THEN
        UPDATE books SET copies_free = copies_free - 1 WHERE book_id = NEW.book_id;
    ELSIF TG_OP = 'UPDATE' AND OLD.returned_on IS NULL AND NEW.returned_on IS NOT NULL THEN
        UPDATE books SET copies_free = copies_free + 1 WHERE book_id = NEW.book_id;
    ELSIF TG_OP = 'DELETE' AND OLD.returned_on IS NULL THEN
        UPDATE books SET copies_free = copies_free + 1 WHERE book_id = OLD.book_id;
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER loan_copies AFTER INSERT OR UPDATE OF returned_on OR DELETE ON loans
    FOR EACH ROW EXECUTE FUNCTION trg_loan_copies();

\echo '--- Перевірка: видача і повернення без ручного оновлення books ---'
SELECT book_id, title, copies_free FROM books WHERE book_id = 2;
INSERT INTO loans (book_id, reader_id, due_on) VALUES (2, 7, CURRENT_DATE + 14) RETURNING loan_id;
SELECT book_id, title, copies_free FROM books WHERE book_id = 2;
UPDATE loans SET returned_on = CURRENT_DATE WHERE book_id = 2 AND reader_id = 7 AND returned_on IS NULL;
SELECT book_id, title, copies_free FROM books WHERE book_id = 2;

\echo '--- Зміна даних читача потрапила в історію ---'
UPDATE readers SET phone = '+380508889900', email = 'dmytro.savchuk@ukr.net' WHERE card_no = 'КЧ-0003';
SELECT change_id, table_name, row_id, operation, changed_cols, changed_by,
       to_char(changed_at, 'HH24:MI:SS') AS "час"
FROM change_history ORDER BY change_id;
SELECT old_data ->> 'phone' AS "старий телефон", new_data ->> 'phone' AS "новий",
       old_data ->> 'email' AS "старий email", new_data ->> 'email' AS "новий email"
FROM change_history WHERE table_name = 'readers' ORDER BY change_id DESC LIMIT 1;
```

- `trg_history` — **одна** функція для всіх таблиць: ім'я стовпця-ключа передається аргументом тригера, а для UPDATE записуються лише стовпці, що справді змінилися (порівняння `jsonb`). Функція має `SECURITY DEFINER`, тому користувачам не потрібні права на запис у `change_history`, і підробити журнал вони не можуть.
- `trg_loan_copies` — автоматично зменшує кількість вільних примірників при видачі та збільшує при поверненні або видаленні незакритої видачі. Ручні `UPDATE books` у транзакціях видачі більше не потрібні.

![Тригери](screenshots/12_triggers.png)

#### Крок 6. Блокування записів

Два бібліотекарі одночасно оприбутковують нові примірники «Берестечка». Команди виконувалися у двох терміналах (сеанс A ліворуч, сеанс B праворуч).

```sql
-- Рівень 2, крок 6. Блокування записів при паралельному доступі.
-- Виконується у ДВОХ терміналах (сеанс A і сеанс B), команди вводяться по черзі.
-- Ситуація: два бібліотекарі одночасно оприбутковують нові примірники «Берестечка» (book_id = 2).
-- Без блокування одне зі збільшень могло б загубитися (lost update); з блокуванням друге чекає на перше.

-- ===== Сеанс A =====
BEGIN;
SELECT book_id, title, copies_free FROM books WHERE book_id = 2 FOR UPDATE;   -- рядок заблоковано
UPDATE books SET copies_total = copies_total + 1, copies_free = copies_free + 1 WHERE book_id = 2;

-- ===== Сеанс B (поки A не завершив транзакцію) =====
-- 1) одразу отримати помилку замість очікування
SELECT book_id, title FROM books WHERE book_id = 2 FOR UPDATE NOWAIT;        -- ERROR: could not obtain lock
-- 2) взяти інший, незаблокований рядок (так працюють черги завдань і бронювань)
SELECT book_id, title FROM books WHERE copies_free > 0 ORDER BY book_id LIMIT 1 FOR UPDATE SKIP LOCKED;
-- 3) звичайне оновлення чекає, доки A завершить транзакцію
UPDATE books SET copies_total = copies_total + 1, copies_free = copies_free + 1 WHERE book_id = 2;  -- «висить»

-- ===== Сеанс A =====
-- хто кого блокує
SELECT pid, wait_event_type, pg_blocking_pids(pid) AS blocked_by, left(query, 45) AS query
FROM pg_stat_activity WHERE datname = 'library_lab3' AND pid <> pg_backend_pid();

COMMIT;      -- після цього очікувальний UPDATE у сеансі B виконується

-- ===== Сеанс B =====
SELECT book_id, title, copies_total, copies_free FROM books WHERE book_id = 2;   -- обидва збільшення враховано
```

1. Сеанс A блокує рядок (`FOR UPDATE`) і змінює його, не завершуючи транзакцію.
2. Сеанс B з `NOWAIT` одразу отримує помилку, а з `SKIP LOCKED` бере інший, вільний рядок (так працюють черги завдань).
3. Звичайний UPDATE у сеансі B «висить». Запит до `pg_stat_activity` показує, що процес B чекає (`wait_event_type = Lock`) і блокується процесом A.
4. Після COMMIT у сеансі A оновлення B виконується, і обидва збільшення враховано (`copies_total = 4`). Без блокування одне зі збільшень могло б загубитися (lost update).

![Сеанс A тримає блокування](screenshots/13_locking_wait.png)

![Після COMMIT сеанс B продовжив роботу](screenshots/13_locking_commit.png)

### Рівень 3. Творче розширення

#### Крок 1. Система версіонування записів

```sql
-- Рівень 3, крок 1. Версіонування записів книг: кожна зміна створює нову версію,
-- можна подивитися стан книги на будь-який момент часу і повернутися до будь-якої версії.

ALTER TABLE books ADD COLUMN version INTEGER NOT NULL DEFAULT 1;

CREATE TABLE book_versions (
    book_id    INTEGER     NOT NULL,
    version    INTEGER     NOT NULL,
    valid_from TIMESTAMPTZ NOT NULL,
    valid_to   TIMESTAMPTZ,                  -- NULL = версія чинна зараз
    data       JSONB       NOT NULL,
    PRIMARY KEY (book_id, version)
);

-- Початкові версії для наявних книг
INSERT INTO book_versions (book_id, version, valid_from, data)
SELECT book_id, 1, now(), to_jsonb(b) FROM books b;

-- BEFORE UPDATE: збільшує номер версії; AFTER UPDATE: закриває стару версію і відкриває нову
CREATE OR REPLACE FUNCTION trg_book_version_bump() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF to_jsonb(NEW) - 'version' IS DISTINCT FROM to_jsonb(OLD) - 'version' THEN
        NEW.version := OLD.version + 1;
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION trg_book_version_save() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.version <> OLD.version THEN
        UPDATE book_versions SET valid_to = clock_timestamp()
        WHERE book_id = NEW.book_id AND valid_to IS NULL;
        INSERT INTO book_versions (book_id, version, valid_from, data)
        VALUES (NEW.book_id, NEW.version, clock_timestamp(), to_jsonb(NEW));
    END IF;
    RETURN NULL;
END $$;

CREATE TRIGGER book_version_bump BEFORE UPDATE ON books FOR EACH ROW EXECUTE FUNCTION trg_book_version_bump();
CREATE TRIGGER book_version_save AFTER  UPDATE ON books FOR EACH ROW EXECUTE FUNCTION trg_book_version_save();

-- Стан книги на момент часу
CREATE OR REPLACE FUNCTION book_as_of(p_book_id INTEGER, p_at TIMESTAMPTZ)
RETURNS JSONB LANGUAGE sql STABLE AS $$
    SELECT data FROM book_versions
    WHERE book_id = p_book_id AND valid_from <= p_at AND (valid_to IS NULL OR valid_to > p_at)
$$;

-- Повернення до версії: дані старої версії записуються як НОВА версія (історія не губиться)
CREATE OR REPLACE FUNCTION book_restore(p_book_id INTEGER, p_version INTEGER)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE v JSONB; new_version INTEGER;
BEGIN
    SELECT data INTO v FROM book_versions WHERE book_id = p_book_id AND version = p_version;
    IF v IS NULL THEN
        RAISE EXCEPTION 'Версії % книги % не існує', p_version, p_book_id;
    END IF;
    UPDATE books SET title          = v ->> 'title',
                     year_published = (v ->> 'year_published')::smallint,
                     copies_total   = (v ->> 'copies_total')::smallint,
                     -- вільних примірників стає менше рівно на стільки, на скільки зменшилась загальна кількість
                     copies_free    = GREATEST(copies_free - (copies_total - (v ->> 'copies_total')::smallint), 0),
                     branch_code    = v ->> 'branch_code'
    WHERE book_id = p_book_id
    RETURNING version INTO new_version;
    RETURN new_version;
END $$;

\echo '--- Три редагування книги «Земля» (запам''ятовуємо моменти часу між ними) ---'
SELECT clock_timestamp() AS t_original \gset
SELECT pg_sleep(1);
UPDATE books SET title = 'Земля (повість)'       WHERE book_id = 4;
SELECT clock_timestamp() AS t_after_title \gset
SELECT pg_sleep(1);
UPDATE books SET copies_total = 5, copies_free = copies_free + 3 WHERE book_id = 4;
SELECT pg_sleep(1);
UPDATE books SET branch_code = 'ФЛ-1'            WHERE book_id = 4;

SELECT version, to_char(valid_from, 'HH24:MI:SS') AS "з", to_char(valid_to, 'HH24:MI:SS') AS "до",
       data ->> 'title' AS title, data ->> 'copies_total' AS total, data ->> 'branch_code' AS branch
FROM book_versions WHERE book_id = 4 ORDER BY version;

\echo '--- Якою була книга в запам''ятовані моменти? ---'
SELECT 'до змін'            AS "момент", book_as_of(4, :'t_original')    ->> 'title' AS title,
       book_as_of(4, :'t_original')    ->> 'copies_total' AS total
UNION ALL
SELECT 'після зміни назви', book_as_of(4, :'t_after_title') ->> 'title',
       book_as_of(4, :'t_after_title') ->> 'copies_total'
UNION ALL
SELECT 'зараз',             book_as_of(4, now())             ->> 'title',
       book_as_of(4, now())             ->> 'copies_total';

\echo '--- Повернення до версії 1 ---'
SELECT book_restore(4, 1) AS "нова версія";
SELECT book_id, title, copies_total, branch_code, version FROM books WHERE book_id = 4;
SELECT book_restore(4, 42);
```

- У книги з'явився номер версії `version`. Тригер `BEFORE UPDATE` збільшує його лише тоді, коли дані справді змінилися, а `AFTER UPDATE` закриває стару версію (`valid_to`) і зберігає нову в `book_versions`.
- `book_as_of(id, момент)` повертає стан книги на будь-який момент часу. Моменти між редагуваннями запам'ятовано змінними psql (`\gset`).
- `book_restore(id, версія)` повертає старі дані, але як **нову** версію, тож історія не переписується. Кількість вільних примірників при цьому зменшується рівно на стільки, на скільки зменшилась загальна кількість. Неіснуюча версія дає зрозумілу помилку.

![Версіонування](screenshots/14_versioning.png)

#### Крок 2. Відкладені операції з автоматичним виконанням

```sql
-- Рівень 3, крок 2. Відкладені операції з автоматичним виконанням.
-- Операція записується в чергу з часом виконання; контейнер scheduler (docker-compose.yml)
-- кожні 15 секунд викликає CALL run_due_jobs(), яка виконує всі операції, час яких настав.

CREATE TABLE fines (
    fine_id   SERIAL PRIMARY KEY,
    loan_id   INTEGER NOT NULL REFERENCES loans(loan_id),
    amount    NUMERIC(8,2) NOT NULL CHECK (amount > 0),
    days_late INTEGER NOT NULL,
    created   TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (loan_id)
);

CREATE TABLE deferred_jobs (
    job_id     SERIAL PRIMARY KEY,
    kind       VARCHAR(20) NOT NULL CHECK (kind IN ('expire_holds', 'charge_fines', 'unblock_reader', 'retire_book')),
    payload    JSONB NOT NULL DEFAULT '{}',
    run_at     TIMESTAMPTZ NOT NULL,
    status     VARCHAR(8) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'done', 'failed')),
    result     TEXT,
    created_by TEXT NOT NULL DEFAULT current_user,
    done_at    TIMESTAMPTZ
);
CREATE INDEX ix_jobs_due ON deferred_jobs (run_at) WHERE status = 'pending';

CREATE OR REPLACE PROCEDURE run_due_jobs()
LANGUAGE plpgsql AS $$
DECLARE j deferred_jobs; n INTEGER;
BEGIN
    -- SKIP LOCKED: якщо планувальник і людина запустять процедуру одночасно, завдання не виконається двічі
    FOR j IN SELECT * FROM deferred_jobs
             WHERE status = 'pending' AND run_at <= now()
             ORDER BY run_at FOR UPDATE SKIP LOCKED
    LOOP
        BEGIN                                   -- кожне завдання у власному блоці: помилка одного не зупиняє інші
            CASE j.kind
            WHEN 'expire_holds' THEN
                UPDATE book_holds SET status = 'expired'
                WHERE status IN ('waiting', 'ready') AND expires_at < now();
                GET DIAGNOSTICS n = ROW_COUNT;
            WHEN 'charge_fines' THEN            -- 5 грн за кожен день прострочення незакритих видач
                INSERT INTO fines (loan_id, amount, days_late)
                SELECT loan_id, 5 * (CURRENT_DATE - due_on), CURRENT_DATE - due_on
                FROM loans WHERE returned_on IS NULL AND due_on < CURRENT_DATE
                ON CONFLICT (loan_id) DO UPDATE SET amount = EXCLUDED.amount, days_late = EXCLUDED.days_late;
                GET DIAGNOSTICS n = ROW_COUNT;
            WHEN 'unblock_reader' THEN
                UPDATE readers SET status = 'active'
                WHERE reader_id = (j.payload ->> 'reader_id')::int AND status = 'blocked';
                GET DIAGNOSTICS n = ROW_COUNT;
            WHEN 'retire_book' THEN             -- списання примірника (зменшує кількість)
                UPDATE books SET copies_total = copies_total - 1, copies_free = copies_free - 1
                WHERE book_id = (j.payload ->> 'book_id')::int;
                GET DIAGNOSTICS n = ROW_COUNT;
            END CASE;
            UPDATE deferred_jobs SET status = 'done', done_at = now(), result = 'змінено рядків: ' || n
            WHERE job_id = j.job_id;
        EXCEPTION WHEN OTHERS THEN
            UPDATE deferred_jobs SET status = 'failed', done_at = now(), result = SQLERRM
            WHERE job_id = j.job_id;
        END;
    END LOOP;
END $$;

\echo '--- Плануємо 4 операції на найближчі секунди ---'
INSERT INTO deferred_jobs (kind, payload, run_at) VALUES
    ('expire_holds',   '{}',                 now() + INTERVAL '5 seconds'),
    ('charge_fines',   '{}',                 now() + INTERVAL '5 seconds'),
    ('unblock_reader', '{"reader_id": 3}',   now() + INTERVAL '10 seconds'),
    ('retire_book',    '{"book_id": 5}',     now() + INTERVAL '10 seconds'),   -- у книги 5 вільних 1 з 1
    ('unblock_reader', '{"reader_id": 1}',   now() + INTERVAL '1 day');        -- ще не настав час
SELECT job_id, kind, payload, to_char(run_at, 'DD.MM HH24:MI:SS') AS run_at, status FROM deferred_jobs ORDER BY job_id;
```

Операції записуються в чергу `deferred_jobs` з часом виконання. Автоматичне виконання забезпечує контейнер `scheduler` з `docker-compose.yml`: кожні 15 секунд він викликає `CALL run_due_jobs()`. Це працює однаково на будь-якій ОС без встановлення розширень на кшталт pg_cron.

У процедурі:
- `FOR UPDATE SKIP LOCKED` — якщо процедуру одночасно запустять планувальник і людина, жодне завдання не виконається двічі;
- кожне завдання виконується у власному блоці `BEGIN … EXCEPTION`: помилка одного позначає його `failed`, але не зупиняє інші;
- підтримано 4 види операцій: прострочення бронювань, нарахування штрафів, розблокування читача, списання примірника.

![Плануємо операції](screenshots/15_deferred_jobs.png)

Через 30 секунд перевіряємо результат:

```sql
-- Рівень 3, крок 2 (продовження). Через ~30 секунд після планування: що виконав планувальник
SELECT job_id, kind, status, result,
       to_char(run_at, 'DD.MM HH24:MI:SS') AS run_at, to_char(done_at, 'HH24:MI:SS') AS done_at
FROM deferred_jobs ORDER BY job_id;

\echo 'Наслідки виконаних операцій:'
SELECT hold_id, book_id, status FROM book_holds WHERE status = 'expired';
SELECT f.loan_id, r.full_name, f.days_late, f.amount
FROM fines f JOIN loans l USING (loan_id) JOIN readers r USING (reader_id) ORDER BY f.amount DESC;
SELECT reader_id, full_name, status FROM readers WHERE reader_id = 3;
SELECT book_id, title, copies_total, copies_free FROM books WHERE book_id = 5;
```

Чотири операції, час яких настав, виконано автоматично: прострочене бронювання позначено `expired`, нараховано штрафи за дві прострочені видачі, читача Дмитра розблоковано, примірник книги списано. П'ята операція (запланована на завтра) чекає свого часу.

![Результат роботи планувальника](screenshots/15b_jobs_result.png)

#### Крок 3. Складна бізнес-логіка через збережені процедури

```sql
-- Рівень 3, крок 3. Складна бізнес-логіка у збережених процедурах.
-- Правила бібліотеки перевіряються в одному місці — у СУБД, а не в кожній програмі окремо.

ALTER TABLE loans ADD COLUMN renewals SMALLINT NOT NULL DEFAULT 0 CHECK (renewals BETWEEN 0 AND 2);

-- Видача книги за номером квитка та ISBN
CREATE OR REPLACE PROCEDURE issue_book(p_card VARCHAR, p_isbn VARCHAR, p_days INTEGER DEFAULT 21)
LANGUAGE plpgsql AS $$
DECLARE r readers; b books; open_loans INTEGER; queue_before INTEGER; new_loan INTEGER;
BEGIN
    SELECT * INTO r FROM readers WHERE card_no = p_card;
    IF NOT FOUND THEN RAISE EXCEPTION 'Читача з квитком % не існує', p_card; END IF;
    IF r.status <> 'active' THEN
        RAISE EXCEPTION 'Читач % має статус %', r.full_name, r.status USING HINT = 'Спочатку розблокуйте читача';
    END IF;

    SELECT COUNT(*) INTO open_loans FROM loans WHERE reader_id = r.reader_id AND returned_on IS NULL;
    IF open_loans >= 3 THEN
        RAISE EXCEPTION 'Ліміт: у читача вже % книги на руках', open_loans;
    END IF;
    IF EXISTS (SELECT 1 FROM loans WHERE reader_id = r.reader_id AND returned_on IS NULL AND due_on < CURRENT_DATE) THEN
        RAISE EXCEPTION 'У читача є прострочені книги';
    END IF;

    -- блокуємо рядок книги до кінця транзакції: паралельна видача тієї ж книги чекатиме
    SELECT * INTO b FROM books WHERE isbn = p_isbn FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Книги з ISBN % немає', p_isbn; END IF;

    -- скільки людей стоїть у черзі раніше за цього читача (його власне бронювання не рахується)
    SELECT COUNT(*) INTO queue_before FROM book_holds
    WHERE book_id = b.book_id AND status IN ('waiting', 'ready') AND reader_id <> r.reader_id;
    IF b.copies_free - queue_before <= 0 THEN
        RAISE EXCEPTION 'Немає вільних примірників «%» (вільно %, у черзі %)', b.title, b.copies_free, queue_before
            USING HINT = 'Оформіть бронювання';
    END IF;

    INSERT INTO loans (book_id, reader_id, due_on) VALUES (b.book_id, r.reader_id, CURRENT_DATE + p_days)
    RETURNING loan_id INTO new_loan;                         -- copies_free зменшить тригер loan_copies
    UPDATE book_holds SET status = 'fulfilled'
    WHERE book_id = b.book_id AND reader_id = r.reader_id AND status IN ('waiting', 'ready');
    RAISE NOTICE 'Видано «%» читачу % (видача №%, повернути до %)', b.title, r.full_name, new_loan, CURRENT_DATE + p_days;
END $$;

-- Повернення книги: штраф за прострочення, наступне бронювання стає «готовим»
CREATE OR REPLACE PROCEDURE return_book(p_loan_id INTEGER, p_returned DATE DEFAULT CURRENT_DATE)
LANGUAGE plpgsql AS $$
DECLARE l loans; late INTEGER; next_hold INTEGER;
BEGIN
    SELECT * INTO l FROM loans WHERE loan_id = p_loan_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Видачі % не існує', p_loan_id; END IF;
    IF l.returned_on IS NOT NULL THEN RAISE EXCEPTION 'Книгу вже повернено %', l.returned_on; END IF;

    UPDATE loans SET returned_on = p_returned WHERE loan_id = p_loan_id;   -- +1 примірник через тригер
    late := p_returned - l.due_on;
    IF late > 0 THEN
        INSERT INTO fines (loan_id, amount, days_late) VALUES (p_loan_id, late * 5, late)
        ON CONFLICT (loan_id) DO UPDATE SET amount = EXCLUDED.amount, days_late = EXCLUDED.days_late;
        RAISE NOTICE 'Прострочено на % дн., штраф % грн', late, late * 5;
    END IF;

    SELECT hold_id INTO next_hold FROM book_holds
    WHERE book_id = l.book_id AND status = 'waiting' ORDER BY placed_at LIMIT 1 FOR UPDATE;
    IF FOUND THEN
        UPDATE book_holds SET status = 'ready', expires_at = now() + INTERVAL '2 days' WHERE hold_id = next_hold;
        RAISE NOTICE 'Бронювання №% готове до видачі', next_hold;
    END IF;
END $$;

-- Продовження строку: не більше 2 разів і лише якщо на книгу немає черги
CREATE OR REPLACE PROCEDURE renew_loan(p_loan_id INTEGER, p_days INTEGER DEFAULT 14)
LANGUAGE plpgsql AS $$
DECLARE l loans;
BEGIN
    SELECT * INTO l FROM loans WHERE loan_id = p_loan_id FOR UPDATE;
    IF NOT FOUND OR l.returned_on IS NOT NULL THEN RAISE EXCEPTION 'Видача % не активна', p_loan_id; END IF;
    IF l.renewals >= 2 THEN RAISE EXCEPTION 'Строк уже продовжували двічі'; END IF;
    IF EXISTS (SELECT 1 FROM book_holds WHERE book_id = l.book_id AND status = 'waiting') THEN
        RAISE EXCEPTION 'На книгу є черга — продовжити не можна';
    END IF;
    UPDATE loans SET due_on = GREATEST(due_on, CURRENT_DATE) + p_days, renewals = renewals + 1
    WHERE loan_id = p_loan_id;
    RAISE NOTICE 'Строк продовжено до %', (SELECT due_on FROM loans WHERE loan_id = p_loan_id);
END $$;

\echo '--- Видача: успішна і з порушенням правил ---'
CALL issue_book('КЧ-0007', '978-966-03-4567-1');            -- успішно
CALL issue_book('КЧ-0007', '978-966-03-1122-6');            -- успішно
CALL issue_book('КЧ-0007', '978-966-14-0900-7');            -- 3-тя книга: успішно, якщо є вільні
CALL issue_book('КЧ-0007', '978-617-614-210-4');            -- 4-та: ліміт
CALL issue_book('КЧ-0005', '978-617-614-210-4');            -- у читача прострочена книга
CALL issue_book('КЧ-0004', '978-966-03-5112-2');            -- «Солодка Даруся»: власне бронювання виконується
CALL issue_book('КЧ-0999', '978-617-614-210-4');            -- немає такого читача
CALL issue_book('КЧ-0002', '978-966-03-3333-0');            -- немає такої книги

\echo '--- Продовження і повернення ---'
-- CALL не приймає підзапити, тому номер видачі зберігаємо в змінну psql (\gset)
SELECT loan_id AS renew_id FROM loans WHERE reader_id = 7 AND book_id = 1 AND returned_on IS NULL \gset
CALL renew_loan(:renew_id);
CALL renew_loan(:renew_id);
CALL renew_loan(:renew_id);                                 -- 3-й раз
SELECT loan_id AS late_id FROM loans WHERE reader_id = 3 AND book_id = 9 AND returned_on IS NULL \gset
CALL return_book(:late_id);                                 -- прострочено
CALL return_book(1);                                        -- вже повернено

SELECT l.loan_id, r.card_no, b.title, l.due_on, l.renewals, l.returned_on
FROM loans l JOIN readers r USING (reader_id) JOIN books b USING (book_id)
WHERE r.card_no IN ('КЧ-0007', 'КЧ-0004', 'КЧ-0003') ORDER BY l.loan_id;
```

Правила бібліотеки зосереджено в трьох процедурах:

| Процедура | Правила |
|---|---|
| `issue_book(квиток, ISBN, днів)` | читач існує й активний; не більше 3 книг на руках; немає прострочених книг; вільних примірників більше, ніж людей у черзі перед ним; власне бронювання виконується; рядок книги блокується `FOR UPDATE` |
| `return_book(видача, дата)` | видача існує й ще не закрита; штраф 5 грн за кожен день прострочення; перше бронювання в черзі стає «готовим» |
| `renew_loan(видача, днів)` | не більше двох продовжень; не можна продовжити, якщо на книгу є черга |

Кожне порушення — `RAISE EXCEPTION` зі зрозумілим текстом (і підказкою `HINT`), тому вся транзакція виклику скасовується. Успішні дії повідомляються через `RAISE NOTICE`.

![Бізнес-логіка](screenshots/16_business_logic.png)

#### Крок 4. Система прав доступу на рівні операцій модифікації

```sql
-- Рівень 3, крок 4. Права доступу на рівні операцій модифікації.
--   lib_viewer    — лише перегляд каталогу (книги, автори)
--   lib_librarian — читає все, змінює контакти й статус читачів (лише ці стовпці), видає книги
--                   ТІЛЬКИ через процедури; напряму змінювати books/loans і видаляти не може
--   lib_admin     — усі права
DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lib_viewer')    THEN CREATE ROLE lib_viewer;    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lib_librarian') THEN CREATE ROLE lib_librarian; END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lib_admin')     THEN CREATE ROLE lib_admin;     END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'oksana_view')   THEN CREATE ROLE oksana_view LOGIN PASSWORD 'view123'  IN ROLE lib_viewer;    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'petro_lib')     THEN CREATE ROLE petro_lib   LOGIN PASSWORD 'lib123'   IN ROLE lib_librarian; END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'olha_admin')    THEN CREATE ROLE olha_admin  LOGIN PASSWORD 'admin123' IN ROLE lib_admin;     END IF;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO lib_viewer, lib_librarian, lib_admin;

GRANT SELECT ON books, authors, genres, book_genres, branches TO lib_viewer;

GRANT SELECT ON ALL TABLES IN SCHEMA public TO lib_librarian;
GRANT INSERT ON readers, book_holds TO lib_librarian;
GRANT UPDATE (email, phone, status) ON readers TO lib_librarian;       -- права на рівні стовпців
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO lib_librarian;

GRANT ALL ON ALL TABLES IN SCHEMA public TO lib_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO lib_admin;

-- Процедури виконуються з правами власника (SECURITY DEFINER): бібліотекар видає книгу
-- через issue_book, хоча прямого права змінювати loans і books не має
ALTER PROCEDURE issue_book(VARCHAR, VARCHAR, INTEGER) SECURITY DEFINER;
ALTER PROCEDURE return_book(INTEGER, DATE)            SECURITY DEFINER;
ALTER PROCEDURE renew_loan(INTEGER, INTEGER)          SECURITY DEFINER;
REVOKE EXECUTE ON ALL PROCEDURES IN SCHEMA public FROM PUBLIC;
GRANT EXECUTE ON PROCEDURE issue_book(VARCHAR, VARCHAR, INTEGER), return_book(INTEGER, DATE),
                           renew_loan(INTEGER, INTEGER) TO lib_librarian;

\echo '--- Матриця прав на модифікацію ---'
SELECT t.tbl AS "таблиця",
       has_table_privilege(r.role, t.tbl, 'INSERT') AS "insert",
       has_any_column_privilege(r.role, t.tbl, 'UPDATE') AS "update (хоч один стовпець)",
       has_table_privilege(r.role, t.tbl, 'DELETE') AS "delete",
       r.role AS "роль"
FROM (VALUES ('lib_viewer'), ('lib_librarian'), ('lib_admin')) r(role),
     (VALUES ('books'), ('readers'), ('loans')) t(tbl)
ORDER BY r.role, t.tbl;
```

| Роль | Читання | Модифікація |
|---|---|---|
| `lib_viewer` | лише каталог (книги, автори, жанри, філії) | жодної |
| `lib_librarian` | усі таблиці | додавання читачів і бронювань; оновлення лише стовпців `email`, `phone`, `status` читачів; видача і повернення книг тільки через процедури |
| `lib_admin` | усі таблиці | усі операції |

Процедури мають `SECURITY DEFINER` і виконуються з правами власника, тож бібліотекар може видати книгу, хоча прямо змінювати `loans` і `books` не має права. Так усі правила видачі гарантовано проходять через бізнес-логіку.

![Матриця прав](screenshots/17_permissions.png)

```sql
-- Рівень 3, крок 4 (продовження). Перевірка прав: виконуємо команди від імені різних ролей

\echo '=== Переглядач oksana_view ==='
SET ROLE oksana_view;
SELECT title, copies_free FROM books ORDER BY book_id LIMIT 3;
SELECT full_name FROM readers LIMIT 1;                          -- особисті дані читачів недоступні
UPDATE books SET copies_free = 0 WHERE book_id = 1;
RESET ROLE;

\echo '=== Бібліотекар petro_lib ==='
SET ROLE petro_lib;
UPDATE readers SET phone = '+380671119999' WHERE card_no = 'КЧ-0006'
RETURNING card_no, phone;                                       -- дозволено (стовпець phone)
UPDATE readers SET card_no = 'КЧ-1006' WHERE card_no = 'КЧ-0006';   -- стовпець card_no заборонено
UPDATE books SET copies_free = copies_free + 1 WHERE book_id = 2;   -- напряму змінювати книги не можна
DELETE FROM readers WHERE card_no = 'КЧ-0006';                      -- видаляти не можна
CALL issue_book('КЧ-0006', '978-966-14-0911-3');                    -- через процедуру — можна
SELECT current_user AS "хто", session_user AS "сеанс";
RESET ROLE;

\echo '=== Хто виконав видачу — видно в історії змін ==='
SELECT change_id, table_name, operation, changed_by, to_char(changed_at, 'HH24:MI:SS') AS "час"
FROM change_history ORDER BY change_id DESC LIMIT 4;
```

Переглядач не бачить особистих даних читачів і не може нічого змінити. Бібліотекар змінює телефон, але не номер квитка, не може напряму змінити книгу чи видалити читача, а через процедуру видає книгу успішно. В історії змін автором записано `petro_lib`.

![Перевірка прав від імені різних ролей](screenshots/17b_permissions_demo.png)

#### Крок 5. Автоматичне відновлення даних після збою

PostgreSQL записує кожну зміну спочатку в журнал попереднього запису (WAL) і підтверджує COMMIT лише після запису журналу на диск (`synchronous_commit = on`, `fsync = on`). Збій імітовано аварійним завершенням (SIGKILL) серверного процесу, у якому була відкрита непідтверджена транзакція.

```sql
-- Рівень 3, крок 5. Автоматичне відновлення даних після збою.
-- PostgreSQL записує кожну зміну спочатку в журнал попереднього запису (WAL) і лише після цього
-- підтверджує COMMIT. Якщо серверний процес аварійно завершиться, postmaster сам перезапускає
-- сервер і «програє» журнал (redo): підтверджені транзакції відновлюються, непідтверджені — зникають.
--
-- Сценарій (команди в терміналі):
--   1) docker compose exec db psql -U postgres -d library_lab3 -f /sql/18_recovery.sql        -- підготовка
--   2) у фоні запускаємо транзакцію, яка вставляє рядок і «зависає» без COMMIT:
--      docker compose exec -T db psql -U postgres -d library_lab3 \
--        -c "BEGIN; INSERT INTO crash_test(note) VALUES ('uncommitted row'); SELECT pg_sleep(120); COMMIT;" &
--   3) знаходимо її серверний процес і аварійно вбиваємо сигналом SIGKILL (імітація збою):
--      PID=$(docker compose exec -T db psql -U postgres -d library_lab3 -tAc \
--            "SELECT pid FROM pg_stat_activity WHERE query LIKE 'BEGIN; INSERT INTO crash_test%'")
--      docker compose exec db kill -9 $PID
--   4) docker compose logs db --tail 12     -- у журналі видно автоматичне відновлення
--   5) docker compose exec db psql -U postgres -d library_lab3 -f /sql/18b_recovery_check.sql

DROP TABLE IF EXISTS crash_test;
CREATE TABLE crash_test (
    id      SERIAL PRIMARY KEY,
    note    TEXT NOT NULL,
    created TIMESTAMPTZ DEFAULT clock_timestamp()
);

SHOW synchronous_commit;     -- on: COMMIT повертається лише після запису WAL на диск
SHOW fsync;

INSERT INTO crash_test (note) VALUES ('підтверджено до збою №1'), ('підтверджено до збою №2');
SELECT * FROM crash_test;
SELECT pg_current_wal_lsn() AS "позиція WAL до збою";
```

```bash
docker compose exec -T db psql -U postgres -d library_lab3 \
  -c "BEGIN; INSERT INTO crash_test(note) VALUES ('uncommitted row'); SELECT pg_sleep(120); COMMIT;" < /dev/null > crash.log 2>&1 &
PID=$(docker compose exec -T db psql -U postgres -d library_lab3 -tAc \
      "SELECT pid FROM pg_stat_activity WHERE query LIKE 'BEGIN; INSERT INTO crash_test%'")
docker compose exec db kill -9 $PID
cat crash.log
```

![Імітація збою](screenshots/18_crash.png)

Після загибелі серверного процесу головний процес PostgreSQL (postmaster) **сам** завершує всі сеанси, перезапускає сервер і виконує відновлення за журналом. У журналі видно: `database system was not properly shut down; automatic recovery in progress` → `redo starts` → `redo done` → `database system is ready to accept connections`. Втручання адміністратора не потрібне.

```sql
-- Рівень 3, крок 5 (продовження). Стан після автоматичного відновлення
SELECT pg_is_in_recovery() AS "ще відновлюється?",
       now()::time(0)       AS "зараз";
SELECT * FROM crash_test ORDER BY id;          -- рядка 'uncommitted row' немає
SELECT COUNT(*) AS books, SUM(copies_free) AS free_copies FROM books;   -- основні дані цілі
SELECT pg_current_wal_lsn() AS "позиція WAL після відновлення";
```

Обидва підтверджені рядки збереглися, непідтверджений рядок `uncommitted row` відсутній (атомарність), основні дані бібліотеки цілі (довговічність).

![Журнал відновлення та стан даних](screenshots/18_recovery.png)

#### Крок 6. Інтерфейс перегляду та відкату змін за період

```sql
-- Рівень 3, крок 6. Інтерфейс перегляду та відкату змін за період (на основі change_history)

-- Звіт: що змінилося за період, з поясненням людською мовою
CREATE OR REPLACE FUNCTION changes_report(p_from TIMESTAMPTZ, p_to TIMESTAMPTZ DEFAULT now(), p_table TEXT DEFAULT NULL)
RETURNS TABLE (change_id BIGINT, "час" TEXT, "таблиця" TEXT, "рядок" INTEGER, "дія" TEXT, "хто" TEXT, "що змінено" TEXT)
LANGUAGE sql STABLE AS $$
    SELECT h.change_id,
           to_char(h.changed_at, 'DD.MM HH24:MI:SS'),
           h.table_name, h.row_id,
           CASE h.operation WHEN 'I' THEN 'додано' WHEN 'U' THEN 'змінено' ELSE 'видалено' END,
           h.changed_by,
           CASE h.operation
               WHEN 'U' THEN (SELECT string_agg(c || ': ' || COALESCE(h.old_data ->> c, '∅') || ' → ' || COALESCE(h.new_data ->> c, '∅'), '; ')
                              FROM unnest(h.changed_cols) c WHERE c <> 'version')
               WHEN 'I' THEN left(h.new_data::text, 60)
               ELSE left(h.old_data::text, 60)
           END
    FROM change_history h
    WHERE h.changed_at BETWEEN p_from AND p_to
      AND (p_table IS NULL OR h.table_name = p_table)
    ORDER BY h.change_id
$$;

-- Відкат усіх змін таблиці за період у зворотному порядку:
-- INSERT -> DELETE, UPDATE -> повернення старих значень змінених стовпців, DELETE -> відновлення рядка
CREATE OR REPLACE FUNCTION undo_changes(p_table TEXT, p_from TIMESTAMPTZ, p_to TIMESTAMPTZ DEFAULT now())
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE h change_history; pk TEXT; sets TEXT; cnt INTEGER := 0;
BEGIN
    pk := CASE p_table WHEN 'readers' THEN 'reader_id' WHEN 'books' THEN 'book_id'
                       WHEN 'book_holds' THEN 'hold_id' END;
    IF pk IS NULL THEN RAISE EXCEPTION 'Відкат для таблиці % не підтримується', p_table; END IF;

    FOR h IN SELECT * FROM change_history
             WHERE table_name = p_table AND changed_at BETWEEN p_from AND p_to
             ORDER BY change_id DESC
    LOOP
        IF h.operation = 'I' THEN
            EXECUTE format('DELETE FROM %I WHERE %I = $1', p_table, pk) USING h.row_id;
        ELSIF h.operation = 'U' THEN
            SELECT string_agg(format('%I = (jsonb_populate_record(NULL::%I, $1)).%I', c, p_table, c), ', ')
            INTO sets FROM unnest(h.changed_cols) c WHERE c <> 'version';
            IF sets IS NOT NULL THEN
                EXECUTE format('UPDATE %I SET %s WHERE %I = $2', p_table, sets, pk) USING h.old_data, h.row_id;
            END IF;
        ELSE
            EXECUTE format('INSERT INTO %I SELECT * FROM jsonb_populate_record(NULL::%I, $1)', p_table, p_table)
            USING h.old_data;
        END IF;
        cnt := cnt + 1;
    END LOOP;
    RETURN cnt;
END $$;

\echo '--- «Помилкова» пакетна операція: стажер помилково змінив статуси й телефони та додав зайвого читача ---'
SELECT clock_timestamp() AS t_mistake \gset
UPDATE readers SET status = 'blocked' WHERE reader_id IN (1, 2, 4);
UPDATE readers SET phone = NULL WHERE reader_id IN (2, 5);
INSERT INTO readers (card_no, full_name) VALUES ('КЧ-0050', 'Тестовий Запис Стажера');
SELECT reader_id, card_no, full_name, status, phone FROM readers ORDER BY reader_id;

\echo '--- Перегляд змін таблиці readers за останню хвилину ---'
SELECT * FROM changes_report(:'t_mistake', now(), 'readers');

\echo '--- Відкат усіх змін readers з моменту помилки ---'
SELECT undo_changes('readers', :'t_mistake', clock_timestamp()) AS "відкочено змін";
SELECT reader_id, card_no, full_name, status, phone FROM readers ORDER BY reader_id;
```

- `changes_report(з, по, таблиця)` — звіт про всі зміни за період людською мовою: що, ким і коли змінено (наприклад, `status: active → blocked`).
- `undo_changes(таблиця, з, по)` — відкат усіх змін таблиці за період у зворотному порядку: додані рядки видаляються, у змінених повертаються старі значення **лише змінених стовпців**, видалені рядки відновлюються з `jsonb`. Динамічний SQL використовує `format('%I')`, тому імена таблиць і стовпців безпечно екрануються. Сам відкат теж потрапляє в історію, тому його можна переглянути або скасувати.

У демонстрації стажер помилково заблокував трьох читачів, стер два телефони й додав зайвий запис. Звіт показав 6 змін, а `undo_changes` повернув таблицю `readers` до стану перед помилкою.

![Перегляд і відкат змін](screenshots/19_history_ui.png)

## Висновки

1. Обмеження цілісності (PRIMARY KEY, FOREIGN KEY, UNIQUE, CHECK, NOT NULL, частковий унікальний індекс) не пропускають некоректні дані незалежно від того, яка програма їх вносить. Кожна помилка в роботі відхилялась із назвою конкретного обмеження.
2. Безпечна модифікація — це попередній SELECT з тією самою умовою, точна умова WHERE і RETURNING для контролю. UPDATE і DELETE без WHERE в роботі не використовувались.
3. Транзакції зробили видачу, повернення та передачу книги з черги атомарними. ROLLBACK скасовує всі зміни після помилки, SAVEPOINT дозволяє відкотити лише частину, а каскадні дії (CASCADE, SET NULL, RESTRICT) автоматично узгоджують пов'язані таблиці.
4. Тригери ведуть історію змін для всіх таблиць однією функцією і автоматично підтримують кількість вільних примірників. Блокування `FOR UPDATE` / `NOWAIT` / `SKIP LOCKED` запобігає втраченим оновленням при паралельній роботі.
5. На рівні 3 реалізовано версіонування з переглядом стану на будь-який момент, відкладені операції з автоматичним виконанням планувальником, бізнес-логіку в процедурах, ролі з правами на рівні стовпців і SECURITY DEFINER, а також відкат змін за період. На практиці перевірено автоматичне відновлення PostgreSQL після аварійного збою за журналом WAL.

## Відповіді на контрольні запитання

1. **INSERT** додає рядки, **UPDATE** змінює наявні, **DELETE** видаляє. При вставці треба враховувати NOT NULL, UNIQUE, CHECK і наявність батьківського запису (FOREIGN KEY); при оновленні — ті самі обмеження та ON UPDATE-дії зовнішніх ключів; при видаленні — залежні записи (RESTRICT / CASCADE / SET NULL).
2. WHERE визначає, які рядки змінюються. Без неї UPDATE змінить, а DELETE видалить **усі** рядки таблиці. Наприклад, `UPDATE readers SET status = 'blocked'` без умови заблокує всіх читачів. Тому спочатку виконують SELECT з тією самою умовою і працюють у транзакції.
3. Транзакція — група операцій, що виконується як одне ціле. **Atomicity**: видача (рядок у loans + мінус примірник) відбувається повністю або ніяк (крок 5). **Consistency**: після транзакції всі обмеження виконуються (`copies_free <= copies_total`). **Isolation**: паралельні транзакції не бачать незавершених змін одна одної і не псують їх (блокування, крок 6). **Durability**: підтверджені дані переживають збій сервера (WAL, рівень 3, крок 5).
4. **COMMIT** фіксує всі зміни транзакції, **ROLLBACK** скасовує їх. COMMIT — коли всі кроки бізнес-операції успішні, ROLLBACK — після помилки або коли операцію треба скасувати (демонстрація без збереження, перевірка «що буде, якщо»).
5. SAVEPOINT — проміжна точка всередині транзакції. `ROLLBACK TO SAVEPOINT` скасовує лише зміни після точки, а транзакція продовжується (імпорт книг, де одна з помилкою — крок 3). Звичайний ROLLBACK скасував би все.
6. PRIMARY KEY — унікальна ідентифікація рядка; FOREIGN KEY — посилання лише на наявні записи; UNIQUE — без дублікатів (ISBN, квиток); CHECK — довільне правило (формат телефону, `copies_free <= copies_total`); NOT NULL — обов'язкове значення; DEFAULT — значення за замовчуванням.
7. Каскадні операції визначають, що станеться з дочірніми записами при зміні або видаленні батьківського: CASCADE — змінити / видалити разом (код філії, бронювання читача); SET NULL — обнулити посилання (книги закритої філії); SET DEFAULT — поставити значення за замовчуванням; RESTRICT / NO ACTION — заборонити операцію (видачі книг).
8. Тригери автоматично виконують дії при зміні даних: ведуть журнал змін (`trg_history`), підтримують похідні значення (`copies_free`), створюють версії записів, перевіряють складні правила. Вони спрацьовують незалежно від програми, що змінює дані.
9. Без блокувань можливі втрачені оновлення (два бібліотекарі одночасно змінюють кількість примірників, і одна зміна зникає), видача останнього примірника двом людям, неузгоджені читання. `SELECT … FOR UPDATE` змушує другу транзакцію чекати; `NOWAIT` повертає помилку одразу; `SKIP LOCKED` бере вільні рядки.
10. Рівні ізоляції: **Read Committed** (за замовчуванням у PostgreSQL) — немає «брудного» читання, але можливі неповторювані читання; **Repeatable Read** — знімок даних на початок транзакції, без неповторюваних і фантомних читань (у PostgreSQL); **Serializable** — результат як при послідовному виконанні, ціна — можливі помилки серіалізації, які треба повторювати. Для звичайних операцій (видача, повернення) достатньо Read Committed з `FOR UPDATE`; для звітів, що мають бачити узгоджений знімок, — Repeatable Read; для складних фінансових розрахунків — Serializable.
