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
