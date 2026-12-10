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
