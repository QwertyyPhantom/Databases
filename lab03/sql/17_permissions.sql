-- Рівень 3, крок 4. Права доступу на рівні операцій модифікації.
--   lib_viewer    — лише перегляд каталогу (книги, автори)
--   lib_librarian — читає все, змінює контакти й статус читачів (лише ці стовпці), видає книги
--                   ТІЛЬКИ через процедури; напряму змінювати books/loans і видаляти не може
--   lib_admin     — усі права
DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lib_viewer')    THEN CREATE ROLE lib_viewer;    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lib_librarian') THEN CREATE ROLE lib_librarian; END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'lib_admin')     THEN CREATE ROLE lib_admin;     END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'oksana_view')   THEN CREATE ROLE oksana_view LOGIN PASSWORD 'view123'  IN ROLE lib_viewer;    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'petro_lib')     THEN CREATE ROLE petro_lib   LOGIN PASSWORD 'lib123'   IN ROLE lib_librarian; END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'olha_admin')    THEN CREATE ROLE olha_admin  LOGIN PASSWORD 'admin123' IN ROLE lib_admin;     END IF;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO lib_viewer, lib_librarian, lib_admin;

GRANT SELECT ON books, authors, genres, book_genres, branches TO lib_viewer;

GRANT SELECT ON ALL TABLES IN SCHEMA public TO lib_librarian;
GRANT INSERT ON readers, book_holds TO lib_librarian;
GRANT UPDATE (email, phone, status) ON readers TO lib_librarian;       -- права на рівні стовпців
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO lib_librarian;

GRANT ALL ON ALL TABLES IN SCHEMA public TO lib_admin;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO lib_admin;

-- Процедури виконуються з правами власника (SECURITY DEFINER): бібліотекар видає книгу
-- через issue_book, хоча прямого права змінювати loans і books не має
ALTER PROCEDURE issue_book(VARCHAR, VARCHAR, INTEGER) SECURITY DEFINER;
ALTER PROCEDURE return_book(INTEGER, DATE)            SECURITY DEFINER;
ALTER PROCEDURE renew_loan(INTEGER, INTEGER)          SECURITY DEFINER;
REVOKE EXECUTE ON ALL PROCEDURES IN SCHEMA public FROM PUBLIC;
GRANT EXECUTE ON PROCEDURE issue_book(VARCHAR, VARCHAR, INTEGER), return_book(INTEGER, DATE),
                           renew_loan(INTEGER, INTEGER) TO lib_librarian;

\echo '--- Матриця прав на модифікацію ---'
SELECT t.tbl AS "таблиця",
       has_table_privilege(r.role, t.tbl, 'INSERT') AS "insert",
       has_any_column_privilege(r.role, t.tbl, 'UPDATE') AS "update (хоч один стовпець)",
       has_table_privilege(r.role, t.tbl, 'DELETE') AS "delete",
       r.role AS "роль"
FROM (VALUES ('lib_viewer'), ('lib_librarian'), ('lib_admin')) r(role),
     (VALUES ('books'), ('readers'), ('loans')) t(tbl)
ORDER BY r.role, t.tbl;
