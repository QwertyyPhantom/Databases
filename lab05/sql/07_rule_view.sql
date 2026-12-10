-- Крок 7 (рівень 2). Представлення з двох таблиць, яке можна оновлювати завдяки правилу (RULE)
\set QUIET on
\pset pager off
CREATE OR REPLACE VIEW v_car_owners AS
SELECT a.car_id, a.plate, a.make, a.model, a.mileage_km, c.client_id, c.full_name AS owner, c.phone
FROM cars a JOIN clients c USING (client_id);

-- Представлення з JOIN PostgreSQL не оновлює автоматично. Правило описує, що робити з UPDATE:
-- пробіг змінюється в cars, телефон — у clients; інші стовпці змінювати через представлення не можна.
CREATE OR REPLACE RULE v_car_owners_update AS
ON UPDATE TO v_car_owners
DO INSTEAD (
    UPDATE cars    SET mileage_km = NEW.mileage_km WHERE car_id = OLD.car_id;
    UPDATE clients SET phone = NEW.phone           WHERE client_id = OLD.client_id
);

\set QUIET off
\echo '=== До оновлення ==='
SELECT car_id, plate, make, mileage_km, owner, phone FROM v_car_owners WHERE plate = 'AC0011AA';
-- менеджер приймання вносить новий пробіг і новий номер телефону власника однією командою
UPDATE v_car_owners SET mileage_km = 168500, phone = '+380931112233' WHERE plate = 'AC0011AA';
\echo '=== Після оновлення через представлення ==='
SELECT car_id, plate, make, mileage_km, owner, phone FROM v_car_owners WHERE plate = 'AC0011AA';
\echo '=== Зміни потрапили в базові таблиці ==='
SELECT 'cars' AS "таблиця", mileage_km::text AS "значення" FROM cars WHERE plate = 'AC0011AA'
UNION ALL
SELECT 'clients', phone FROM clients WHERE client_id = (SELECT client_id FROM cars WHERE plate = 'AC0011AA');
\echo '=== Спроба змінити стовпець, який правило не обробляє: марка не змінюється ==='
UPDATE v_car_owners SET make = 'Lada' WHERE plate = 'AC0011AA';
SELECT plate, make FROM v_car_owners WHERE plate = 'AC0011AA';
