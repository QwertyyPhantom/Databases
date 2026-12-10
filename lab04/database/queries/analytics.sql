-- Аналітичні запити (рівень 2). Запуск:
--   docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/analytics.sql

\echo '=== Рівень 2. Аналітика 1: виручка по місяцях з наростаючим підсумком ==='
SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month,
       COUNT(*)                                          AS payments,
       SUM(amount)                                       AS revenue,
       ROUND(AVG(amount), 2)                             AS avg_check,
       SUM(SUM(amount)) OVER (ORDER BY date_trunc('month', paid_at)) AS running_total
FROM payments
GROUP BY date_trunc('month', paid_at)
ORDER BY 1;

\echo '=== Аналітика 2: популярність і дохідність категорій робіт ==='
SELECT s.category,
       COUNT(*)                            AS times_done,
       SUM(os.hours)                       AS hours,
       SUM(os.price)                       AS revenue,
       ROUND(100.0 * SUM(os.price) / SUM(SUM(os.price)) OVER (), 1) AS share_pct
FROM order_services os
JOIN services s USING (service_id)
GROUP BY s.category
ORDER BY revenue DESC;

\echo '=== Аналітика 3: внесок кожного майстра (з представлення v_mechanic_load) і ранг ==='
SELECT full_name, position, orders, hours, works_sum,
       RANK() OVER (ORDER BY works_sum DESC) AS place
FROM v_mechanic_load
ORDER BY place;

\echo '=== Аналітика 4: середній чек і частка запчастин у вартості ремонту за маркою авто ==='
SELECT split_part(car, ' ', 1) AS make,
       COUNT(*)                AS orders,
       ROUND(AVG(total_amount), 2) AS avg_total,
       ROUND(100.0 * SUM(parts_sum) / NULLIF(SUM(total_amount), 0), 1) AS parts_pct
FROM v_orders
WHERE status = 'done'
GROUP BY 1
ORDER BY avg_total DESC;
