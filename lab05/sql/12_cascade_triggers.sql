-- Крок 12 (рівень 3). Каскадні тригери: оплата → закриття наряду → накопичення клієнта → знижка → сповіщення
\set QUIET on
\pset pager off
ALTER TABLE clients ADD COLUMN total_spent NUMERIC(12,2) NOT NULL DEFAULT 0,
                    ADD COLUMN visits      INTEGER       NOT NULL DEFAULT 0;
-- початкові значення з історії оплат (історичне заповнення — без тригерів аудиту)
SET session_replication_role = replica;
UPDATE clients c SET total_spent = s.sum, visits = s.cnt
FROM (SELECT a.client_id, SUM(p.amount) AS sum, COUNT(DISTINCT o.order_id) AS cnt
      FROM payments p JOIN repair_orders o USING (order_id) JOIN cars a USING (car_id) GROUP BY a.client_id) s
WHERE s.client_id = c.client_id;
SET session_replication_role = DEFAULT;

CREATE TABLE client_notifications (
    notification_id SERIAL PRIMARY KEY,
    client_id       INTEGER     NOT NULL REFERENCES clients(client_id),
    message         TEXT        NOT NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Рівень 1 каскаду: оплата повністю покриває суму наряду → наряд закривається
CREATE OR REPLACE FUNCTION cascade_payment_closes_order() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_paid NUMERIC; o repair_orders; v_disc SMALLINT;
BEGIN
    SELECT * INTO o FROM repair_orders WHERE order_id = NEW.order_id;
    SELECT c.discount_pct INTO v_disc FROM cars a JOIN clients c USING (client_id) WHERE a.car_id = o.car_id;
    SELECT SUM(amount) INTO v_paid FROM payments WHERE order_id = NEW.order_id;
    IF o.status NOT IN ('done', 'cancelled') AND v_paid >= ROUND(o.total_amount * (100 - v_disc) / 100, 2) THEN
        RAISE NOTICE '[1] Оплата % грн покриває наряд № % — закриваю наряд', v_paid, o.order_id;
        UPDATE repair_orders SET status = 'done', closed_at = now() WHERE order_id = o.order_id;
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER trg_cascade_payment AFTER INSERT ON payments
FOR EACH ROW EXECUTE FUNCTION cascade_payment_closes_order();

-- Рівень 2: наряд перейшов у статус done → оновлюються накопичення клієнта
CREATE OR REPLACE FUNCTION cascade_order_done() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_client INTEGER; v_paid NUMERIC;
BEGIN
    SELECT client_id INTO v_client FROM cars WHERE car_id = NEW.car_id;
    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments WHERE order_id = NEW.order_id;
    RAISE NOTICE '[2] Наряд № % виконано — додаю % грн до витрат клієнта № %', NEW.order_id, v_paid, v_client;
    UPDATE clients SET total_spent = total_spent + v_paid, visits = visits + 1 WHERE client_id = v_client;
    RETURN NULL;
END $$;
CREATE TRIGGER trg_cascade_order_done AFTER UPDATE OF status ON repair_orders
FOR EACH ROW WHEN (NEW.status = 'done' AND OLD.status <> 'done')
EXECUTE FUNCTION cascade_order_done();

-- Рівень 3: програма лояльності — знижка за сумою витрат (BEFORE: змінюємо рядок до запису)
CREATE OR REPLACE FUNCTION cascade_loyalty_discount() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_new SMALLINT;
BEGIN
    v_new := CASE WHEN NEW.total_spent >= 30000 THEN 10 WHEN NEW.total_spent >= 15000 THEN 5 ELSE 0 END;
    IF v_new > NEW.discount_pct THEN
        RAISE NOTICE '[3] Витрати клієнта % грн — знижку підвищено з % до % %%', NEW.total_spent, NEW.discount_pct, v_new;
        NEW.discount_pct := v_new;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER trg_cascade_loyalty BEFORE UPDATE OF total_spent ON clients
FOR EACH ROW EXECUTE FUNCTION cascade_loyalty_discount();

-- Рівень 4: знижка змінилась → сповіщення клієнту
CREATE OR REPLACE FUNCTION cascade_notify_client() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO client_notifications (client_id, message)
    VALUES (NEW.client_id, format('%s, дякуємо, що обираєте АвтоДрайв! Ваша постійна знижка тепер %s %%.',
                                  NEW.full_name, NEW.discount_pct));
    RAISE NOTICE '[4] Сповіщення для клієнта № % створено', NEW.client_id;
    RETURN NULL;
END $$;
-- без «OF discount_pct»: знижку змінює BEFORE-тригер, а не сама команда UPDATE, тому умову перевіряє WHEN
CREATE TRIGGER trg_cascade_notify AFTER UPDATE ON clients
FOR EACH ROW WHEN (NEW.discount_pct > OLD.discount_pct)
EXECUTE FUNCTION cascade_notify_client();

\set QUIET off
\echo '=== Клієнт наряду № 13 до оплати ==='
SELECT c.client_id, c.full_name, c.total_spent, c.visits, c.discount_pct, o.order_id, o.status, o.total_amount
FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 13;
-- щоб показати підвищення знижки, клієнт уже має близько 14 тис. грн витрат за минулі роки
UPDATE clients SET total_spent = 13800 WHERE client_id = (SELECT a.client_id FROM repair_orders o JOIN cars a USING (car_id) WHERE o.order_id = 13);

\echo '=== Одна команда INSERT у payments запускає весь ланцюжок ==='
INSERT INTO payments (order_id, amount, method) VALUES (13, 1500, 'card');

\echo '=== Результат каскаду ==='
SELECT c.client_id, c.full_name, c.total_spent, c.visits, c.discount_pct, o.order_id, o.status, o.closed_at::time(0)
FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 13;
SELECT * FROM client_notifications;
