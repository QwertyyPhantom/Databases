# Звіт з лабораторної роботи 6. Робота з СУБД MongoDB та реалізація операцій

**Виконав:** Козачук Максим
**Група:** ІПЗ-31
**Варіант:** Інформаційна система автосервісу (СТО «АвтоДрайв»)
**Рівень:** 3

## Мета роботи

Освоїти принципи роботи з документо-орієнтованою базою даних MongoDB. Навчитися виконувати операції створення, читання, оновлення та видалення документів, опанувати запити, агрегацію та індексування. Порівняти документний підхід з реляційним на прикладі власної предметної області.

## Середовище

| Компонент | Версія / налаштування |
|---|---|
| MongoDB | 8.0 у Docker, набір реплік `sto-rs` з трьох вузлів (`mongo1`–`mongo3`) |
| Оболонка | mongosh |
| Утиліти | `mongodump`, `mongorestore`, `mongoexport` з офіційного образу |

Окремо нічого встановлювати не потрібно: усе запускається через `docker compose`, однаково на Windows, macOS і Linux. MongoDB Compass підключається до `mongodb://localhost:27020/?directConnection=true`.

Як працює набір реплік:
- одноразовий контейнер `rs-init` ініціалізує набір реплік відразу після старту вузлів (`replica/init.js`);
- вузол `mongo1` має пріоритет 2, тому за нормальної роботи він основний.

Замість бази `library` з методички використано власну предметну область — СТО, як і в лабораторних 4–5. Тоді документну модель можна порівняти з реляційною на однакових даних (крок 18).

| Колекція | Вміст |
|---|---|
| `clients` | клієнти: вкладені `contacts` і `address` (з координатами GeoJSON), масив авто `cars`, об'єкт `loyalty`, масив `tags` |
| `services` | каталог робіт: категорія, нормативний час, ціна нормо-години, опис, теги, потрібні запчастини |
| `orders` | наряди: знімок даних авто, посилання на клієнта, масиви робіт `works` і запчастин `parts`, вкладена оплата `payment` |

Додаткові колекції рівня 3:
- `stations` — філії й партнери з координатами;
- `reminders` — нагадування з TTL;
- `orders_history` — версії нарядів.

```yaml
# ЛР6 — MongoDB для СТО «АвтоДрайв»
#   mongo1, mongo2, mongo3 — набір реплік sto-rs (рівень 3, реплікація); mongo1 стає основним вузлом
#   rs-init                — одноразовий контейнер: ініціалізує набір реплік і завершується
# Запуск:   docker compose up -d
# Оболонка: docker compose exec mongo1 mongosh autodrive
# Кроки:    docker compose exec mongo1 mongosh autodrive --quiet -f /mongo/01_create.js   (і далі за номерами)

x-node: &node
  image: mongo:8.0
  command: ["mongod", "--replSet", "sto-rs", "--bind_ip_all"]
  environment:
    TZ: Europe/Kyiv
  restart: unless-stopped
  healthcheck:
    test: ["CMD", "mongosh", "--quiet", "--eval", "db.adminCommand('ping').ok"]
    interval: 5s
    retries: 20

services:
  mongo1:
    <<: *node
    container_name: lab6_mongo1
    hostname: mongo1
    ports:
      - "27020:27017"              # для MongoDB Compass: mongodb://localhost:27020/?directConnection=true
    volumes:
      - mongo1:/data/db
      - ./mongo:/mongo:ro,z        # скрипти лабораторної
      - ./backups:/backups:z       # резервні копії mongodump

  mongo2:
    <<: *node
    container_name: lab6_mongo2
    hostname: mongo2
    volumes:
      - mongo2:/data/db
      - ./mongo:/mongo:ro,z

  mongo3:
    <<: *node
    container_name: lab6_mongo3
    hostname: mongo3
    volumes:
      - mongo3:/data/db
      - ./mongo:/mongo:ro,z

  rs-init:
    image: mongo:8.0
    container_name: lab6_rs_init
    depends_on:
      mongo1: { condition: service_healthy }
      mongo2: { condition: service_healthy }
      mongo3: { condition: service_healthy }
    volumes:
      - ./replica:/replica:ro,z
    command: ["mongosh", "--host", "mongo1", "--quiet", "--file", "/replica/init.js"]
    restart: "no"

volumes:
  mongo1:
  mongo2:
  mongo3:
```

```javascript
// Ініціалізація набору реплік sto-rs. mongo1 має найвищий пріоритет, тому за нормальної роботи є основним (PRIMARY).
try {
  rs.status();
  print('Набір реплік уже ініціалізовано');
} catch (e) {
  rs.initiate({
    _id: 'sto-rs',
    members: [
      { _id: 0, host: 'mongo1:27017', priority: 2 },
      { _id: 1, host: 'mongo2:27017', priority: 1 },
      { _id: 2, host: 'mongo3:27017', priority: 1 }
    ]
  });
  while (!db.hello().isWritablePrimary) sleep(500);
  print('Набір реплік sto-rs створено, основний вузол: ' + db.hello().primary);
}
```

```bash
docker compose up -d
docker compose exec mongo1 mongosh autodrive --quiet -f /mongo/01_create.js    # і далі за номерами
```

Для охайного виводу в терміналі всі скрипти підключають `lib/out.js` з двома допоміжними функціями:
- `table()` друкує документи таблицею;
- `planSummary()` стискає результат `explain()` до одного рядка: етапи плану, переглянуті документи й ключі, час.

```javascript
// Допоміжні функції для охайного виводу результатів у терміналі
function title(text) { print('\n=== ' + text + ' ==='); }

// Таблиця з масиву документів: cols — список полів (підтримується крапкова нотація)
function table(rows, cols) {
  rows = Array.isArray(rows) ? rows : rows.toArray();
  if (!rows.length) { print('(нічого не знайдено)'); return; }
  cols = cols || Object.keys(rows[0]);
  // крок по шляху; якщо по дорозі трапився масив — беремо поле з кожного елемента
  const get = (d, path) => path.split('.').reduce((v, k) => v == null ? v : Array.isArray(v) ? v.map(x => x == null ? x : x[k]) : v[k], d);
  const fmt = v => v == null ? '' : v instanceof Date ? v.toISOString().slice(0, 16).replace('T', ' ')
    : Array.isArray(v) ? v.map(x => typeof x === 'object' ? JSON.stringify(x) : x).join(', ')
    : typeof v === 'object' ? JSON.stringify(v) : String(v);
  const data = rows.map(r => cols.map(c => fmt(get(r, c))));
  const w = cols.map((c, i) => Math.min(48, Math.max(c.length, ...data.map(r => r[i].length))));
  const line = cells => ' ' + cells.map((s, i) => (s.length > w[i] ? s.slice(0, w[i] - 1) + '…' : s).padEnd(w[i])).join(' | ');
  print(line(cols)); print('-' + w.map(n => '-'.repeat(n)).join('-+-') + '-');
  data.forEach(r => print(line(r)));
  print('(' + rows.length + ' док.)');
}

// Короткий підсумок плану виконання (explain executionStats)
function planSummary(exp) {
  const s = exp.executionStats;
  const stages = [];
  (function walk(p) { if (!p) return; stages.push(p.stage + (p.indexName ? '(' + p.indexName + ')' : ''));
    walk(p.inputStage); (p.inputStages || []).forEach(walk); })(s.executionStages);
  return { stages: stages.join(' ← '), returned: s.nReturned, docsExamined: s.totalDocsExamined,
           keysExamined: s.totalKeysExamined, ms: s.executionTimeMillis };
}
```

![Запущені вузли](screenshots/00_compose.png)

## Рівень 1

### Кроки 1–4. База, колекції та документи

Скрипт `01_create.js`:
- створює базу `autodrive` і три колекції;
- додає одного клієнта через `insertOne`, решту дев'ять — через `insertMany`.

Структура документів навмисно різна, бо MongoDB не вимагає однакової схеми:
- в організацій є `edrpou`, номер договору і контактна особа;
- у деяких клієнтів немає email;
- у Бондаренка два авто, у «Волиньлогістик» — три.

Каталог робіт містить 12 документів.

```javascript
// Крок 3–4. База autodrive, колекції та початкові документи (клієнти з авто і каталог робіт)
load('/mongo/lib/out.js');
db.dropDatabase();

db.createCollection('clients');
db.createCollection('services');
db.createCollection('orders');
title('Колекції бази ' + db.getName());
print(db.getCollectionNames().sort().join(', '));

// insertOne — один документ з вкладеними об’єктами (contacts, address) і масивом авто
db.clients.insertOne({
  _id: 'CL-001', full_name: 'Олександр Ковальчук', type: 'person',
  contacts: { phone: '+380671234501', email: 'o.kovalchuk@gmail.com' },
  address: { city: 'Луцьк', street: 'вул. Соборності, 14', location: { type: 'Point', coordinates: [25.3605, 50.7590] } },
  cars: [{ vin: 'WVWZZZ1KZ8W123456', plate: 'AC1234BK', make: 'Volkswagen', model: 'Golf', year: 2008, mileage_km: 214000 }],
  loyalty: { discount_pct: 5, since: ISODate('2023-04-12') }, tags: ['постійний'], registered_at: ISODate('2023-04-12')
});

// insertMany — решта клієнтів; у різних документів різний набір полів (гнучка схема)
db.clients.insertMany([
  { _id: 'CL-002', full_name: 'Марина Шевчук', type: 'person',
    contacts: { phone: '+380502345602', email: 'maryna.shevchuk@ukr.net' },
    address: { city: 'Луцьк', street: 'просп. Волі, 33', location: { type: 'Point', coordinates: [25.3291, 50.7466] } },
    cars: [{ vin: 'VF1BZ0B0H45678901', plate: 'AC5678CE', make: 'Renault', model: 'Megane', year: 2014, mileage_km: 167000 }],
    loyalty: { discount_pct: 0 }, tags: [], registered_at: ISODate('2024-01-20') },
  { _id: 'CL-003', full_name: 'Віктор Бондаренко', type: 'person',
    contacts: { phone: '+380933456703', email: 'v.bondarenko@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Ковельська, 52', location: { type: 'Point', coordinates: [25.3070, 50.7550] } },
    cars: [{ vin: 'JTDBR32E720045678', plate: 'AC0011AA', make: 'Toyota', model: 'Corolla', year: 2012, mileage_km: 78000 },
           { vin: 'JTMBF4DV305123456', plate: 'AC0012AA', make: 'Toyota', model: 'RAV4', year: 2019, mileage_km: 96000 }],
    loyalty: { discount_pct: 10, since: ISODate('2022-09-01') }, tags: ['постійний', 'дві машини'], registered_at: ISODate('2022-09-01') },
  { _id: 'CL-004', full_name: 'Ірина Ткачук', type: 'person',
    contacts: { phone: '+380664567804' },
    address: { city: 'Луцьк', street: 'вул. Рівненська, 101', location: { type: 'Point', coordinates: [25.3800, 50.7390] } },
    cars: [{ vin: 'U5YHN516AHL234567', plate: 'AC7777HH', make: 'Kia', model: 'Ceed', year: 2017, mileage_km: 121000 }],
    loyalty: { discount_pct: 0 }, tags: ['новий'], registered_at: ISODate('2026-07-02') },
  { _id: 'CL-005', full_name: 'Сергій Мельник', type: 'person',
    contacts: { phone: '+380975678905', email: 's.melnyk@i.ua' },
    address: { city: 'Ківерці', street: 'вул. Грушевського, 8', location: { type: 'Point', coordinates: [25.4930, 50.8340] } },
    cars: [{ vin: 'WBA8E5G50HK345678', plate: 'AC2468MO', make: 'BMW', model: '320d', year: 2017, mileage_km: 189000 }],
    loyalty: { discount_pct: 0 }, tags: [], registered_at: ISODate('2025-03-15') },
  { _id: 'CL-006', full_name: 'Тетяна Кравчук', type: 'person',
    contacts: { phone: '+380636789006', email: 'tetiana.k@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Винниченка, 27', location: { type: 'Point', coordinates: [25.3420, 50.7480] } },
    cars: [{ vin: 'TMBJJ7NE8J0456789', plate: 'AC1357KC', make: 'Skoda', model: 'Octavia', year: 2018, mileage_km: 143000 }],
    loyalty: { discount_pct: 5 }, tags: ['постійний'], registered_at: ISODate('2023-11-08') },
  { _id: 'CL-007', full_name: 'ТОВ «Волиньлогістик»', type: 'company', edrpou: '41234567',
    contacts: { phone: '+380332778899', email: 'fleet@volynlogistic.com.ua', manager: 'Андрій Ющук' },
    address: { city: 'Луцьк', street: 'вул. Дубнівська, 26', location: { type: 'Point', coordinates: [25.3720, 50.7290] } },
    cars: [{ vin: 'WF0XXXTTGXKA56789', plate: 'AC9001EB', make: 'Ford', model: 'Transit', year: 2019, mileage_km: 287000 },
           { vin: 'WF0XXXTTGXKA56790', plate: 'AC9002EB', make: 'Ford', model: 'Transit', year: 2019, mileage_km: 301000 },
           { vin: 'WDB9066331S567891', plate: 'AC9003EB', make: 'Mercedes-Benz', model: 'Sprinter', year: 2016, mileage_km: 412000 }],
    loyalty: { discount_pct: 15, contract: 'Д-17/2024' }, tags: ['автопарк', 'безготівка'], registered_at: ISODate('2024-02-01') },
  { _id: 'CL-008', full_name: 'Андрій Поліщук', type: 'person',
    contacts: { phone: '+380507890107', email: 'andrii.pol@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Львівська, 64', location: { type: 'Point', coordinates: [25.3080, 50.7370] } },
    cars: [{ vin: 'SJNFAAJ11U2678912', plate: 'AC4321IA', make: 'Nissan', model: 'X-Trail', year: 2013, mileage_km: 236000 }],
    loyalty: { discount_pct: 0 }, tags: [], registered_at: ISODate('2025-10-14') },
  { _id: 'CL-009', full_name: 'Наталія Гуменюк', type: 'person',
    contacts: { phone: '+380688901208' },
    address: { city: 'Рожище', street: 'вул. Незалежності, 3', location: { type: 'Point', coordinates: [25.2690, 50.9150] } },
    cars: [{ vin: 'VF3LCYHZPHS789123', plate: 'AC8642BT', make: 'Peugeot', model: '308', year: 2016, mileage_km: 158000 }],
    loyalty: { discount_pct: 0 }, tags: ['новий'], registered_at: ISODate('2026-11-25') },
  { _id: 'CL-010', full_name: 'ФОП Литвинчук Д. В.', type: 'company', edrpou: '3012345678',
    contacts: { phone: '+380681112211', email: 'lytvynchuk.taxi@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Карпенка-Карого, 9', location: { type: 'Point', coordinates: [25.3350, 50.7620] } },
    cars: [{ vin: 'VF1RFA00X61891234', plate: 'AC7070TX', make: 'Renault', model: 'Logan', year: 2015, mileage_km: 398000 }],
    loyalty: { discount_pct: 10 }, tags: ['таксі', 'автопарк'], registered_at: ISODate('2024-06-30') }
]);

db.services.insertMany([
  { code: 'DIAG-PC', name: "Комп'ютерна діагностика", category: 'діагностика', norm_hours: 1.0, hour_price: 600,
    description: 'Зчитування помилок блоків керування, перевірка датчиків двигуна', tags: ['двигун', 'електроніка'] },
  { code: 'OIL', name: 'Заміна моторної оливи та фільтра', category: 'ТО', norm_hours: 0.8, hour_price: 500,
    description: 'Злив старої оливи, заміна оливного фільтра, заливання нової оливи', tags: ['двигун', 'регламент'], parts_needed: ['OIL-5W30-4', 'OF-1001'] },
  { code: 'BRK-PAD', name: 'Заміна гальмівних колодок (вісь)', category: 'гальма', norm_hours: 1.2, hour_price: 550,
    description: 'Заміна передніх або задніх гальмівних колодок, перевірка гальмівних дисків', tags: ['гальма', 'безпека'], parts_needed: ['BP-F-220'] },
  { code: 'BRK-DISC', name: 'Заміна гальмівних дисків (вісь)', category: 'гальма', norm_hours: 1.8, hour_price: 550,
    description: 'Заміна зношених гальмівних дисків разом з колодками', tags: ['гальма', 'безпека'], parts_needed: ['BD-F-310'] },
  { code: 'TIMING', name: 'Заміна ременя ГРМ', category: 'двигун', norm_hours: 3.5, hour_price: 650,
    description: 'Заміна ременя газорозподільного механізму, роликів і помпи', tags: ['двигун', 'регламент'], parts_needed: ['TB-KIT-77'] },
  { code: 'ALIGN', name: 'Розвал-сходження', category: 'ходова', norm_hours: 1.0, hour_price: 600,
    description: 'Регулювання кутів встановлення коліс на стенді', tags: ['ходова', 'шини'] },
  { code: 'SHOCK', name: 'Заміна амортизаторів (вісь)', category: 'ходова', norm_hours: 2.5, hour_price: 600,
    description: 'Заміна амортизаторів і опорних підшипників, усуває стук у підвісці', tags: ['ходова'], parts_needed: ['SA-F-11'] },
  { code: 'SUSP-DIAG', name: 'Діагностика ходової', category: 'діагностика', norm_hours: 0.7, hour_price: 500,
    description: 'Перевірка сайлентблоків, кульових опор, рульових тяг, пошук стуку', tags: ['ходова'] },
  { code: 'BATT', name: 'Заміна акумулятора', category: 'електрика', norm_hours: 0.3, hour_price: 500,
    description: 'Перевірка зарядки, заміна акумуляторної батареї', tags: ['електроніка'], parts_needed: ['BAT-74AH'] },
  { code: 'ALT', name: 'Ремонт генератора', category: 'електрика', norm_hours: 2.0, hour_price: 700,
    description: 'Заміна щіток, регулятора напруги, підшипників генератора', tags: ['електроніка'] },
  { code: 'PAINT', name: 'Фарбування елемента кузова', category: 'кузов', norm_hours: 4.0, hour_price: 700,
    description: 'Підготовка поверхні, фарбування і полірування одного елемента', tags: ['кузов'] },
  { code: 'AC', name: 'Заправка кондиціонера', category: 'клімат', norm_hours: 1.0, hour_price: 600,
    description: 'Перевірка герметичності, заправка фреоном, дезінфекція системи', tags: ['клімат'] }
]);

title('Кількість документів');
table(['clients', 'services', 'orders'].map(c => ({ 'колекція': c, 'документів': db[c].countDocuments() })));
title('Приклад клієнта з двома авто (вкладені документи і масив)');
printjson(db.clients.findOne({ _id: 'CL-003' }));
```

![Створення бази](screenshots/01_create.png)

Наряди (`02_orders.js`) зберігають у собі все, що потрібно для картки ремонту: роботи з виконавцями, запчастини, суму та оплату зі знижкою клієнта.

Дані авто й ім'я клієнта скопійовано в наряд знімком на момент ремонту. Тому картку наряду можна показати одним запитом, а сам наряд не зміниться, навіть якщо клієнт згодом продасть авто.

```javascript
// Крок 4. Наряди: вкладені масиви робіт і запчастин, знімок даних авто, посилання на клієнта
load('/mongo/lib/out.js');
const svc = Object.fromEntries(db.services.find().toArray().map(s => [s.code, s]));
function work(code, mechanic, hours) {
  const s = svc[code]; hours = hours || s.norm_hours;
  return { service_code: code, name: s.name, mechanic, hours, price: Math.round(hours * s.hour_price) };
}
function order(num, clientId, plate, opened, status, complaint, works, parts, method) {
  const c = db.clients.findOne({ _id: clientId });
  const car = c.cars.find(a => a.plate === plate);
  const total = works.reduce((s, w) => s + w.price, 0) + parts.reduce((s, p) => s + p.qty * p.price, 0);
  const doc = { number: num, client_id: clientId, client_name: c.full_name,
    car: { vin: car.vin, plate: car.plate, make: car.make, model: car.model },
    status, opened_at: ISODate(opened), complaint, works, parts, total };
  if (status === 'done') {
    doc.closed_at = new Date(doc.opened_at.getTime() + 26 * 3600e3);
    doc.payment = { method, amount: Math.round(total * (100 - c.loyalty.discount_pct) / 100), paid_at: doc.closed_at };
  }
  return doc;
}
const P = (sku, name, qty, price) => ({ sku, name, qty, price });

db.orders.insertMany([
  order(1, 'CL-001', 'AC1234BK', '2026-06-03T09:15:00Z', 'done', 'Планове ТО, скрип при гальмуванні',
        [work('OIL', 'Петро Данилюк'), work('BRK-PAD', 'Микола Гнатюк')],
        [P('OIL-5W30-4', 'Олива моторна 5W-30, 4 л', 1, 1650), P('OF-1001', 'Фільтр оливний', 1, 280), P('BP-F-220', 'Колодки гальмівні передні', 1, 1450)], 'card'),
  order(2, 'CL-002', 'AC5678CE', '2026-06-10T10:00:00Z', 'done', 'Вібрація керма на швидкості, стук спереду',
        [work('BRK-DISC', 'Микола Гнатюк'), work('ALIGN', 'Петро Данилюк')],
        [P('BD-F-310', 'Диск гальмівний передній', 2, 2100)], 'cash'),
  order(3, 'CL-003', 'AC0011AA', '2026-06-21T08:30:00Z', 'done', 'Горить Check Engine',
        [work('DIAG-PC', 'Андрій Сидорук')], [], 'card'),
  order(4, 'CL-004', 'AC7777HH', '2026-07-02T12:40:00Z', 'done', 'Стук у підвісці на нерівностях',
        [work('SUSP-DIAG', 'Василь Ковальчук'), work('SHOCK', 'Василь Ковальчук')],
        [P('SA-F-11', 'Амортизатор передній', 2, 2900)], 'card'),
  order(5, 'CL-005', 'AC2468MO', '2026-07-15T07:50:00Z', 'done', 'Не заводиться зранку, слабкий акумулятор',
        [work('BATT', 'Андрій Сидорук'), work('ALT', 'Тарас Олійник', 2.2)],
        [P('BAT-74AH', 'Акумулятор 74 Аг', 1, 4300)], 'transfer'),
  order(6, 'CL-007', 'AC9001EB', '2026-07-28T09:00:00Z', 'done', 'Регламентне ТО автопарку, 280 тис. км',
        [work('OIL', 'Петро Данилюк'), work('TIMING', 'Дмитро Кузьмич')],
        [P('OIL-5W30-4', 'Олива моторна 5W-30, 4 л', 2, 1650), P('TB-KIT-77', 'Комплект ГРМ з помпою', 1, 5200)], 'transfer'),
  order(7, 'CL-006', 'AC1357KC', '2026-08-09T11:20:00Z', 'done', 'Не холодить кондиціонер',
        [work('AC', 'Тарас Олійник')], [P('R134-1', 'Фреон R134a, 1 кг', 1, 900)], 'card'),
  order(8, 'CL-007', 'AC9002EB', '2026-08-19T08:10:00Z', 'done', 'Скрип гальм на вантажі',
        [work('BRK-PAD', 'Микола Гнатюк')], [P('BP-F-220', 'Колодки гальмівні передні', 1, 1450)], 'transfer'),
  order(9, 'CL-008', 'AC4321IA', '2026-10-14T13:00:00Z', 'done', 'Подряпина на передньому крилі',
        [work('PAINT', 'Юрій Бойчук')], [P('PNT-BASE', 'Фарба базова, 1 л', 1, 1800)], 'cash'),
  order(10, 'CL-009', 'AC8642BT', '2026-11-28T12:36:00Z', 'in_progress', 'Стукіт у двигуні на холодну, заміна ГРМ',
        [work('TIMING', 'Дмитро Кузьмич')], [P('TB-KIT-77', 'Комплект ГРМ з помпою', 1, 5200)]),
  order(11, 'CL-003', 'AC0012AA', '2026-12-01T13:49:00Z', 'waiting_parts', 'Заміна задніх гальмівних колодок',
        [work('BRK-PAD', 'Микола Гнатюк')], []),
  order(12, 'CL-010', 'AC7070TX', '2026-12-04T07:02:00Z', 'new', 'Таксі: планове ТО і перевірка ходової', [], [])
]);
title('Наряди (коротко)');
table(db.orders.find({}, { _id: 0, number: 1, 'car.plate': 1, client_name: 1, status: 1, total: 1, 'payment.amount': 1 }).sort({ number: 1 }),
      ['number', 'car.plate', 'client_name', 'status', 'total', 'payment.amount']);
title('Повний документ наряду № 1');
printjson(db.orders.findOne({ number: 1 }, { _id: 0 }));
```

![Наряди](screenshots/02_orders.png)

### Крок 5. CRUD-операції

**Пошук (`03_read.js`).** Використано:
- рівність;
- порівняння `$gt`, `$gte`/`$lt` для дат;
- пошук у вкладеному масиві документів `$elemMatch` (обидві умови мають виконуватись для одного й того самого авто);
- логічні `$or` і `$nin`;
- перевірку наявності поля `$exists`;
- `countDocuments` і `distinct`.

```javascript
// Крок 5. Пошук документів: рівність, порівняння, логічні оператори, вкладені поля, масиви, проєкція і сортування
load('/mongo/lib/out.js');
title('1. Рівність: клієнти-організації');
table(db.clients.find({ type: 'company' }, { full_name: 1, 'contacts.phone': 1, 'loyalty.discount_pct': 1 }),
      ['_id', 'full_name', 'contacts.phone', 'loyalty.discount_pct']);

title('2. Порівняння: наряди дорожчі за 7000 грн ($gt), від найдорожчого');
table(db.orders.find({ total: { $gt: 7000 } }, { _id: 0, number: 1, 'car.plate': 1, total: 1 }).sort({ total: -1 }),
      ['number', 'car.plate', 'total']);

title('3. Діапазон дат ($gte і $lt): наряди за липень 2026');
table(db.orders.find({ opened_at: { $gte: ISODate('2026-07-01'), $lt: ISODate('2026-08-01') } },
                     { _id: 0, number: 1, opened_at: 1, complaint: 1 }), ['number', 'opened_at', 'complaint']);

title('4. Вкладене поле і масив документів: клієнти, у яких є авто старше 2014 року з пробігом > 200 тис. км ($elemMatch)');
table(db.clients.find({ cars: { $elemMatch: { year: { $lt: 2014 }, mileage_km: { $gt: 200000 } } } },
                      { full_name: 1, 'cars.plate': 1, 'cars.year': 1 }), ['full_name', 'cars.plate', 'cars.year']);

title('5. Логічні оператори: незакриті наряди ($nin) АБО наряди, де працював Гнатюк ($or)');
table(db.orders.find({ $or: [{ status: { $nin: ['done', 'cancelled'] } }, { 'works.mechanic': 'Микола Гнатюк' }] },
                     { _id: 0, number: 1, status: 1, 'works.mechanic': 1 }), ['number', 'status', 'works.mechanic']);

title('6. Відсутнє поле ($exists): клієнти без email');
table(db.clients.find({ 'contacts.email': { $exists: false } }, { full_name: 1, 'contacts.phone': 1 }),
      ['full_name', 'contacts.phone']);

title('7. Підрахунок і унікальні значення');
print('Нарядів зі статусом done: ' + db.orders.countDocuments({ status: 'done' }));
print('Марки авто клієнтів:      ' + db.clients.distinct('cars.make').join(', '));
```

![Пошук](screenshots/03_read.png)

**Оновлення (`04_update.js`).**
- `$set`, `$push` і `$inc` змінюють наряд однією атомарною командою.
- Оператор `$[c]` з `arrayFilters` оновлює пробіг лише потрібного авто в масиві.
- `$addToSet` не додає дублікат тегу.
- `updateMany` з конвеєром оновлення (`$multiply`, `$round`) піднімає ціни категорії.
- `replaceOne` повністю замінює документ, тож поле `tags` зникло.
- `upsert` створює документ, якого ще не було.

```javascript
// Крок 5. Оновлення документів: $set, $inc, $push, $addToSet, $pull, оператор $[елемент], updateMany, replaceOne, upsert
load('/mongo/lib/out.js');
title('1. updateOne + $set: наряд № 12 узято в роботу, додано роботу ($push)');
let r = db.orders.updateOne({ number: 12 },
  { $set: { status: 'in_progress' },
    $push: { works: { service_code: 'SUSP-DIAG', name: 'Діагностика ходової', mechanic: 'Василь Ковальчук', hours: 0.7, price: 350 } },
    $inc: { total: 350 } });
printjson({ matched: r.matchedCount, modified: r.modifiedCount });
table(db.orders.find({ number: 12 }, { _id: 0, number: 1, status: 1, total: 1, 'works.name': 1 }), ['number', 'status', 'total', 'works.name']);

title('2. Оновлення елемента масиву за умовою (arrayFilters): новий пробіг авто AC0012AA');
db.clients.updateOne({ _id: 'CL-003' }, { $set: { 'cars.$[c].mileage_km': 101500 } }, { arrayFilters: [{ 'c.plate': 'AC0012AA' }] });
table(db.clients.aggregate([{ $match: { _id: 'CL-003' } }, { $unwind: '$cars' }, { $project: { _id: 0, plate: '$cars.plate', mileage: '$cars.mileage_km' } }]));

title('3. $addToSet / $pull з масивом тегів');
db.clients.updateOne({ _id: 'CL-004' }, { $pull: { tags: 'новий' } });
db.clients.updateOne({ _id: 'CL-004' }, { $addToSet: { tags: 'постійний' } });
db.clients.updateOne({ _id: 'CL-004' }, { $addToSet: { tags: 'постійний' } });   // повтор нічого не додає
table(db.clients.find({ _id: 'CL-004' }, { full_name: 1, tags: 1 }), ['full_name', 'tags']);

title('4. updateMany: подорожчання нормо-години на 10 % для категорії «ходова»');
r = db.services.updateMany({ category: 'ходова' }, [{ $set: { hour_price: { $round: [{ $multiply: ['$hour_price', 1.1] }, 0] } } }]);
print('оновлено: ' + r.modifiedCount);
table(db.services.find({ category: 'ходова' }, { _id: 0, code: 1, name: 1, hour_price: 1 }), ['code', 'name', 'hour_price']);

title('5. replaceOne: повна заміна документа послуги (поле tags зникло, бо його не передано)');
db.services.replaceOne({ code: 'AC' }, { code: 'AC', name: 'Заправка і чистка кондиціонера', category: 'клімат', norm_hours: 1.2,
                                         hour_price: 650, description: 'Заправка фреоном, антибактеріальна чистка випарника' });
printjson(db.services.findOne({ code: 'AC' }, { _id: 0 }));

title('6. upsert: послуги ще немає — вона створюється');
r = db.services.updateOne({ code: 'TIRES' }, { $set: { name: 'Сезонна заміна шин', category: 'шини', norm_hours: 0.8, hour_price: 500,
                                                     description: 'Демонтаж, монтаж і балансування чотирьох коліс' } }, { upsert: true });
printjson({ matched: r.matchedCount, upserted: r.upsertedCount });
table(db.services.find({ code: 'TIRES' }, { _id: 0, code: 1, name: 1, hour_price: 1 }), ['code', 'name', 'hour_price']);
```

![Оновлення](screenshots/04_update.png)

**Видалення (`05_delete.js`).**
- `deleteMany` видалив скасовані наряди, старші за рік (дві умови разом).
- `findOneAndDelete` видаляє документ і повертає його.
- `deleteOne` прибрав дублікат послуги.

```javascript
// Крок 5. Вставка тимчасових документів і видалення за умовами
load('/mongo/lib/out.js');
db.orders.insertMany([
  { number: 901, client_id: 'CL-002', status: 'cancelled', opened_at: ISODate('2025-02-11'), complaint: 'Клієнт не приїхав', works: [], parts: [], total: 0 },
  { number: 902, client_id: 'CL-005', status: 'cancelled', opened_at: ISODate('2025-05-03'), complaint: 'Помилковий запис', works: [], parts: [], total: 0 },
  { number: 903, client_id: 'CL-008', status: 'cancelled', opened_at: ISODate('2026-11-30'), complaint: 'Перенесено на січень', works: [], parts: [], total: 0 }
]);
title('Скасовані наряди до видалення');
table(db.orders.find({ status: 'cancelled' }, { _id: 0, number: 1, opened_at: 1, complaint: 1 }), ['number', 'opened_at', 'complaint']);

title('deleteMany: скасовані наряди, старші за 1 рік (дві умови разом)');
let r = db.orders.deleteMany({ status: 'cancelled', opened_at: { $lt: ISODate('2025-12-01') } });
print('видалено: ' + r.deletedCount);

title('findOneAndDelete: видалити й отримати видалений документ');
printjson(db.orders.findOneAndDelete({ number: 903 }, { projection: { _id: 0, number: 1, complaint: 1 } }));

title('deleteOne: послуга-дублікат');
db.services.insertOne({ code: 'OIL-COPY', name: 'Заміна оливи (дубль)', category: 'ТО', norm_hours: 0.8, hour_price: 500 });
print('видалено: ' + db.services.deleteOne({ code: 'OIL-COPY' }).deletedCount);
print('Залишилось нарядів: ' + db.orders.countDocuments() + ', послуг: ' + db.services.countDocuments());
```

![Видалення](screenshots/05_delete.png)

### Крок 6. Індекси та порівняння швидкості

На 12 документах різниці з індексами не видно, тому `06_seed_bulk.js` згенерував 20 тис. клієнтів і 80 тис. нарядів за три роки. Генератор детермінований: лінійний конгруентний метод зі сталим початковим значенням.

Під час перевірки виявилась особливість цього методу: молодші біти мають дуже короткий період. Через це перший варіант розподілив роботи між майстрами нерівномірно. Тепер береться старша частина числа.

```javascript
// Крок 6 (підготовка). 20 000 клієнтів і 80 000 нарядів за 3 роки, щоб різниця з індексами була помітною
load('/mongo/lib/out.js');
let seed = 2026;
// відтворюваний генератор (лінійний конгруентний; молодші біти мають короткий період, тому беремо старші)
const rnd = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return Math.floor(seed / 65536) % n; };
const first = ['Олександр', 'Ірина', 'Сергій', 'Наталія', 'Віталій', 'Оксана', 'Богдан', 'Юлія', 'Тарас', 'Марія'];
const last = ['Мельник', 'Шевчук', 'Бойко', 'Коваленко', 'Ткачук', 'Кравчук', 'Олійник', 'Савчук', 'Лисенко', 'Гнатюк'];
const models = [['Toyota', 'Corolla'], ['Volkswagen', 'Passat'], ['Skoda', 'Octavia'], ['Renault', 'Megane'], ['Hyundai', 'Tucson'],
                ['Kia', 'Sportage'], ['Ford', 'Focus'], ['Nissan', 'Qashqai'], ['BMW', 'X5'], ['Mazda', '6']];
const L = 'ABCEHIKMOPTX';
const mechanics = ['Петро Данилюк', 'Микола Гнатюк', 'Василь Ковальчук', 'Тарас Олійник', 'Юрій Бойчук', 'Дмитро Кузьмич',
                   'Андрій Сидорук', 'Леонід Петрук'];
const complaints = ['Планове ТО', 'Стук у підвісці', 'Скрип гальм', 'Не заводиться', 'Горить Check Engine', 'Заміна шин',
                    'Не працює кондиціонер', 'Вібрація керма'];
const services = db.services.find({}, { code: 1, name: 1, norm_hours: 1, hour_price: 1 }).toArray();
const t0 = Date.now();

const clients = [];
for (let i = 1; i <= 20000; i++) {
  const [make, model] = models[rnd(10)];
  clients.push({ _id: 'CL-B' + String(i).padStart(5, '0'), full_name: first[rnd(10)] + ' ' + last[rnd(10)], type: 'person',
    contacts: { phone: '+38050' + String(1000000 + i) }, address: { city: 'Луцьк' },
    cars: [{ vin: 'XTB' + String(i).padStart(14, '0'),
             plate: 'BC' + String(i % 10000).padStart(4, '0') + L[Math.floor(i / 10000)] + L[i % 12],
             make, model, year: 2000 + rnd(26), mileage_km: rnd(350000) }],
    loyalty: { discount_pct: [0, 0, 0, 5, 10][rnd(5)] }, tags: [], registered_at: new Date(Date.UTC(2023, 0, 1) + rnd(1000) * 864e5) });
}
for (let i = 0; i < clients.length; i += 5000) db.clients.insertMany(clients.slice(i, i + 5000));

let batch = [];
const start = Date.UTC(2023, 11, 10);
for (let n = 1; n <= 80000; n++) {
  const c = clients[rnd(clients.length)], car = c.cars[0];
  const opened = new Date(start + n * 1183e3);                       // рівномірно за 3 роки
  const picked = [services[rnd(services.length)], services[rnd(services.length)]].filter((s, i, a) => a.indexOf(s) === i);
  const works = picked.map(s => ({ service_code: s.code, name: s.name, mechanic: mechanics[rnd(8)], hours: s.norm_hours,
                                   price: Math.round(s.norm_hours * s.hour_price) }));
  const total = works.reduce((s, w) => s + w.price, 0);
  const status = n > 79800 ? 'in_progress' : n % 40 === 0 ? 'cancelled' : 'done';
  const doc = { number: 1000 + n, client_id: c._id, client_name: c.full_name,
                car: { vin: car.vin, plate: car.plate, make: car.make, model: car.model },
                status, opened_at: opened, complaint: complaints[rnd(8)], works, parts: [], total };
  if (status === 'done') {
    doc.closed_at = new Date(opened.getTime() + 864e5);
    doc.payment = { method: ['card', 'cash', 'transfer'][rnd(3)], amount: Math.round(total * (100 - c.loyalty.discount_pct) / 100), paid_at: doc.closed_at };
  }
  batch.push(doc);
  if (batch.length === 5000) { db.orders.insertMany(batch); batch = []; }
}
title('Згенеровано за ' + ((Date.now() - t0) / 1000).toFixed(1) + ' с');
table(['clients', 'services', 'orders'].map(c => ({ 'колекція': c, 'документів': db[c].countDocuments(),
  'розмір даних, МБ': (db[c].stats().size / 1048576).toFixed(1), 'індексів': db[c].getIndexes().length })));
```

![Генерація даних](screenshots/06_seed_bulk.png)

Створено три індекси різних типів. Кожен запит виконано з `explain('executionStats')` до і після створення індексу.

```javascript
// Крок 6. Три індекси різних типів і порівняння запитів без індексу та з ним (explain('executionStats'))
load('/mongo/lib/out.js');
const queries = [
  { name: '1. Наряди авто за номером', coll: 'orders', filter: { 'car.plate': 'BC1800AA' },
    index: { 'car.plate': 1 }, opts: { name: 'idx_orders_plate' }, kind: 'звичайний (вкладене поле)' },
  { name: '2. Клієнт за телефоном', coll: 'clients', filter: { 'contacts.phone': '+380501017777' },
    index: { 'contacts.phone': 1 }, opts: { name: 'idx_clients_phone', unique: true }, kind: 'унікальний' },
  { name: '3. Незакриті наряди майстра', coll: 'orders', filter: { 'works.mechanic': 'Юрій Бойчук', status: 'in_progress' },
    index: { 'works.mechanic': 1, status: 1 }, opts: { name: 'idx_orders_mechanic_status' }, kind: 'multikey (поле в масиві)' }
];
const rows = [];
for (const q of queries) {
  try { db[q.coll].dropIndex(q.opts.name); } catch (e) { /* індексу ще немає — це нормально */ }
  db[q.coll].find(q.filter).toArray();                               // «прогрів» кешу, щоб порівняння було чесним
  const before = planSummary(db[q.coll].find(q.filter).explain('executionStats'));
  db[q.coll].createIndex(q.index, q.opts);
  db[q.coll].find(q.filter).toArray();
  const after = planSummary(db[q.coll].find(q.filter).explain('executionStats'));
  rows.push({ 'запит': q.name, 'коли': 'без індексу', ...before });
  rows.push({ 'запит': '', 'коли': 'з індексом', ...after });
}
title('Порівняння (docsExamined — переглянуто документів, keysExamined — переглянуто ключів індексу)');
table(rows, ['запит', 'коли', 'stages', 'returned', 'docsExamined', 'keysExamined', 'ms']);

title('Створені індекси');
table(queries.map(q => ({ 'індекс': q.opts.name, 'тип': q.kind, 'ключ': JSON.stringify(q.index),
  'розмір, КБ': Math.round(db[q.coll].stats({ indexDetails: false }).indexSizes[q.opts.name] / 1024) })));

title('Унікальний індекс не дає додати другого клієнта з тим самим телефоном');
try { db.clients.insertOne({ _id: 'CL-X', full_name: 'Дублікат', contacts: { phone: '+380501017777' }, cars: [] }); }
catch (e) { print('E' + e.code + ': ' + e.message.slice(0, 120)); }
```

![Індекси](screenshots/07_indexes.png)

| Запит | Без індексу | З індексом |
|---|---|---|
| Наряди авто за номером (`car.plate`) | COLLSCAN, 80 012 документів, 55 мс | IXSCAN, 9 документів, < 1 мс |
| Клієнт за телефоном (унікальний індекс) | COLLSCAN, 20 010 документів, 17 мс | EXPRESS_IXSCAN, 1 документ, < 1 мс |
| Незакриті наряди майстра (multikey `works.mechanic` + `status`) | COLLSCAN, 80 012 документів, 48 мс | IXSCAN, 54 документи, < 1 мс |

Що показало порівняння:
- **Без індексу** MongoDB читає кожен документ колекції.
- **З індексом** переглядається рівно стільки ключів і документів, скільки повертається.
- **Multikey-індекс** на полі всередині масиву створює окремий ключ для кожного елемента масиву.
- **Унікальний індекс** додатково не дає зареєструвати другого клієнта з тим самим телефоном (помилка E11000).

## Рівень 2

### Крок 7. Складні запити

Приклади в `08_complex_queries.js`:
- `$and` з `$in` і діапазоном дат;
- `$or` між різними полями;
- `$regex` без урахування регістру, а також з якорем `^` (такий шаблон може використовувати індекс);
- `$expr` для порівняння двох полів одного документа: сума оплати менша за суму наряду, тобто діяла знижка;
- `$all` (усі значення в масиві) і `$size`.

```javascript
// Крок 7 (рівень 2). Складні запити: $and, $or, $in, $regex, $expr, $all
load('/mongo/lib/out.js');
title('1. $and + $in: дорогі (> 2000 грн) виконані наряди на Toyota або Skoda за листопад 2026');
table(db.orders.find({ $and: [ { status: 'done' }, { 'car.make': { $in: ['Toyota', 'Skoda'] } }, { total: { $gt: 2000 } },
                               { opened_at: { $gte: ISODate('2026-11-01'), $lt: ISODate('2026-12-01') } } ] },
                     { _id: 0, number: 1, 'car.make': 1, 'car.plate': 1, total: 1, opened_at: 1 }).sort({ total: -1 }).limit(6),
      ['number', 'car.make', 'car.plate', 'total', 'opened_at']);

title('2. $or між різними полями: корпоративні клієнти АБО клієнти зі знижкою ≥ 10 %');
table(db.clients.find({ _id: { $regex: /^CL-0/ }, $or: [{ type: 'company' }, { 'loyalty.discount_pct': { $gte: 10 } }] },
                      { full_name: 1, type: 1, 'loyalty.discount_pct': 1 }), ['_id', 'full_name', 'type', 'loyalty.discount_pct']);

title('3. $regex: скарги, що містять «гальм» (без урахування регістру), серед перших нарядів');
table(db.orders.find({ number: { $lt: 100 }, complaint: { $regex: 'гальм', $options: 'i' } }, { _id: 0, number: 1, complaint: 1 }),
      ['number', 'complaint']);

title('4. $regex з якорем ^: номери авто, що починаються з AC90 (автопарк)');
table(db.clients.aggregate([{ $unwind: '$cars' }, { $match: { 'cars.plate': { $regex: /^AC90/ } } },
                            { $project: { _id: 0, owner: '$full_name', plate: '$cars.plate', car: { $concat: ['$cars.make', ' ', '$cars.model'] } } }]));

title('5. $expr — порівняння двох полів документа: наряди, де сплачено менше за суму (діяла знижка)');
table(db.orders.find({ number: { $lt: 100 }, 'payment.amount': { $exists: true }, $expr: { $lt: ['$payment.amount', '$total'] } },
                     { _id: 0, number: 1, client_name: 1, total: 1, 'payment.amount': 1 }), ['number', 'client_name', 'total', 'payment.amount']);

title('6. $all і $size: наряди, де виконано і діагностику, і ремонт ходової; наряди рівно з двома роботами');
table(db.orders.find({ 'works.service_code': { $all: ['SUSP-DIAG', 'SHOCK'] } }, { _id: 0, number: 1, 'works.name': 1 }).limit(3),
      ['number', 'works.name']);
print('Нарядів рівно з двома роботами: ' + db.orders.countDocuments({ works: { $size: 2 } }));
```

![Складні запити](screenshots/08_complex_queries.png)

### Агрегація

Конвеєри в `09_aggregation.js`:

| № | Що рахує | Етапи |
|---|---|---|
| 1 | кількість нарядів за статусами | `$group`, `$sort` |
| 2 | середній чек і середня кількість робіт за марками | `$avg`, `$size` |
| 3 | виручка по місяцях | `$dateToString` |
| 4 | навантаження майстрів | `$unwind` масиву робіт |
| 5 | способи оплати і цінові діапазони за один прохід даних | `$facet`, `$bucket` |

```javascript
// Крок 7 (рівень 2). Агрегаційні конвеєри: підрахунок за категоріями, середні значення, групування і сортування
load('/mongo/lib/out.js');
title('1. Кількість нарядів за статусами ($group + $sort)');
table(db.orders.aggregate([{ $group: { _id: '$status', 'нарядів': { $sum: 1 } } }, { $sort: { 'нарядів': -1 } }]));

title('2. Середній чек і середня кількість робіт за марками авто (виконані наряди)');
table(db.orders.aggregate([
  { $match: { status: 'done' } },
  { $group: { _id: '$car.make', orders: { $sum: 1 }, avg_check: { $avg: '$payment.amount' }, avg_works: { $avg: { $size: '$works' } } } },
  { $project: { _id: 0, make: '$_id', orders: 1, avg_check: { $round: ['$avg_check', 0] }, avg_works: { $round: ['$avg_works', 2] } } },
  { $sort: { avg_check: -1 } }, { $limit: 8 }]));

title('3. Виручка по місяцях 2026 року ($dateToString)');
table(db.orders.aggregate([
  { $match: { 'payment.paid_at': { $gte: ISODate('2026-01-01') } } },
  { $group: { _id: { $dateToString: { format: '%Y-%m', date: '$payment.paid_at' } }, revenue: { $sum: '$payment.amount' }, payments: { $sum: 1 } } },
  { $sort: { _id: 1 } }, { $project: { _id: 0, month: '$_id', payments: 1, revenue: 1 } }]));

title('4. Навантаження майстрів ($unwind масиву робіт): години, кількість робіт, середня ціна');
table(db.orders.aggregate([
  { $match: { opened_at: { $gte: ISODate('2026-01-01') } } },
  { $unwind: '$works' },
  { $group: { _id: '$works.mechanic', works: { $sum: 1 }, hours: { $sum: '$works.hours' }, avg_price: { $avg: '$works.price' } } },
  { $project: { _id: 0, mechanic: '$_id', works: 1, hours: { $round: ['$hours', 1] }, avg_price: { $round: ['$avg_price', 0] } } },
  { $sort: { hours: -1 } }]));

title('5. $facet — кілька звітів за один прохід: способи оплати і цінові діапазони');
const f = db.orders.aggregate([{ $match: { status: 'done' } }, { $facet: {
  methods: [{ $group: { _id: '$payment.method', n: { $sum: 1 } } }, { $sort: { n: -1 } }],
  ranges: [{ $bucket: { groupBy: '$total', boundaries: [0, 1000, 2000, 3000, 100000], default: 'інше', output: { n: { $sum: 1 } } } }] } }]).toArray()[0];
table(f.methods.map(m => ({ 'спосіб оплати': m._id, 'оплат': m.n })));
table(f.ranges.map(r => ({ 'сума від, грн': r._id, 'нарядів': r.n })));
```

![Агрегація](screenshots/09_aggregation.png)

### Крок 8. Складені індекси

Запит — 20 найновіших виконаних нарядів BMW від 2500 грн. Поля індексу розташовано за правилом ESR: спершу поля рівності (`status`, `car.make`), далі поле сортування (`opened_at`), потім поле діапазону (`total`).

| Варіант | План | Документів переглянуто | Час |
|---|---|---|---|
| без індексу | COLLSCAN + SORT у пам'яті | 80 012 | 65 мс |
| `{status, opened_at}` | IXSCAN | 730 | 3 мс |
| ESR `{status, car.make, opened_at, total}` | IXSCAN без сортування | 20 | 2 мс |

Додатково показано покриваючий запит: усі потрібні поля є в індексі, тому документи не читаються взагалі (`docsExamined = 0`).

```javascript
// Крок 8 (рівень 2). Складені індекси: правило «рівність → сортування → діапазон» (ESR) і покриваючий запит
load('/mongo/lib/out.js');
const q = { status: 'done', 'car.make': 'BMW', total: { $gte: 2500 } };
const sort = { opened_at: -1 };
const run = () => planSummary(db.orders.find(q).sort(sort).limit(20).explain('executionStats'));
['idx_status_opened', 'idx_esr_status_make_opened_total'].forEach(n => { try { db.orders.dropIndex(n); } catch (e) {} });
const rows = [];
rows.push({ 'варіант': 'без складеного індексу', ...run() });

db.orders.createIndex({ status: 1, opened_at: -1 }, { name: 'idx_status_opened' });
rows.push({ 'варіант': '{status, opened_at}', ...run() });

// ESR: поля рівності (status, car.make) → поле сортування (opened_at) → поле діапазону (total)
db.orders.createIndex({ status: 1, 'car.make': 1, opened_at: -1, total: 1 }, { name: 'idx_esr_status_make_opened_total' });
rows.push({ 'варіант': 'ESR {status, make, opened_at, total}', ...run() });
title('20 найновіших виконаних нарядів BMW від 2500 грн');
table(rows, ['варіант', 'stages', 'returned', 'docsExamined', 'keysExamined', 'ms']);
print('SORT у плані означає сортування в пам’яті; з ESR-індексом документи вже йдуть з індексу в потрібному порядку.');

title('Покриваючий запит: усі потрібні поля є в індексі — документи не читаються (docsExamined = 0)');
const cov = planSummary(db.orders.find({ status: 'in_progress', 'car.make': 'BMW' }, { _id: 0, status: 1, 'car.make': 1, opened_at: 1, total: 1 })
                          .hint('idx_esr_status_make_opened_total').explain('executionStats'));
table([cov], ['stages', 'returned', 'docsExamined', 'keysExamined', 'ms']);

title('Індекси колекції orders');
table(db.orders.getIndexes().map(i => ({ name: i.name, key: JSON.stringify(i.key) })));
```

![Складені індекси](screenshots/10_compound_indexes.png)

### Крок 9. Текстовий пошук

Text-індекс побудовано на назві, описі й тегах послуги з вагами 10, 1 і 5, тому збіг у назві важить найбільше. Продемонстровано:
- пошук за кількома словами з сортуванням за `textScore`;
- фразу в лапках;
- виключення слова мінусом.

Стемера для української мови MongoDB не має, тож індекс створено з `default_language: 'none'`. Через це «колодка» не знаходить «колодок». Як це виправити — показано в кроці 15.

```javascript
// Крок 9 (рівень 2). Текстовий пошук з індексом типу text (з вагами полів)
load('/mongo/lib/out.js');
// Для української мови стемінгу в MongoDB немає, тому default_language: 'none' — слова індексуються без змін
db.services.createIndex({ name: 'text', description: 'text', tags: 'text' },
                        { name: 'txt_services', weights: { name: 10, tags: 5, description: 1 }, default_language: 'none' });

const search = s => db.services.find({ $text: { $search: s } }, { _id: 0, code: 1, name: 1, score: { $meta: 'textScore' } })
                               .sort({ score: { $meta: 'textScore' } });
title('1. Пошук за кількома словами (АБО): «гальмівних дисків»');
table(search('гальмівних дисків'), ['code', 'name', 'score']);
title('2. Фраза в лапках: «ременя газорозподільного»');
table(search('"ременя газорозподільного"'), ['code', 'name', 'score']);
title('3. Виключення слова (мінус): «заміна -гальмівних»');
table(search('заміна -гальмівних'), ['code', 'name', 'score']);
title('4. Обмеження: «колодка» не знаходить «колодок» — без стемінгу інші відмінки слова не збігаються');
table(search('колодка'), ['code', 'name', 'score']);
print('Рішення для українських словоформ — у кроці 17 (власна нормалізація слів).');
```

![Текстовий пошук](screenshots/11_text_search.png)

### Крок 10. Об'єднання колекцій ($lookup)

| № | Об'єднання | Що показує |
|---|---|---|
| 1 | наряди → клієнти | аналог `JOIN` за полем |
| 2 | роботи наряду → каталог (`$lookup` з `pipeline` і змінною `let`) | ціна амортизаторів у наряді (1500) відрізняється від поточної (1650), бо в кроці 5 ціни піднімали |
| 3 | клієнт → його наряди | картка клієнта |

```javascript
// Крок 10 (рівень 2). $lookup — об’єднання колекцій (аналог JOIN)
load('/mongo/lib/out.js');
title('1. Наряди з даними клієнта (orders → clients)');
table(db.orders.aggregate([
  { $match: { number: { $lte: 12 } } },
  { $lookup: { from: 'clients', localField: 'client_id', foreignField: '_id', as: 'client' } },
  { $unwind: '$client' },
  { $project: { _id: 0, number: 1, plate: '$car.plate', client: '$client.full_name', phone: '$client.contacts.phone',
                discount: '$client.loyalty.discount_pct', total: 1 } },
  { $sort: { number: 1 } }]));

title('2. Роботи наряду з поточними цінами каталогу ($lookup з pipeline): чи змінилась ціна після оформлення');
table(db.orders.aggregate([
  { $match: { number: 4 } }, { $unwind: '$works' },
  { $lookup: { from: 'services', let: { code: '$works.service_code' },
               pipeline: [{ $match: { $expr: { $eq: ['$code', '$$code'] } } }, { $project: { _id: 0, hour_price: 1, norm_hours: 1 } }],
               as: 'catalog' } },
  { $unwind: '$catalog' },
  { $project: { _id: 0, work: '$works.name', 'ціна в наряді': '$works.price',
                'ціна зараз': { $round: [{ $multiply: ['$catalog.hour_price', '$catalog.norm_hours'] }, 0] } } }]));

title('3. Картка клієнта: його авто + історія нарядів (clients → orders)');
const card = db.clients.aggregate([
  { $match: { _id: 'CL-003' } },
  { $lookup: { from: 'orders', localField: '_id', foreignField: 'client_id', as: 'orders',
               pipeline: [{ $project: { _id: 0, number: 1, plate: '$car.plate', status: 1, total: 1 } }, { $sort: { number: 1 } }] } },
  { $project: { _id: 0, full_name: 1, cars: '$cars.plate', orders: 1, spent: { $sum: '$orders.total' } } }]).toArray()[0];
printjson(card);
```

![$lookup](screenshots/12_lookup.png)

### Крок 11. Представлення

| Представлення | Що містить |
|---|---|
| `v_open_orders` | черга незакритих нарядів із днями очікування (`$dateDiff` від `$$NOW`) |
| `v_client_summary` | авто, наряди й сума оплат для кожного клієнта |

Представлення читаються звичайним `find()` з фільтрами й сортуванням. Записувати в них не можна.

```javascript
// Крок 11 (рівень 2). Представлення (view) для часто використовуваних запитів
load('/mongo/lib/out.js');
['v_open_orders', 'v_client_summary'].forEach(v => db.getCollection(v).drop());

// Черга незакритих нарядів: потрібна майстрам щодня
db.createView('v_open_orders', 'orders', [
  { $match: { status: { $in: ['new', 'in_progress', 'waiting_parts'] } } },
  { $project: { _id: 0, number: 1, status: 1, plate: '$car.plate', car: { $concat: ['$car.make', ' ', '$car.model'] },
                complaint: 1, mechanics: '$works.mechanic',
                days: { $toInt: { $dateDiff: { startDate: '$opened_at', endDate: '$$NOW', unit: 'day' } } } } },
  { $sort: { days: -1 } }]);

// Підсумок по клієнту: кількість авто, нарядів, загальна сума оплат
db.createView('v_client_summary', 'clients', [
  { $lookup: { from: 'orders', localField: '_id', foreignField: 'client_id', as: 'o' } },
  { $project: { _id: 1, full_name: 1, type: 1, cars: { $size: '$cars' }, orders: { $size: '$o' },
                paid: { $sum: '$o.payment.amount' }, discount: '$loyalty.discount_pct' } }]);

title('Представлення в базі');
table(db.getCollectionInfos({ type: 'view' }).map(v => ({ name: v.name, 'на основі': v.options.viewOn, 'етапів': v.options.pipeline.length })));
title('Найстаріші незакриті наряди (find по представленню — як по звичайній колекції)');
table(db.v_open_orders.find().limit(5), ['number', 'status', 'plate', 'car', 'days', 'mechanics']);
title('Найцінніші клієнти з першої десятки');
table(db.v_client_summary.find({ _id: /^CL-0/ }).sort({ paid: -1 }).limit(5), ['_id', 'full_name', 'type', 'cars', 'orders', 'paid', 'discount']);
title('Представлення лише читає дані: спроба вставки');
try { db.v_open_orders.insertOne({ number: 1 }); } catch (e) { print('Помилка: ' + e.message); }
```

![Представлення](screenshots/13_views.png)

## Рівень 3

### Крок 12. Валідація схеми (JSON Schema)

**Колекція `clients`** перевіряє:
- обов'язкові поля;
- формат телефону, VIN (без I, O, Q) та номера;
- діапазон року;
- знижку від 0 до 20 %.

**Колекція `orders`** перевіряє:
- допустимі статуси;
- тип дати;
- невід'ємні ціни робіт.

Рівні перевірки:
- для клієнтів `validationLevel: 'strict'`;
- для нарядів `moderate`, щоб правила не блокували оновлення старих документів, створених до появи схеми.

Щоб пояснити причину відмови, функція `tryInsert` розбирає дерево `errInfo.details` і показує конкретне поле й порушене правило. Оновлення (знижка 35 %) теж перевіряється.

```javascript
// Крок 12 (рівень 3). Валідація схеми документів через JSON Schema ($jsonSchema)
load('/mongo/lib/out.js');
db.runCommand({ collMod: 'clients', validationLevel: 'strict', validationAction: 'error', validator: { $jsonSchema: {
  bsonType: 'object', title: 'Клієнт СТО',
  required: ['_id', 'full_name', 'type', 'contacts', 'cars'],
  properties: {
    full_name: { bsonType: 'string', minLength: 5, description: 'ПІБ або назва, щонайменше 5 символів' },
    type: { enum: ['person', 'company'] },
    contacts: { bsonType: 'object', required: ['phone'], properties: {
      phone: { bsonType: 'string', pattern: '^\\+380\\d{9}$', description: 'формат +380XXXXXXXXX' },
      email: { bsonType: 'string', pattern: '^[^@\\s]+@[^@\\s]+\\.[a-z]{2,}$' } } },
    cars: { bsonType: 'array', items: { bsonType: 'object', required: ['vin', 'plate', 'make', 'year'], properties: {
      vin: { bsonType: 'string', pattern: '^[A-HJ-NPR-Z0-9]{17}$', description: '17 символів без I, O, Q' },
      plate: { bsonType: 'string', pattern: '^[A-ZА-ЯІЇЄ]{2}\\d{4}[A-ZА-ЯІЇЄ]{2}$' },
      year: { bsonType: 'int', minimum: 1980, maximum: 2027 },
      mileage_km: { bsonType: ['int', 'double'], minimum: 0 } } } },
    loyalty: { bsonType: 'object', properties: { discount_pct: { bsonType: ['int', 'double'], minimum: 0, maximum: 20 } } }
  } } } });

db.runCommand({ collMod: 'orders', validationLevel: 'moderate', validationAction: 'error', validator: { $jsonSchema: {
  bsonType: 'object', required: ['number', 'client_id', 'car', 'status', 'opened_at', 'works', 'total'],
  properties: {
    number: { bsonType: ['int', 'long', 'double'], minimum: 1 },
    status: { enum: ['new', 'in_progress', 'waiting_parts', 'done', 'cancelled'] },
    opened_at: { bsonType: 'date' },
    total: { bsonType: ['int', 'long', 'double'], minimum: 0 },
    works: { bsonType: 'array', items: { bsonType: 'object', required: ['service_code', 'mechanic', 'price'],
             properties: { price: { bsonType: ['int', 'double'], minimum: 0 } } } }
  } } } });
// validationLevel: 'moderate' для нарядів — правила діють для нових документів і тих, що вже відповідають схемі

function tryInsert(label, coll, doc) {
  try { db[coll].insertOne(doc); print('✔ ' + label + ': вставлено'); }
  catch (e) {
    // з дерева errInfo.details дістаємо шлях до поля і правило, яке воно порушило
    const leaf = (n, path) => {
      if (n.propertiesNotSatisfied) return leaf(n.propertiesNotSatisfied[0], path);
      if (n.propertyName) return leaf(n.details[0], path.concat(n.propertyName));
      if (n.details) return leaf(n.details[0], path.concat('[]'));
      return (path.join('.') || 'документ') + ' — правило ' + n.operatorName +
             (n.missingProperties ? ' (немає: ' + n.missingProperties.join(', ') + ')' : '') +
             (n.specifiedAs ? ' ' + JSON.stringify(n.specifiedAs).replace(/"/g, '').slice(0, 70) : '');
    };
    const d = e.errInfo && e.errInfo.details;
    const why = d ? leaf(d.schemaRulesNotSatisfied[0], []) : e.message.slice(0, 120);
    print('✘ ' + label + ': відхилено\n    ' + why);
  }
}
const car = { vin: 'WAUZZZ8V5HA123456', plate: 'AC6060KM', make: 'Audi', model: 'A3', year: NumberInt(2017), mileage_km: NumberInt(98000) };
title('Перевірка правил');
tryInsert('коректний клієнт', 'clients', { _id: 'CL-011', full_name: 'Ольга Сидорчук', type: 'person', contacts: { phone: '+380671119922' }, cars: [car] });
tryInsert('телефон без +380', 'clients', { _id: 'CL-012', full_name: 'Петро Дячук', type: 'person', contacts: { phone: '0671119923' }, cars: [] });
tryInsert('VIN з літерою O', 'clients', { _id: 'CL-013', full_name: 'Петро Дячук', type: 'person', contacts: { phone: '+380671119923' },
                                          cars: [{ ...car, vin: 'WAUZZZ8V5HAO23456' }] });
tryInsert('немає обов’язкового cars', 'clients', { _id: 'CL-014', full_name: 'Петро Дячук', type: 'person', contacts: { phone: '+380671119924' } });
tryInsert('невідомий статус наряду', 'orders', { number: 99001, client_id: 'CL-011', car: { plate: 'AC6060KM' }, status: 'paused',
                                                 opened_at: new Date(), works: [], total: 0 });
tryInsert('від’ємна ціна роботи', 'orders', { number: 99002, client_id: 'CL-011', car: { plate: 'AC6060KM' }, status: 'new', opened_at: new Date(),
                                               works: [{ service_code: 'OIL', mechanic: 'Петро Данилюк', price: -400 }], total: 0 });
title('Оновлення теж перевіряється');
try { db.clients.updateOne({ _id: 'CL-011' }, { $set: { 'loyalty.discount_pct': 35 } }); }
catch (e) { print('✘ знижка 35 %: ' + e.message.slice(0, 60)); }
```

![Валідація](screenshots/14_validation.png)

### Крок 13. Геопросторові та TTL-індекси

Колекція `stations` містить 8 точок у Луцьку та області з координатами GeoJSON та індексом `2dsphere`. Запити:

| № | Оператор | Що знаходить |
|---|---|---|
| 1 | `$geoNear` | три найближчі точки до домашньої адреси клієнта, з відстанню |
| 2 | `$near` з `$maxDistance` | СТО в радіусі 4 км, де роблять ТО |
| 3 | `$geoWithin` з полігоном | клієнти в центрі Луцька |
| 4 | `$centerSphere` із запереченням | клієнти, що живуть далі 10 км від головної СТО (Ківерці, Рожище) |

Окремо створено TTL-індекс на `reminders`. Нагадування видаляються фоновим процесом через 30 днів після створення.

```javascript
// Крок 13 (рівень 3). Геопросторовий індекс 2dsphere: філії й партнери СТО, найближчі до клієнта. TTL-індекс для нагадувань
load('/mongo/lib/out.js');
db.stations.drop();
db.stations.insertMany([
  { name: 'АвтоДрайв — головна СТО', kind: 'СТО', address: 'вул. Рівненська, 76', services: ['ТО', 'ходова', 'двигун', 'кузов'],
    location: { type: 'Point', coordinates: [25.3740, 50.7425] } },
  { name: 'АвтоДрайв — Гнідава', kind: 'СТО', address: 'вул. Гнідавська, 21', services: ['ТО', 'шини', 'електрика'],
    location: { type: 'Point', coordinates: [25.2990, 50.7655] } },
  { name: 'АвтоДрайв Express Ківерці', kind: 'СТО', address: 'вул. Філатова, 4, Ківерці', services: ['ТО', 'шини'],
    location: { type: 'Point', coordinates: [25.4880, 50.8360] } },
  { name: 'Шиномонтаж «Колесо»', kind: 'партнер', address: 'просп. Відродження, 30', services: ['шини'],
    location: { type: 'Point', coordinates: [25.3540, 50.7395] } },
  { name: 'Склад запчастин «ВолиньДеталь»', kind: 'склад', address: 'вул. Дубнівська, 9', services: ['запчастини'],
    location: { type: 'Point', coordinates: [25.3780, 50.7280] } },
  { name: 'Евакуатор 24/7', kind: 'партнер', address: 'вул. Ківерцівська, 3', services: ['евакуація'],
    location: { type: 'Point', coordinates: [25.3470, 50.7760] } },
  { name: 'Автомийка «Блиск»', kind: 'партнер', address: 'вул. Конякіна, 18', services: ['мийка'],
    location: { type: 'Point', coordinates: [25.3150, 50.7480] } },
  { name: 'АвтоДрайв — Рожище (пункт прийому)', kind: 'СТО', address: 'вул. Володимирська, 2, Рожище', services: ['прийом авто'],
    location: { type: 'Point', coordinates: [25.2720, 50.9130] } }
]);
db.stations.createIndex({ location: '2dsphere' });
db.clients.createIndex({ 'address.location': '2dsphere' });

const home = db.clients.findOne({ _id: 'CL-008' });
title('1. $near: три найближчі точки до клієнта ' + home.full_name + ' (' + home.address.street + ')');
table(db.stations.aggregate([
  { $geoNear: { near: home.address.location, distanceField: 'dist', spherical: true } }, { $limit: 3 },
  { $project: { _id: 0, name: 1, kind: 1, 'відстань, км': { $round: [{ $divide: ['$dist', 1000] }, 2] } } }]));

title('2. $near з обмеженням 4 км і фільтром: найближчі СТО, де роблять ТО');
table(db.stations.find({ kind: 'СТО', services: 'ТО',
                         location: { $near: { $geometry: home.address.location, $maxDistance: 4000 } } }, { _id: 0, name: 1, address: 1 }));

title('3. $geoWithin: клієнти в межах центральної частини Луцька (полігон)');
const center = { type: 'Polygon', coordinates: [[[25.30, 50.73], [25.39, 50.73], [25.39, 50.77], [25.30, 50.77], [25.30, 50.73]]] };
table(db.clients.find({ 'address.location': { $geoWithin: { $geometry: center } } }, { full_name: 1, 'address.street': 1 }),
      ['_id', 'full_name', 'address.street']);

title('4. $centerSphere: клієнти поза містом — далі 10 км від головної СТО (заперечення $not)');
const main = db.stations.findOne({ name: /головна/ }).location.coordinates;
table(db.clients.find({ 'address.location': { $exists: true, $not: { $geoWithin: { $centerSphere: [main, 10 / 6378.1] } } } },
                      { full_name: 1, 'address.city': 1 }), ['_id', 'full_name', 'address.city']);

// TTL-індекс: нагадування клієнтам видаляються автоматично через 30 днів після створення
db.reminders.drop();
db.reminders.createIndex({ created_at: 1 }, { expireAfterSeconds: 30 * 24 * 3600, name: 'ttl_reminders_30d' });
db.reminders.insertMany([
  { client_id: 'CL-001', text: 'Наступне ТО через 1000 км', created_at: new Date() },
  { client_id: 'CL-005', text: 'Перевірте акумулятор перед морозами', created_at: new Date(Date.now() - 40 * 864e5) }
]);
title('5. TTL-індекс на reminders');
table(db.reminders.getIndexes().map(i => ({ name: i.name, key: JSON.stringify(i.key), expireAfterSeconds: i.expireAfterSeconds })));
print('Нагадувань зараз: ' + db.reminders.countDocuments() + ' (старе, 40-денне, фоновий процес видалить протягом хвилини)');
```

![Геопошук і TTL](screenshots/15_geo.png)

### Крок 14. Версіонування документів

Функція `updateWithHistory` перед кожною зміною наряду:
- копіює поточний документ в `orders_history` разом з номером версії, автором і приміткою;
- збільшує поле `version` у самому наряді.

Умова `{ version: поточна }` в оновленні працює як оптимістичне блокування: зміну на основі застарілої версії буде відхилено. Функція `restoreVersion` повертає будь-яку попередню версію, і саме відновлення теж записується як нова версія.

Час на скріні вказано в UTC: так MongoDB зберігає дати.

```javascript
// Крок 14 (рівень 3). Версіонування документів: кожна зміна наряду зберігає попередню версію в orders_history
load('/mongo/lib/out.js');
db.orders_history.drop();
db.orders_history.createIndex({ order_number: 1, version: -1 }, { unique: true });

// Оновлення з версіонуванням: поточний документ копіюється в історію, лічильник version збільшується.
// Умова { version: current } захищає від одночасного редагування двома користувачами (оптимістичне блокування).
function updateWithHistory(number, update, author, note) {
  const cur = db.orders.findOne({ number });
  const version = cur.version || 1;
  const { _id, ...snapshot } = cur;
  db.orders_history.insertOne({ order_number: number, version, saved_at: new Date(), changed_by: author, note, document: snapshot });
  update.$set = { ...(update.$set || {}), version: version + 1, updated_by: author, updated_at: new Date() };
  const r = db.orders.updateOne({ number, $or: [{ version }, { version: { $exists: false } }] }, update);
  if (r.modifiedCount !== 1) throw new Error('Документ змінив інший користувач — оновіть дані');
  return version + 1;
}

// Відновлення будь-якої попередньої версії (сама дія відновлення теж стає новою версією)
function restoreVersion(number, version, author) {
  const old = db.orders_history.findOne({ order_number: number, version });
  const { version: _v, updated_by, updated_at, ...fields } = old.document;
  return updateWithHistory(number, { $set: fields }, author, 'відновлено версію ' + version);
}

updateWithHistory(11, { $set: { status: 'in_progress' } }, 'levchuk', 'запчастини надійшли');
updateWithHistory(11, { $push: { parts: { sku: 'BP-R-118', name: 'Колодки гальмівні задні', qty: 1, price: 1150 } }, $inc: { total: 1150 } },
                  'hnatiuk', 'додано колодки');
updateWithHistory(11, { $set: { status: 'cancelled', complaint: 'Клієнт відмовився' } }, 'levchuk', 'помилкове скасування');

title('Історія змін наряду № 11');
table(db.orders_history.find({ order_number: 11 }).sort({ version: 1 }),
      ['version', 'saved_at', 'changed_by', 'note', 'document.status', 'document.total']);
title('Поточний стан');
table(db.orders.find({ number: 11 }, { _id: 0, number: 1, version: 1, status: 1, total: 1, updated_by: 1 }));

title('Відновлення версії 3 (до помилкового скасування)');
restoreVersion(11, 3, 'admin');
table(db.orders.find({ number: 11 }, { _id: 0, number: 1, version: 1, status: 1, total: 1, complaint: 1, updated_by: 1 }));

title('Захист від одночасного редагування');
const stale = db.orders.findOne({ number: 11 }).version - 1;
const r = db.orders.updateOne({ number: 11, version: stale }, { $set: { status: 'done' } });
print('Оновлення зі застарілою версією ' + stale + ': змінено документів — ' + r.modifiedCount);
```

![Версіонування](screenshots/16_versioning.png)

### Крок 15. Повнотекстовий пошук українською

Вбудований text-індекс не зводить слова до основи для української мови. Тому реалізовано власну нормалізацію:
1. нижній регістр;
2. однаковий вигляд апострофів;
3. заміна ґ на г;
4. відкидання стоп-слів і типових закінчень;
5. основа — перші 5 літер.

Основи зберігаються в масиві `search_stems` з multikey-індексом. Рейтинг дорівнює кількості спільних основ запиту й документа.

| Запит | Що знайдено |
|---|---|
| «колодка» | послуги зі словами «колодок» і «колодками» |
| «гальма» | «гальмівних» |
| «комп'ютерній діагностиці» | «Комп'ютерна діагностика» |

Для правильного алфавітного порядку використано `collation({ locale: 'uk' })`. Без неї Є, І, Ї стоять перед А, а Ґ — у кінці. Із нею порядок такий: Андрощук, Гнатюк, Ґудзь, Єременко, Іванчук, Їжак, Ющук.

Обмеження: це спрощений стемер, а не морфологічний аналізатор. Для промислового пошуку краще використати Atlas Search або Elasticsearch з українським аналізатором.

```javascript
// Крок 15 (рівень 3). Повнотекстовий пошук з урахуванням української мови.
// Вбудований text-індекс MongoDB не має українського стемера, тому слова нормалізуються в коді:
// нижній регістр, апострофи, ґ → г, відкидання закінчень. Основи зберігаються в масиві search_stems з multikey-індексом.
load('/mongo/lib/out.js');
const ENDINGS = ['ування', 'ювання', 'ення', 'іння', 'ання', 'ості', 'ість', 'ами', 'ями', 'ові', 'еві', 'ого', 'ому', 'ими',
                 'их', 'ій', 'ий', 'ої', 'ою', 'ею', 'ів', 'ам', 'ям', 'ах', 'ях', 'а', 'я', 'у', 'ю', 'і', 'и', 'е', 'о', 'ь', 'й'];
const STOP = new Set(['та', 'і', 'й', 'або', 'на', 'в', 'у', 'з', 'із', 'до', 'для', 'по', 'при', 'не', 'від']);
function stem(word) {
  let w = word.toLowerCase().replace(/[’ʼ`']/g, '').replace(/ґ/g, 'г');
  for (const e of ENDINGS) if (w.length - e.length >= 4 && w.endsWith(e)) { w = w.slice(0, -e.length); break; }
  return w.slice(0, 5);   // спрощено: основа — перші 5 літер (колодка/колодок → колод, гальма/гальмівних → гальм)
}
const stems = text => [...new Set((text.match(/[а-яіїєґ’ʼ']+/gi) || []).filter(w => !STOP.has(w.toLowerCase()) && w.length > 2).map(stem))];

// 1) Обчислюємо основи для каталогу робіт і скарг клієнтів
db.services.find().forEach(s => db.services.updateOne({ _id: s._id },
  { $set: { search_stems: stems([s.name, s.description, (s.tags || []).join(' ')].join(' ')) } }));
db.orders.find({ number: { $lt: 1000 } }).forEach(o => db.orders.updateOne({ _id: o._id }, { $set: { search_stems: stems(o.complaint) } }));
db.services.createIndex({ search_stems: 1 }, { name: 'idx_services_stems' });

// 2) Пошук: кожне слово запиту → основа; документ підходить, якщо містить усі основи ($all), рейтинг — кількість збігів
function searchUk(query) {
  const q = stems(query);
  print('Запит «' + query + '» → основи: ' + q.join(', '));
  return db.services.aggregate([
    { $match: { search_stems: { $in: q } } },
    { $addFields: { score: { $size: { $setIntersection: ['$search_stems', q] } } } },
    { $sort: { score: -1, name: 1 } },
    { $project: { _id: 0, code: 1, name: 1, score: 1 } }]);
}
title('1. Різні відмінки знаходять ту саму послугу');
table(searchUk('колодка'));
table(searchUk('гальма'));
title('2. Кілька слів — найкращий збіг першим');
table(searchUk('заміна амортизатора підвіски'));
title('3. Апостроф і ґ нормалізуються однаково');
table(searchUk("комп'ютерній діагностиці"));
title('4. Пошук у скаргах клієнтів (наряди)');
const q = stems('гальмування скрипить');
table(db.orders.find({ search_stems: { $in: q } }, { _id: 0, number: 1, complaint: 1 }));

title('5. Сортування з українськими правилами (collation uk): «Є», «І», «Ї» стоять на своїх місцях');
db.tmp_names.drop();
db.tmp_names.insertMany(['Їжак', 'Іванчук', 'Єременко', 'Ющук', 'Гнатюк', 'Ґудзь', 'Андрощук'].map(n => ({ n })));
print('без collation: ' + db.tmp_names.find().sort({ n: 1 }).toArray().map(d => d.n).join(', '));
print('collation uk:  ' + db.tmp_names.find().sort({ n: 1 }).collation({ locale: 'uk' }).toArray().map(d => d.n).join(', '));
db.tmp_names.drop();
```

![Пошук українською](screenshots/17_ukrainian_search.png)

### Крок 16. Реплікація

Набір реплік `sto-rs` має три вузли.

Скрипт `18_replication.js` підключається до всього набору і показує:
- ролі вузлів;
- запис із `writeConcern: majority` (підтвердження після копіювання на 2 з 3 вузлів);
- читання того самого документа з вторинного вузла `mongo2` (`readPreference=secondary`);
- відставання реплік.

```javascript
// Крок 16 (рівень 3). Набір реплік sto-rs: стан вузлів, запис з підтвердженням більшості, читання з вторинного вузла.
// Запуск з підключенням до всього набору:
//   mongosh "mongodb://mongo1,mongo2,mongo3/autodrive?replicaSet=sto-rs" --quiet -f /mongo/18_replication.js
load('/mongo/lib/out.js');
title('Вузли набору реплік ' + rs.status().set);
table(rs.status().members.map(m => ({ 'вузол': m.name, 'роль': m.stateStr, 'стан': m.health === 1 ? 'працює' : 'недоступний',
  'пріоритет': rs.conf().members.find(c => c.host === m.name).priority, 'остання операція': m.optimeDate })));

title('Запис з writeConcern majority: підтвердження після копіювання на більшість вузлів (2 з 3)');
const t = Date.now();
const r = db.getSiblingDB('autodrive').orders.insertOne(
  { number: 99500, client_id: 'CL-006', car: { plate: 'AC1357KC' }, status: 'new', opened_at: new Date(),
    complaint: 'Перевірка реплікації', works: [], total: 0 },
  { writeConcern: { w: 'majority', wtimeout: 5000 } });
print('вставлено ' + r.insertedId + ' за ' + (Date.now() - t) + ' мс');

title('Читання того самого документа з вторинного вузла (readPreference secondary)');
const sec = new Mongo('mongodb://mongo1,mongo2,mongo3/?replicaSet=sto-rs&readPreference=secondary');
const doc = sec.getDB('autodrive').orders.findOne({ number: 99500 }, { _id: 0, number: 1, complaint: 1 });
const host = sec.getDB('autodrive').orders.find({ number: 99500 }).explain().serverInfo.host;
print('прочитано з вузла ' + host + ': ' + JSON.stringify(doc));

title('Відставання вторинних вузлів від основного');
const st = rs.status().members, prim = st.find(m => m.stateStr === 'PRIMARY');
table(st.filter(m => m.stateStr === 'SECONDARY').map(m => ({ 'вузол': m.name, 'синхронізується з': m.syncSourceHost,
  'відставання, с': (prim.optimeDate - m.optimeDate) / 1000 })));
```

![Реплікація](screenshots/18_replication.png)

Перевірка відмовостійкості:
1. Основний вузол `mongo1` зупинено.
2. За кілька секунд вузли обрали новий основний — `mongo2`.
3. Запис через підключення до набору працює далі.
4. Після повернення `mongo1` наздогнав зміни, зробив свої дані актуальними і, маючи вищий пріоритет, знову став основним.
5. Документ, записаний під час його відсутності, на ньому є.

![Перемикання основного вузла](screenshots/18b_failover.png)

### Крок 17. Автоматизоване резервне копіювання

Скрипт `scripts/backup.sh`:
- створює стиснений архів `mongodump --gzip --archive`;
- експортує каталог робіт у JSON через `mongoexport`;
- залишає 7 найновіших архівів.

Як додати його в cron, описано в коментарі скрипта.

Скрипт `scripts/restore_check.sh` відновлює архів в окрему базу `autodrive_check` (`--nsFrom/--nsTo`) і порівнює кількість документів кожної колекції. Усі значення збіглися, представлення теж відновились.

```bash
#!/usr/bin/env bash
# Автоматизоване резервне копіювання БД autodrive: стиснений архів mongodump + експорт каталогу робіт у JSON.
# Зберігаються 7 останніх архівів. Для щоденного запуску додайте в crontab:
#   0 2 * * *  cd /шлях/до/lab06 && bash scripts/backup.sh >> backups/backup.log 2>&1
set -euo pipefail
cd "$(dirname "$0")/.."
stamp=$(date +%Y%m%d_%H%M%S)
docker compose exec -T mongo1 mongodump --quiet --db autodrive --gzip --archive="/backups/autodrive_$stamp.archive.gz"
docker compose exec -T mongo1 mongoexport --quiet --db autodrive --collection services --jsonArray --pretty \
  --out="/backups/services_$stamp.json"
# ротація: лишаємо 7 найновіших (виконується в контейнері, тому однаково працює на macOS, Linux і Windows)
docker compose exec -T mongo1 sh -c 'ls -1t /backups/autodrive_*.archive.gz | tail -n +8 | xargs -r rm -f'
echo "Створено копію $stamp:"
ls -lh backups/autodrive_$stamp.archive.gz backups/services_$stamp.json
```

```bash
#!/usr/bin/env bash
# Перевірка копії: відновлення архіву в окрему базу autodrive_check і порівняння кількості документів.
# Запуск: bash scripts/restore_check.sh backups/autodrive_YYYYMMDD_HHMMSS.archive.gz
set -euo pipefail
cd "$(dirname "$0")/.."
file=$(basename "${1:?Вкажіть файл архіву}")
docker compose exec -T mongo1 mongorestore --quiet --gzip --archive="/backups/$file" \
  --nsFrom='autodrive.*' --nsTo='autodrive_check.*' --drop
docker compose exec -T mongo1 mongosh --quiet --eval '
  const a = db.getSiblingDB("autodrive"), b = db.getSiblingDB("autodrive_check");
  a.getCollectionInfos({ type: "collection" }).map(c => c.name).sort().forEach(n => {
    const x = a[n].countDocuments(), y = b[n].countDocuments();
    print(n.padEnd(16) + String(x).padStart(8) + String(y).padStart(8) + "   " + (x === y ? "збігається" : "РІЗНИЦЯ"));
  });
  print("Представлення в копії: " + b.getCollectionInfos({ type: "view" }).map(v => v.name).join(", "));'
```

![Резервне копіювання](screenshots/19_backup.png)

### Крок 18. Порівняльний аналіз реляційного та документного підходів

Повний аналіз — у файлі [`docs/comparison.md`](docs/comparison.md).

```
# Порівняння реляційного і документного підходів для СТО «АвтоДрайв»

Одна предметна область реалізована двічі: у PostgreSQL (лабораторні 4–5, 9 таблиць у 3НФ) і в MongoDB (ця робота, 3 основні колекції). Нижче порівняно, як кожна модель справляється з типовими задачами сервісу.

## Структура даних

| Сутність | PostgreSQL (ЛР4) | MongoDB (ЛР6) |
|---|---|---|
| Клієнт і його авто | `clients` + `cars` (FK `client_id`) | один документ `clients` з масивом `cars` |
| Наряд, роботи, запчастини | `repair_orders` + `order_services` + `order_parts` | один документ `orders` з масивами `works` і `parts` |
| Оплата | окрема таблиця `payments` | вкладений об'єкт `payment` у наряді |
| Дані авто в наряді | лише `car_id`, решта через JOIN | знімок `car` {vin, plate, make, model} |
| Каталог робіт, працівники | `services`, `employees` | `services`; ім'я майстра записане в роботі |

## Типові операції

| Задача | PostgreSQL | MongoDB |
|---|---|---|
| Відкрити картку наряду з роботами, запчастинами й оплатою | JOIN 5–6 таблиць або кілька запитів | `findOne({ number })` — один документ |
| Історія ремонтів авто за номером | JOIN `cars` → `repair_orders` (+ індекс на FK) | `find({ 'car.plate': … })` з індексом на вкладеному полі |
| Змінити телефон клієнта | один `UPDATE clients` | один `updateOne`; але ім'я клієнта, скопійоване в наряди, лишається старим, якщо його не оновити окремо |
| Звіт «виручка по місяцях / майстрах» | `GROUP BY` з JOIN; можна прискорити матеріалізованим представленням | агрегаційний конвеєр з `$unwind` і `$group` |
| Списання запчастини зі складу разом зі зміною наряду | тригер + транзакція, цілісність гарантує СУБД | потрібна багатодокументна транзакція або логіка в застосунку |
| Додати нове поле для частини записів (ЄДРПОУ, номер договору) | `ALTER TABLE`, міграція, NULL для решти | просто записати поле в потрібні документи |
| Перевірка коректності даних | типи, `CHECK`, `FOREIGN KEY`, `UNIQUE` — завжди | JSON Schema-валідатор (крок 12) і унікальні індекси; зовнішніх ключів немає |

## Узагальнення

| Аспект | Реляційний підхід | Документний підхід |
|---|---|---|
| Нормалізація | висока, кожен факт зберігається один раз | денормалізація, дані групуються так, як їх читають |
| Запити | гнучкі довільні JOIN між будь-якими таблицями | швидке читання цілого агрегату; `$lookup` можливий, але повільніший за JOIN |
| Схема | жорстка, зміни через міграції | гнучка; контроль — через валідатор |
| Цілісність | зовнішні ключі, обмеження, тригери | на рівні застосунку; ACID-транзакції є, але потрібні явно |
| Масштабування | переважно вертикальне, реплікація для читання | вбудовані реплікація (крок 16) і шардинг |
| Аналітика | потужний SQL, віконні функції, звіти | конвеєр агрегації, менш зручний для складних звітів |
| Запис | швидкий, кожне значення в одному місці | наряд пишеться одним документом, але копії даних (ім'я клієнта, авто) треба підтримувати |

## Висновок для СТО

**Ядро обліку краще тримати в реляційній БД.** Наряди, оплати, склад і програма лояльності вимагають жорсткої цілісності: сума наряду, залишок запчастин і знижка мають бути узгоджені завжди. Саме це PostgreSQL робить обмеженнями і тригерами (ЛР4–5).

**MongoDB вигідна там, де дані читаються цілим документом і мають змінну структуру:**
- картка наряду для мобільного застосунку майстра;
- історія версій нарядів;
- геопошук найближчої СТО;
- журнали подій і нагадування з TTL.

**Практичне рішення — поєднання.** PostgreSQL лишається джерелом правди. Документна модель служить вітриною для швидкого читання та обміну з мобільними клієнтами.
```

## Висновки

1. **Документна модель.** Наряд СТО природно лягає в один документ разом з роботами, запчастинами й оплатою. Тому картка ремонту читається одним запитом без об'єднань. Платити за це доводиться копіями даних (ім'я клієнта, авто в наряді) і відсутністю зовнішніх ключів. Цілісність у MongoDB забезпечують валідатор JSON Schema, унікальні індекси та логіка застосунку.
2. **Індекси.** На 80 тис. нарядів індекси зменшили кількість переглянутих документів з 80 012 до 9–54, а час — з 50–65 мс до часток мілісекунди. Складений індекс за правилом ESR прибрав сортування в пам'яті, а покриваючий запит взагалі не читав документів.
3. **Агрегація.** Конвеєр з `$unwind`, `$group`, `$facet` і `$lookup` дає змогу будувати звіти, проте складна аналітика в SQL записується коротше.
4. **Можливості рівня 3.** Найбільше переваг MongoDB проявилось у таких задачах:
   - вбудований геопошук;
   - TTL-індекси;
   - гнучке версіонування;
   - реплікація з автоматичним перемиканням вузлів (перевірено зупинкою основного вузла).
5. **Українська мова.** Для неї text-індексу недостатньо, тож потрібна власна нормалізація слів або зовнішній пошуковий рушій.

## Відповіді на контрольні запитання

1. **Реляційні та документні БД.**
   - **Реляційні** зберігають дані в таблицях з фіксованою схемою, нормалізують їх і пов'язують зовнішніми ключами. Вони сильні в цілісності, транзакціях і довільних запитах з JOIN.
   - **Документні** зберігають самодостатні документи з вкладеними об'єктами й масивами та гнучкою схемою. Вони сильні у швидкому читанні цілих агрегатів і горизонтальному масштабуванні.
   - **Вибір:** реляційну БД варто брати для обліку, фінансів і складу; документну — для каталогів, профілів, журналів, контенту й даних зі змінною структурою.
2. **BSON і JSON.**
   - BSON — двійковий формат документів MongoDB.
   - На відміну від JSON, він має додаткові типи: `Date`, `ObjectId`, `Int32`/`Int64`, `Decimal128`, `Binary`.
   - Він зберігає довжини полів, тому документ швидко розбирається і по ньому можна переміщатися без повного розбору.
   - Через це BSON трохи більший за JSON, зате ефективніший для зберігання та індексування.
3. **Денормалізація.** Це навмисне дублювання даних, щоб читати потрібне одним запитом. Приклад з роботи: знімок авто й ім'я клієнта в наряді.
   - **Переваги:** немає об'єднань, швидке читання, атомарне оновлення одного документа.
   - **Недоліки:** більший обсяг даних, ризик розбіжностей між копіями, складніше оновлювати дані, що повторюються.
4. **Агрегаційний конвеєр.** Це послідовність етапів, де кожен отримує документи від попереднього. Основні етапи:

   | Етап | Призначення |
   |---|---|
   | `$match` | фільтр (варто ставити першим, щоб використати індекс) |
   | `$project` / `$addFields` | формування полів |
   | `$unwind` | розгортання масиву |
   | `$group` | групування й агрегатні функції |
   | `$sort`, `$limit` | сортування й обмеження |
   | `$lookup` | об'єднання з іншою колекцією |
   | `$facet` | кілька паралельних конвеєрів |
   | `$bucket` | розбиття на діапазони |
   | `$geoNear` | геопошук |
5. **Індекси в MongoDB.** Індекс — це B-дерево з ключами та посиланнями на документи. Він дає змогу замість COLLSCAN робити IXSCAN, а за відповідного порядку полів — обходитись без сортування в пам'яті. Типи індексів:
   - одиночний і складений;
   - multikey (масиви);
   - text;
   - 2dsphere / 2d (геодані);
   - hashed (шардинг);
   - wildcard;
   - TTL;
   - частковий;
   - унікальний;
   - sparse.
6. **updateOne, updateMany, replaceOne.**
   - `updateOne` змінює перший документ за умовою операторами `$set`, `$inc` тощо.
   - `updateMany` робить те саме з усіма документами, що підходять (масова зміна цін, крок 5).
   - `replaceOne` повністю замінює документ новим, крім `_id`. Поля, яких немає в новому документі, зникають.
7. **Валідація схеми.** Правила задаються оператором `$jsonSchema` у `validator` колекції під час `createCollection` або через `collMod`:
   - `required` — обов'язкові поля;
   - `bsonType` — типи;
   - `pattern` — формати;
   - `minimum`/`maximum` — межі;
   - `enum` — допустимі значення;
   - вимоги до елементів масивів.

   Режим `validationLevel` (`strict` / `moderate`) визначає, які документи перевіряються, а `validationAction` (`error` / `warn`) — відхиляти порушення чи лише записувати попередження в журнал.
8. **Зв'язки між документами.**
   - **Вкладення:** дані зберігаються всередині документа (роботи в наряді, авто в клієнті). Підходить для зв'язків «один до кількох», які читаються разом і не ростуть безмежно.
   - **Посилання:** зберігається ідентифікатор (`client_id` у наряді), об'єднання — через `$lookup` або другий запит. Підходить для великих чи незалежних сутностей, зв'язків «багато до багатьох» і даних, що часто змінюються.

   Часто поєднують обидва підходи: посилання плюс знімок потрібних полів.
9. **Текстовий індекс.** Він розбиває рядки на слова, відкидає стоп-слова і зводить слова до основи (для мов, які підтримує). Пошук виконується оператором `$text: { $search }`, рейтинг — через `{ $meta: 'textScore' }`. Підтримуються фрази в лапках, виключення мінусом і ваги полів. Українська мова не підтримується, тому в роботі зроблено власну нормалізацію.
10. **Масштабування.**
    - **Вертикальне** — потужніший сервер.
    - **Реплікація** — набір реплік: один основний і кілька вторинних вузлів з копіями даних. Дає відмовостійкість з автоматичним вибором нового основного вузла (перевірено в кроці 16) і змогу читати з вторинних вузлів.
    - **Шардинг** — горизонтальний поділ колекції між кількома шардами за ключем шардування. Кожен шард — окремий набір реплік, а маршрутизатор `mongos` спрямовує запити. Шардинг збільшує обсяг даних і пропускну здатність запису.
