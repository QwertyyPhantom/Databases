-- Рівень 3, крок 6. Інтерфейс перегляду та відкату змін за період (на основі change_history)

-- Звіт: що змінилося за період, з поясненням людською мовою
CREATE OR REPLACE FUNCTION changes_report(p_from TIMESTAMPTZ, p_to TIMESTAMPTZ DEFAULT now(), p_table TEXT DEFAULT NULL)
RETURNS TABLE (change_id BIGINT, "час" TEXT, "таблиця" TEXT, "рядок" INTEGER, "дія" TEXT, "хто" TEXT, "що змінено" TEXT)
LANGUAGE sql STABLE AS $$
    SELECT h.change_id,
           to_char(h.changed_at, 'DD.MM HH24:MI:SS'),
           h.table_name, h.row_id,
           CASE h.operation WHEN 'I' THEN 'додано' WHEN 'U' THEN 'змінено' ELSE 'видалено' END,
           h.changed_by,
           CASE h.operation
               WHEN 'U' THEN (SELECT string_agg(c || ': ' || COALESCE(h.old_data ->> c, '∅') || ' → ' || COALESCE(h.new_data ->> c, '∅'), '; ')
                              FROM unnest(h.changed_cols) c WHERE c <> 'version')
               WHEN 'I' THEN left(h.new_data::text, 60)
               ELSE left(h.old_data::text, 60)
           END
    FROM change_history h
    WHERE h.changed_at BETWEEN p_from AND p_to
      AND (p_table IS NULL OR h.table_name = p_table)
    ORDER BY h.change_id
$$;

-- Відкат усіх змін таблиці за період у зворотному порядку:
-- INSERT -> DELETE, UPDATE -> повернення старих значень змінених стовпців, DELETE -> відновлення рядка
CREATE OR REPLACE FUNCTION undo_changes(p_table TEXT, p_from TIMESTAMPTZ, p_to TIMESTAMPTZ DEFAULT now())
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE h change_history; pk TEXT; sets TEXT; cnt INTEGER := 0;
BEGIN
    pk := CASE p_table WHEN 'readers' THEN 'reader_id' WHEN 'books' THEN 'book_id'
                       WHEN 'book_holds' THEN 'hold_id' END;
    IF pk IS NULL THEN RAISE EXCEPTION 'Відкат для таблиці % не підтримується', p_table; END IF;

    FOR h IN SELECT * FROM change_history
             WHERE table_name = p_table AND changed_at BETWEEN p_from AND p_to
             ORDER BY change_id DESC
    LOOP
        IF h.operation = 'I' THEN
            EXECUTE format('DELETE FROM %I WHERE %I = $1', p_table, pk) USING h.row_id;
        ELSIF h.operation = 'U' THEN
            SELECT string_agg(format('%I = (jsonb_populate_record(NULL::%I, $1)).%I', c, p_table, c), ', ')
            INTO sets FROM unnest(h.changed_cols) c WHERE c <> 'version';
            IF sets IS NOT NULL THEN
                EXECUTE format('UPDATE %I SET %s WHERE %I = $2', p_table, sets, pk) USING h.old_data, h.row_id;
            END IF;
        ELSE
            EXECUTE format('INSERT INTO %I SELECT * FROM jsonb_populate_record(NULL::%I, $1)', p_table, p_table)
            USING h.old_data;
        END IF;
        cnt := cnt + 1;
    END LOOP;
    RETURN cnt;
END $$;

\echo '--- «Помилкова» пакетна операція: стажер помилково змінив статуси й телефони та додав зайвого читача ---'
SELECT clock_timestamp() AS t_mistake \gset
UPDATE readers SET status = 'blocked' WHERE reader_id IN (1, 2, 4);
UPDATE readers SET phone = NULL WHERE reader_id IN (2, 5);
INSERT INTO readers (card_no, full_name) VALUES ('КЧ-0050', 'Тестовий Запис Стажера');
SELECT reader_id, card_no, full_name, status, phone FROM readers ORDER BY reader_id;

\echo '--- Перегляд змін таблиці readers за останню хвилину ---'
SELECT * FROM changes_report(:'t_mistake', now(), 'readers');

\echo '--- Відкат усіх змін readers з моменту помилки ---'
SELECT undo_changes('readers', :'t_mistake', clock_timestamp()) AS "відкочено змін";
SELECT reader_id, card_no, full_name, status, phone FROM readers ORDER BY reader_id;
