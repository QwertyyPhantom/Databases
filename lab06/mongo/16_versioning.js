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
