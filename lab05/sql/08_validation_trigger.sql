-- Крок 8 (рівень 2). Тригер валідації BEFORE INSERT/UPDATE: нормалізує дані та відхиляє некоректні значення
\set QUIET on
\pset pager off
CREATE OR REPLACE FUNCTION validate_car() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- нормалізація: номер і VIN без пробілів і дефісів, у верхньому регістрі; марка з великої літери
    NEW.plate := upper(regexp_replace(NEW.plate, '[\s-]', '', 'g'));
    NEW.vin   := upper(regexp_replace(NEW.vin,   '[\s-]', '', 'g'));
    NEW.make  := initcap(trim(NEW.make));

    IF NEW.year > EXTRACT(YEAR FROM now()) THEN
        RAISE EXCEPTION 'Рік випуску % ще не настав', NEW.year USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.vin ~ '[IOQ]' THEN
        RAISE EXCEPTION 'VIN % містить заборонені літери I, O або Q', NEW.vin
              USING ERRCODE = 'check_violation', HINT = 'Ймовірно, замість цифр 1 і 0 введено літери';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.mileage_km < OLD.mileage_km THEN
        RAISE EXCEPTION 'Пробіг не може зменшитись: було %, введено %', OLD.mileage_km, NEW.mileage_km
              USING ERRCODE = 'check_violation', HINT = 'Скручування пробігу або помилка введення';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_validate_car BEFORE INSERT OR UPDATE ON cars
FOR EACH ROW EXECUTE FUNCTION validate_car();

-- Друга перевірка: оплата не може перевищувати суму наряду і не приймається за скасований наряд
CREATE OR REPLACE FUNCTION validate_payment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE o repair_orders; v_paid NUMERIC;
BEGIN
    SELECT * INTO o FROM repair_orders WHERE order_id = NEW.order_id;
    IF o.status = 'cancelled' THEN
        RAISE EXCEPTION 'Наряд № % скасовано — оплата неможлива', NEW.order_id;
    END IF;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments WHERE order_id = NEW.order_id;
    IF v_paid + NEW.amount > o.total_amount THEN
        RAISE EXCEPTION 'Переплата за наряд № %: сума % грн, уже сплачено %, внесено %',
              NEW.order_id, o.total_amount, v_paid, NEW.amount;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_validate_payment BEFORE INSERT ON payments
FOR EACH ROW EXECUTE FUNCTION validate_payment();

\set QUIET off
\echo '=== 1. Коректні дані з «брудним» форматом: тригер нормалізує ==='
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES (5, 'wf0xxxgcdx1234567', 'ac 7171-km', '  ford ', 'Kuga', 2019, 87000)
RETURNING car_id, vin, plate, make;
\echo '=== 2. Некоректні дані: тригер відхиляє ==='
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES (5, 'WF0XXXGCDX7654321', 'AC7272KM', 'Ford', 'Kuga', 2031, 0);
INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km)
VALUES (5, 'WF0OOOGCDX7654321', 'AC7272KM', 'Ford', 'Kuga', 2020, 0);
UPDATE cars SET mileage_km = 50000 WHERE plate = 'AC7171KM';
INSERT INTO payments (order_id, amount, method) VALUES (15, 100, 'cash');
INSERT INTO payments (order_id, amount, method) VALUES (13, 99999, 'card');
\echo '=== Авто AC7171KM залишилось з коректним пробігом ==='
SELECT plate, mileage_km FROM cars WHERE plate = 'AC7171KM';
