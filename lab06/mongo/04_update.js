// Крок 5. Оновлення документів: $set, $inc, $push, $addToSet, $pull, оператор $[елемент], updateMany, replaceOne, upsert
load('/mongo/lib/out.js');
title('1. updateOne + $set: наряд № 12 узято в роботу, додано роботу ($push)');
let r = db.orders.updateOne({ number: 12 },
  { $set: { status: 'in_progress' },
    $push: { works: { service_code: 'SUSP-DIAG', name: 'Діагностика ходової', mechanic: 'Василь Ковальчук', hours: 0.7, price: 350 } },
    $inc: { total: 350 } });
printjson({ matched: r.matchedCount, modified: r.modifiedCount });
table(db.orders.find({ number: 12 }, { _id: 0, number: 1, status: 1, total: 1, 'works.name': 1 }), ['number', 'status', 'total', 'works.name']);

title('2. Оновлення елемента масиву за умовою (arrayFilters): новий пробіг авто AC0012AA');
db.clients.updateOne({ _id: 'CL-003' }, { $set: { 'cars.$[c].mileage_km': 101500 } }, { arrayFilters: [{ 'c.plate': 'AC0012AA' }] });
table(db.clients.aggregate([{ $match: { _id: 'CL-003' } }, { $unwind: '$cars' }, { $project: { _id: 0, plate: '$cars.plate', mileage: '$cars.mileage_km' } }]));

title('3. $addToSet / $pull з масивом тегів');
db.clients.updateOne({ _id: 'CL-004' }, { $pull: { tags: 'новий' } });
db.clients.updateOne({ _id: 'CL-004' }, { $addToSet: { tags: 'постійний' } });
db.clients.updateOne({ _id: 'CL-004' }, { $addToSet: { tags: 'постійний' } });   // повтор нічого не додає
table(db.clients.find({ _id: 'CL-004' }, { full_name: 1, tags: 1 }), ['full_name', 'tags']);

title('4. updateMany: подорожчання нормо-години на 10 % для категорії «ходова»');
r = db.services.updateMany({ category: 'ходова' }, [{ $set: { hour_price: { $round: [{ $multiply: ['$hour_price', 1.1] }, 0] } } }]);
print('оновлено: ' + r.modifiedCount);
table(db.services.find({ category: 'ходова' }, { _id: 0, code: 1, name: 1, hour_price: 1 }), ['code', 'name', 'hour_price']);

title('5. replaceOne: повна заміна документа послуги (поле tags зникло, бо його не передано)');
db.services.replaceOne({ code: 'AC' }, { code: 'AC', name: 'Заправка і чистка кондиціонера', category: 'клімат', norm_hours: 1.2,
                                         hour_price: 650, description: 'Заправка фреоном, антибактеріальна чистка випарника' });
printjson(db.services.findOne({ code: 'AC' }, { _id: 0 }));

title('6. upsert: послуги ще немає — вона створюється');
r = db.services.updateOne({ code: 'TIRES' }, { $set: { name: 'Сезонна заміна шин', category: 'шини', norm_hours: 0.8, hour_price: 500,
                                                     description: 'Демонтаж, монтаж і балансування чотирьох коліс' } }, { upsert: true });
printjson({ matched: r.matchedCount, upserted: r.upsertedCount });
table(db.services.find({ code: 'TIRES' }, { _id: 0, code: 1, name: 1, hour_price: 1 }), ['code', 'name', 'hour_price']);
