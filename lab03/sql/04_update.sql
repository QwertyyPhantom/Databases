-- Рівень 1, крок 3. Безпечне оновлення записів
-- Правило: спочатку SELECT з тією самою умовою WHERE, потім UPDATE і перевірка через RETURNING.

\echo '1) Які видачі прострочені на 01.12.2026? (перевірка перед оновленням)'
SELECT loan_id, book_id, reader_id, due_on
FROM loans
WHERE returned_on IS NULL AND due_on < DATE '2026-12-01';

\echo '2) Блокуємо читачів з простроченими видачами — лише тих, хто ще active'
UPDATE readers
SET status = 'blocked'
WHERE status = 'active'
  AND reader_id IN (SELECT reader_id FROM loans
                    WHERE returned_on IS NULL AND due_on < DATE '2026-12-01')
RETURNING reader_id, card_no, full_name, status;

\echo '3) Оновлення за первинним ключем: новий email однієї читачки'
UPDATE readers
SET email = 'n.bondar@ukr.net', phone = '+380952223344'
WHERE reader_id = 6
RETURNING reader_id, full_name, email, phone;

\echo '4) Закупили ще 2 примірники «Маруся Чурай»: збільшуємо обидва лічильники'
UPDATE books
SET copies_total = copies_total + 2,
    copies_free  = copies_free  + 2
WHERE isbn = '978-966-03-4567-1'
RETURNING book_id, title, copies_total, copies_free;

\echo '5) Оновлення, що порушує CHECK, не застосовується зовсім'
UPDATE books SET copies_free = copies_free + 10 WHERE book_id = 2;

\echo '6) Умова без збігів нічого не змінює (UPDATE 0) — це краще, ніж змінити зайве'
UPDATE readers SET status = 'left' WHERE card_no = 'КЧ-9999';
