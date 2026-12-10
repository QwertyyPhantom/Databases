-- Рівень 2, крок 1. Нові таблиці: філії, жанри, бронювання книг, історія змін

-- Філії бібліотеки: код філії — природний ключ, на нього посилаються книги
CREATE TABLE branches (
    code    VARCHAR(10) PRIMARY KEY,
    name    VARCHAR(100) NOT NULL,
    address VARCHAR(150)
);
INSERT INTO branches VALUES
    ('ЦБ',   'Центральна бібліотека',  'вул. Лесі Українки, 1'),
    ('ФЛ-1', 'Філія №1 (Боголюби)',     'вул. Володимирська, 45'),
    ('ФЛ-2', 'Філія №2 (33-й мікрорайон)', 'просп. Молоді, 10');

ALTER TABLE books
    ADD COLUMN branch_code VARCHAR(10) DEFAULT 'ЦБ'
        REFERENCES branches(code) ON UPDATE CASCADE ON DELETE SET NULL;
UPDATE books SET branch_code = CASE WHEN book_id % 3 = 0 THEN 'ФЛ-1'
                                    WHEN book_id % 5 = 0 THEN 'ФЛ-2' ELSE 'ЦБ' END;

-- Жанри і зв'язок «багато-до-багатьох»: видалення жанру або книги прибирає зв'язки (CASCADE)
CREATE TABLE genres (
    genre_id SERIAL PRIMARY KEY,
    name     VARCHAR(40) NOT NULL UNIQUE
);
CREATE TABLE book_genres (
    book_id  INTEGER REFERENCES books(book_id)   ON DELETE CASCADE,
    genre_id INTEGER REFERENCES genres(genre_id) ON DELETE CASCADE,
    PRIMARY KEY (book_id, genre_id)
);
INSERT INTO genres (name) VALUES ('роман'), ('поезія'), ('повість'), ('новела'), ('сучасна проза');
INSERT INTO book_genres VALUES (1,2),(2,2),(3,1),(4,1),(5,3),(6,4),(7,1),(8,1),(9,1),(9,5),(10,5),(11,3),(12,5),(13,2);

-- Бронювання: черга читачів на книгу, якої зараз немає
CREATE TABLE book_holds (
    hold_id    SERIAL PRIMARY KEY,
    book_id    INTEGER NOT NULL REFERENCES books(book_id)     ON DELETE CASCADE,
    reader_id  INTEGER NOT NULL REFERENCES readers(reader_id) ON DELETE CASCADE,
    placed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT now() + INTERVAL '3 days',
    status     VARCHAR(10) NOT NULL DEFAULT 'waiting'
               CHECK (status IN ('waiting', 'ready', 'fulfilled', 'cancelled', 'expired')),
    CHECK (expires_at > placed_at)
);
CREATE UNIQUE INDEX uq_active_hold ON book_holds (book_id, reader_id)
    WHERE status IN ('waiting', 'ready');

INSERT INTO book_holds (book_id, reader_id, placed_at, expires_at) VALUES
    (7, 6, now() - INTERVAL '2 hours',  now() + INTERVAL '3 days'),     -- «Тигролови»: черга з двох
    (7, 8, now() - INTERVAL '1 hour',   now() + INTERVAL '3 days'),
    (9, 5, now() - INTERVAL '30 min',   now() + INTERVAL '3 days'),
    (12, 2, now() - INTERVAL '5 days',  now() - INTERVAL '2 days'),     -- вже прострочене бронювання
    (11, 4, now() - INTERVAL '10 min',  now() + INTERVAL '3 days');

-- Історія змін: одна таблиця для всіх таблиць, старий і новий стан рядка в jsonb
CREATE TABLE change_history (
    change_id    BIGSERIAL PRIMARY KEY,
    table_name   TEXT        NOT NULL,
    row_id       INTEGER     NOT NULL,
    operation    CHAR(1)     NOT NULL CHECK (operation IN ('I', 'U', 'D')),
    changed_at   TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    -- хто змінив: роль, встановлена SET ROLE, інакше користувач сеансу (працює і в SECURITY DEFINER)
    changed_by   TEXT        NOT NULL DEFAULT COALESCE(NULLIF(current_setting('role'), 'none'), session_user),
    changed_cols TEXT[],
    old_data     JSONB,
    new_data     JSONB
);
CREATE INDEX ix_history_row  ON change_history (table_name, row_id);
CREATE INDEX ix_history_time ON change_history (changed_at);

\echo '--- Нові таблиці ---'
SELECT table_name AS "таблиця",
       (SELECT COUNT(*) FROM information_schema.columns c WHERE c.table_name = t.table_name) AS "стовпців"
FROM information_schema.tables t
WHERE table_schema = 'public' AND table_name IN ('branches', 'genres', 'book_genres', 'book_holds', 'change_history')
ORDER BY 1;
SELECT h.hold_id, b.title, r.full_name, h.status, h.expires_at::date AS "до"
FROM book_holds h JOIN books b USING (book_id) JOIN readers r USING (reader_id)
ORDER BY h.hold_id;
