-- Рівень 3, крок 3. Складна бізнес-логіка у збережених процедурах.
-- Правила бібліотеки перевіряються в одному місці — у СУБД, а не в кожній програмі окремо.

ALTER TABLE loans ADD COLUMN renewals SMALLINT NOT NULL DEFAULT 0 CHECK (renewals BETWEEN 0 AND 2);

-- Видача книги за номером квитка та ISBN
CREATE OR REPLACE PROCEDURE issue_book(p_card VARCHAR, p_isbn VARCHAR, p_days INTEGER DEFAULT 21)
LANGUAGE plpgsql AS $$
DECLARE r readers; b books; open_loans INTEGER; queue_before INTEGER; new_loan INTEGER;
BEGIN
    SELECT * INTO r FROM readers WHERE card_no = p_card;
    IF NOT FOUND THEN RAISE EXCEPTION 'Читача з квитком % не існує', p_card; END IF;
    IF r.status <> 'active' THEN
        RAISE EXCEPTION 'Читач % має статус %', r.full_name, r.status USING HINT = 'Спочатку розблокуйте читача';
    END IF;

    SELECT COUNT(*) INTO open_loans FROM loans WHERE reader_id = r.reader_id AND returned_on IS NULL;
    IF open_loans >= 3 THEN
        RAISE EXCEPTION 'Ліміт: у читача вже % книги на руках', open_loans;
    END IF;
    IF EXISTS (SELECT 1 FROM loans WHERE reader_id = r.reader_id AND returned_on IS NULL AND due_on < CURRENT_DATE) THEN
        RAISE EXCEPTION 'У читача є прострочені книги';
    END IF;

    -- блокуємо рядок книги до кінця транзакції: паралельна видача тієї ж книги чекатиме
    SELECT * INTO b FROM books WHERE isbn = p_isbn FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Книги з ISBN % немає', p_isbn; END IF;

    -- скільки людей стоїть у черзі раніше за цього читача (його власне бронювання не рахується)
    SELECT COUNT(*) INTO queue_before FROM book_holds
    WHERE book_id = b.book_id AND status IN ('waiting', 'ready') AND reader_id <> r.reader_id;
    IF b.copies_free - queue_before <= 0 THEN
        RAISE EXCEPTION 'Немає вільних примірників «%» (вільно %, у черзі %)', b.title, b.copies_free, queue_before
            USING HINT = 'Оформіть бронювання';
    END IF;

    INSERT INTO loans (book_id, reader_id, due_on) VALUES (b.book_id, r.reader_id, CURRENT_DATE + p_days)
    RETURNING loan_id INTO new_loan;                         -- copies_free зменшить тригер loan_copies
    UPDATE book_holds SET status = 'fulfilled'
    WHERE book_id = b.book_id AND reader_id = r.reader_id AND status IN ('waiting', 'ready');
    RAISE NOTICE 'Видано «%» читачу % (видача №%, повернути до %)', b.title, r.full_name, new_loan, CURRENT_DATE + p_days;
END $$;

-- Повернення книги: штраф за прострочення, наступне бронювання стає «готовим»
CREATE OR REPLACE PROCEDURE return_book(p_loan_id INTEGER, p_returned DATE DEFAULT CURRENT_DATE)
LANGUAGE plpgsql AS $$
DECLARE l loans; late INTEGER; next_hold INTEGER;
BEGIN
    SELECT * INTO l FROM loans WHERE loan_id = p_loan_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Видачі % не існує', p_loan_id; END IF;
    IF l.returned_on IS NOT NULL THEN RAISE EXCEPTION 'Книгу вже повернено %', l.returned_on; END IF;

    UPDATE loans SET returned_on = p_returned WHERE loan_id = p_loan_id;   -- +1 примірник через тригер
    late := p_returned - l.due_on;
    IF late > 0 THEN
        INSERT INTO fines (loan_id, amount, days_late) VALUES (p_loan_id, late * 5, late)
        ON CONFLICT (loan_id) DO UPDATE SET amount = EXCLUDED.amount, days_late = EXCLUDED.days_late;
        RAISE NOTICE 'Прострочено на % дн., штраф % грн', late, late * 5;
    END IF;

    SELECT hold_id INTO next_hold FROM book_holds
    WHERE book_id = l.book_id AND status = 'waiting' ORDER BY placed_at LIMIT 1 FOR UPDATE;
    IF FOUND THEN
        UPDATE book_holds SET status = 'ready', expires_at = now() + INTERVAL '2 days' WHERE hold_id = next_hold;
        RAISE NOTICE 'Бронювання №% готове до видачі', next_hold;
    END IF;
END $$;

-- Продовження строку: не більше 2 разів і лише якщо на книгу немає черги
CREATE OR REPLACE PROCEDURE renew_loan(p_loan_id INTEGER, p_days INTEGER DEFAULT 14)
LANGUAGE plpgsql AS $$
DECLARE l loans;
BEGIN
    SELECT * INTO l FROM loans WHERE loan_id = p_loan_id FOR UPDATE;
    IF NOT FOUND OR l.returned_on IS NOT NULL THEN RAISE EXCEPTION 'Видача % не активна', p_loan_id; END IF;
    IF l.renewals >= 2 THEN RAISE EXCEPTION 'Строк уже продовжували двічі'; END IF;
    IF EXISTS (SELECT 1 FROM book_holds WHERE book_id = l.book_id AND status = 'waiting') THEN
        RAISE EXCEPTION 'На книгу є черга — продовжити не можна';
    END IF;
    UPDATE loans SET due_on = GREATEST(due_on, CURRENT_DATE) + p_days, renewals = renewals + 1
    WHERE loan_id = p_loan_id;
    RAISE NOTICE 'Строк продовжено до %', (SELECT due_on FROM loans WHERE loan_id = p_loan_id);
END $$;

\echo '--- Видача: успішна і з порушенням правил ---'
CALL issue_book('КЧ-0007', '978-966-03-4567-1');            -- успішно
CALL issue_book('КЧ-0007', '978-966-03-1122-6');            -- успішно
CALL issue_book('КЧ-0007', '978-966-14-0900-7');            -- 3-тя книга: успішно, якщо є вільні
CALL issue_book('КЧ-0007', '978-617-614-210-4');            -- 4-та: ліміт
CALL issue_book('КЧ-0005', '978-617-614-210-4');            -- у читача прострочена книга
CALL issue_book('КЧ-0004', '978-966-03-5112-2');            -- «Солодка Даруся»: власне бронювання виконується
CALL issue_book('КЧ-0999', '978-617-614-210-4');            -- немає такого читача
CALL issue_book('КЧ-0002', '978-966-03-3333-0');            -- немає такої книги

\echo '--- Продовження і повернення ---'
-- CALL не приймає підзапити, тому номер видачі зберігаємо в змінну psql (\gset)
SELECT loan_id AS renew_id FROM loans WHERE reader_id = 7 AND book_id = 1 AND returned_on IS NULL \gset
CALL renew_loan(:renew_id);
CALL renew_loan(:renew_id);
CALL renew_loan(:renew_id);                                 -- 3-й раз
SELECT loan_id AS late_id FROM loans WHERE reader_id = 3 AND book_id = 9 AND returned_on IS NULL \gset
CALL return_book(:late_id);                                 -- прострочено
CALL return_book(1);                                        -- вже повернено

SELECT l.loan_id, r.card_no, b.title, l.due_on, l.renewals, l.returned_on
FROM loans l JOIN readers r USING (reader_id) JOIN books b USING (book_id)
WHERE r.card_no IN ('КЧ-0007', 'КЧ-0004', 'КЧ-0003') ORDER BY l.loan_id;
