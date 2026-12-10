-- Рівень 3, крок 5. Автоматичне відновлення даних після збою.
-- PostgreSQL записує кожну зміну спочатку в журнал попереднього запису (WAL) і лише після цього
-- підтверджує COMMIT. Якщо серверний процес аварійно завершиться, postmaster сам перезапускає
-- сервер і «програє» журнал (redo): підтверджені транзакції відновлюються, непідтверджені — зникають.
--
-- Сценарій (команди в терміналі):
--   1) docker compose exec db psql -U postgres -d library_lab3 -f /sql/18_recovery.sql        -- підготовка
--   2) у фоні запускаємо транзакцію, яка вставляє рядок і «зависає» без COMMIT:
--      docker compose exec -T db psql -U postgres -d library_lab3 \
--        -c "BEGIN; INSERT INTO crash_test(note) VALUES ('uncommitted row'); SELECT pg_sleep(120); COMMIT;" &
--   3) знаходимо її серверний процес і аварійно вбиваємо сигналом SIGKILL (імітація збою):
--      PID=$(docker compose exec -T db psql -U postgres -d library_lab3 -tAc \
--            "SELECT pid FROM pg_stat_activity WHERE query LIKE 'BEGIN; INSERT INTO crash_test%'")
--      docker compose exec db kill -9 $PID
--   4) docker compose logs db --tail 12     -- у журналі видно автоматичне відновлення
--   5) docker compose exec db psql -U postgres -d library_lab3 -f /sql/18b_recovery_check.sql

DROP TABLE IF EXISTS crash_test;
CREATE TABLE crash_test (
    id      SERIAL PRIMARY KEY,
    note    TEXT NOT NULL,
    created TIMESTAMPTZ DEFAULT clock_timestamp()
);

SHOW synchronous_commit;     -- on: COMMIT повертається лише після запису WAL на диск
SHOW fsync;

INSERT INTO crash_test (note) VALUES ('підтверджено до збою №1'), ('підтверджено до збою №2');
SELECT * FROM crash_test;
SELECT pg_current_wal_lsn() AS "позиція WAL до збою";
