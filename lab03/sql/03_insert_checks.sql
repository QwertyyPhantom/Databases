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
