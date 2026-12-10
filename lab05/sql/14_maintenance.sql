-- Крок 14 (рівень 3). Збережена процедура автоматизованого обслуговування: статистика і перебудова індексів
\pset pager off
CREATE TABLE maintenance_log (
    log_id       SERIAL PRIMARY KEY,
    table_name   TEXT        NOT NULL,
    operation    TEXT        NOT NULL,
    dead_tuples  BIGINT,
    index_before TEXT,
    index_after  TEXT,
    duration_ms  NUMERIC(10,1),
    executed_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- p_dead_ratio — частка «мертвих» рядків, після якої індекси таблиці перебудовуються.
-- VACUUM всередині процедури виконати не можна (працює лише поза транзакцією) — його запускає scripts/maintenance.sh
CREATE OR REPLACE PROCEDURE maintain_database(p_dead_ratio NUMERIC DEFAULT 0.1)
LANGUAGE plpgsql AS $$
DECLARE
    t RECORD; v_start TIMESTAMPTZ; v_before BIGINT; v_op TEXT;
BEGIN
    FOR t IN SELECT relname, n_live_tup, n_dead_tup FROM pg_stat_user_tables WHERE schemaname = 'public' ORDER BY relname
    LOOP
        v_start := clock_timestamp();
        v_before := pg_indexes_size(t.relname::regclass);
        EXECUTE format('ANALYZE %I', t.relname);                         -- оновлення статистики планувальника
        v_op := 'ANALYZE';
        IF t.n_dead_tup > 1000 AND t.n_dead_tup > p_dead_ratio * GREATEST(t.n_live_tup, 1) THEN
            EXECUTE format('REINDEX TABLE %I', t.relname);               -- перебудова «роздутих» індексів
            v_op := 'ANALYZE + REINDEX';
        END IF;
        INSERT INTO maintenance_log (table_name, operation, dead_tuples, index_before, index_after, duration_ms)
        VALUES (t.relname, v_op, t.n_dead_tup, pg_size_pretty(v_before),
                pg_size_pretty(pg_indexes_size(t.relname::regclass)),
                EXTRACT(EPOCH FROM clock_timestamp() - v_start) * 1000);
    END LOOP;
    RAISE NOTICE 'Обслуговування завершено: оброблено % таблиць',
        (SELECT COUNT(*) FROM pg_stat_user_tables WHERE schemaname = 'public');
END $$;

-- імітуємо інтенсивну роботу: масове оновлення пробігу створює «мертві» версії рядків і роздуває індекси
SET session_replication_role = replica;                -- без тригерів аудиту для швидкості
UPDATE cars SET mileage_km = mileage_km + 1;
UPDATE cars SET mileage_km = mileage_km - 1;
SET session_replication_role = DEFAULT;
SELECT pg_stat_force_next_flush();
SELECT relname, n_live_tup, n_dead_tup, pg_size_pretty(pg_indexes_size(relid)) AS "індекси"
FROM pg_stat_user_tables WHERE relname = 'cars';

CALL maintain_database();
SELECT table_name, operation, dead_tuples, index_before, index_after, duration_ms
FROM maintenance_log WHERE dead_tuples > 0 OR operation LIKE '%REINDEX%' ORDER BY log_id;
