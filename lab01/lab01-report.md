# Лабораторна робота 1. Робота з СУБД PostgreSQL та основи SQL

## Загальна інформація

**Здобувач освіти:** Козачук Максим
**Група:** ІПЗ-31
**Обраний рівень складності:** 3

**Мета:** навчитися працювати з хмарною СУБД PostgreSQL у Supabase, писати запити SELECT з фільтрацією (WHERE, LIKE, IN, BETWEEN, IS NULL), логічними операторами, сортуванням і обмеженням кількості рядків, а також аналізувати дані навчальної бази інтернет-магазину «ТехноМарт».

**Середовище:** Supabase (PostgreSQL), SQL Editor. Базу створено імпортом файлу `technomart.sql`.

## Виконання завдань

### 0. Список таблиць і представлень бази

```sql
SELECT table_name, table_type
FROM information_schema.tables
WHERE table_schema = 'public'
ORDER BY table_type, table_name;
```

**Результат:** У схемі public створено 8 таблиць (categories, customers, employees, order_items, orders, products, regions, suppliers) і 4 представлення зі зведеною статистикою. Далі використовуються лише таблиці.

![Результат 0](screenshots/s_0.png)


## Рівень 1

Основні запити SELECT, прості умови WHERE, сортування ORDER BY та обмеження LIMIT.

### 1.1. Усі записи з таблиці customers

```sql
SELECT * FROM customers;
```

**Результат:** Отримано 15 клієнтів: і фізичні особи (поле company_name порожнє — NULL), і компанії з Києва, Харкова, Львова, Одеси та Дніпра.

![Результат 1.1](screenshots/s_1_1.png)

### 1.2. Назви товарів і їхні ціни

```sql
SELECT product_name, unit_price
FROM products;
```

**Результат:** Виведено лише два стовпці для 25 товарів — проєкція зменшує обсяг даних, які передаються клієнту.

![Результат 1.2](screenshots/s_1_2.png)

### 1.3. Контактні дані співробітників

```sql
SELECT first_name, last_name, phone, email
FROM employees;
```

**Результат:** Отримано контакти 8 співробітників магазину; адреси, зарплати та інші службові дані не показуються.

![Результат 1.3](screenshots/s_1_3.png)

### 1.4. Клієнти з міста Київ

```sql
SELECT customer_id, contact_name, company_name, city
FROM customers
WHERE city = 'Київ';
```

**Результат:** Знайдено 4 клієнти з Києва; троє з них — компанії.

![Результат 1.4](screenshots/s_1_4.png)

### 1.5. Товари дорожчі за 25 000 грн

```sql
SELECT product_name, unit_price
FROM products
WHERE unit_price > 25000;
```

**Результат:** Знайдено 13 товарів: флагманські смартфони, ноутбуки, телевізори, холодильник і планшет. Межа 25 000 не входить у результат, бо використано строге порівняння >.

![Результат 1.5](screenshots/s_1_5.png)

### 1.6. Замовлення зі статусом 'delivered'

```sql
SELECT order_id, customer_id, order_date, shipped_date, order_status
FROM orders
WHERE order_status = 'delivered';
```

**Результат:** Доставлено 26 замовлень з 31 — усі замовлення з січня по липень 2024 року.

![Результат 1.6](screenshots/s_1_6.png)

### 1.7. Співробітники відділу продажів

```sql
-- ILIKE не залежить від регістру: знайде і «Продаж», і «продажу»
SELECT last_name, first_name, title, city
FROM employees
WHERE title ILIKE '%продаж%';
```

**Результат:** Знайдено 3 менеджери з продажу в Києві, Львові та Харкові.

![Результат 1.7](screenshots/s_1_7.png)

### 1.8. Товари за зростанням ціни

```sql
SELECT product_name, unit_price
FROM products
ORDER BY unit_price ASC;
```

**Результат:** Список починається з кабелю USB-C за 699 грн і закінчується телевізором LG OLED за 62 999 грн.

![Результат 1.8](screenshots/s_1_8.png)

### 1.9. Клієнти в алфавітному порядку за контактною особою

```sql
SELECT contact_name, company_name, city
FROM customers
ORDER BY contact_name;
```

**Результат:** Клієнтів упорядковано за прізвищем (ПІБ записано з прізвища). Іванова стоїть першою: базове сортування порівнює коди символів, а код української «І» менший за «А». Для порядку української абетки можна додати COLLATE "uk-UA-x-icu".

![Результат 1.9](screenshots/s_1_9.png)

### 1.10. Замовлення від найновіших до найстаріших

```sql
SELECT order_id, order_date, order_status
FROM orders
ORDER BY order_date DESC;
```

**Результат:** Першими йдуть серпневі замовлення 2024 року, які ще в обробці або очікують відправлення.

![Результат 1.10](screenshots/s_1_10.png)

### 1.11. 10 найдорожчих товарів

```sql
SELECT product_name, unit_price
FROM products
ORDER BY unit_price DESC
LIMIT 10;
```

**Результат:** LIMIT разом з ORDER BY DESC дає топ-10: телевізори, ноутбуки, холодильник, планшет і смартфони.

![Результат 1.11](screenshots/s_1_11.png)

### 1.12. 5 останніх замовлень

```sql
SELECT order_id, customer_id, order_date, order_status
FROM orders
ORDER BY order_date DESC
LIMIT 5;
```

**Результат:** Виведено 5 найсвіжіших замовлень (серпень 2024): два очікують, два в обробці, одне відправлене.

![Результат 1.12](screenshots/s_1_12.png)

### 1.13. Перші 8 клієнтів за алфавітом

```sql
SELECT contact_name, city
FROM customers
ORDER BY contact_name
LIMIT 8;
```

**Результат:** Показано перших 8 клієнтів за алфавітом; без ORDER BY LIMIT повернув би довільні 8 рядків.

![Результат 1.13](screenshots/s_1_13.png)


## Рівень 2

Пошук за зразком, логічні оператори, IN / BETWEEN / IS NULL, комбінування умов, сортування за кількома полями та пагінація. Для самостійних запитів наведено бізнес-сценарій.

### 2.1. Клієнти, чиє ім'я починається на «Іван»

```sql
-- ПІБ записано як «Прізвище Ім'я По батькові», тому ім'я — друге слово.
-- Перевіряємо і початок рядка (прізвища Іванов, Іваненко), і друге слово.
SELECT contact_name, city
FROM customers
WHERE contact_name LIKE 'Іван%'
   OR contact_name LIKE '% Іван %';
```

**Результат:** Знайдено 2 записи: Іванова Марія (прізвище починається на «Іван») і Петров Іван (ім'я Іван). Пробіли в шаблоні '% Іван %' не дають знайти «Іванович» у по батькові.

![Результат 2.1](screenshots/s_2_1.png)

### 2.2. Товари, у назві яких є «phone» або «телефон»

```sql
SELECT product_name, unit_price
FROM products
WHERE product_name ILIKE '%phone%'
   OR product_name ILIKE '%телефон%';
```

**Результат:** Знайдено 1 товар — iPhone 15. Інші смартфони в назві не мають цих слів, тому для пошуку категорії краще використовувати category_id.

![Результат 2.2](screenshots/s_2_2.png)

### 2.3. Самостійно (LIKE — початок): постачальники-товариства з обмеженою відповідальністю

```sql
-- Бізнес-логіка: бухгалтерії потрібен список постачальників-ТОВ для звірки договорів
SELECT company_name, city, phone
FROM suppliers
WHERE company_name LIKE 'ТОВ%';
```

**Результат:** Знайдено 5 постачальників, назва яких починається з «ТОВ»; ПП і ПАТ не потрапили у вибірку.

![Результат 2.3](screenshots/s_2_3.png)

### 2.4. Самостійно (LIKE — кінець): клієнти з поштою Gmail

```sql
-- Бізнес-логіка: розсилка акцій через Gmail-промоції
SELECT contact_name, email
FROM customers
WHERE email LIKE '%@gmail.com';
```

**Результат:** У 5 клієнтів пошта на gmail.com; шаблон '%@gmail.com' перевіряє саме закінчення рядка.

![Результат 2.4](screenshots/s_2_4.png)

### 2.5. Самостійно (LIKE — містить): товари з пам'яттю 256 ГБ

```sql
-- Бізнес-логіка: консультант підбирає моделі з однаковим обсягом пам'яті
SELECT product_name, unit_price
FROM products
WHERE product_name LIKE '%256GB%'
ORDER BY unit_price;
```

**Результат:** Знайдено 4 моделі з 256 ГБ: смартфони, ноутбук і планшет.

![Результат 2.5](screenshots/s_2_5.png)

### 2.6. Товари дорожчі за 15 000 і дешевші за 50 000 грн

```sql
SELECT product_name, unit_price
FROM products
WHERE unit_price > 15000
  AND unit_price < 50000
ORDER BY unit_price;
```

**Результат:** У середньому ціновому діапазоні 16 товарів. Обидві межі виключені, бо використано > і <.

![Результат 2.6](screenshots/s_2_6.png)

### 2.7. Юридичні особи з Києва або Львова

```sql
-- Дужки обов'язкові: без них AND виконався б раніше за OR
SELECT company_name, contact_name, city
FROM customers
WHERE (city = 'Київ' OR city = 'Львів')
  AND customer_type = 'company';
```

**Результат:** Знайдено 3 компанії — усі з Києва; у Львові всі клієнти — фізичні особи.

![Результат 2.7](screenshots/s_2_7.png)

### 2.8. Самостійно: товари, які час дозамовити

```sql
-- Бізнес-логіка: на складі менше 10 штук, товар не знятий з продажу
SELECT product_name, units_in_stock, unit_price
FROM products
WHERE units_in_stock < 10
  AND NOT discontinued
ORDER BY units_in_stock;
```

**Результат:** 9 товарів закінчуються: найменше лишилось PlayStation 5 (3 шт.). Список передається менеджеру з закупівель.

![Результат 2.8](screenshots/s_2_8.png)

### 2.9. Самостійно: менеджери з продажу поза Києвом

```sql
-- Бізнес-логіка: регіональні менеджери для виїзних презентацій
SELECT last_name, first_name, city, salary
FROM employees
WHERE title = 'Менеджер з продажу'
  AND NOT city = 'Київ';
```

**Результат:** Знайдено 2 регіональні менеджери — у Львові та Харкові.

![Результат 2.9](screenshots/s_2_9.png)

### 2.10. Самостійно: дорогі доставки або доставки перевізником САТ

```sql
-- Бізнес-логіка: логіст перевіряє замовлення з високою вартістю доставки
SELECT order_id, ship_via, freight, ship_city
FROM orders
WHERE freight >= 300
   OR ship_via = 'САТ'
ORDER BY freight DESC;
```

**Результат:** Відібрано 12 замовлень: доставка від 300 грн або перевізник САТ.

![Результат 2.10](screenshots/s_2_10.png)

### 2.11. Самостійно: постачальники-керівники не з Києва

```sql
-- Бізнес-логіка: з ким із постачальників домовлятися про знижки напряму
SELECT company_name, contact_name, contact_title, city
FROM suppliers
WHERE (contact_title ILIKE '%директор%' OR contact_title = 'Власник')
  AND city <> 'Київ';
```

**Результат:** Знайдено 4 постачальники, у яких контактна особа — директор або власник, і які розташовані не в Києві.

![Результат 2.11](screenshots/s_2_11.png)

### 2.12. Клієнти з Києва, Харкова, Одеси, Дніпра

```sql
SELECT contact_name, city
FROM customers
WHERE city IN ('Київ', 'Харків', 'Одеса', 'Дніпро')
ORDER BY city;
```

**Результат:** IN замінює чотири умови з OR; знайдено 12 клієнтів (не потрапили лише львів'яни).

![Результат 2.12](screenshots/s_2_12.png)

### 2.13. Товари від 10 000 до 30 000 грн

```sql
SELECT product_name, unit_price
FROM products
WHERE unit_price BETWEEN 10000 AND 30000
ORDER BY unit_price;
```

**Результат:** BETWEEN включає обидві межі (це те саме, що >= 10000 AND <= 30000); знайдено 13 товарів від 12 999 до 29 999 грн.

![Результат 2.13](screenshots/s_2_13.png)

### 2.14. Самостійно (IN): товари для геймерів і аксесуари

```sql
-- Бізнес-логіка: вітрина «Подарунки до свят» — консолі (6), планшети (7), аксесуари (8)
SELECT product_name, category_id, unit_price
FROM products
WHERE category_id IN (6, 7, 8)
ORDER BY category_id, unit_price;
```

**Результат:** На святкову вітрину відібрано 8 товарів трьох категорій.

![Результат 2.14](screenshots/s_2_14.png)

### 2.15. Самостійно (IN): незавершені замовлення

```sql
-- Бізнес-логіка: замовлення, які ще потребують дій від магазину
SELECT order_id, order_date, order_status
FROM orders
WHERE order_status IN ('pending', 'processing', 'shipped')
ORDER BY order_date;
```

**Результат:** В роботі 5 замовлень.

![Результат 2.15](screenshots/s_2_15.png)

### 2.16. Самостійно (BETWEEN): замовлення весни 2024 року

```sql
-- Бізнес-логіка: звіт про продажі за весняний сезон
SELECT order_id, order_date, ship_city, freight
FROM orders
WHERE order_date BETWEEN '2024-03-01' AND '2024-05-31'
ORDER BY order_date;
```

**Результат:** За березень–травень 2024 оформлено 12 замовлень.

![Результат 2.16](screenshots/s_2_16.png)

### 2.17. Самостійно (BETWEEN): співробітники, прийняті у 2021–2022 роках

```sql
-- Бізнес-логіка: кому цього року належить перша атестація
SELECT last_name, first_name, title, hire_date
FROM employees
WHERE hire_date BETWEEN '2021-01-01' AND '2022-12-31'
ORDER BY hire_date;
```

**Результат:** За два роки прийнято 4 співробітники.

![Результат 2.17](screenshots/s_2_17.png)

### 2.18. Самостійно (IS NULL): ще не відправлені замовлення

```sql
-- Бізнес-логіка: склад має зібрати ці замовлення — дати відправлення ще немає
SELECT order_id, order_date, required_date, order_status
FROM orders
WHERE shipped_date IS NULL;
```

**Результат:** 4 замовлення без дати відправлення; умова «= NULL» тут не спрацювала б, бо порівняння з NULL дає UNKNOWN.

![Результат 2.18](screenshots/s_2_18.png)

### 2.19. Самостійно (IS NULL): співробітник без керівника

```sql
-- Бізнес-логіка: у генерального директора немає керівника (reports_to порожнє)
SELECT last_name, first_name, title
FROM employees
WHERE reports_to IS NULL;
```

**Результат:** Лише 1 співробітник без керівника — генеральний директор Петренко.

![Результат 2.19](screenshots/s_2_19.png)

### 2.20. Самостійно (IS NOT NULL): клієнти з посадою контактної особи

```sql
-- Бізнес-логіка: менеджеру потрібні клієнти, де відомо, з якою посадою спілкуватися
SELECT company_name, contact_name, contact_title
FROM customers
WHERE contact_title IS NOT NULL
ORDER BY company_name;
```

**Результат:** Посада відома для 6 клієнтів — усі вони юридичні особи.

![Результат 2.20](screenshots/s_2_20.png)

### 2.21. Самостійно (LIKE + AND): ноутбуки з 512 ГБ дешевші за 50 000

```sql
SELECT product_name, unit_price
FROM products
WHERE category_id = 2
  AND product_name LIKE '%512GB%'
  AND unit_price < 50000;
```

**Результат:** Під умови підходить 1 ноутбук — HP Pavilion 15; Dell XPS з тим самим SSD дорожчий за 50 000.

![Результат 2.21](screenshots/s_2_21.png)

### 2.22. Самостійно (BETWEEN + IN): літні доставки Новою Поштою або Делівері

```sql
SELECT order_id, order_date, ship_via, ship_city
FROM orders
WHERE order_date BETWEEN '2024-06-01' AND '2024-08-31'
  AND ship_via IN ('Нова Пошта', 'Делівері')
ORDER BY order_date;
```

**Результат:** Влітку цими перевізниками відправлено 7 замовлень.

![Результат 2.22](screenshots/s_2_22.png)

### 2.23. Самостійно (NOT LIKE + IS NOT NULL): товари без брендів Apple і Samsung

```sql
-- Бізнес-логіка: асортимент поза Apple/Samsung для порівняння цін
SELECT product_name, unit_price
FROM products
WHERE product_name NOT LIKE '%Samsung%'
  AND product_name NOT ILIKE '%apple%'
  AND product_name NOT LIKE 'i%'
  AND product_name NOT LIKE 'MacBook%'
  AND description IS NOT NULL
ORDER BY unit_price DESC;
```

**Результат:** Залишилось 17 товарів інших брендів (iPhone, iPad і MacBook виключені шаблонами).

![Результат 2.23](screenshots/s_2_23.png)

### 2.24. Самостійно (ILIKE + OR + BETWEEN): телевізори або консолі до 35 000

```sql
SELECT product_name, category_id, unit_price
FROM products
WHERE (product_name ILIKE '%tv%' OR product_name ILIKE '%led%' OR category_id = 6)
  AND unit_price BETWEEN 10000 AND 35000
ORDER BY unit_price;
```

**Результат:** Шаблон '%led%' знаходить і OLED, і QLED, і Mini LED. Під бюджет до 35 000 грн підходять 5 товарів.

![Результат 2.24](screenshots/s_2_24.png)

### 2.25. Самостійно (IN + LIKE + NOT): юрособи з корпоративною поштою

```sql
-- Бізнес-логіка: компанії, що користуються власним доменом (не gmail/ukr.net)
SELECT company_name, email, city
FROM customers
WHERE customer_type = 'company'
  AND city IN ('Київ', 'Харків', 'Дніпро')
  AND email NOT LIKE '%@gmail.com'
  AND email NOT LIKE '%@ukr.net';
```

**Результат:** Знайдено 6 компаній з корпоративною поштою.

![Результат 2.25](screenshots/s_2_25.png)

### 2.26. Самостійно: товари за категорією, всередині — від дорожчого

```sql
SELECT category_id, product_name, unit_price
FROM products
ORDER BY category_id ASC, unit_price DESC;
```

**Результат:** Спершу сортування за категорією, а в межах категорії — за спаданням ціни.

![Результат 2.26](screenshots/s_2_26.png)

### 2.27. Самостійно: клієнти за містом, типом і ПІБ

```sql
SELECT city, customer_type, contact_name
FROM customers
ORDER BY city, customer_type DESC, contact_name;
```

**Результат:** Усередині міста спочатку йдуть фізичні особи (individual), потім компанії; далі — за алфавітом.

![Результат 2.27](screenshots/s_2_27.png)

### 2.28. Самостійно: замовлення за статусом і датою

```sql
SELECT order_status, order_date, order_id, freight
FROM orders
ORDER BY order_status, order_date DESC, freight DESC;
```

**Результат:** Замовлення згруповано за статусом, а всередині статусу — від нових до старих.

![Результат 2.28](screenshots/s_2_28.png)

### 2.29. Самостійно: пагінація каталогу — сторінка 2 по 6 товарів

```sql
-- OFFSET = (номер_сторінки - 1) * розмір_сторінки = (2 - 1) * 6 = 6
SELECT product_id, product_name, unit_price
FROM products
ORDER BY product_id
LIMIT 6 OFFSET 6;
```

**Результат:** Виведено товари з 7-го по 12-й. ORDER BY обов'язковий, інакше порядок сторінок не гарантований.

![Результат 2.29](screenshots/s_2_29.png)

### 2.30. Самостійно: пагінація замовлень — сторінка 3 по 10

```sql
-- OFFSET = (3 - 1) * 10 = 20
SELECT order_id, order_date, order_status
FROM orders
ORDER BY order_date, order_id
LIMIT 10 OFFSET 20;
```

**Результат:** Третя сторінка містить 10 замовлень (з 21-го по 30-те); на четвертій лишиться одне, бо всього замовлень 31.

![Результат 2.30](screenshots/s_2_30.png)


## Рівень 3

Складні комбінації умов, аналітичні звіти, дослідження цінових сегментів, географії та часових закономірностей, нестандартні запити.

### 3.1. Samsung або Apple без слова «чохол»

```sql
SELECT product_name, unit_price
FROM products
WHERE (product_name ILIKE '%samsung%' OR product_name ILIKE '%apple%')
  AND product_name NOT ILIKE '%чохол%';
```

**Результат:** Знайдено 5 товарів. Продукція Apple в назві слово «Apple» має лише в навушниках — тому в наступному запиті бренд визначено точніше.

![Результат 3.1](screenshots/s_3_1.png)

### 3.2. Самостійно: уся техніка Apple за назвами моделей

```sql
-- iPhone, iPad, MacBook не містять слова Apple, тому шукаємо за моделями
SELECT product_name, unit_price
FROM products
WHERE (product_name ILIKE '%apple%'
       OR product_name LIKE 'iPhone%'
       OR product_name LIKE 'iPad%'
       OR product_name LIKE 'MacBook%')
  AND product_name NOT ILIKE '%чохол%'
ORDER BY unit_price DESC;
```

**Результат:** Тепер знайдено всі 4 товари Apple.

![Результат 3.2](screenshots/s_3_2.png)

### 3.3. Самостійно: 4K-телевізори з діагоналлю 65"

```sql
SELECT product_name, unit_price
FROM products
WHERE product_name LIKE '%65"%'
  AND (product_name LIKE '%4K%' OR product_name LIKE '%OLED%');
```

**Результат:** Знайдено 2 великі телевізори; лапки в шаблоні означають дюйми.

![Результат 3.3](screenshots/s_3_3.png)

### 3.4. Самостійно: побутова техніка Samsung або LG, крім мікрохвильовок

```sql
SELECT product_name, unit_price
FROM products
WHERE category_id = 4
  AND (product_name LIKE '%Samsung%' OR product_name LIKE '%LG%')
  AND product_name NOT ILIKE 'мікрохвильова%';
```

**Результат:** Відібрано 2 моделі великої побутової техніки двох брендів.

![Результат 3.4](screenshots/s_3_4.png)

### 3.5. Самостійно: клієнти ІТ-профілю за ключовими словами в назві компанії

```sql
-- Пошук клієнтів ІТ-сфери за ключовими словами назви
SELECT company_name, contact_name, city
FROM customers
WHERE company_name IS NOT NULL
  AND (company_name ILIKE '%технол%' OR company_name ILIKE '%сервіс%' OR company_name ILIKE '%сістем%');
```

**Результат:** Знайдено 3 клієнти ІТ-профілю.

![Результат 3.5](screenshots/s_3_5.png)

### 3.6. Вкладені умови: дорогі смартфони/ноутбуки АБО будь-які дешеві товари

```sql
SELECT product_name, category_id, unit_price
FROM products
WHERE (unit_price > 20000 AND category_id IN (1, 2))
   OR unit_price < 5000
ORDER BY unit_price DESC;
```

**Результат:** Відібрано 12 товарів: дорогі смартфони і ноутбуки (категорії 1, 2) плюс три недорогі товари будь-якої категорії.

![Результат 3.6](screenshots/s_3_6.png)

### 3.7. Самостійно: «гарячі» замовлення

```sql
-- Замовлення, яке не доставлене І (терміновий строк АБО велика доставка)
SELECT order_id, order_status, required_date, freight
FROM orders
WHERE order_status <> 'delivered'
  AND (required_date <= '2024-08-20' OR freight > 300);
```

**Результат:** Потребують уваги 5 замовлень.

![Результат 3.7](screenshots/s_3_7.png)

### 3.8. Самостійно: кадровий резерв

```sql
-- Молоді співробітники (з 1988 р.н.) АБО ті, хто має досвід понад 3 роки й зарплату нижчу за 30 000
SELECT last_name, first_name, birth_date, hire_date, salary
FROM employees
WHERE birth_date >= '1988-01-01'
   OR (hire_date < '2021-06-01' AND salary < 30000);
```

**Результат:** У кадровий резерв потрапили 6 працівників.

![Результат 3.8](screenshots/s_3_8.png)

### 3.9. Самостійно: товари для бюджетної акції

```sql
-- (дешеві аксесуари) АБО (консолі з великим залишком) — але не з нульовим запасом
SELECT product_name, category_id, unit_price, units_in_stock
FROM products
WHERE ((category_id = 8 AND unit_price < 10000)
       OR (category_id = 6 AND units_in_stock >= 5))
  AND units_in_stock > 0;
```

**Результат:** До акції підходять 5 товарів.

![Результат 3.9](screenshots/s_3_9.png)

### 3.10. Самостійно: звіт по товарах з 6 умовами

```sql
-- Товари для головної сторінки: в наявності, не зняті, середній/преміум сегмент,
-- не аксесуари, без моделей 2023 року в назві, від основних постачальників
SELECT product_name, category_id, supplier_id, unit_price, units_in_stock
FROM products
WHERE units_in_stock >= 8
  AND discontinued = false
  AND unit_price BETWEEN 12000 AND 50000
  AND category_id NOT IN (8)
  AND product_name NOT LIKE '%2023%'
  AND supplier_id IN (1, 2, 3, 4)
ORDER BY unit_price DESC;
```

**Результат:** На головну сторінку відібрано 13 товарів.

![Результат 3.10](screenshots/s_3_10.png)

### 3.11. Самостійно: аналіз клієнтської бази з кількома критеріями

```sql
-- Клієнти для програми лояльності: зареєстровані до квітня 2023,
-- з великих міст, юрособи з посадою контакту або фізособи з телефоном Kyivstar/Vodafone
SELECT contact_name, customer_type, city, phone, registration_date
FROM customers
WHERE registration_date < '2023-04-01'
  AND city IN ('Київ', 'Харків', 'Дніпро', 'Львів')
  AND ((customer_type = 'company' AND contact_title IS NOT NULL)
       OR (customer_type = 'individual' AND (phone LIKE '+38050%' OR phone LIKE '+38066%' OR phone LIKE '+38067%')))
ORDER BY registration_date;
```

**Результат:** До програми лояльності запрошено 9 клієнтів.

![Результат 3.11](screenshots/s_3_11.png)

### 3.12. Самостійно (сегменти): ціновий сегмент кожного товару

```sql
SELECT product_name, unit_price,
       CASE
           WHEN unit_price < 5000  THEN 'Бюджетний'
           WHEN unit_price < 20000 THEN 'Середній'
           WHEN unit_price < 40000 THEN 'Вище середнього'
           ELSE 'Преміум'
       END AS segment
FROM products
ORDER BY unit_price;
```

**Результат:** Кожному з 25 товарів призначено сегмент за допомогою CASE.

![Результат 3.12](screenshots/s_3_12.png)

### 3.13. Самостійно (сегменти): скільки товарів у кожному сегменті

```sql
SELECT CASE
           WHEN unit_price < 5000  THEN '1. Бюджетний'
           WHEN unit_price < 20000 THEN '2. Середній'
           WHEN unit_price < 40000 THEN '3. Вище середнього'
           ELSE '4. Преміум'
       END AS segment,
       COUNT(*) AS products,
       MIN(unit_price) AS min_price,
       MAX(unit_price) AS max_price
FROM products
GROUP BY segment
ORDER BY segment;
```

**Результат:** Найбільше товарів — у сегменті «вище середнього» (20–40 тис. грн).

![Результат 3.13](screenshots/s_3_13.png)

### 3.14. Самостійно (сегменти): вартість складських залишків преміум-сегменту

```sql
SELECT product_name, unit_price, units_in_stock,
       unit_price * units_in_stock AS stock_value
FROM products
WHERE unit_price >= 40000
ORDER BY stock_value DESC;
```

**Результат:** Обчислюване поле показує, скільки грошей «заморожено» на складі в дорогих товарах.

![Результат 3.14](screenshots/s_3_14.png)

### 3.15. Самостійно (географія): клієнти з назвами областей

```sql
-- region_id → назва області через підзапит у SELECT
SELECT contact_name, city,
       (SELECT region_name FROM regions r WHERE r.region_id = c.region_id) AS region
FROM customers c
ORDER BY region, city;
```

**Результат:** Для кожного клієнта показано область.

![Результат 3.15](screenshots/s_3_15.png)

### 3.16. Самостійно (географія): кількість клієнтів у містах

```sql
SELECT city, COUNT(*) AS customers,
       COUNT(company_name) AS companies
FROM customers
GROUP BY city
ORDER BY customers DESC;
```

**Результат:** Клієнти рівномірно розподілені по 5 містах; COUNT(company_name) не рахує NULL, тому показує саме компанії.

![Результат 3.16](screenshots/s_3_16.png)

### 3.17. Самостійно (географія): міста доставки, де є власний постачальник

```sql
SELECT DISTINCT o.ship_city
FROM orders o
WHERE o.ship_city IN (SELECT city FROM suppliers);
```

**Результат:** У 5 містах доставки є власний постачальник — туди можна возити без міжміської логістики.

![Результат 3.17](screenshots/s_3_17.png)

### 3.18. Самостійно (географія): області без жодного клієнта

```sql
SELECT region_name
FROM regions
WHERE region_id NOT IN (SELECT region_id FROM customers WHERE region_id IS NOT NULL)
ORDER BY region_name;
```

**Результат:** 20 областей ще не мають клієнтів — потенційні ринки.

![Результат 3.18](screenshots/s_3_18.png)

### 3.19. Самостійно (час): замовлення за днями тижня

```sql
SELECT EXTRACT(ISODOW FROM order_date) AS day_no,
       (ARRAY['Понеділок', 'Вівторок', 'Середа', 'Четвер', 'П''ятниця', 'Субота', 'Неділя'])
           [EXTRACT(ISODOW FROM order_date)] AS weekday,
       COUNT(*) AS orders
FROM orders
GROUP BY day_no, weekday
ORDER BY day_no;
```

**Результат:** Найбільше замовлень оформлюють у понеділок — після вихідних клієнти повертаються до покупок, тож саме на понеділок варто планувати більше менеджерів.

![Результат 3.19](screenshots/s_3_19.png)

### 3.20. Самостійно (час): швидкість доставки

```sql
SELECT order_id, order_date, shipped_date,
       shipped_date - order_date AS days_to_ship,
       required_date - shipped_date AS days_reserve
FROM orders
WHERE shipped_date IS NOT NULL
ORDER BY days_to_ship DESC, order_id
LIMIT 10;
```

**Результат:** Різниця дат у PostgreSQL дає кількість днів; усі замовлення відправлено до потрібної дати (запас ≥ 1 день).

![Результат 3.20](screenshots/s_3_20.png)

### 3.21. Самостійно (час): замовлення по місяцях

```sql
SELECT DATE_TRUNC('month', order_date)::date AS month,
       COUNT(*) AS orders,
       SUM(freight) AS freight_total
FROM orders
GROUP BY month
ORDER BY month;
```

**Результат:** Кількість замовлень і витрати на доставку щомісяця.

![Результат 3.21](screenshots/s_3_21.png)

### 3.22. Креативно: «товар дня» — випадковий товар у наявності

```sql
SELECT product_name, unit_price
FROM products
WHERE units_in_stock > 10
ORDER BY RANDOM()
LIMIT 1;
```

**Результат:** ORDER BY RANDOM() щоразу повертає інший товар — так можна вибирати «товар дня» для банера.

![Результат 3.22](screenshots/s_3_22.png)

### 3.23. Креативно: ціна зі знижкою 7 % і округленням до …99

```sql
SELECT product_name, unit_price,
       FLOOR(unit_price * 0.93 / 100) * 100 + 99 AS promo_price
FROM products
WHERE category_id = 1
ORDER BY unit_price DESC;
```

**Результат:** Маркетингова ціна: знижка 7 % і «психологічне» закінчення на 99 грн.

![Результат 3.23](screenshots/s_3_23.png)

### 3.24. Креативно: перевірка формату телефонів і email

```sql
SELECT contact_name, phone, email,
       phone ~ '^\+380[0-9]{9}$' AS phone_ok,
       email ~* '^[a-z0-9._-]+@[a-z0-9.-]+\.[a-z]{2,}$' AS email_ok
FROM customers;
```

**Результат:** Регулярні вирази (~ і ~*) перевіряють, що всі телефони у форматі +380XXXXXXXXX, а пошта коректна.

![Результат 3.24](screenshots/s_3_24.png)

### 3.25. Креативно: вік і стаж співробітників

```sql
SELECT last_name, first_name,
       DATE_PART('year', AGE(DATE '2024-09-01', birth_date)) AS age,
       DATE_PART('year', AGE(DATE '2024-09-01', hire_date)) AS years_in_company
FROM employees
ORDER BY years_in_company DESC, age;
```

**Результат:** AGE() обчислює вік і стаж на 1 вересня 2024 року.

![Результат 3.25](screenshots/s_3_25.png)

### 3.26. Креативно: замовлення з вартістю доставки, кратною 50 грн

```sql
SELECT order_id, freight, ship_via
FROM orders
WHERE freight % 50 = 0
ORDER BY freight;
```

**Результат:** Оператор % (остача від ділення) знаходить 6 доставок з «круглою» вартістю, кратною 50 грн.

![Результат 3.26](screenshots/s_3_26.png)


## Висновки

1. Під час роботи імпортовано навчальну базу «ТехноМарт» у Supabase і досліджено її структуру: 8 пов'язаних таблиць (товари, категорії, постачальники, клієнти, регіони, співробітники, замовлення та їх позиції).
2. Опрацьовано повний цикл запиту SELECT: вибір і обчислення стовпців, фільтрацію WHERE, сортування за кількома полями, LIMIT і OFFSET для пагінації.
3. Найбільше уваги потребували: порівняння з NULL (лише IS NULL / IS NOT NULL), пріоритет AND над OR (дужки у складних умовах), включення меж у BETWEEN і різниця між LIKE та ILIKE.
4. Самостійні запити побудовано під реальні задачі магазину: дозамовлення товарів, що закінчуються, підбір товарів для акцій і головної сторінки, контроль доставок, програма лояльності, пошук нових регіонів.
5. Аналіз показав, що найбільше товарів у сегменті 20–40 тис. грн, клієнти зосереджені в п'яти обласних центрах, а найбільше замовлень оформлюють у понеділок.

**Самооцінка:** 5

**Обгрунтування:** виконано всі завдання рівнів 1–3, включно з усіма самостійними запитами; кожен самостійний запит має бізнес-обґрунтування і коментарі в коді, результати перевірено на даних бази та підтверджено скріншотами.

## Відповіді на контрольні запитання

1. **SQL** — декларативна мова запитів до реляційних баз: описується, *що* потрібно отримати (`SELECT ... WHERE city = 'Київ'`), а *як* знайти дані, вирішує оптимізатор СУБД. В імперативній мові програміст сам пише цикл перебору записів і перевірку умови.
2. Порядок виконання: FROM → WHERE → GROUP BY → HAVING → SELECT → DISTINCT → ORDER BY → LIMIT/OFFSET. Через це псевдонім із SELECT не можна використати у WHERE, але можна в ORDER BY.
3. `=` перевіряє точний збіг і може використати індекс; `LIKE` — відповідність шаблону. `=` — для відомого значення (місто, статус), `LIKE` — для частини рядка (назва містить «256GB»).
4. `%` — будь-яка кількість символів (навіть нуль), `_` — рівно один символ. Їх можна поєднувати: `'_P%'` — друга літера «P».
5. Будь-яке порівняння з NULL дає UNKNOWN, а WHERE пропускає лише TRUE, тому `= NULL` не знаходить нічого. Треба писати `IS NULL` / `IS NOT NULL`, а для заміни значення — `COALESCE`.
6. `AND` істинне, коли істинні обидві умови; `OR` — коли хоча б одна. AND має вищий пріоритет, тому `A OR B AND C` означає `A OR (B AND C)`; потрібне групування задають дужками.
7. `BETWEEN a AND b` завжди включає обидві межі (`>= a AND <= b`). Щоб виключити межі, пишуть `> a AND < b`.
8. LIMIT обмежує кількість рядків, OFFSET пропускає задану кількість. Для пагінації: `OFFSET = (сторінка − 1) × розмір_сторінки`.
9. Без ORDER BY порядок рядків не визначений, тому LIMIT поверне довільні рядки, а сторінки при пагінації можуть повторюватися або пропускати записи.
10. `LIKE` чутливий до регістру, `ILIKE` (розширення PostgreSQL) — ні. ILIKE зручний для пошуку за введеним користувачем текстом, LIKE — коли регістр важливий (коди, артикули).
11. При сортуванні за зростанням NULL йдуть останніми, за спаданням — першими. Змінити це можна через `NULLS FIRST` / `NULLS LAST`.
12. Приклад: «знайти дорогі смартфони або ноутбуки, а також будь-які дешеві товари» — `(price > 20000 AND category_id IN (1, 2)) OR price < 5000`. Без дужок у варіанті `price > 20000 AND category_id = 1 OR category_id = 2 AND ...` умови згрупуються інакше, і у вибірку потраплять зайві або не потраплять потрібні товари.
