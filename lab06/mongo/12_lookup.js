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
