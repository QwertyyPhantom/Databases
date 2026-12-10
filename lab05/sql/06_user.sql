-- Крок 6. Користувач з обмеженими правами: адміністратор приймання (рецепція)
\pset pager off
DO $$ BEGIN                                   -- для повторного запуску скрипту
    IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'reception') THEN DROP OWNED BY reception; DROP ROLE reception; END IF;
END $$;
CREATE USER reception WITH PASSWORD 'reception_2026';
GRANT CONNECT ON DATABASE sto TO reception;
GRANT USAGE ON SCHEMA public TO reception;
GRANT SELECT, INSERT, UPDATE ON clients, cars TO reception;                 -- реєстрація клієнтів і авто
GRANT SELECT (order_id, car_id, status, opened_at, complaint) ON repair_orders TO reception;  -- лише окремі стовпці
GRANT SELECT ON v_open_orders_queue TO reception;
GRANT USAGE ON SEQUENCE clients_client_id_seq, cars_car_id_seq TO reception;

\echo '=== Матриця прав reception ==='
SELECT t AS "таблиця",
       has_table_privilege('reception', t, 'SELECT') AS "select",
       has_any_column_privilege('reception', t, 'SELECT') AS "select стовпців",
       has_table_privilege('reception', t, 'INSERT') AS "insert",
       has_table_privilege('reception', t, 'UPDATE') AS "update",
       has_table_privilege('reception', t, 'DELETE') AS "delete"
FROM unnest(ARRAY['clients', 'cars', 'repair_orders', 'payments', 'parts']) t;

\echo '=== Перевірка від імені reception ==='
SET ROLE reception;
SELECT current_user;
INSERT INTO clients (full_name, phone) VALUES ('Ганна Литвин', '+380501230099') RETURNING client_id, full_name;
SELECT order_id, status, opened_at::date FROM repair_orders WHERE status = 'new' ORDER BY order_id LIMIT 2;
SELECT total_amount FROM repair_orders LIMIT 1;            -- стовпця з сумою немає в дозволених
SELECT * FROM payments LIMIT 1;                            -- фінанси закриті
DELETE FROM clients WHERE phone = '+380501230099';         -- видаляти не можна
RESET ROLE;
DELETE FROM clients WHERE phone = '+380501230099';
