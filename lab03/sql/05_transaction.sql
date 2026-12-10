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
