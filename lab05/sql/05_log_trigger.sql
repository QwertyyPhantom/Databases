-- Крок 5. Тригер логування: історія змін цін на запчастини (INSERT і UPDATE ціни)
\pset pager off
CREATE TABLE part_price_log (
    log_id     SERIAL PRIMARY KEY,
    part_id    INTEGER       NOT NULL,
    sku        VARCHAR(20)   NOT NULL,
    operation  VARCHAR(6)    NOT NULL,
    old_price  NUMERIC(10,2),
    new_price  NUMERIC(10,2) NOT NULL,
    change_pct NUMERIC(6,1),
    changed_by TEXT          NOT NULL DEFAULT current_user,
    changed_at TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION log_part_price() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO part_price_log (part_id, sku, operation, old_price, new_price, change_pct)
    VALUES (NEW.part_id, NEW.sku, TG_OP,
            CASE WHEN TG_OP = 'UPDATE' THEN OLD.unit_price END, NEW.unit_price,
            CASE WHEN TG_OP = 'UPDATE' THEN ROUND(100.0 * (NEW.unit_price - OLD.unit_price) / OLD.unit_price, 1) END);
    RETURN NEW;
END $$;

-- UPDATE OF unit_price: тригер спрацьовує лише тоді, коли в команді змінюється ціна
CREATE TRIGGER trg_part_price_log
AFTER INSERT OR UPDATE OF unit_price ON parts
FOR EACH ROW EXECUTE FUNCTION log_part_price();

INSERT INTO parts (sku, name, brand, unit_price, stock_qty, min_qty) VALUES ('CF-220', 'Фільтр салону', 'Mann', 390, 10, 3);
UPDATE parts SET unit_price = unit_price * 1.08 WHERE brand = 'Bosch';          -- подорожчання постачальника
UPDATE parts SET stock_qty = stock_qty + 5 WHERE sku = 'CF-220';                -- ціна не змінилась — запису немає
UPDATE parts SET unit_price = 360 WHERE sku = 'CF-220';                         -- знижка

SELECT log_id, sku, operation, old_price, new_price, change_pct AS "зміна, %", changed_by, changed_at::time(0)
FROM part_price_log ORDER BY log_id;
