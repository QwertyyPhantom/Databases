-- Рівень 3, крок 2 (продовження). Через ~30 секунд після планування: що виконав планувальник
SELECT job_id, kind, status, result,
       to_char(run_at, 'DD.MM HH24:MI:SS') AS run_at, to_char(done_at, 'HH24:MI:SS') AS done_at
FROM deferred_jobs ORDER BY job_id;

\echo 'Наслідки виконаних операцій:'
SELECT hold_id, book_id, status FROM book_holds WHERE status = 'expired';
SELECT f.loan_id, r.full_name, f.days_late, f.amount
FROM fines f JOIN loans l USING (loan_id) JOIN readers r USING (reader_id) ORDER BY f.amount DESC;
SELECT reader_id, full_name, status FROM readers WHERE reader_id = 3;
SELECT book_id, title, copies_total, copies_free FROM books WHERE book_id = 5;
