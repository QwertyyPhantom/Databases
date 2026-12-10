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
