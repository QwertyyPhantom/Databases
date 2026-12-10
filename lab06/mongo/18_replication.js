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
