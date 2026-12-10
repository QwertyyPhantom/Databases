-- Рівень 3, крок 5 (продовження). Стан після автоматичного відновлення
SELECT pg_is_in_recovery() AS "ще відновлюється?",
       now()::time(0)       AS "зараз";
SELECT * FROM crash_test ORDER BY id;          -- рядка 'uncommitted row' немає
SELECT COUNT(*) AS books, SUM(copies_free) AS free_copies FROM books;   -- основні дані цілі
SELECT pg_current_wal_lsn() AS "позиція WAL після відновлення";
