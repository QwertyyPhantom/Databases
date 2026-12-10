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
