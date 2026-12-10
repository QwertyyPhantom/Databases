-- Складний запит 2 (використовується в кроках 2 і 3)
\pset pager off
\echo '--- Запит 2. Виручка за минулий місяць у розрізі марок авто ---'
EXPLAIN (ANALYZE, BUFFERS OFF, COSTS OFF)
SELECT a.make, COUNT(*) AS payments, SUM(p.amount) AS revenue
FROM payments p
JOIN repair_orders o ON o.order_id = p.order_id
JOIN cars a          ON a.car_id = o.car_id
WHERE p.paid_at >= date_trunc('month', now()) - INTERVAL '1 month'
  AND p.paid_at <  date_trunc('month', now())
GROUP BY a.make
ORDER BY revenue DESC;
