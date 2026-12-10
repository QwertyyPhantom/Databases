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
