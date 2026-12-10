-- Складний запит 1 (використовується в кроках 2 і 3)
\pset pager off
\echo '--- Запит 1. Історія обслуговування всіх авто клієнта № 777 (наряди, роботи, сума) ---'
EXPLAIN (ANALYZE, BUFFERS OFF, COSTS OFF)
SELECT a.plate, o.order_id, o.opened_at::date, o.status, COUNT(os.service_id) AS works, o.total_amount
FROM clients c
JOIN cars a           ON a.client_id = c.client_id
JOIN repair_orders o  ON o.car_id = a.car_id
LEFT JOIN order_services os ON os.order_id = o.order_id
WHERE c.client_id = 777
GROUP BY a.plate, o.order_id
ORDER BY o.opened_at DESC;
