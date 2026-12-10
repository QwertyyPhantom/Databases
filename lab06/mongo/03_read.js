// Крок 5. Пошук документів: рівність, порівняння, логічні оператори, вкладені поля, масиви, проєкція і сортування
load('/mongo/lib/out.js');
title('1. Рівність: клієнти-організації');
table(db.clients.find({ type: 'company' }, { full_name: 1, 'contacts.phone': 1, 'loyalty.discount_pct': 1 }),
      ['_id', 'full_name', 'contacts.phone', 'loyalty.discount_pct']);

title('2. Порівняння: наряди дорожчі за 7000 грн ($gt), від найдорожчого');
table(db.orders.find({ total: { $gt: 7000 } }, { _id: 0, number: 1, 'car.plate': 1, total: 1 }).sort({ total: -1 }),
      ['number', 'car.plate', 'total']);

title('3. Діапазон дат ($gte і $lt): наряди за липень 2026');
table(db.orders.find({ opened_at: { $gte: ISODate('2026-07-01'), $lt: ISODate('2026-08-01') } },
                     { _id: 0, number: 1, opened_at: 1, complaint: 1 }), ['number', 'opened_at', 'complaint']);

title('4. Вкладене поле і масив документів: клієнти, у яких є авто старше 2014 року з пробігом > 200 тис. км ($elemMatch)');
table(db.clients.find({ cars: { $elemMatch: { year: { $lt: 2014 }, mileage_km: { $gt: 200000 } } } },
                      { full_name: 1, 'cars.plate': 1, 'cars.year': 1 }), ['full_name', 'cars.plate', 'cars.year']);

title('5. Логічні оператори: незакриті наряди ($nin) АБО наряди, де працював Гнатюк ($or)');
table(db.orders.find({ $or: [{ status: { $nin: ['done', 'cancelled'] } }, { 'works.mechanic': 'Микола Гнатюк' }] },
                     { _id: 0, number: 1, status: 1, 'works.mechanic': 1 }), ['number', 'status', 'works.mechanic']);

title('6. Відсутнє поле ($exists): клієнти без email');
table(db.clients.find({ 'contacts.email': { $exists: false } }, { full_name: 1, 'contacts.phone': 1 }),
      ['full_name', 'contacts.phone']);

title('7. Підрахунок і унікальні значення');
print('Нарядів зі статусом done: ' + db.orders.countDocuments({ status: 'done' }));
print('Марки авто клієнтів:      ' + db.clients.distinct('cars.make').join(', '));
