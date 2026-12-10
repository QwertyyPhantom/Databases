-- Збережені процедури і функції для складних операцій (рівень 2)

-- Відкрити наряд на ремонт; повертає номер наряду
CREATE OR REPLACE FUNCTION create_order(p_car_id INTEGER, p_complaint TEXT, p_manager_id INTEGER DEFAULT NULL)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE v_id INTEGER; v_open INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cars WHERE car_id = p_car_id) THEN
        RAISE EXCEPTION 'Автомобіль № % не знайдено', p_car_id USING ERRCODE = 'P0002';
    END IF;
    SELECT COUNT(*) INTO v_open FROM repair_orders
    WHERE car_id = p_car_id AND status IN ('new', 'in_progress', 'waiting_parts');
    IF v_open > 0 THEN
        RAISE EXCEPTION 'На цей автомобіль уже є відкритий наряд' USING HINT = 'Додайте роботи до наявного наряду';
    END IF;
    INSERT INTO repair_orders (car_id, manager_id, complaint, mileage_in)
    SELECT p_car_id, p_manager_id, p_complaint, mileage_km FROM cars WHERE car_id = p_car_id
    RETURNING order_id INTO v_id;
    RETURN v_id;
END $$;

-- Додати роботу: ціна = години × вартість нормо-години; якщо годин не вказано — береться норматив
CREATE OR REPLACE PROCEDURE add_service(p_order INTEGER, p_service INTEGER, p_mechanic INTEGER, p_hours NUMERIC DEFAULT NULL)
LANGUAGE plpgsql AS $$
DECLARE s services; v_pos TEXT;
BEGIN
    SELECT * INTO s FROM services WHERE service_id = p_service;
    IF NOT FOUND THEN RAISE EXCEPTION 'Роботу № % не знайдено', p_service; END IF;
    SELECT position INTO v_pos FROM employees WHERE employee_id = p_mechanic AND is_active;
    IF v_pos IS NULL OR v_pos = 'manager' THEN
        RAISE EXCEPTION 'Працівник № % не може виконувати роботи', p_mechanic;
    END IF;
    INSERT INTO order_services (order_id, service_id, mechanic_id, hours, price)
    VALUES (p_order, p_service, p_mechanic, COALESCE(p_hours, s.norm_hours),
            ROUND(COALESCE(p_hours, s.norm_hours) * s.hour_price, 2))
    ON CONFLICT (order_id, service_id) DO UPDATE
        SET hours = EXCLUDED.hours, price = EXCLUDED.price, mechanic_id = EXCLUDED.mechanic_id;
    UPDATE repair_orders SET status = 'in_progress' WHERE order_id = p_order AND status = 'new';
END $$;

-- Додати запчастину зі складу (наявність перевіряє тригер trg_part_stock)
CREATE OR REPLACE PROCEDURE add_part(p_order INTEGER, p_part INTEGER, p_qty INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO order_parts (order_id, part_id, qty, unit_price)
    SELECT p_order, part_id, p_qty, unit_price FROM parts WHERE part_id = p_part
    ON CONFLICT (order_id, part_id) DO UPDATE SET qty = order_parts.qty + EXCLUDED.qty;
    IF NOT FOUND THEN RAISE EXCEPTION 'Запчастину № % не знайдено', p_part; END IF;
END $$;

-- Закрити наряд і прийняти оплату з урахуванням знижки клієнта; повертає суму до сплати
CREATE OR REPLACE FUNCTION close_order(p_order INTEGER, p_method VARCHAR DEFAULT 'card')
RETURNS NUMERIC LANGUAGE plpgsql AS $$
DECLARE o repair_orders; v_discount SMALLINT; v_sum NUMERIC;
BEGIN
    SELECT * INTO o FROM repair_orders WHERE order_id = p_order FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Наряд № % не знайдено', p_order; END IF;
    IF o.status IN ('done', 'cancelled') THEN
        RAISE EXCEPTION 'Наряд № % уже закрито (%)', p_order, o.status;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM order_services WHERE order_id = p_order) THEN
        RAISE EXCEPTION 'У наряді немає жодної виконаної роботи';
    END IF;
    SELECT c.discount_pct INTO v_discount
    FROM cars a JOIN clients c USING (client_id) WHERE a.car_id = o.car_id;
    v_sum := ROUND(o.total_amount * (100 - v_discount) / 100, 2);

    UPDATE repair_orders SET status = 'done', closed_at = now() WHERE order_id = p_order;
    INSERT INTO payments (order_id, amount, method) VALUES (p_order, v_sum, p_method);
    UPDATE cars SET mileage_km = GREATEST(mileage_km, COALESCE(o.mileage_in, 0)) WHERE car_id = o.car_id;
    RETURN v_sum;
END $$;

-- Скасувати наряд: запчастини повертаються на склад (через тригер при видаленні рядків)
CREATE OR REPLACE PROCEDURE cancel_order(p_order INTEGER)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM repair_orders WHERE order_id = p_order AND status NOT IN ('done', 'cancelled')) THEN
        RAISE EXCEPTION 'Наряд № % не можна скасувати', p_order;
    END IF;
    DELETE FROM order_parts WHERE order_id = p_order;
    DELETE FROM order_services WHERE order_id = p_order;
    UPDATE repair_orders SET status = 'cancelled', closed_at = now() WHERE order_id = p_order;
END $$;

-- Надходження запчастин на склад
CREATE OR REPLACE PROCEDURE receive_parts(p_part INTEGER, p_qty INTEGER, p_price NUMERIC DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_qty <= 0 THEN RAISE EXCEPTION 'Кількість має бути додатною'; END IF;
    UPDATE parts SET stock_qty = stock_qty + p_qty, unit_price = COALESCE(p_price, unit_price)
    WHERE part_id = p_part;
    IF NOT FOUND THEN RAISE EXCEPTION 'Запчастину № % не знайдено', p_part; END IF;
END $$;
