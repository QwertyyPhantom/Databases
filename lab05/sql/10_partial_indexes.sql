-- Крок 10 (рівень 2). Часткові індекси для запитів з постійною умовою WHERE
\set QUIET on
\pset pager off
\set QUIET off
\echo '=== Запит черги відкритих нарядів БЕЗ часткового індексу ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF)
SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at LIMIT 20;

-- Відкритих нарядів лише ~0,3 %, тож індексувати всі 200 тис. рядків немає сенсу
CREATE INDEX idx_orders_open_partial ON repair_orders (opened_at)
WHERE status IN ('new', 'in_progress', 'waiting_parts');
-- Дорогі ремонти (понад 3000 грн, ~16 % нарядів) — для звіту менеджера про великі чеки
CREATE INDEX idx_orders_big_partial ON repair_orders (total_amount DESC)
WHERE total_amount > 3000;
ANALYZE repair_orders;

\echo '=== Той самий запит З частковим індексом ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF)
SELECT order_id, opened_at, status FROM repair_orders
WHERE status IN ('new', 'in_progress', 'waiting_parts') ORDER BY opened_at LIMIT 20;

\echo '=== Великі чеки: індекс використовується, бо умова запиту входить в умову індексу ==='
EXPLAIN (ANALYZE, COSTS OFF, BUFFERS OFF)
SELECT order_id, total_amount FROM repair_orders WHERE total_amount > 3100 ORDER BY total_amount DESC LIMIT 5;
\echo '=== А для total_amount > 1000 індекс непридатний (умова ширша за умову індексу) ==='
EXPLAIN (COSTS OFF) SELECT order_id FROM repair_orders WHERE total_amount > 1000 ORDER BY total_amount DESC LIMIT 5;

\echo '=== Розмір часткових індексів порівняно з повним індексом на тому самому стовпці (idx_repair_orders_opened з кроку 3) ==='
SELECT indexrelname AS "індекс", pg_size_pretty(pg_relation_size(indexrelid)) AS "розмір",
       (SELECT reltuples::bigint FROM pg_class WHERE oid = indexrelid) AS "рядків в індексі"
FROM pg_stat_user_indexes
WHERE indexrelname IN ('idx_orders_open_partial', 'idx_orders_big_partial', 'idx_repair_orders_opened') ORDER BY 2;
