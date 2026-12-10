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
