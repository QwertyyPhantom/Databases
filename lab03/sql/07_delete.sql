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
