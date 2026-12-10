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
