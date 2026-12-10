-- Тригери для автоматизації (рівень 2) і журнал змін (рівень 3)

-- 1) Сума наряду перераховується при будь-якій зміні робіт або запчастин
CREATE OR REPLACE FUNCTION trg_order_total() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_order INTEGER := COALESCE(NEW.order_id, OLD.order_id);
BEGIN
    UPDATE repair_orders SET total_amount =
          COALESCE((SELECT SUM(price) FROM order_services WHERE order_id = v_order), 0)
        + COALESCE((SELECT SUM(qty * unit_price) FROM order_parts WHERE order_id = v_order), 0)
    WHERE order_id = v_order;
    RETURN NULL;
END $$;
CREATE TRIGGER order_total_services AFTER INSERT OR UPDATE OR DELETE ON order_services
    FOR EACH ROW EXECUTE FUNCTION trg_order_total();
CREATE TRIGGER order_total_parts AFTER INSERT OR UPDATE OR DELETE ON order_parts
    FOR EACH ROW EXECUTE FUNCTION trg_order_total();

-- 2) Склад: використання запчастини списує її, видалення з наряду повертає; нестача — помилка
CREATE OR REPLACE FUNCTION trg_part_stock() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_delta INTEGER; v_left INTEGER;
BEGIN
    v_delta := COALESCE(NEW.qty, 0) - COALESCE(OLD.qty, 0);
    UPDATE parts SET stock_qty = stock_qty - v_delta
    WHERE part_id = COALESCE(NEW.part_id, OLD.part_id) AND stock_qty - v_delta >= 0
    RETURNING stock_qty INTO v_left;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Недостатньо запчастини № % на складі', COALESCE(NEW.part_id, OLD.part_id)
            USING HINT = 'Оформіть надходження (receive_parts) або змініть статус на waiting_parts';
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER part_stock AFTER INSERT OR UPDATE OF qty OR DELETE ON order_parts
    FOR EACH ROW EXECUTE FUNCTION trg_part_stock();

-- 3) Закритий наряд змінювати не можна (роботи, запчастини)
CREATE OR REPLACE FUNCTION trg_closed_order_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM repair_orders
               WHERE order_id = COALESCE(NEW.order_id, OLD.order_id) AND status IN ('done', 'cancelled')
                 AND current_setting('app.allow_closed', true) IS DISTINCT FROM 'on') THEN
        RAISE EXCEPTION 'Наряд № % закрито, змінювати його не можна', COALESCE(NEW.order_id, OLD.order_id);
    END IF;
    RETURN COALESCE(NEW, OLD);
END $$;
CREATE TRIGGER closed_guard_services BEFORE INSERT OR UPDATE OR DELETE ON order_services
    FOR EACH ROW EXECUTE FUNCTION trg_closed_order_guard();
CREATE TRIGGER closed_guard_parts BEFORE INSERT OR UPDATE OR DELETE ON order_parts
    FOR EACH ROW EXECUTE FUNCTION trg_closed_order_guard();
