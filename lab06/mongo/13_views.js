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
