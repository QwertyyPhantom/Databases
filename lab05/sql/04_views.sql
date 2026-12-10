-- Крок 4. Представлення для часто використовуваних запитів
\set QUIET on
\pset pager off
-- 1) Картка автомобіля: власник, кількість ремонтів, дата останнього візиту, загальні витрати
CREATE OR REPLACE VIEW v_car_service_card AS
SELECT a.car_id, a.plate, a.make || ' ' || a.model AS car, a.year, a.mileage_km,
       c.full_name AS owner, c.phone,
       COUNT(o.order_id)                                   AS visits,
       MAX(o.opened_at)::date                              AS last_visit,
       COALESCE(SUM(o.total_amount) FILTER (WHERE o.status = 'done'), 0) AS spent
FROM cars a
JOIN clients c USING (client_id)
LEFT JOIN repair_orders o ON o.car_id = a.car_id
GROUP BY a.car_id, c.client_id;

-- 2) Робоча черга: незакриті наряди з тривалістю очікування і призначеними майстрами
CREATE OR REPLACE VIEW v_open_orders_queue AS
SELECT o.order_id, o.status, o.opened_at::timestamp(0) AS opened_at,
       date_part('day', now() - o.opened_at)::int AS days_waiting,
       a.plate, a.make || ' ' || a.model AS car, o.complaint,
       (SELECT string_agg(DISTINCT e.full_name, ', ') FROM order_services os
          JOIN employees e ON e.employee_id = os.mechanic_id WHERE os.order_id = o.order_id) AS mechanics
FROM repair_orders o JOIN cars a USING (car_id)
WHERE o.status IN ('new', 'in_progress', 'waiting_parts');

\set QUIET off
\echo '=== Картка авто AC1234BK (одним рядком замість JOIN трьох таблиць) ==='
SELECT * FROM v_car_service_card WHERE plate = 'AC1234BK';
\echo '=== Найдовше очікують ==='
SELECT order_id, status, opened_at, days_waiting, plate, car, mechanics FROM v_open_orders_queue
ORDER BY days_waiting DESC, order_id LIMIT 8;
\echo '=== Розподіл черги за статусами ==='
SELECT status, COUNT(*) FROM v_open_orders_queue GROUP BY status ORDER BY 2 DESC;
