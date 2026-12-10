-- Рівень 3, крок 4 (продовження). Перевірка прав: виконуємо команди від імені різних ролей

\echo '=== Переглядач oksana_view ==='
SET ROLE oksana_view;
SELECT title, copies_free FROM books ORDER BY book_id LIMIT 3;
SELECT full_name FROM readers LIMIT 1;                          -- особисті дані читачів недоступні
UPDATE books SET copies_free = 0 WHERE book_id = 1;
RESET ROLE;

\echo '=== Бібліотекар petro_lib ==='
SET ROLE petro_lib;
UPDATE readers SET phone = '+380671119999' WHERE card_no = 'КЧ-0006'
RETURNING card_no, phone;                                       -- дозволено (стовпець phone)
UPDATE readers SET card_no = 'КЧ-1006' WHERE card_no = 'КЧ-0006';   -- стовпець card_no заборонено
UPDATE books SET copies_free = copies_free + 1 WHERE book_id = 2;   -- напряму змінювати книги не можна
DELETE FROM readers WHERE card_no = 'КЧ-0006';                      -- видаляти не можна
CALL issue_book('КЧ-0006', '978-966-14-0911-3');                    -- через процедуру — можна
SELECT current_user AS "хто", session_user AS "сеанс";
RESET ROLE;

\echo '=== Хто виконав видачу — видно в історії змін ==='
SELECT change_id, table_name, operation, changed_by, to_char(changed_at, 'HH24:MI:SS') AS "час"
FROM change_history ORDER BY change_id DESC LIMIT 4;
