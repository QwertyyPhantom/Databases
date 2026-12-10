-- Запити до бази СТО (каталог queries/ не виконується при ініціалізації; запуск:
--   docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/queries.sql)
--   аналітика — у файлі analytics.sql

\echo '=== Рівень 1. Запит 1 (фільтрація): автомобілі старші за 10 років з пробігом понад 180 000 км ==='
SELECT plate, make, model, year, mileage_km
FROM cars
WHERE year <= EXTRACT(YEAR FROM CURRENT_DATE) - 10 AND mileage_km > 180000
ORDER BY mileage_km DESC;

\echo '=== Запит 2 (JOIN): відкриті наряди з клієнтом, авто і менеджером ==='
SELECT o.order_id, o.opened_at::date AS opened, o.status, c.full_name AS client, a.plate,
       a.make || ' ' || a.model AS car, e.full_name AS manager
FROM repair_orders o
JOIN cars a      ON a.car_id = o.car_id
JOIN clients c   ON c.client_id = a.client_id
LEFT JOIN employees e ON e.employee_id = o.manager_id
WHERE o.status IN ('new', 'in_progress', 'waiting_parts')
ORDER BY o.opened_at;

\echo '=== Запит 3 (агрегація): кількість і сума нарядів кожного клієнта ==='
SELECT c.full_name, COUNT(o.order_id) AS orders, COALESCE(SUM(o.total_amount), 0) AS total
FROM clients c
LEFT JOIN cars a          ON a.client_id = c.client_id
LEFT JOIN repair_orders o ON o.car_id = a.car_id AND o.status = 'done'
GROUP BY c.client_id
ORDER BY total DESC;

\echo '=== Запит 4 (підзапит): запчастини, дорожчі за середню ціну свого бренду ==='
SELECT sku, name, brand, unit_price
FROM parts p
WHERE unit_price > (SELECT AVG(unit_price) FROM parts p2 WHERE p2.brand = p.brand)
ORDER BY brand, unit_price DESC;

\echo '=== Запит 5 (NOT EXISTS): клієнти, які ще жодного разу не ремонтувалися ==='
SELECT c.full_name, c.phone
FROM clients c
WHERE NOT EXISTS (SELECT 1 FROM cars a JOIN repair_orders o ON o.car_id = a.car_id
                  WHERE a.client_id = c.client_id AND o.status = 'done');

