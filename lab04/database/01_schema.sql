-- Система обліку автосервісу (СТО «АвтоДрайв»): фізична структура в 3НФ
CREATE EXTENSION IF NOT EXISTS pg_trgm;          -- швидкий пошук ILIKE '%текст%' (рівень 3, індекси)

-- Клієнти
CREATE TABLE clients (
    client_id    SERIAL PRIMARY KEY,
    full_name    VARCHAR(100) NOT NULL CHECK (length(trim(full_name)) >= 5),
    phone        VARCHAR(13)  NOT NULL UNIQUE CHECK (phone ~ '^\+380[0-9]{9}$'),
    email        VARCHAR(100) UNIQUE CHECK (email ~* '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$'),
    discount_pct SMALLINT     NOT NULL DEFAULT 0 CHECK (discount_pct BETWEEN 0 AND 20),
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Автомобілі клієнтів (у одного клієнта може бути кілька авто)
CREATE TABLE cars (
    car_id     SERIAL PRIMARY KEY,
    client_id  INTEGER     NOT NULL REFERENCES clients(client_id) ON DELETE RESTRICT,
    vin        CHAR(17)    NOT NULL UNIQUE CHECK (vin ~ '^[A-HJ-NPR-Z0-9]{17}$'),   -- без I, O, Q
    plate      VARCHAR(10) NOT NULL UNIQUE CHECK (plate ~ '^[A-ZА-ЯІЇЄ]{2}[0-9]{4}[A-ZА-ЯІЇЄ]{2}$'),
    make       VARCHAR(30) NOT NULL,
    model      VARCHAR(40) NOT NULL,
    year       SMALLINT    NOT NULL CHECK (year BETWEEN 1980 AND EXTRACT(YEAR FROM CURRENT_DATE) + 1),
    mileage_km INTEGER     NOT NULL DEFAULT 0 CHECK (mileage_km >= 0)
);

-- Працівники СТО
CREATE TABLE employees (
    employee_id SERIAL PRIMARY KEY,
    full_name   VARCHAR(100) NOT NULL,
    position    VARCHAR(20)  NOT NULL CHECK (position IN ('manager', 'mechanic', 'electrician', 'bodyman')),
    hourly_rate NUMERIC(8,2) NOT NULL CHECK (hourly_rate > 0),
    phone       VARCHAR(13)  UNIQUE CHECK (phone ~ '^\+380[0-9]{9}$'),
    hired_on    DATE         NOT NULL DEFAULT CURRENT_DATE,
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE
);

-- Каталог робіт: нормо-години і вартість нормо-години
CREATE TABLE services (
    service_id  SERIAL PRIMARY KEY,
    name        VARCHAR(80)  NOT NULL UNIQUE,
    category    VARCHAR(30)  NOT NULL,
    norm_hours  NUMERIC(4,2) NOT NULL CHECK (norm_hours > 0),
    hour_price  NUMERIC(8,2) NOT NULL CHECK (hour_price > 0)
);

-- Склад запчастин
CREATE TABLE parts (
    part_id    SERIAL PRIMARY KEY,
    sku        VARCHAR(20)  NOT NULL UNIQUE,
    name       VARCHAR(100) NOT NULL,
    brand      VARCHAR(40)  NOT NULL,
    unit_price NUMERIC(10,2) NOT NULL CHECK (unit_price > 0),
    stock_qty  INTEGER      NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
    min_qty    INTEGER      NOT NULL DEFAULT 2 CHECK (min_qty >= 0)
);

-- Замовлення-наряди на ремонт
CREATE TABLE repair_orders (
    order_id     SERIAL PRIMARY KEY,
    car_id       INTEGER      NOT NULL REFERENCES cars(car_id) ON DELETE RESTRICT,
    manager_id   INTEGER      REFERENCES employees(employee_id) ON DELETE SET NULL,
    opened_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    closed_at    TIMESTAMPTZ,
    status       VARCHAR(15)  NOT NULL DEFAULT 'new'
                 CHECK (status IN ('new', 'in_progress', 'waiting_parts', 'done', 'cancelled')),
    complaint    TEXT         NOT NULL,
    mileage_in   INTEGER      CHECK (mileage_in >= 0),
    total_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
    CHECK (closed_at IS NULL OR closed_at >= opened_at),
    CHECK ((status IN ('done', 'cancelled')) = (closed_at IS NOT NULL))
);

-- Виконані роботи в наряді (М:N замовлення — роботи) з виконавцем
CREATE TABLE order_services (
    order_id    INTEGER      NOT NULL REFERENCES repair_orders(order_id) ON DELETE CASCADE,
    service_id  INTEGER      NOT NULL REFERENCES services(service_id)    ON DELETE RESTRICT,
    mechanic_id INTEGER      NOT NULL REFERENCES employees(employee_id)  ON DELETE RESTRICT,
    hours       NUMERIC(4,2) NOT NULL CHECK (hours > 0),
    price       NUMERIC(10,2) NOT NULL CHECK (price >= 0),
    PRIMARY KEY (order_id, service_id)
);

-- Використані запчастини (М:N замовлення — запчастини)
CREATE TABLE order_parts (
    order_id   INTEGER      NOT NULL REFERENCES repair_orders(order_id) ON DELETE CASCADE,
    part_id    INTEGER      NOT NULL REFERENCES parts(part_id)          ON DELETE RESTRICT,
    qty        INTEGER      NOT NULL CHECK (qty > 0),
    unit_price NUMERIC(10,2) NOT NULL CHECK (unit_price > 0),
    PRIMARY KEY (order_id, part_id)
);

-- Оплати
CREATE TABLE payments (
    payment_id SERIAL PRIMARY KEY,
    order_id   INTEGER      NOT NULL REFERENCES repair_orders(order_id) ON DELETE RESTRICT,
    paid_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    amount     NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    method     VARCHAR(10)  NOT NULL CHECK (method IN ('cash', 'card', 'transfer'))
);

-- Користувачі вебзастосунку (рівень 3: аутентифікація і ролі)
CREATE TABLE users (
    user_id       SERIAL PRIMARY KEY,
    username      VARCHAR(30)  NOT NULL UNIQUE CHECK (username ~ '^[a-z0-9_]{3,30}$'),
    password_hash VARCHAR(200) NOT NULL,
    role          VARCHAR(10)  NOT NULL DEFAULT 'mechanic' CHECK (role IN ('admin', 'manager', 'mechanic')),
    employee_id   INTEGER      UNIQUE REFERENCES employees(employee_id) ON DELETE SET NULL,
    api_token     CHAR(32)     UNIQUE,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Журнал усіх змін даних (рівень 3: логування)
CREATE TABLE audit_log (
    log_id     BIGSERIAL PRIMARY KEY,
    at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    username   TEXT        NOT NULL,
    action     VARCHAR(20) NOT NULL,
    table_name TEXT        NOT NULL,
    record_id  TEXT,
    details    JSONB
);
