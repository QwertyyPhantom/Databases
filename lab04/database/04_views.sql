-- Представлення для спрощення доступу до даних (рівень 2)

-- Повна картка наряду: клієнт, авто, менеджер, суми робіт/запчастин, оплачено
CREATE OR REPLACE VIEW v_orders AS
SELECT o.order_id,
       o.opened_at,
       o.closed_at,
       o.status,
       c.client_id,
       c.full_name                                   AS client,
       c.phone                                       AS client_phone,
       a.car_id,
       a.plate,
       a.make || ' ' || a.model                      AS car,
       m.full_name                                   AS manager,
       o.complaint,
       COALESCE((SELECT SUM(price) FROM order_services s WHERE s.order_id = o.order_id), 0)          AS works_sum,
       COALESCE((SELECT SUM(qty * unit_price) FROM order_parts p WHERE p.order_id = o.order_id), 0) AS parts_sum,
       o.total_amount,
       c.discount_pct,
       COALESCE((SELECT SUM(amount) FROM payments pm WHERE pm.order_id = o.order_id), 0)           AS paid
FROM repair_orders o
JOIN cars a           ON a.car_id = o.car_id
JOIN clients c        ON c.client_id = a.client_id
LEFT JOIN employees m ON m.employee_id = o.manager_id;

-- Завантаженість і виробіток працівників за весь час
CREATE OR REPLACE VIEW v_mechanic_load AS
SELECT e.employee_id,
       e.full_name,
       e.position,
       COUNT(DISTINCT s.order_id)                 AS orders,
       COALESCE(SUM(s.hours), 0)                  AS hours,
       COALESCE(SUM(s.price), 0)                  AS works_sum,
       ROUND(COALESCE(SUM(s.hours), 0) * e.hourly_rate, 2) AS salary_part
FROM employees e
LEFT JOIN order_services s ON s.mechanic_id = e.employee_id
WHERE e.position <> 'manager'
GROUP BY e.employee_id;

-- Запчастини, які треба дозамовити
CREATE OR REPLACE VIEW v_low_stock AS
SELECT part_id, sku, name, brand, stock_qty, min_qty, min_qty * 2 - stock_qty AS to_order
FROM parts
WHERE stock_qty <= min_qty;
