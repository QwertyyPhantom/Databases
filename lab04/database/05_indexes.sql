-- Індекси для продуктивності (рівень 3). Обґрунтування — у звіті, розділ «Оптимізація».

-- Зовнішні ключі, за якими часто з'єднуються таблиці (PostgreSQL не створює їх автоматично)
CREATE INDEX ix_cars_client        ON cars (client_id);
CREATE INDEX ix_orders_car         ON repair_orders (car_id);
CREATE INDEX ix_order_services_mech ON order_services (mechanic_id);
CREATE INDEX ix_order_parts_part   ON order_parts (part_id);
CREATE INDEX ix_payments_order     ON payments (order_id);

-- Список нарядів: фільтр за статусом + сортування за датою
CREATE INDEX ix_orders_status_opened ON repair_orders (status, opened_at DESC);
-- Звіти за період (виручка по місяцях)
CREATE INDEX ix_payments_paid_at ON payments (paid_at);
-- Лише відкриті наряди — частковий індекс менший за повний
CREATE INDEX ix_orders_open ON repair_orders (opened_at) WHERE status IN ('new', 'in_progress', 'waiting_parts');

-- Пошук за частиною ПІБ, номера авто, назви запчастини (ILIKE '%...%') — триграмні GIN-індекси
CREATE INDEX ix_clients_name_trgm ON clients USING gin (full_name gin_trgm_ops);
CREATE INDEX ix_cars_plate_trgm   ON cars    USING gin (plate gin_trgm_ops);
CREATE INDEX ix_parts_name_trgm   ON parts   USING gin (name gin_trgm_ops);

-- Журнал: перегляд за часом і за таблицею
CREATE INDEX ix_audit_at    ON audit_log (at DESC);
CREATE INDEX ix_audit_table ON audit_log (table_name, record_id);
