-- Перевірка ефективності індексів на великому обсязі даних.
-- Тестові записи додаються в транзакції і наприкінці відкочуються (ROLLBACK) — робоча база не змінюється.
-- Запуск: docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/explain.sql
\set QUIET on
\pset pager off
BEGIN;
SET LOCAL session_replication_role = replica;      -- тригери аудиту на час генерації вимкнено
INSERT INTO clients (full_name, phone, discount_pct)
SELECT 'Тестовий клієнт ' || g, '+38050' || lpad(g::text, 7, '0'), 0 FROM generate_series(1, 50000) g;
INSERT INTO repair_orders (car_id, opened_at, closed_at, status, complaint, total_amount)
SELECT 1 + g % 14, ts, CASE WHEN g % 400 = 0 THEN NULL ELSE ts + INTERVAL '3 hours' END,
       CASE WHEN g % 400 = 0 THEN 'in_progress' ELSE 'done' END, 'Тестовий наряд', 1000 + g % 5000
FROM generate_series(1, 200000) g, LATERAL (SELECT now() - g * INTERVAL '7 minutes' AS ts) t;
ANALYZE clients; ANALYZE repair_orders;
SELECT (SELECT COUNT(*) FROM clients) AS clients, (SELECT COUNT(*) FROM repair_orders) AS orders;

\echo '=== 1. Пошук клієнта за частиною імені (ILIKE) — триграмний GIN-індекс ix_clients_name_trgm ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT client_id, full_name FROM clients WHERE full_name ILIKE '%клієнт 4242%';
\echo '--- той самий запит без індексу (послідовне сканування) ---'
SET LOCAL enable_bitmapscan = off; SET LOCAL enable_indexscan = off;
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT client_id, full_name FROM clients WHERE full_name ILIKE '%клієнт 4242%';
RESET enable_bitmapscan; RESET enable_indexscan;

\echo '=== 2. Відкриті наряди, нові спочатку — частковий індекс ix_orders_open ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at DESC LIMIT 20;
\echo '--- без індексів ---'
SET LOCAL enable_bitmapscan = off; SET LOCAL enable_indexscan = off;
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at DESC LIMIT 20;
RESET enable_bitmapscan; RESET enable_indexscan;

\echo '=== 3. Наряди за тиждень (звіт за період) — індекс ix_orders_status_opened ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF) SELECT COUNT(*), SUM(total_amount) FROM repair_orders
WHERE status = 'done' AND opened_at >= now() - INTERVAL '7 days';
ROLLBACK;
-- ROLLBACK не повертає лічильники SERIAL назад — вирівнюємо їх за фактичними даними
SELECT setval('clients_client_id_seq', (SELECT MAX(client_id) FROM clients)),
       setval('repair_orders_order_id_seq', (SELECT MAX(order_id) FROM repair_orders)) \g /dev/null
