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
