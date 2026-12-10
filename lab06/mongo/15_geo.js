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
