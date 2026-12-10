-- Крок 15 (рівень 3). Моніторинг продуктивності (запускається скриптом scripts/monitor.sh)
\pset pager off
\echo '======== 1. Використання індексів (скільки разів кожен індекс застосовувався) ========'
SELECT relname AS "таблиця", indexrelname AS "індекс", idx_scan AS "сканувань",
       idx_tup_fetch AS "рядків отримано", pg_size_pretty(pg_relation_size(indexrelid)) AS "розмір"
FROM pg_stat_user_indexes WHERE schemaname = 'public' AND relname NOT LIKE 'mv_%'
ORDER BY idx_scan DESC LIMIT 12;

\echo '======== 2. Індекси, які жодного разу не використовувались (кандидати на видалення) ========'
SELECT relname AS "таблиця", indexrelname AS "індекс", pg_size_pretty(pg_relation_size(i.indexrelid)) AS "розмір"
FROM pg_stat_user_indexes i JOIN pg_index x USING (indexrelid)
WHERE idx_scan = 0 AND NOT x.indisunique AND schemaname = 'public'
ORDER BY pg_relation_size(i.indexrelid) DESC;

\echo '======== 3. Таблиці, які частіше читаються послідовним скануванням ========'
SELECT relname AS "таблиця", seq_scan, idx_scan,
       ROUND(100.0 * idx_scan / NULLIF(seq_scan + idx_scan, 0), 1) AS "% через індекс", n_live_tup AS "рядків"
FROM pg_stat_user_tables WHERE n_live_tup > 1000 ORDER BY seq_scan DESC;

\echo '======== 4. Частка звернень, обслужених з кешу (норма > 99 %) ========'
SELECT datname, ROUND(100.0 * blks_hit / NULLIF(blks_hit + blks_read, 0), 2) AS "cache hit, %"
FROM pg_stat_database WHERE datname = current_database();

\echo '======== 5. П’ять найповільніших запитів на читання (середній час) (pg_stat_statements) ========'
SELECT calls AS "викликів", ROUND(mean_exec_time::numeric, 2) AS "сер., мс", ROUND(max_exec_time::numeric, 2) AS "макс., мс",
       left(regexp_replace(query, '\s+', ' ', 'g'), 70) AS "запит"
FROM pg_stat_statements
WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
  AND query ~* '^\s*(select|with)' AND query NOT ILIKE '%pg_stat%' AND query NOT ILIKE '%pg_catalog%'
ORDER BY mean_exec_time DESC LIMIT 5;
