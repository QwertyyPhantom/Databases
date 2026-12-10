-- Рівень 3, крок 2. Відкладені операції з автоматичним виконанням.
-- Операція записується в чергу з часом виконання; контейнер scheduler (docker-compose.yml)
-- кожні 15 секунд викликає CALL run_due_jobs(), яка виконує всі операції, час яких настав.

CREATE TABLE fines (
    fine_id   SERIAL PRIMARY KEY,
    loan_id   INTEGER NOT NULL REFERENCES loans(loan_id),
    amount    NUMERIC(8,2) NOT NULL CHECK (amount > 0),
    days_late INTEGER NOT NULL,
    created   TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (loan_id)
);

CREATE TABLE deferred_jobs (
    job_id     SERIAL PRIMARY KEY,
    kind       VARCHAR(20) NOT NULL CHECK (kind IN ('expire_holds', 'charge_fines', 'unblock_reader', 'retire_book')),
    payload    JSONB NOT NULL DEFAULT '{}',
    run_at     TIMESTAMPTZ NOT NULL,
    status     VARCHAR(8) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'done', 'failed')),
    result     TEXT,
    created_by TEXT NOT NULL DEFAULT current_user,
    done_at    TIMESTAMPTZ
);
CREATE INDEX ix_jobs_due ON deferred_jobs (run_at) WHERE status = 'pending';

CREATE OR REPLACE PROCEDURE run_due_jobs()
LANGUAGE plpgsql AS $$
DECLARE j deferred_jobs; n INTEGER;
BEGIN
    -- SKIP LOCKED: якщо планувальник і людина запустять процедуру одночасно, завдання не виконається двічі
    FOR j IN SELECT * FROM deferred_jobs
             WHERE status = 'pending' AND run_at <= now()
             ORDER BY run_at FOR UPDATE SKIP LOCKED
    LOOP
        BEGIN                                   -- кожне завдання у власному блоці: помилка одного не зупиняє інші
            CASE j.kind
            WHEN 'expire_holds' THEN
                UPDATE book_holds SET status = 'expired'
                WHERE status IN ('waiting', 'ready') AND expires_at < now();
                GET DIAGNOSTICS n = ROW_COUNT;
            WHEN 'charge_fines' THEN            -- 5 грн за кожен день прострочення незакритих видач
                INSERT INTO fines (loan_id, amount, days_late)
                SELECT loan_id, 5 * (CURRENT_DATE - due_on), CURRENT_DATE - due_on
                FROM loans WHERE returned_on IS NULL AND due_on < CURRENT_DATE
                ON CONFLICT (loan_id) DO UPDATE SET amount = EXCLUDED.amount, days_late = EXCLUDED.days_late;
                GET DIAGNOSTICS n = ROW_COUNT;
            WHEN 'unblock_reader' THEN
                UPDATE readers SET status = 'active'
                WHERE reader_id = (j.payload ->> 'reader_id')::int AND status = 'blocked';
                GET DIAGNOSTICS n = ROW_COUNT;
            WHEN 'retire_book' THEN             -- списання примірника (зменшує кількість)
                UPDATE books SET copies_total = copies_total - 1, copies_free = copies_free - 1
                WHERE book_id = (j.payload ->> 'book_id')::int;
                GET DIAGNOSTICS n = ROW_COUNT;
            END CASE;
            UPDATE deferred_jobs SET status = 'done', done_at = now(), result = 'змінено рядків: ' || n
            WHERE job_id = j.job_id;
        EXCEPTION WHEN OTHERS THEN
            UPDATE deferred_jobs SET status = 'failed', done_at = now(), result = SQLERRM
            WHERE job_id = j.job_id;
        END;
    END LOOP;
END $$;

\echo '--- Плануємо 4 операції на найближчі секунди ---'
INSERT INTO deferred_jobs (kind, payload, run_at) VALUES
    ('expire_holds',   '{}',                 now() + INTERVAL '5 seconds'),
    ('charge_fines',   '{}',                 now() + INTERVAL '5 seconds'),
    ('unblock_reader', '{"reader_id": 3}',   now() + INTERVAL '10 seconds'),
    ('retire_book',    '{"book_id": 5}',     now() + INTERVAL '10 seconds'),   -- у книги 5 вільних 1 з 1
    ('unblock_reader', '{"reader_id": 1}',   now() + INTERVAL '1 day');        -- ще не настав час
SELECT job_id, kind, payload, to_char(run_at, 'DD.MM HH24:MI:SS') AS run_at, status FROM deferred_jobs ORDER BY job_id;
