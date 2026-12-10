-- Крок 9 (рівень 2). Повноцінний журнал змін audit_log для INSERT, UPDATE і DELETE кількох таблиць
\set QUIET on
\pset pager off
CREATE TABLE audit_log (
    audit_id   BIGSERIAL PRIMARY KEY,
    operation  VARCHAR(6)  NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    table_name TEXT        NOT NULL,
    record_id  TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed_by TEXT        NOT NULL DEFAULT current_user,
    old_values JSONB,                 -- рядок до зміни (UPDATE, DELETE)
    new_values JSONB                  -- рядок після зміни (INSERT, UPDATE)
);
CREATE INDEX idx_audit_table_record ON audit_log (table_name, record_id);

-- Універсальна функція: назва стовпця первинного ключа передається аргументом тригера (TG_ARGV[0]),
-- тому одна функція обслуговує таблиці з різними ключами (client_id, car_id, order_id ...)
CREATE OR REPLACE FUNCTION audit_changes() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE v_old JSONB; v_new JSONB;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_old := to_jsonb(OLD); END IF;
    IF TG_OP <> 'DELETE' THEN v_new := to_jsonb(NEW); END IF;
    IF TG_OP = 'UPDATE' AND v_old = v_new THEN RETURN NULL; END IF;     -- нічого не змінилось
    INSERT INTO audit_log (operation, table_name, record_id, changed_by, old_values, new_values)
    VALUES (TG_OP, TG_TABLE_NAME, COALESCE(v_new, v_old) ->> TG_ARGV[0], session_user, v_old, v_new);
    RETURN NULL;
END $$;

CREATE TRIGGER trg_audit_clients AFTER INSERT OR UPDATE OR DELETE ON clients
    FOR EACH ROW EXECUTE FUNCTION audit_changes('client_id');
CREATE TRIGGER trg_audit_cars AFTER INSERT OR UPDATE OR DELETE ON cars
    FOR EACH ROW EXECUTE FUNCTION audit_changes('car_id');
CREATE TRIGGER trg_audit_orders AFTER INSERT OR UPDATE OR DELETE ON repair_orders
    FOR EACH ROW EXECUTE FUNCTION audit_changes('order_id');
CREATE TRIGGER trg_audit_payments AFTER INSERT OR UPDATE OR DELETE ON payments
    FOR EACH ROW EXECUTE FUNCTION audit_changes('payment_id');

-- Демонстрація: повний цикл — новий клієнт, авто, наряд, зміна, видалення
INSERT INTO clients (full_name, phone, email) VALUES ('Роман Дячук', '+380661234321', 'r.diachuk@ukr.net');
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES ((SELECT client_id FROM clients WHERE phone = '+380661234321'), 'TMBJJ7NE1J0123456', 'AC5151AM', 'Skoda', 'Octavia', 2018, 141000);
SELECT create_order((SELECT car_id FROM cars WHERE plate = 'AC5151AM'), 'Заміна ременя ГРМ', 1) AS order_id \gset
UPDATE clients SET email = 'roman.diachuk@gmail.com', discount_pct = 5 WHERE phone = '+380661234321';
CALL cancel_order(:order_id);
DELETE FROM repair_orders WHERE order_id = :order_id;

\set QUIET off
\echo '=== Журнал: тип операції, таблиця, час, користувач ==='
SELECT audit_id, operation, table_name, record_id, changed_at::time(0) AS "час", changed_by FROM audit_log ORDER BY audit_id;
\echo '=== UPDATE клієнта: лише змінені поля (старе → нове) ==='
SELECT key AS "поле", old_values -> key AS "було", new_values -> key AS "стало"
FROM audit_log, jsonb_object_keys(new_values) key
WHERE table_name = 'clients' AND operation = 'UPDATE' AND old_values -> key IS DISTINCT FROM new_values -> key;
\echo '=== DELETE: видалений наряд зберігся в журналі повністю ==='
SELECT jsonb_pretty(old_values) FROM audit_log WHERE table_name = 'repair_orders' AND operation = 'DELETE';
