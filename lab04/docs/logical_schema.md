# Логічна схема бази даних «СТО АвтоДрайв»

Схема має 11 таблиць і перебуває в третій нормальній формі (3НФ). Позначення: **PK** — первинний ключ, **FK** — зовнішній ключ, **UQ** — унікальне значення.

![ER-діаграма](er_diagram.png)

## Сутності та атрибути

| Таблиця | Призначення | Ключі | Основні атрибути та обмеження |
|---|---|---|---|
| `clients` | клієнти: фізичні особи й організації | PK `client_id` | `full_name`; `phone` (UQ, формат `+380XXXXXXXXX`); `email` (UQ, може бути NULL); `discount_pct` від 0 до 20 |
| `cars` | автомобілі клієнтів | PK `car_id`, FK `client_id` → `clients` | `vin` (UQ, 17 символів без I/O/Q); `plate` (UQ, формат `АА1234АА`); `make`, `model`; `year` від 1980; `mileage_km` ≥ 0 |
| `employees` | працівники СТО | PK `employee_id` | `full_name`; `position` (manager / mechanic / electrician / bodyman); `hourly_rate` > 0; `phone`; `hired_on`; `is_active` |
| `services` | каталог робіт | PK `service_id` | `name` (UQ); `category`; `norm_hours` — нормативний час; `hour_price` — ціна нормо-години |
| `parts` | склад запчастин | PK `part_id` | `sku` (UQ); `name`; `brand`; `unit_price` > 0; `stock_qty` ≥ 0; `min_qty` — мінімальний залишок |
| `repair_orders` | наряд-замовлення на ремонт | PK `order_id`, FK `car_id` → `cars`, FK `manager_id` → `employees` | `opened_at`, `closed_at`; `status` (new / in_progress / waiting_parts / done / cancelled); `complaint`; `mileage_in`; `total_amount` — підсумок, який рахує тригер |
| `order_services` | роботи в наряді (зв'язок M:N наряд–робота) | PK (`order_id`, `service_id`), FK на `repair_orders`, `services`, `employees` (`mechanic_id`) | `hours`; `price` — ціна, зафіксована в момент додавання |
| `order_parts` | запчастини в наряді (зв'язок M:N наряд–запчастина) | PK (`order_id`, `part_id`), FK на `repair_orders`, `parts` | `qty` > 0; `unit_price` — ціна на момент продажу |
| `payments` | оплати нарядів | PK `payment_id`, FK `order_id` → `repair_orders` | `paid_at`; `amount` > 0; `method` (cash / card / transfer) |
| `users` | облікові записи вебзастосунку | PK `user_id`, FK `employee_id` → `employees` | `username` (UQ); `password_hash` (PBKDF2); `role` (admin / manager / mechanic); `api_token` (UQ) |
| `audit_log` | журнал усіх змін і дій | PK `log_id` | `at`; `username`; `action`; `table_name`; `record_id`; `details` (jsonb) |

## Зв'язки

| Зв'язок | Тип | Правило видалення | Пояснення |
|---|---|---|---|
| `clients` → `cars` | 1:N | RESTRICT | клієнт може мати кілька авто; клієнта з авто видалити не можна |
| `cars` → `repair_orders` | 1:N | RESTRICT | історія ремонтів авто не повинна зникати |
| `employees` → `repair_orders` (менеджер) | 1:N | SET NULL | після звільнення менеджера наряд залишається |
| `repair_orders` ↔ `services` через `order_services` | M:N | CASCADE з боку наряду | в одному наряді багато робіт, одна робота входить у багато нарядів |
| `employees` → `order_services` (виконавець) | 1:N | RESTRICT | не можна видалити майстра, за яким є виконані роботи |
| `repair_orders` ↔ `parts` через `order_parts` | M:N | CASCADE з боку наряду | аналогічно для запчастин |
| `repair_orders` → `payments` | 1:N | RESTRICT | оплачений наряд не видаляється |
| `employees` → `users` | 1:1 (необов'язковий) | SET NULL | обліковий запис може бути не прив'язаний до працівника |

## Нормалізація

**1НФ.** Усі атрибути атомарні: немає списків у полях (роботи й запчастини винесено в окремі таблиці `order_services` і `order_parts`). Кожна таблиця має первинний ключ.

**2НФ.** У таблицях зі складеним ключем (`order_services`, `order_parts`) неключові атрибути залежать від усього ключа. Наприклад, `hours` і `price` описують конкретну роботу в конкретному наряді. Назва роботи залежить лише від `service_id`, тому зберігається в `services`, а не в `order_services`.

**3НФ.** Немає транзитивних залежностей: дані про власника не дублюються в `cars` і `repair_orders` (лише FK), назва й бренд запчастини зберігаються тільки в `parts`.

**Свідома денормалізація.**
- `order_services.price` і `order_parts.unit_price` фіксують ціну на момент ремонту. Якщо прайс зміниться, старі наряди не повинні змінюватися.
- `repair_orders.total_amount` — підсумок, який тригер `trg_order_total` перераховує після кожної зміни робіт чи запчастин. Це прискорює списки й звіти, а розбіжностей не виникає, бо значення змінює лише тригер.

## Бізнес-правила, реалізовані в базі

| Правило | Де реалізовано |
|---|---|
| На одне авто не можна відкрити другий незакритий наряд | функція `create_order` |
| Ціна роботи = нормо-години × ціна години (або фактичні години) | процедура `add_service` |
| Запчастина списується зі складу, залишок не може стати від'ємним | тригер `trg_part_stock`, CHECK `stock_qty >= 0` |
| Сума наряду завжди актуальна | тригер `trg_order_total` |
| Закритий або скасований наряд не можна змінювати | тригер `trg_closed_order_guard` |
| Під час закриття враховується знижка клієнта й створюється оплата | функція `close_order` |
| Під час скасування запчастини повертаються на склад | процедура `cancel_order` |
| Статус `done`/`cancelled` ⇔ заповнена дата закриття | CHECK у `repair_orders` |
| Усі зміни записуються в журнал разом з ім'ям користувача | тригер `trg_audit` + `current_setting('app.user')` |
