-- Крок 11 (рівень 3). Матеріалізоване представлення з агрегатами та автоматичне оновлення тригером
\set QUIET on
\pset pager off
CREATE MATERIALIZED VIEW mv_monthly_revenue AS
SELECT date_trunc('month', p.paid_at)::date         AS month,
       COUNT(*)                                     AS payments,
       SUM(p.amount)                                AS revenue,
       ROUND(AVG(p.amount), 2)                      AS avg_check,
       COUNT(*) FILTER (WHERE p.method = 'cash')    AS cash_payments
FROM payments p
GROUP BY 1;
-- унікальний індекс потрібен для REFRESH ... CONCURRENTLY (оновлення без блокування читачів)
CREATE UNIQUE INDEX idx_mv_monthly_revenue ON mv_monthly_revenue (month);

\set QUIET off
\echo '=== Швидкість: агрегування 195 тис. оплат проти читання готового результату ==='
\timing on
SELECT date_trunc('month', paid_at)::date AS month, SUM(amount) FROM payments
WHERE paid_at >= date_trunc('month', now()) - INTERVAL '2 months' GROUP BY 1 ORDER BY 1;
SELECT month, revenue FROM mv_monthly_revenue WHERE month >= date_trunc('month', now()) - INTERVAL '2 months' ORDER BY 1;
\timing off

-- Тригер на рівні оператора (FOR EACH STATEMENT): одне оновлення на команду, а не на кожен рядок
CREATE OR REPLACE FUNCTION refresh_monthly_revenue() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_monthly_revenue;
    RETURN NULL;
END $$;
CREATE TRIGGER trg_refresh_monthly_revenue
AFTER INSERT OR UPDATE OR DELETE ON payments
FOR EACH STATEMENT EXECUTE FUNCTION refresh_monthly_revenue();

\echo '=== Поточний місяць до нової оплати ==='
SELECT * FROM mv_monthly_revenue WHERE month = date_trunc('month', now())::date;
-- закриваємо наряд № 12: функція close_order вставляє оплату → тригер оновлює представлення
SELECT close_order(12, 'cash') AS "сплачено";
\echo '=== Після оплати представлення оновилось автоматично ==='
SELECT * FROM mv_monthly_revenue WHERE month = date_trunc('month', now())::date;
