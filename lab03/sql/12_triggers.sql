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
