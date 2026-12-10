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
