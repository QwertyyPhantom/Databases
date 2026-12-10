-- Крок 3. Індекси для найповільніших місць, знайдених у кроці 2, і повторний аналіз тих самих запитів
\pset pager off
-- Запит 1: з'єднання cars → repair_orders виконувалось послідовним скануванням 200 тис. нарядів
CREATE INDEX idx_repair_orders_car   ON repair_orders (car_id);
-- Запит 1: пошук авто клієнта (PostgreSQL не створює індекси для зовнішніх ключів автоматично)
CREATE INDEX idx_cars_client         ON cars (client_id);
-- Запит 2: діапазон дат оплат
CREATE INDEX idx_payments_paid_at    ON payments (paid_at);
-- Запит 3: відбір нарядів за останні 30 днів (діапазон дат) — далі роботи беруться за первинним ключем order_services
CREATE INDEX idx_repair_orders_opened ON repair_orders (opened_at);
ANALYZE cars; ANALYZE repair_orders; ANALYZE payments; ANALYZE order_services;

SELECT indexrelname AS "індекс", relname AS "таблиця", pg_size_pretty(pg_relation_size(indexrelid)) AS "розмір"
FROM pg_stat_user_indexes WHERE indexrelname LIKE 'idx_%' ORDER BY 1;

-- далі ті самі запити q1–q3 виконуються повторно
