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
