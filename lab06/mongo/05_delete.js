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
