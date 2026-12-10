-- Тестові дані СТО «АвтоДрайв» (згенеровано скриптом, дані вигадані)
INSERT INTO clients (full_name, phone, email, discount_pct, created_at) VALUES
  ('Олександр Ковальчук', '+380671234501', 'o.kovalchuk@gmail.com', 5, '2025-03-01 10:00'),
  ('Марина Шевчук', '+380502345602', 'maryna.shevchuk@ukr.net', 0, '2025-04-04 10:00'),
  ('Віктор Бондаренко', '+380933456703', 'v.bondarenko@gmail.com', 10, '2025-05-07 10:00'),
  ('Ірина Ткачук', '+380664567804', NULL, 0, '2025-06-10 10:00'),
  ('Сергій Мельник', '+380975678905', 's.melnyk@i.ua', 0, '2025-07-13 10:00'),
  ('Тетяна Кравчук', '+380636789006', 'tetiana.k@gmail.com', 5, '2025-08-16 10:00'),
  ('ТОВ «Волиньлогістик»', '+380332778899', 'fleet@volynlogistic.com.ua', 15, '2025-09-19 10:00'),
  ('Андрій Поліщук', '+380507890107', 'andrii.pol@gmail.com', 0, '2025-10-22 10:00'),
  ('Наталія Гуменюк', '+380688901208', NULL, 0, '2025-11-25 10:00'),
  ('Роман Савчук', '+380969012309', 'roman.savchuk@ukr.net', 5, '2025-03-01 10:00'),
  ('Олена Мороз', '+380731234510', 'olena.moroz@gmail.com', 0, '2025-04-04 10:00'),
  ('ФОП Литвинчук Д. В.', '+380681112211', 'lytvynchuk.taxi@gmail.com', 10, '2025-05-07 10:00');

INSERT INTO cars (client_id, vin, plate, make, model, year, mileage_km) VALUES
  (1, 'WVWZZZ1KZ8W123451', 'AC1234BK', 'Volkswagen', 'Golf', 2008, 214000),
  (2, 'VF1RFB00X57789012', 'AC5678CE', 'Renault', 'Megane', 2015, 156000),
  (3, 'JTDBR32E720045671', 'AC0011AA', 'Toyota', 'Corolla', 2019, 78000),
  (3, 'JTMRFREV40D012345', 'AC0012AA', 'Toyota', 'RAV4', 2021, 54000),
  (4, 'KNAFX4A69E5123456', 'AC7777HH', 'Kia', 'Ceed', 2014, 187000),
  (5, 'WBA3A5C50DF123789', 'AC2468MO', 'BMW', '320d', 2013, 241000),
  (6, 'TMBJJ7NE8J0123456', 'AC1357KC', 'Skoda', 'Octavia', 2018, 132000),
  (7, 'WF0XXXTTGXKA12345', 'AC9001EB', 'Ford', 'Transit', 2019, 289000),
  (7, 'WF0XXXTTGXKA12346', 'AC9002EB', 'Ford', 'Transit', 2020, 251000),
  (8, 'JN1TBNT30U0123456', 'AC4321IA', 'Nissan', 'X-Trail', 2016, 167000),
  (9, 'VF3LCYHZPHS123456', 'AC8642BT', 'Peugeot', '308', 2017, 121000),
  (10, 'SALGA2EF4EA123456', 'AC5555PP', 'Land Rover', 'Range Rover', 2014, 198000),
  (11, 'Z94CT41DBLR123456', 'AC3210CB', 'Hyundai', 'Accent', 2020, 63000),
  (12, 'VF1RFE00X65123456', 'AC7070TX', 'Renault', 'Logan', 2019, 312000);

INSERT INTO employees (full_name, position, hourly_rate, phone, hired_on) VALUES
  ('Ігор Савчук', 'manager', 250, '+380671000001', '2021-03-01'),
  ('Оксана Левчук', 'manager', 240, '+380671000002', '2022-08-15'),
  ('Петро Данилюк', 'mechanic', 320, '+380671000003', '2019-05-10'),
  ('Микола Гнатюк', 'mechanic', 300, '+380671000004', '2020-02-01'),
  ('Василь Ковальчук', 'mechanic', 280, '+380671000005', '2023-01-09'),
  ('Тарас Олійник', 'electrician', 350, '+380671000006', '2021-11-22'),
  ('Юрій Бойчук', 'bodyman', 330, '+380671000007', '2020-06-17'),
  ('Дмитро Кузьмич', 'mechanic', 290, '+380671000008', '2024-04-01'),
  ('Андрій Сидорук', 'electrician', 340, '+380671000009', '2022-03-14'),
  ('Леонід Петрук', 'bodyman', 310, '+380671000010', '2018-09-03');

INSERT INTO services (name, category, norm_hours, hour_price) VALUES
  ('Комп''ютерна діагностика', 'діагностика', 1.0, 600),
  ('Заміна моторної оливи та фільтра', 'ТО', 0.8, 500),
  ('Заміна гальмівних колодок (вісь)', 'гальма', 1.2, 550),
  ('Заміна гальмівних дисків (вісь)', 'гальма', 1.8, 550),
  ('Заміна ременя ГРМ', 'двигун', 3.5, 650),
  ('Розвал-сходження', 'ходова', 1.0, 600),
  ('Заміна амортизаторів (вісь)', 'ходова', 2.5, 600),
  ('Діагностика ходової', 'діагностика', 0.7, 500),
  ('Заміна акумулятора', 'електрика', 0.3, 500),
  ('Ремонт генератора', 'електрика', 2.0, 700),
  ('Фарбування елемента кузова', 'кузов', 4.0, 700),
  ('Заправка кондиціонера', 'клімат', 1.0, 600);

INSERT INTO parts (sku, name, brand, unit_price, stock_qty, min_qty) VALUES
  ('OF-1001', 'Фільтр оливний', 'Mann', 280, 25, 5),
  ('OIL-5W30-4', 'Олива моторна 5W-30, 4 л', 'Castrol', 1650, 18, 6),
  ('BP-F-220', 'Колодки гальмівні передні', 'Bosch', 1450, 10, 4),
  ('BD-F-310', 'Диск гальмівний передній', 'Brembo', 2100, 6, 4),
  ('TB-KIT-77', 'Комплект ГРМ з помпою', 'Gates', 5400, 3, 2),
  ('SA-F-12', 'Амортизатор передній', 'KYB', 2900, 8, 4),
  ('BAT-74AH', 'Акумулятор 74 Аг', 'Varta', 4300, 4, 2),
  ('AF-2040', 'Фільтр повітряний', 'Mann', 420, 14, 5),
  ('CF-3311', 'Фільтр салону вугільний', 'Bosch', 520, 12, 5),
  ('SP-IR-4', 'Свічки запалювання (к-т 4 шт.)', 'NGK', 1200, 9, 3),
  ('ALT-90A', 'Генератор 90 А (відновлений)', 'Valeo', 6800, 1, 1),
  ('R134A-1', 'Фреон R134a, 1 кг', 'Mobil', 950, 7, 2),
  ('WB-600', 'Щітки склоочисника (к-т)', 'Bosch', 690, 2, 4),
  ('PAINT-1L', 'Фарба базова, 1 л', 'Sikkens', 2600, 5, 2),
  ('BF-DOT4', 'Гальмівна рідина DOT4, 1 л', 'ATE', 420, 3, 4);

-- Наряди вставляються зі статусом 'new'; тригери рахують суму і списують запчастини,
-- після цього наряди переводяться в кінцевий статус
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (1, 2, '2026-06-03 10:13', 'Скрип при гальмуванні', 213911);
INSERT INTO order_services VALUES (1, 2, 3, 0.8, 400.0);
INSERT INTO order_services VALUES (1, 1, 6, 1.0, 600.0);
INSERT INTO order_parts VALUES (1, 1, 1, 280);
INSERT INTO order_parts VALUES (1, 2, 1, 1650);
INSERT INTO order_parts VALUES (1, 8, 1, 420);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (2, 1, '2026-06-10 11:26', 'Горить Check Engine', 155585);
INSERT INTO order_services VALUES (2, 3, 4, 1.2, 660.0);
INSERT INTO order_services VALUES (2, 4, 4, 1.8, 990.0);
INSERT INTO order_parts VALUES (2, 3, 1, 1450);
INSERT INTO order_parts VALUES (2, 4, 2, 2100);
INSERT INTO order_parts VALUES (2, 15, 1, 420);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (3, 2, '2026-06-21 12:39', 'Стук у передній підвісці', 77997);
INSERT INTO order_services VALUES (3, 1, 6, 1.0, 600.0);
INSERT INTO order_parts VALUES (3, 10, 1, 1200);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (5, 1, '2026-07-02 13:52', 'Не заряджається акумулятор', 186470);
INSERT INTO order_services VALUES (4, 8, 5, 0.7, 350.0);
INSERT INTO order_services VALUES (4, 7, 5, 2.5, 1500.0);
INSERT INTO order_parts VALUES (4, 6, 2, 2900);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (6, 2, '2026-07-15 14:05', 'Тягне вбік, нерівномірний знос шин', 240905);
INSERT INTO order_services VALUES (5, 9, 9, 0.3, 150.0);
INSERT INTO order_services VALUES (5, 10, 9, 2.2, 1540.0);
INSERT INTO order_parts VALUES (5, 7, 1, 4300);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (8, 1, '2026-07-28 15:18', 'Подряпина на передньому крилі', 288302);
INSERT INTO order_services VALUES (6, 2, 3, 0.8, 400.0);
INSERT INTO order_services VALUES (6, 6, 4, 1.0, 600.0);
INSERT INTO order_parts VALUES (6, 1, 1, 280);
INSERT INTO order_parts VALUES (6, 2, 2, 1650);
INSERT INTO order_parts VALUES (6, 9, 1, 520);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (7, 2, '2026-08-09 9:31', 'Не холодить кондиціонер', 131389);
INSERT INTO order_services VALUES (7, 11, 7, 4.5, 3150.0);
INSERT INTO order_parts VALUES (7, 14, 1, 2600);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (9, 1, '2026-08-19 10:44', 'Заміна ГРМ за регламентом', 250903);
INSERT INTO order_services VALUES (8, 12, 6, 1.0, 600.0);
INSERT INTO order_parts VALUES (8, 12, 1, 950);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (12, 2, '2026-09-05 11:57', 'Вібрація керма при гальмуванні', 197660);
INSERT INTO order_services VALUES (9, 5, 3, 3.8, 2470.0);
INSERT INTO order_services VALUES (9, 2, 3, 0.8, 400.0);
INSERT INTO order_parts VALUES (9, 5, 1, 5400);
INSERT INTO order_parts VALUES (9, 1, 1, 280);
INSERT INTO order_parts VALUES (9, 2, 1, 1650);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (4, 1, '2026-09-23 12:10', 'Важко заводиться зранку', 53863);
INSERT INTO order_services VALUES (10, 2, 8, 0.8, 400.0);
INSERT INTO order_services VALUES (10, 6, 8, 1.0, 600.0);
INSERT INTO order_parts VALUES (10, 1, 1, 280);
INSERT INTO order_parts VALUES (10, 2, 1, 1650);
INSERT INTO order_parts VALUES (10, 8, 1, 420);
INSERT INTO order_parts VALUES (10, 9, 1, 520);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (10, 2, '2026-10-14 13:23', 'Підготовка до техогляду', 166595);
INSERT INTO order_services VALUES (11, 3, 5, 1.2, 660.0);
INSERT INTO order_services VALUES (11, 8, 5, 0.7, 350.0);
INSERT INTO order_parts VALUES (11, 3, 1, 1450);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (11, 1, '2026-11-28 14:36', 'Пропадає зарядка, блимає лампа АКБ', 120898);
INSERT INTO order_services VALUES (12, 1, 9, 1.0, 600.0);
INSERT INTO order_services VALUES (12, 10, 9, 2.0, 1400.0);
INSERT INTO order_parts VALUES (12, 11, 1, 6800);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (13, 2, '2026-12-01 15:49', 'Шум ходової на нерівностях', 62979);
INSERT INTO order_services VALUES (13, 7, 4, 2.5, 1500.0);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (14, 1, '2026-12-04 9:02', 'Планове ТО: заміна оливи і фільтрів', 311329);
INSERT INTO repair_orders (car_id, manager_id, opened_at, complaint, mileage_in) VALUES (2, 2, '2026-11-11 10:15', 'Скрип при гальмуванні', 155317);
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '1 days 6 hours' WHERE order_id = 1;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '2 days 6 hours' WHERE order_id = 2;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '1 days 6 hours' WHERE order_id = 3;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '1 days 6 hours' WHERE order_id = 4;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '2 days 6 hours' WHERE order_id = 5;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '1 days 6 hours' WHERE order_id = 6;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '3 days 6 hours' WHERE order_id = 7;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '1 days 6 hours' WHERE order_id = 8;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '4 days 6 hours' WHERE order_id = 9;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '1 days 6 hours' WHERE order_id = 10;
UPDATE repair_orders SET status = 'done', closed_at = opened_at + INTERVAL '2 days 6 hours' WHERE order_id = 11;
UPDATE repair_orders SET status = 'in_progress' WHERE order_id = 12;
UPDATE repair_orders SET status = 'waiting_parts' WHERE order_id = 13;
UPDATE repair_orders SET status = 'cancelled', closed_at = opened_at + INTERVAL '0 days 6 hours' WHERE order_id = 15;

-- Оплати закритих нарядів (зі знижкою клієнта)
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'cash' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 1;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'transfer' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 2;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'card' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 3;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'cash' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 4;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'transfer' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 5;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'card' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 6;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'cash' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 7;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'transfer' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 8;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'card' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 9;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'cash' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 10;
INSERT INTO payments (order_id, paid_at, amount, method) SELECT o.order_id, o.closed_at, ROUND(o.total_amount * (100 - c.discount_pct) / 100, 2), 'transfer' FROM repair_orders o JOIN cars a USING (car_id) JOIN clients c USING (client_id) WHERE o.order_id = 11;

-- Користувачі вебзастосунку (паролі навчальні: admin123 / manager123 / mechanic123)
INSERT INTO users (username, password_hash, role, employee_id, api_token) VALUES
  ('admin', 'pbkdf2_sha256$120000$saltadmin$63a923e18722806439ea46158eccff557b00481f452bfd8da32fbc318b7ad0c7', 'admin', NULL, 'aeab173eaacd6efceef1736f3e62d245'),
  ('savchuk', 'pbkdf2_sha256$120000$saltsavchuk$bd62a1c35dd8b9297d14c43cf9fd5ab98f9d95a6d791e11b9855ea84328b0c7e', 'manager', 1, 'a956ed0e7355319e6aee969637ac1ca1'),
  ('levchuk', 'pbkdf2_sha256$120000$saltlevchuk$56c09fb5755b11b8793c8dded8f55b12e532cc21908c977bdd116a858e583740', 'manager', 2, '7c228ef497a4886b0f51f0ce5e39a5f4'),
  ('danyliuk', 'pbkdf2_sha256$120000$saltdanyliuk$799bc113575c62406fca6eff1bd2fdbd0b4c13f98552cee341be436870fa4c4b', 'mechanic', 3, 'e15087b7777d696dc8a0a8e25c8f2920'),
  ('hnatiuk', 'pbkdf2_sha256$120000$salthnatiuk$b344e93d3c653e2ea901688a341abdf41f4a0f5af9f4359f87fc03aad2a8a0a6', 'mechanic', 4, 'cf411ae0393b5d8f2aca30d0c5a37153'),
  ('kovalchuk', 'pbkdf2_sha256$120000$saltkovalchuk$6642d6b93a2fb80c71c2a8a51c6b75b571d9a4f57e6a3d19588aac500fda7c6a', 'mechanic', 5, '81a747092bf33b834a913006c8332755'),
  ('oliinyk', 'pbkdf2_sha256$120000$saltoliinyk$5044ad61bda2cb56313bf49c368267ef0ea1ad7d07c08343fc1aca0ac82ded66', 'mechanic', 6, '1ff5d44e195f215a652ee5a0306d4912'),
  ('boichuk', 'pbkdf2_sha256$120000$saltboichuk$1be05e2bfc960371182de212addc7c621aca2b71262f44fe145388926c8ffd59', 'mechanic', 7, 'a0cb9342430c85ac772c1ab20aea9773'),
  ('kuzmych', 'pbkdf2_sha256$120000$saltkuzmych$1030b533666d02195921688097fca604e051770e929419c5315e54be424fe22a', 'mechanic', 8, 'b757dc579bda1f3cd41a3c889889f054'),
  ('sydoruk', 'pbkdf2_sha256$120000$saltsydoruk$374ba6896e934ac319ea37caff764f757389275baff5159ad2d851d215564da1', 'mechanic', 9, 'cf293fee6a51013c74d75274dba53f9b');
