-- Крок 1. Підготовка: наповнення бази великим обсягом даних, щоб різниця з індексами була помітною.
-- Генеруються 30 000 клієнтів, 40 000 авто, 200 000 нарядів за 3 роки, роботи в нарядах та оплати.
-- Бізнес-тригери на час генерації вимкнено (session_replication_role = replica), суми розраховуються одним UPDATE.
\set QUIET on
\timing on
SET session_replication_role = replica;

INSERT INTO clients (full_name, phone, email, discount_pct, created_at)
SELECT (ARRAY['Олександр','Ірина','Сергій','Наталія','Віталій','Оксана','Богдан','Юлія','Тарас','Марія'])[1 + g % 10] || ' ' ||
       (ARRAY['Мельник','Шевчук','Бойко','Коваленко','Ткачук','Кравчук','Олійник','Савчук','Лисенко','Гнатюк','Поліщук'])[1 + g % 11],
       '+38067' || lpad(g::text, 7, '0'),
       CASE WHEN g % 3 = 0 THEN 'client' || g || '@mail.ua' END,
       (ARRAY[0, 0, 0, 0, 5, 10])[1 + g % 6],
       now() - (g % 1500) * INTERVAL '1 day'
FROM generate_series(1, 30000) g;

INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
SELECT 13 + (g * 7919) % 30000,
       'XTA' || lpad(g::text, 14, '0'),
       (ARRAY['AC','AA','BC','BK','AI','KA'])[1 + g % 6] || lpad((g % 10000)::text, 4, '0') ||
       (ARRAY['AB','BC','CE','EH','HK','KM','MO','OP','PT','TX','XA','IA'])[1 + (g / 10000) % 12],
       (ARRAY['Toyota','Volkswagen','Skoda','Renault','Hyundai','Kia','Ford','Nissan','BMW','Mazda'])[1 + g % 10],
       (ARRAY['Corolla','Passat','Octavia','Megane','Tucson','Sportage','Focus','Qashqai','X5','6'])[1 + g % 10],
       1998 + g % 28, (g * 37) % 320000
FROM generate_series(1, 40000) g;

INSERT INTO repair_orders (car_id, manager_id, opened_at, closed_at, status, complaint, mileage_in)
SELECT 15 + (g::bigint * 104729) % 39990, 1 + g % 2, ts,
       CASE WHEN g > 199400 THEN NULL WHEN g % 50 = 0 THEN ts + INTERVAL '2 hours' ELSE ts + INTERVAL '1 day' END,
       CASE WHEN g > 199400 THEN (ARRAY['new','in_progress','waiting_parts'])[1 + g % 3]
            WHEN g % 50 = 0 THEN 'cancelled' ELSE 'done' END,
       (ARRAY['Планове ТО','Стук у підвісці','Скрип гальм','Не заводиться','Горить Check Engine','Заміна шин',
              'Не працює кондиціонер','Вібрація керма'])[1 + g % 8],
       (g * 13) % 300000
FROM generate_series(1, 200000) g, LATERAL (SELECT now() - INTERVAL '3 years' + g * INTERVAL '473 seconds' AS ts) t;

-- 1–2 роботи на наряд; виконавці — працівники 3–10 (не менеджери)
INSERT INTO order_services (order_id, service_id, mechanic_id, hours, price)
SELECT o.order_id, s.service_id, 3 + abs(hashint4(o.order_id * 100 + s.service_id)) % 8, s.norm_hours, ROUND(s.norm_hours * s.hour_price, 2)
FROM repair_orders o
JOIN services s ON s.service_id IN (1 + o.order_id % 12, 1 + (o.order_id * 7 + 3) % 12)
WHERE o.order_id > 15 AND o.status <> 'cancelled';

UPDATE repair_orders o SET total_amount = w.total
FROM (SELECT order_id, SUM(price) AS total FROM order_services GROUP BY order_id) w
WHERE w.order_id = o.order_id AND o.order_id > 15;

INSERT INTO payments (order_id, paid_at, amount, method)
SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2),
       (ARRAY['card','cash','transfer','card'])[1 + o.order_id % 4]
FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id)
WHERE o.order_id > 15 AND o.status = 'done';

SET session_replication_role = DEFAULT;
ANALYZE;
\timing off
\set QUIET off
SELECT 'clients' AS "таблиця", COUNT(*) AS "записів", pg_size_pretty(pg_total_relation_size('clients')) AS "розмір" FROM clients
UNION ALL SELECT 'cars', COUNT(*), pg_size_pretty(pg_total_relation_size('cars')) FROM cars
UNION ALL SELECT 'repair_orders', COUNT(*), pg_size_pretty(pg_total_relation_size('repair_orders')) FROM repair_orders
UNION ALL SELECT 'order_services', COUNT(*), pg_size_pretty(pg_total_relation_size('order_services')) FROM order_services
UNION ALL SELECT 'payments', COUNT(*), pg_size_pretty(pg_total_relation_size('payments')) FROM payments;

\echo '=== Наявні індекси (лише первинні ключі та UNIQUE зі схеми) ==='
SELECT tablename AS "таблиця", indexname AS "індекс" FROM pg_indexes
WHERE schemaname = 'public' AND tablename IN ('cars', 'repair_orders', 'order_services', 'payments')
ORDER BY 1, 2;
