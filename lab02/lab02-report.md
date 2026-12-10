# Лабораторна робота 2. Створення складних SQL запитів

## Загальна інформація

**Здобувач освіти:** Козачук Максим
**Група:** ІПЗ-31
**Обраний рівень складності:** 3

**Мета:** опанувати з'єднання таблиць різних типів, агрегатні функції з GROUP BY і HAVING, підзапити (у тому числі корельовані), віконні функції, CTE, матеріалізовані представлення та збережені функції; навчитися аналізувати плани виконання запитів і оптимізувати їх індексами.

**Середовище:** Supabase (PostgreSQL), SQL Editor, база «ТехноМарт» з лабораторної роботи 1.

**Виручка позиції замовлення** в усіх запитах рахується як `quantity * unit_price * (1 - discount)` — кількість × ціна продажу з урахуванням знижки.

## Виконання завдань


## Рівень 1

#### 1. З'єднання таблиць

**Завдання 1.1.** INNER JOIN — товари з категоріями та постачальниками

```sql
SELECT p.product_name,
       c.category_name,
       s.company_name AS supplier,
       s.city         AS supplier_city,
       p.unit_price
FROM products p
INNER JOIN categories c ON c.category_id = p.category_id
INNER JOIN suppliers  s ON s.supplier_id = p.supplier_id
ORDER BY c.category_name, p.unit_price DESC;
```

**Пояснення:** До кожного з 25 товарів через зовнішні ключі category_id і supplier_id додано назву категорії та постачальника з його містом. INNER JOIN повертає лише рядки, для яких знайшлася пара в обох таблицях; оскільки всі товари мають категорію і постачальника, жоден товар не загубився.

![Результат 1.1](screenshots/s_1_1.png)

**Завдання 1.2.** LEFT JOIN — клієнти з кількістю замовлень і сумою доставок

```sql
SELECT c.contact_name,
       c.customer_type,
       r.region_name,
       COUNT(o.order_id)          AS orders_count,
       COALESCE(SUM(o.freight), 0) AS freight_total
FROM customers c
LEFT JOIN orders  o ON o.customer_id = c.customer_id
LEFT JOIN regions r ON r.region_id   = c.region_id
GROUP BY c.customer_id, c.contact_name, c.customer_type, r.region_name
ORDER BY orders_count DESC, freight_total DESC;
```

**Пояснення:** LEFT JOIN зберігає всіх 15 клієнтів, навіть якщо в них немає замовлень (тоді COUNT(o.order_id) дав би 0, бо COUNT по стовпцю не рахує NULL). У цій базі кожен клієнт має хоча б одне замовлення, тому INNER JOIN повернув би те саме. Різницю показує наступний запит.

![Результат 1.2](screenshots/s_1_2.png)

**Завдання 1.3.** LEFT JOIN vs INNER JOIN на регіонах

```sql
-- Скільки регіонів повертає кожен вид з'єднання
SELECT 'LEFT JOIN'  AS join_type, COUNT(DISTINCT r.region_id) AS regions
FROM regions r LEFT JOIN customers c ON c.region_id = r.region_id
UNION ALL
SELECT 'INNER JOIN', COUNT(DISTINCT r.region_id)
FROM regions r INNER JOIN customers c ON c.region_id = r.region_id;
```

**Пояснення:** LEFT JOIN повертає всі 25 регіонів (для 20 з них поля клієнта будуть NULL), а INNER JOIN — лише 5 регіонів, де є клієнти. LEFT JOIN потрібен, коли треба бачити і «порожні» записи головної таблиці.

![Результат 1.3](screenshots/s_1_3.png)

**Завдання 1.4.** Множинне з'єднання 5 таблиць — деталізація замовлень

```sql
SELECT o.order_id,
       o.order_date,
       cu.contact_name                    AS customer,
       e.last_name || ' ' || e.first_name AS manager,
       p.product_name,
       oi.quantity,
       oi.unit_price,
       oi.discount,
       ROUND(oi.quantity * oi.unit_price * (1 - oi.discount), 2) AS line_total
FROM orders o
JOIN customers   cu ON cu.customer_id = o.customer_id
JOIN employees   e  ON e.employee_id  = o.employee_id
JOIN order_items oi ON oi.order_id    = o.order_id
JOIN products    p  ON p.product_id   = oi.product_id
WHERE o.order_date >= '2024-06-01'
ORDER BY o.order_date, o.order_id, line_total DESC;
```

**Пояснення:** Для замовлень з червня 2024 року показано клієнта, менеджера, кожну позицію та її суму зі знижкою (16 позицій).

![Результат 1.4](screenshots/s_1_4.png)

**Аналіз складності:** запит з'єднує 5 таблиць. Від orders (центральна таблиця) через зовнішні ключі приєднуються довідники клієнтів і співробітників (один рядок на замовлення), а потім order_items розмножує замовлення на позиції, і до кожної позиції приєднується товар. Фільтр за датою зменшує кількість замовлень до з'єднання з позиціями. Усі з'єднання йдуть за первинними ключами або проіндексованими полями (idx_order_items_order, products_pkey), тому складність близька до лінійної відносно кількості вибраних позицій.

#### 2. Агрегатні функції

**Завдання 2.1.** Статистика товарів за категоріями

```sql
SELECT c.category_name,
       COUNT(p.product_id)                     AS products,
       ROUND(AVG(p.unit_price), 2)             AS avg_price,
       MIN(p.unit_price)                       AS min_price,
       MAX(p.unit_price)                       AS max_price,
       COALESCE(SUM(p.units_in_stock), 0)      AS units_in_stock,
       COALESCE(SUM(p.unit_price * p.units_in_stock), 0) AS stock_value
FROM categories c
LEFT JOIN products p ON p.category_id = c.category_id
GROUP BY c.category_id, c.category_name
ORDER BY stock_value DESC;
```

**Пояснення:** Для кожної з 10 категорій пораховано кількість товарів, середню, мінімальну й максимальну ціну, залишок на складі та його вартість. Категорії «Фото та відео», «Розумний дім» і «Спортивні технології» поки порожні (0 товарів), що видно завдяки LEFT JOIN.

![Результат 2.1](screenshots/s_2_1.png)

**Завдання 2.2.** Продажі за регіонами з HAVING

```sql
SELECT r.region_name,
       COUNT(DISTINCT o.order_id)                                   AS orders,
       SUM(oi.quantity)                                             AS units_sold,
       ROUND(SUM(oi.quantity * oi.unit_price * (1 - oi.discount)), 2) AS revenue
FROM orders o
JOIN customers   c  ON c.customer_id = o.customer_id
JOIN regions     r  ON r.region_id   = c.region_id
JOIN order_items oi ON oi.order_id   = o.order_id
WHERE o.order_status = 'delivered'
GROUP BY r.region_name
HAVING SUM(oi.quantity * oi.unit_price * (1 - oi.discount)) > 150000
ORDER BY revenue DESC;
```

**Пояснення:** WHERE відбирає лише доставлені замовлення ще до групування, а HAVING відкидає вже згруповані регіони з виручкою до 150 000 грн. Залишилось 3 регіонів-лідерів.

![Результат 2.2](screenshots/s_2_2.png)

**Завдання 2.3.** Постачальники, у яких більше двох товарів

```sql
SELECT s.company_name,
       s.city,
       COUNT(*)                    AS products,
       ROUND(AVG(p.unit_price), 2) AS avg_price,
       STRING_AGG(p.product_name, '; ' ORDER BY p.unit_price DESC) AS assortment
FROM suppliers s
JOIN products p ON p.supplier_id = s.supplier_id
GROUP BY s.supplier_id, s.company_name, s.city
HAVING COUNT(*) > 2
ORDER BY products DESC;
```

**Пояснення:** Знайдено 4 ключових постачальників. STRING_AGG збирає їхній асортимент в один рядок, упорядкований від найдорожчого товару.

![Результат 2.3](screenshots/s_2_3.png)

**Завдання 2.4.** Ефективність менеджерів (власний запит)

```sql
-- Бізнес-логіка: кому з менеджерів нараховувати премію за продажі
SELECT e.last_name || ' ' || e.first_name AS manager,
       e.city,
       COUNT(DISTINCT o.order_id)          AS orders,
       ROUND(SUM(oi.quantity * oi.unit_price * (1 - oi.discount)), 2)  AS revenue,
       ROUND(SUM(oi.quantity * oi.unit_price * (1 - oi.discount))
             / COUNT(DISTINCT o.order_id), 2)                          AS avg_check
FROM employees e
JOIN orders      o  ON o.employee_id = e.employee_id
JOIN order_items oi ON oi.order_id   = o.order_id
GROUP BY e.employee_id, e.last_name, e.first_name, e.city
HAVING COUNT(DISTINCT o.order_id) >= 5
ORDER BY revenue DESC;
```

**Пояснення:** Умову HAVING (не менше 5 замовлень) виконують 3 менеджери; Сидоренко з 4 замовленнями не потрапила у звіт. COUNT(DISTINCT) потрібен, бо після з'єднання з позиціями одне замовлення повторюється кілька разів.

![Результат 2.4](screenshots/s_2_4.png)

#### 3. Базові підзапити

**Завдання 3.1.** Товари з ціною вище середньої по своїй категорії (корельований підзапит)

```sql
SELECT p.product_name,
       c.category_name,
       p.unit_price,
       (SELECT ROUND(AVG(p2.unit_price), 2)
          FROM products p2
         WHERE p2.category_id = p.category_id) AS category_avg
FROM products p
JOIN categories c ON c.category_id = p.category_id
WHERE p.unit_price > (SELECT AVG(p2.unit_price)
                        FROM products p2
                       WHERE p2.category_id = p.category_id)
ORDER BY c.category_name, p.unit_price DESC;
```

**Пояснення:** Підзапит корельований: він посилається на p.category_id зовнішнього запиту і виконується для кожного товару. Знайдено 14 товарів, дорожчих за середню ціну своєї категорії; середнє показано поряд для порівняння.

![Результат 3.1](screenshots/s_3_1.png)

**Завдання 3.2.** Клієнти, які купували влітку 2024 року (підзапит з IN)

```sql
SELECT contact_name, city, customer_type
FROM customers
WHERE customer_id IN (SELECT customer_id
                        FROM orders
                       WHERE order_date BETWEEN '2024-06-01' AND '2024-08-31')
ORDER BY contact_name;
```

**Пояснення:** Підзапит повертає список id клієнтів із замовленнями за червень–серпень, а IN перевіряє належність до нього. Таких клієнтів 12. (У 2024 році загалом замовляли всі 15 клієнтів, тому для змістовнішого результату взято літо.)

![Результат 3.2](screenshots/s_3_2.png)

**Завдання 3.3.** Клієнти, які купували планшети (EXISTS)

```sql
SELECT c.contact_name, c.city
FROM customers c
WHERE EXISTS (SELECT 1
                FROM orders o
                JOIN order_items oi ON oi.order_id   = o.order_id
                JOIN products    p  ON p.product_id  = oi.product_id
               WHERE o.customer_id = c.customer_id
                 -- категорія 7 — планшети та електронні книги
                 AND p.category_id = 7);
```

**Пояснення:** EXISTS зупиняє пошук на першому знайденому рядку, тому зручний для перевірки «чи є хоч одна покупка». Планшети купували 5 клієнтів — цільова аудиторія для розсилки про чохли та стилуси.

![Результат 3.3](screenshots/s_3_3.png)

**Завдання 3.4.** Товари, яких ніхто не купував (NOT EXISTS)

```sql
SELECT p.product_name, p.unit_price, p.units_in_stock
FROM products p
WHERE NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.product_id = p.product_id)
ORDER BY p.unit_price DESC;
```

**Пояснення:** 4 товарів жодного разу не продавалися — кандидати на знижку або на виведення з асортименту. NOT EXISTS, на відміну від NOT IN, коректно працює, навіть якщо в підзапиті є NULL.

![Результат 3.4](screenshots/s_3_4.png)

**Завдання 3.5.** Загальна кількість продажів кожного товару (підзапит у SELECT)

```sql
SELECT p.product_name,
       p.unit_price,
       (SELECT COALESCE(SUM(oi.quantity), 0)
          FROM order_items oi
         WHERE oi.product_id = p.product_id) AS units_sold,
       (SELECT COUNT(DISTINCT oi.order_id)
          FROM order_items oi
         WHERE oi.product_id = p.product_id) AS orders_with_product
FROM products p
ORDER BY units_sold DESC, p.product_name;
```

**Пояснення:** Скалярні підзапити в SELECT додають до кожного товару обчислювані поля: скільки одиниць продано і в скількох замовленнях він був. COALESCE замінює NULL на 0 для непроданих товарів.

![Результат 3.5](screenshots/s_3_5.png)


## Рівень 2

#### 4. Складні з'єднання

**Завдання 4.1.** RIGHT JOIN — наповненість категорій

```sql
SELECT c.category_name,
       COUNT(p.product_id)                     AS products,
       COALESCE(ROUND(AVG(p.unit_price)), 0)  AS avg_price,
       CASE WHEN COUNT(p.product_id) = 0 THEN 'потрібно наповнити' ELSE 'є товари' END AS status
FROM products p
RIGHT JOIN categories c ON c.category_id = p.category_id
GROUP BY c.category_id, c.category_name
ORDER BY products DESC, c.category_name;
```

**Пояснення:** RIGHT JOIN зберігає всі рядки правої таблиці (categories), тому видно і 3 порожні категорії. Це те саме, що categories LEFT JOIN products — на практиці частіше переставляють таблиці й пишуть LEFT JOIN.

![Результат 4.1](screenshots/s_4_1.png)

**Завдання 4.2.** FULL OUTER JOIN — міста клієнтів і постачальників

```sql
SELECT COALESCE(cu.city, su.city) AS city,
       COALESCE(cu.customers, 0)  AS customers,
       COALESCE(su.suppliers, 0)  AS suppliers
FROM (SELECT city, COUNT(*) AS customers FROM customers GROUP BY city) cu
FULL OUTER JOIN
     (SELECT city, COUNT(*) AS suppliers FROM suppliers GROUP BY city) su
  ON su.city = cu.city
ORDER BY customers DESC, suppliers DESC;
```

**Пояснення:** FULL OUTER JOIN показує всі 7 міст: де є і клієнти, і постачальники; лише постачальники (Запоріжжя, Івано-Франківськ — там варто шукати клієнтів); лише клієнти. Відсутня сторона заповнюється NULL, який замінено на 0.

![Результат 4.2](screenshots/s_4_2.png)

**Завдання 4.3.** Self-join — співробітники та їхні керівники

```sql
SELECT e.last_name || ' ' || e.first_name AS employee,
       e.title,
       COALESCE(m.last_name || ' ' || m.first_name, '—') AS manager,
       m.title AS manager_title,
       (SELECT COUNT(*) FROM employees s WHERE s.reports_to = e.employee_id) AS subordinates
FROM employees e
LEFT JOIN employees m ON m.employee_id = e.reports_to
ORDER BY m.employee_id NULLS FIRST, e.last_name;
```

**Пояснення:** Таблиця employees з'єднується сама з собою: e — працівник, m — його керівник за полем reports_to. LEFT JOIN залишає генерального директора, у якого керівника немає.

![Результат 4.3](screenshots/s_4_3.png)

**Завдання 4.4.** Self-join — пари клієнтів з одного міста

```sql
-- Бізнес-логіка: пари клієнтів для спільної доставки однією машиною
SELECT c1.city,
       c1.contact_name AS customer_1,
       c2.contact_name AS customer_2
FROM customers c1
JOIN customers c2 ON c2.city = c1.city
                 AND c2.customer_id > c1.customer_id
ORDER BY c1.city, customer_1;
```

**Пояснення:** Умова c2.customer_id > c1.customer_id прибирає пари клієнта з самим собою і дублікати (А–Б і Б–А). Отримано 16 пар.

![Результат 4.4](screenshots/s_4_4.png)

**Завдання 4.5.** Умовне з'єднання — замовлення і позиції зі знижкою

```sql
SELECT o.order_id,
       o.order_date,
       COUNT(oi.order_item_id)              AS discounted_items,
       COALESCE(MAX(oi.discount) * 100, 0)  AS max_discount_pct
FROM orders o
LEFT JOIN order_items oi ON oi.order_id = o.order_id
                        AND oi.discount > 0     -- умова прямо в ON
GROUP BY o.order_id, o.order_date
ORDER BY discounted_items DESC, o.order_id
LIMIT 15;
```

**Пояснення:** Додаткова умова в ON фільтрує лише позиції, що приєднуються, а замовлення без знижок залишаються з нулем. Якби умову oi.discount > 0 перенесли у WHERE, такі замовлення зникли б із результату — LEFT JOIN фактично став би INNER JOIN.

![Результат 4.5](screenshots/s_4_5.png)

#### 5. Віконні функції

**Завдання 5.1.** ROW_NUMBER, RANK, DENSE_RANK по всьому каталогу

```sql
SELECT product_name,
       unit_price,
       ROW_NUMBER() OVER (ORDER BY unit_price DESC) AS row_num,
       RANK()       OVER (ORDER BY unit_price DESC) AS rnk,
       DENSE_RANK() OVER (ORDER BY unit_price DESC) AS dense_rnk
FROM products
WHERE unit_price BETWEEN 12000 AND 30000
ORDER BY unit_price DESC;
```

**Пояснення:** У каталозі є однакові ціни: iPhone 15 і TCL — по 29 999 грн, Xiaomi і Nintendo Switch — по 12 999 грн. ROW_NUMBER дає їм різні номери (1 і 2), RANK — однаковий ранг 1 з пропуском наступного номера (наступний товар отримує 3), DENSE_RANK — однаковий ранг без пропуску (наступний товар отримує 2). Так само поводяться Xiaomi і Nintendo внизу списку.

![Результат 5.1](screenshots/s_5_1.png)

**Завдання 5.2.** Ранжування товарів за ціною всередині категорії

```sql
SELECT c.category_name,
       p.product_name,
       p.unit_price,
       DENSE_RANK() OVER w AS price_place,
       ROUND(100.0 * p.unit_price / SUM(p.unit_price) OVER (PARTITION BY c.category_id), 1) AS pct_of_category
FROM products p
JOIN categories c ON c.category_id = p.category_id
WINDOW w AS (PARTITION BY c.category_id ORDER BY p.unit_price DESC)
ORDER BY c.category_name, price_place;
```

**Пояснення:** PARTITION BY починає нумерацію заново в кожній категорії. Іменоване вікно WINDOW w скорочує запис. Додатково показано частку ціни товару від суми цін категорії.

![Результат 5.2](screenshots/s_5_2.png)

**Завдання 5.3.** LAG і LEAD — інтервали між замовленнями клієнта

```sql
SELECT c.contact_name,
       o.order_id,
       o.order_date,
       LAG(o.order_date)  OVER w               AS prev_order,
       o.order_date - LAG(o.order_date) OVER w AS days_since_prev,
       LEAD(o.order_date) OVER w               AS next_order
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
WINDOW w AS (PARTITION BY o.customer_id ORDER BY o.order_date)
ORDER BY c.contact_name, o.order_date;
```

**Пояснення:** LAG бере значення з попереднього рядка вікна, LEAD — з наступного. Для першого замовлення клієнта попереднього немає (NULL). Видно, як часто клієнти повертаються: інтервал між замовленнями — від 79 до 172 днів.

![Результат 5.3](screenshots/s_5_3.png)

**Завдання 5.4.** Наростаючий підсумок виручки по місяцях

```sql
WITH monthly AS (
    SELECT DATE_TRUNC('month', o.order_date)::date AS month,
           SUM(oi.quantity * oi.unit_price * (1 - oi.discount)) AS revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    GROUP BY 1
)
SELECT month,
       ROUND(revenue, 2)                                   AS revenue,
       ROUND(SUM(revenue) OVER (ORDER BY month), 2)        AS running_total,
       ROUND(revenue - LAG(revenue) OVER (ORDER BY month), 2) AS change_vs_prev,
       ROUND(AVG(revenue) OVER (ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS avg_3_months
FROM monthly
ORDER BY month;
```

**Пояснення:** SUM() OVER (ORDER BY month) накопичує виручку від початку року, LAG показує зміну до попереднього місяця, а AVG з рамкою ROWS BETWEEN 2 PRECEDING AND CURRENT ROW — ковзне середнє за 3 місяці.

![Результат 5.4](screenshots/s_5_4.png)

**Завдання 5.5.** PARTITION BY — замовлення менеджера порівняно з його середнім

```sql
WITH order_totals AS (
    SELECT o.order_id, o.employee_id, o.order_date,
           SUM(oi.quantity * oi.unit_price * (1 - oi.discount)) AS total
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    GROUP BY o.order_id, o.employee_id, o.order_date
)
SELECT e.last_name AS manager,
       t.order_id,
       ROUND(t.total, 2)                                          AS order_total,
       ROUND(AVG(t.total) OVER (PARTITION BY t.employee_id), 2)   AS manager_avg,
       ROUND(t.total - AVG(t.total) OVER (PARTITION BY t.employee_id), 2) AS diff,
       NTILE(3) OVER (PARTITION BY t.employee_id ORDER BY t.total DESC) AS tier
FROM order_totals t
JOIN employees e ON e.employee_id = t.employee_id
ORDER BY manager, order_total DESC;
```

**Пояснення:** На відміну від GROUP BY, віконна функція не згортає рядки: кожне замовлення лишається в результаті поряд із середнім чеком свого менеджера. NTILE(3) ділить замовлення кожного менеджера на три групи — великі, середні, малі.

![Результат 5.5](screenshots/s_5_5.png)


## Рівень 3

#### 6. Матеріалізовані представлення, рекурсивні запити, збережені функції

**Завдання 6.1.** Матеріалізоване представлення — продажі за місяцями та категоріями

```sql
DROP MATERIALIZED VIEW IF EXISTS mv_category_sales;

CREATE MATERIALIZED VIEW mv_category_sales AS
SELECT DATE_TRUNC('month', o.order_date)::date AS month,
       c.category_name,
       COUNT(DISTINCT o.order_id)          AS orders,
       SUM(oi.quantity)                    AS units,
       ROUND(SUM(oi.quantity * oi.unit_price * (1 - oi.discount)), 2) AS revenue
FROM orders o
JOIN order_items oi ON oi.order_id   = o.order_id
JOIN products    p  ON p.product_id  = oi.product_id
JOIN categories  c  ON c.category_id = p.category_id
WHERE o.order_status = 'delivered'
GROUP BY 1, 2;

CREATE UNIQUE INDEX idx_mv_category_sales ON mv_category_sales (month, category_name);

SELECT * FROM mv_category_sales ORDER BY month, revenue DESC;
```

**Пояснення:** Результат важкого запиту з 4 таблиць збережено на диску як матеріалізоване представлення, тому наступні звернення читають готові рядки без з'єднань і групування. Унікальний індекс прискорює пошук і дозволяє оновлювати представлення без блокування читання.

![Результат 6.1](screenshots/s_6_1.png)

**Завдання 6.2.** Оновлення матеріалізованого представлення

```sql
-- Дані в mv не оновлюються самі: після нових продажів треба виконати REFRESH.
-- CONCURRENTLY не блокує читання (потрібен унікальний індекс)
REFRESH MATERIALIZED VIEW CONCURRENTLY mv_category_sales;

SELECT category_name,
       SUM(revenue) AS revenue,
       SUM(units)   AS units
FROM mv_category_sales
GROUP BY category_name
ORDER BY revenue DESC;
```

**Пояснення:** Після REFRESH представлення перераховане; запит до нього рахує річний підсумок за категоріями, звертаючись лише до однієї невеликої таблиці.

![Результат 6.2](screenshots/s_6_2.png)

**Переваги матеріалізованих представлень:** важкі аналітичні запити (з'єднання, групування) виконуються один раз, а звіти та дашборди читають готовий результат; на представлення можна створювати індекси. Недолік — дані актуальні лише на момент останнього REFRESH, тому вони підходять для звітів, а не для операційних даних (залишки, статуси замовлень).

**Завдання 6.3.** Рекурсивний CTE — ієрархія співробітників

```sql
WITH RECURSIVE tree AS (
    -- базовий випадок: керівник верхнього рівня
    SELECT employee_id, last_name, first_name, title, reports_to,
           1 AS level,
           last_name::text AS path
    FROM employees
    WHERE reports_to IS NULL
    UNION ALL
    -- рекурсивний крок: підлеглі вже знайдених співробітників
    SELECT e.employee_id, e.last_name, e.first_name, e.title, e.reports_to,
           t.level + 1,
           t.path || ' → ' || e.last_name
    FROM employees e
    JOIN tree t ON e.reports_to = t.employee_id
)
SELECT REPEAT('— ', level - 1) || last_name || ' ' || first_name AS employee,
       title,
       level,
       path
FROM tree
ORDER BY path;
```

**Пояснення:** Рекурсія стартує з генерального директора і на кожному кроці додає підлеглих уже знайдених працівників, доки їх не стане. Поле path показує ланцюжок підпорядкування, а тире перед прізвищем — рівень у структурі (3 рівні).

![Результат 6.3](screenshots/s_6_3.png)

**Завдання 6.4.** Рекурсивний CTE — календар місяців без «дірок»

```sql
-- Бізнес-логіка: у звіті мають бути всі місяці року, навіть без продажів
WITH RECURSIVE months AS (
    SELECT DATE '2024-01-01' AS month
    UNION ALL
    SELECT (month + INTERVAL '1 month')::date FROM months WHERE month < DATE '2024-12-01'
)
SELECT m.month,
       COUNT(o.order_id)          AS orders,
       COALESCE(SUM(o.freight), 0) AS freight
FROM months m
LEFT JOIN orders o ON DATE_TRUNC('month', o.order_date) = m.month
GROUP BY m.month
ORDER BY m.month;
```

**Пояснення:** Рекурсивний CTE генерує 12 місяців 2024 року, а LEFT JOIN приєднує до них замовлення. Місяці з вересня по грудень без замовлень показано з нулями — звичайне групування за order_date їх би просто пропустило.

![Результат 6.4](screenshots/s_6_4.png)

**Завдання 6.5.** Збережена функція для параметризованої аналітики

```sql
CREATE OR REPLACE FUNCTION sales_report(p_from date, p_to date, p_category int DEFAULT NULL)
RETURNS TABLE (product text, category text, units bigint, revenue numeric)
LANGUAGE sql STABLE AS $$
    SELECT p.product_name::text, c.category_name::text,
           SUM(oi.quantity),
           ROUND(SUM(oi.quantity * oi.unit_price * (1 - oi.discount)), 2)
    FROM orders o
    JOIN order_items oi ON oi.order_id   = o.order_id
    JOIN products    p  ON p.product_id  = oi.product_id
    JOIN categories  c  ON c.category_id = p.category_id
    WHERE o.order_date BETWEEN p_from AND p_to
      AND (p_category IS NULL OR p.category_id = p_category)
    GROUP BY p.product_name, c.category_name
    ORDER BY 4 DESC
$$;

-- звіт за другий квартал по всіх категоріях
SELECT * FROM sales_report('2024-04-01', '2024-06-30');
```

**Пояснення:** Функція приймає період і (необов'язково) категорію та повертає таблицю продажів. Той самий звіт можна отримати для будь-якого періоду, не переписуючи запит; параметр за замовчуванням NULL означає «усі категорії».

![Результат 6.5](screenshots/s_6_5.png)

**Завдання 6.6.** Виклик функції з параметром категорії

```sql
-- лише смартфони (category_id = 1) за все перше півріччя
SELECT * FROM sales_report('2024-01-01', '2024-06-30', 1);
```

**Пояснення:** Той самий звіт для однієї категорії — параметр p_category звужує вибірку.

![Результат 6.6](screenshots/s_6_6.png)

**Завдання 6.7.** Динамічний SQL — топ-N за будь-яким полем

```sql
CREATE OR REPLACE FUNCTION top_n(p_table text, p_label text, p_value text, p_n int DEFAULT 5)
RETURNS TABLE (label text, value numeric)
LANGUAGE plpgsql STABLE AS $$
BEGIN
    -- format(%I) екранує імена таблиці й стовпців, тому SQL-ін'єкція неможлива
    RETURN QUERY EXECUTE format(
        'SELECT %I::text, %I::numeric FROM %I ORDER BY 2 DESC NULLS LAST LIMIT %s',
        p_label, p_value, p_table, p_n);
END;
$$;

SELECT 'товари за залишком' AS report, * FROM top_n('products', 'product_name', 'units_in_stock', 3)
UNION ALL
SELECT 'працівники за зарплатою', * FROM top_n('employees', 'last_name', 'salary', 3)
UNION ALL
SELECT 'замовлення за доставкою', * FROM top_n('orders', 'ship_city', 'freight', 3);
```

**Пояснення:** Функція будує текст запиту під час виконання (EXECUTE) з назви таблиці та стовпців, переданих параметрами. Одна функція дала три різні звіти. format('%I') бере імена в лапки, тому підставити шкідливий SQL через параметр не вийде.

![Результат 6.7](screenshots/s_6_7.png)


## Аналіз продуктивності

Найбільше часу серед запитів роботи займає деталізація замовлень (завдання 1.4) — з'єднання 5 таблиць із сортуванням.

**Завдання 7.1.** План виконання найважчого запиту

```sql
EXPLAIN ANALYZE
SELECT o.order_id, o.order_date, cu.contact_name, p.product_name,
       oi.quantity * oi.unit_price * (1 - oi.discount) AS line_total
FROM orders o
JOIN customers   cu ON cu.customer_id = o.customer_id
JOIN employees   e  ON e.employee_id  = o.employee_id
JOIN order_items oi ON oi.order_id    = o.order_id
JOIN products    p  ON p.product_id   = oi.product_id
WHERE o.order_status = 'delivered' AND o.order_date >= '2024-06-01'
ORDER BY o.order_date;
```

**Пояснення:** Оптимізатор з'єднує замовлення, клієнтів і співробітників через Hash Join із послідовним скануванням (Seq Scan): у кожній таблиці менше 50 рядків, тож прочитати її цілком дешевше, ніж звертатися до індексу. Лише товари для кожної позиції шукаються за первинним ключем (Index Scan using products_pkey у Nested Loop). Фільтр за статусом і датою відкидає 24 з 31 замовлення вже під час сканування. Execution Time — частки мілісекунди.

![Результат 7.1](screenshots/s_7_1.png)

**Завдання 7.2.** Індекси під фільтри та сортування

```sql
-- 1) фільтр за статусом + діапазон дат + сортування за датою
CREATE INDEX IF NOT EXISTS idx_orders_status_date ON orders (order_status, order_date);
-- 2) ранжування товарів у категорії за ціною (віконні функції, топ-N)
CREATE INDEX IF NOT EXISTS idx_products_category_price ON products (category_id, unit_price DESC);
-- 3) з'єднання замовлень з клієнтами
CREATE INDEX IF NOT EXISTS idx_orders_customer_date ON orders (customer_id, order_date);

SELECT indexname, indexdef
FROM pg_indexes
WHERE tablename IN ('orders', 'products') AND indexname LIKE 'idx_%'
ORDER BY tablename, indexname;
```

**Пояснення:** Створено три складені індекси; запит до pg_indexes показує всі індекси таблиць orders і products.

![Результат 7.2](screenshots/s_7_2.png)

**Завдання 7.3.** Перевірка використання індексу

```sql
-- На малій таблиці оптимізатор все одно обере Seq Scan, тому для перевірки
-- тимчасово забороняємо послідовне сканування в межах цього запиту
SET enable_seqscan = off;
EXPLAIN ANALYZE
SELECT order_id, order_date
FROM orders
WHERE order_status = 'delivered' AND order_date >= '2024-06-01'
ORDER BY order_date;
```

**Пояснення:** У плані з'явився Index Scan using idx_orders_status_date: індекс одразу знаходить потрібний статус і діапазон дат, і рядки вже впорядковані за order_date — окремий вузол Sort не потрібен. На великій таблиці (сотні тисяч замовлень) оптимізатор обере цей індекс сам.

![Результат 7.3](screenshots/s_7_3.png)

**Запропоновані оптимізації:**
1. Складений індекс `(order_status, order_date)` для звітів за статусом і періодом — він замінює і фільтрацію, і сортування.
2. Фільтрувати замовлення за датою *до* з'єднання з order_items (умова в WHERE або в підзапиті), щоб з'єднувати менше рядків.
3. Важкі агрегати для дашбордів зберігати в матеріалізованому представленні (завдання 6.1) і оновлювати за розкладом.
4. Не вибирати зайві стовпці (`SELECT *`) у запитах з багатьма з'єднаннями — менше даних читається і передається.

**Обґрунтування індексів:**
- `idx_orders_status_date` — найчастіший фільтр у звітах («доставлені за період») і сортування за датою.
- `idx_products_category_price` — запити «топ-N товарів у категорії» (5.2, порівняльний аналіз нижче) читають товари категорії одразу у порядку спадання ціни.
- `idx_orders_customer_date` — історія замовлень клієнта (LAG/LEAD у 5.3) та з'єднання orders ↔ customers.


## Порівняльний аналіз

**Завдання:** знайти 3 найдорожчі товари в кожній категорії двома способами й порівняти час виконання.

**Завдання 8.1.** Підхід 1 — віконна функція

```sql
RESET enable_seqscan;  -- повертаємо стандартні налаштування планувальника

EXPLAIN ANALYZE
SELECT category_id, product_name, unit_price
FROM (SELECT category_id, product_name, unit_price,
             ROW_NUMBER() OVER (PARTITION BY category_id ORDER BY unit_price DESC) AS rn
      FROM products) t
WHERE rn <= 3
ORDER BY category_id, unit_price DESC;
```

**Пояснення:** Таблиця products читається один раз, рядки сортуються за категорією і ціною, а WindowAgg нумерує їх у кожній категорії.

![Результат 8.1](screenshots/s_8_1.png)

**Завдання 8.2.** Підхід 2 — корельований підзапит

```sql
EXPLAIN ANALYZE
SELECT p.category_id, p.product_name, p.unit_price
FROM products p
WHERE (SELECT COUNT(*)
         FROM products p2
        WHERE p2.category_id = p.category_id
          AND p2.unit_price > p.unit_price) < 3
ORDER BY p.category_id, p.unit_price DESC;
```

**Пояснення:** Для кожного з 25 товарів окремо виконується підзапит (SubPlan, loops=25), який рахує дорожчі товари тієї ж категорії. Кількість роботи зростає квадратично від кількості товарів у категорії.

![Результат 8.2](screenshots/s_8_2.png)

**Завдання 8.3.** Результат (обидва підходи повертають однакові рядки)

```sql
SELECT c.category_name, t.product_name, t.unit_price, t.rn AS place
FROM (SELECT category_id, product_name, unit_price,
             ROW_NUMBER() OVER (PARTITION BY category_id ORDER BY unit_price DESC) AS rn
      FROM products) t
JOIN categories c ON c.category_id = t.category_id
WHERE t.rn <= 3
ORDER BY c.category_name, t.rn;
```

**Пояснення:** По три лідери ціни в кожній категорії (у категоріях з меншою кількістю товарів — усі товари).

![Результат 8.3](screenshots/s_8_3.png)


**Час виконання** (Execution Time з EXPLAIN ANALYZE, середнє з кількох запусків):
- віконна функція: ≈ 0,13 мс;
- корельований підзапит: ≈ 0,14 мс.

**Висновок:** на 25 товарах обидва варіанти виконуються за частки мілісекунди, і різниця майже непомітна. Але план показує головне: корельований підзапит виконується окремо для кожного рядка (SubPlan, loops=25), тоді як віконна функція читає таблицю один раз. Віконна функція читає таблицю один раз і масштабується як сортування (n·log n), тоді як підзапит — як n² у межах категорії. Тому для задач «топ-N у групі» краще використовувати ROW_NUMBER() / RANK() з PARTITION BY, а індекс `(category_id, unit_price DESC)` додатково прискорює такий запит на великих таблицях.

## Висновки

1. Опрацьовано всі види з'єднань: INNER, LEFT, RIGHT, FULL OUTER, самоз'єднання та з'єднання з додатковими умовами в ON. На прикладах показано, коли LEFT JOIN дає інший результат, ніж INNER, і чому умову для приєднуваної таблиці треба писати в ON, а не у WHERE.
2. Агрегатні функції з GROUP BY і HAVING дозволили отримати статистику категорій, регіонів, постачальників і менеджерів; WHERE фільтрує рядки до групування, HAVING — групи після нього.
3. Підзапити застосовано у WHERE (IN, EXISTS, NOT EXISTS) і в SELECT; корельований підзапит порівнює товар із середнім по його категорії.
4. Віконні функції (ROW_NUMBER, RANK, DENSE_RANK, LAG, LEAD, SUM/AVG OVER, NTILE) дали аналітику без згортання рядків: ранжування, інтервали між замовленнями, наростаючі підсумки й ковзне середнє.
5. На рівні 3 створено матеріалізоване представлення з індексом і оновленням CONCURRENTLY, два рекурсивні CTE (ієрархія працівників і календар місяців), параметризовану SQL-функцію та функцію з динамічним SQL.
6. Аналіз планів показав, що на малих таблицях PostgreSQL обирає послідовне сканування; створені складені індекси використовуються, коли таблиці зростають (перевірено з enable_seqscan = off). Для «топ-N у групі» віконна функція ефективніша за корельований підзапит.

**Самооцінка:** 5

**Обгрунтування:** виконано всі завдання рівнів 1–3, аналіз продуктивності та порівняльний аналіз; запити мають коментарі, результати пояснені та підтверджені скріншотами.

## Відповіді на контрольні запитання

1. **INNER JOIN** повертає лише рядки, що мають пару в обох таблицях; **LEFT JOIN** — усі рядки лівої таблиці, а відсутні дані правої заповнює NULL. У базі ТехноМарт INNER JOIN доречний для деталізації замовлень (позиція завжди має товар), LEFT JOIN — для звітів «усі категорії / усі регіони», де потрібно бачити й порожні (завдання 1.3, 2.1).
2. WHERE виконується до групування, коли агрегатів ще не обчислено, тому `WHERE SUM(...) > X` — помилка. HAVING фільтрує вже згруповані рядки: наприклад, лише регіони з виручкою понад 150 000 грн (2.2) або постачальники з більш ніж двома товарами (2.3).
3. Звичайний підзапит виконується один раз і не залежить від зовнішнього запиту. Корельований посилається на стовпці зовнішнього рядка і виконується для кожного з них: `WHERE p.unit_price > (SELECT AVG(p2.unit_price) FROM products p2 WHERE p2.category_id = p.category_id)` (3.1).
4. Коли потрібно поєднати деталі й агрегат в одному рядку: кожне замовлення разом із середнім чеком клієнта чи менеджера (5.5), порівняння з попереднім замовленням (LAG, 5.3), наростаючий підсумок (5.4), ранжування (5.2). GROUP BY для цього довелося б поєднувати з підзапитами.
5. Матеріалізоване представлення зберігає результат запиту на диску. Для аналітики продажів воно прибирає повторні з'єднання 4–5 таблиць і групування, дозволяє створити індекси на результаті; оновлюється командою REFRESH (CONCURRENTLY — без блокування читання).
6. Індекси на зовнішніх ключах і полях фільтрів (order_items.order_id, orders(order_status, order_date), orders.customer_id); фільтрація до з'єднання; вибір лише потрібних стовпців; COUNT(DISTINCT) лише там, де без нього не обійтися; попередня агрегація позицій у CTE перед з'єднанням з довідниками; матеріалізовані представлення для частих звітів; перевірка планів через EXPLAIN ANALYZE.
7. Обидві функції дають однаковий ранг однаковим значенням, але RANK після групи однакових пропускає номери, а DENSE_RANK — ні. У каталозі iPhone 15 і TCL C845 коштують по 29 999 грн: у діапазоні 12–30 тис. грн вони обидва отримують ранг 1, а наступний товар — 3 у RANK і 2 у DENSE_RANK (5.1).
