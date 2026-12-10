-- Складний запит 3 (використовується в кроках 2 і 3)
\pset pager off
\echo '--- Запит 3. Роботи майстра № 5 за останні 30 днів ---'
EXPLAIN (ANALYZE, BUFFERS OFF, COSTS OFF)
SELECT o.order_id, o.opened_at::date, s.name, os.hours, os.price
FROM order_services os
JOIN repair_orders o ON o.order_id = os.order_id
JOIN services s      ON s.service_id = os.service_id
WHERE os.mechanic_id = 5
  AND o.opened_at >= now() - INTERVAL '30 days'
ORDER BY o.opened_at DESC;
