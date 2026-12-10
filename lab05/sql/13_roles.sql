-- Крок 13 (рівень 3). Ієрархія ролей: читач → модератор → адміністратор
\set QUIET on
\pset pager off
-- групові ролі без входу (NOLOGIN); права успадковуються знизу вгору через GRANT роль TO роль
CREATE ROLE sto_reader NOLOGIN;
GRANT CONNECT ON DATABASE sto TO sto_reader;
GRANT USAGE ON SCHEMA public TO sto_reader;
GRANT SELECT ON clients, cars, services, parts, repair_orders, order_services, order_parts,
                v_car_service_card, v_open_orders_queue, mv_monthly_revenue TO sto_reader;

CREATE ROLE sto_moderator NOLOGIN;
GRANT sto_reader TO sto_moderator;                                    -- усе, що може читач
GRANT INSERT, UPDATE ON clients, cars, repair_orders, order_services, order_parts TO sto_moderator;
GRANT SELECT, INSERT ON payments TO sto_moderator;                    -- приймає оплати, але не змінює їх
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO sto_moderator;
GRANT EXECUTE ON FUNCTION create_order(INTEGER, TEXT, INTEGER), close_order(INTEGER, VARCHAR) TO sto_moderator;

CREATE ROLE sto_admin NOLOGIN CREATEROLE;
GRANT sto_moderator TO sto_admin WITH ADMIN OPTION;                   -- може видавати роль модератора іншим
GRANT ALL ON ALL TABLES IN SCHEMA public TO sto_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO sto_admin;
GRANT CREATE ON SCHEMA public TO sto_admin;

-- облікові записи працівників
CREATE USER olha_viewer  WITH PASSWORD 'view_2026';   GRANT sto_reader    TO olha_viewer;   -- бухгалтер-аналітик
CREATE USER ivan_master  WITH PASSWORD 'master_2026'; GRANT sto_moderator TO ivan_master;   -- майстер-приймальник
CREATE USER petro_admin  WITH PASSWORD 'admin_2026';  GRANT sto_admin     TO petro_admin;   -- адміністратор БД

\set QUIET off
\echo '=== Дерево ролей ==='
SELECT r.rolname AS "користувач / роль", string_agg(g.rolname, ', ') AS "входить до"
FROM pg_roles r JOIN pg_auth_members m ON m.member = r.oid JOIN pg_roles g ON g.oid = m.roleid
WHERE r.rolname LIKE 'sto_%' OR r.rolname IN ('olha_viewer', 'ivan_master', 'petro_admin')
GROUP BY r.rolname ORDER BY 1;

\echo '=== Ефективні права (з урахуванням успадкування) ==='
SELECT u AS "користувач", t AS "таблиця",
       CASE WHEN has_table_privilege(u, t, 'SELECT') THEN 'R' ELSE '-' END ||
       CASE WHEN has_table_privilege(u, t, 'INSERT') THEN 'I' ELSE '-' END ||
       CASE WHEN has_table_privilege(u, t, 'UPDATE') THEN 'U' ELSE '-' END ||
       CASE WHEN has_table_privilege(u, t, 'DELETE') THEN 'D' ELSE '-' END AS "права"
FROM unnest(ARRAY['olha_viewer', 'ivan_master', 'petro_admin']) u,
     unnest(ARRAY['clients', 'repair_orders', 'payments', 'audit_log']) t
ORDER BY 1, 2 \crosstabview "користувач" "таблиця" "права"

\echo '=== Перевірка дій ==='
SET ROLE olha_viewer;
SELECT COUNT(*) AS "читач бачить наряди" FROM repair_orders;
UPDATE cars SET mileage_km = mileage_km WHERE car_id = 1;
SET ROLE ivan_master;
SELECT create_order(1, 'Діагностика підвіски', 1) AS "модератор відкрив наряд";
DELETE FROM payments WHERE payment_id = 1;
SET ROLE petro_admin;
SELECT COUNT(*) AS "адміністратор читає журнал" FROM audit_log;
GRANT sto_moderator TO olha_viewer;          -- адміністратор підвищує права бухгалтера
REVOKE sto_moderator FROM olha_viewer;
RESET ROLE;
