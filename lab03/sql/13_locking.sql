-- Рівень 2, крок 6. Блокування записів при паралельному доступі.
-- Виконується у ДВОХ терміналах (сеанс A і сеанс B), команди вводяться по черзі.
-- Ситуація: два бібліотекарі одночасно оприбутковують нові примірники «Берестечка» (book_id = 2).
-- Без блокування одне зі збільшень могло б загубитися (lost update); з блокуванням друге чекає на перше.

-- ===== Сеанс A =====
BEGIN;
SELECT book_id, title, copies_free FROM books WHERE book_id = 2 FOR UPDATE;   -- рядок заблоковано
UPDATE books SET copies_total = copies_total + 1, copies_free = copies_free + 1 WHERE book_id = 2;

-- ===== Сеанс B (поки A не завершив транзакцію) =====
-- 1) одразу отримати помилку замість очікування
SELECT book_id, title FROM books WHERE book_id = 2 FOR UPDATE NOWAIT;        -- ERROR: could not obtain lock
-- 2) взяти інший, незаблокований рядок (так працюють черги завдань і бронювань)
SELECT book_id, title FROM books WHERE copies_free > 0 ORDER BY book_id LIMIT 1 FOR UPDATE SKIP LOCKED;
-- 3) звичайне оновлення чекає, доки A завершить транзакцію
UPDATE books SET copies_total = copies_total + 1, copies_free = copies_free + 1 WHERE book_id = 2;  -- «висить»

-- ===== Сеанс A =====
-- хто кого блокує
SELECT pid, wait_event_type, pg_blocking_pids(pid) AS blocked_by, left(query, 45) AS query
FROM pg_stat_activity WHERE datname = 'library_lab3' AND pid <> pg_backend_pid();

COMMIT;      -- після цього очікувальний UPDATE у сеансі B виконується

-- ===== Сеанс B =====
SELECT book_id, title, copies_total, copies_free FROM books WHERE book_id = 2;   -- обидва збільшення враховано

