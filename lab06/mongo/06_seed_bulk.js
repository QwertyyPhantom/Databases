// Крок 6 (підготовка). 20 000 клієнтів і 80 000 нарядів за 3 роки, щоб різниця з індексами була помітною
load('/mongo/lib/out.js');
let seed = 2026;
// відтворюваний генератор (лінійний конгруентний; молодші біти мають короткий період, тому беремо старші)
const rnd = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return Math.floor(seed / 65536) % n; };
const first = ['Олександр', 'Ірина', 'Сергій', 'Наталія', 'Віталій', 'Оксана', 'Богдан', 'Юлія', 'Тарас', 'Марія'];
const last = ['Мельник', 'Шевчук', 'Бойко', 'Коваленко', 'Ткачук', 'Кравчук', 'Олійник', 'Савчук', 'Лисенко', 'Гнатюк'];
const models = [['Toyota', 'Corolla'], ['Volkswagen', 'Passat'], ['Skoda', 'Octavia'], ['Renault', 'Megane'], ['Hyundai', 'Tucson'],
                ['Kia', 'Sportage'], ['Ford', 'Focus'], ['Nissan', 'Qashqai'], ['BMW', 'X5'], ['Mazda', '6']];
const L = 'ABCEHIKMOPTX';
const mechanics = ['Петро Данилюк', 'Микола Гнатюк', 'Василь Ковальчук', 'Тарас Олійник', 'Юрій Бойчук', 'Дмитро Кузьмич',
                   'Андрій Сидорук', 'Леонід Петрук'];
const complaints = ['Планове ТО', 'Стук у підвісці', 'Скрип гальм', 'Не заводиться', 'Горить Check Engine', 'Заміна шин',
                    'Не працює кондиціонер', 'Вібрація керма'];
const services = db.services.find({}, { code: 1, name: 1, norm_hours: 1, hour_price: 1 }).toArray();
const t0 = Date.now();

const clients = [];
for (let i = 1; i <= 20000; i++) {
  const [make, model] = models[rnd(10)];
  clients.push({ _id: 'CL-B' + String(i).padStart(5, '0'), full_name: first[rnd(10)] + ' ' + last[rnd(10)], type: 'person',
    contacts: { phone: '+38050' + String(1000000 + i) }, address: { city: 'Луцьк' },
    cars: [{ vin: 'XTB' + String(i).padStart(14, '0'),
             plate: 'BC' + String(i % 10000).padStart(4, '0') + L[Math.floor(i / 10000)] + L[i % 12],
             make, model, year: 2000 + rnd(26), mileage_km: rnd(350000) }],
    loyalty: { discount_pct: [0, 0, 0, 5, 10][rnd(5)] }, tags: [], registered_at: new Date(Date.UTC(2023, 0, 1) + rnd(1000) * 864e5) });
}
for (let i = 0; i < clients.length; i += 5000) db.clients.insertMany(clients.slice(i, i + 5000));

let batch = [];
const start = Date.UTC(2023, 11, 10);
for (let n = 1; n <= 80000; n++) {
  const c = clients[rnd(clients.length)], car = c.cars[0];
  const opened = new Date(start + n * 1183e3);                       // рівномірно за 3 роки
  const picked = [services[rnd(services.length)], services[rnd(services.length)]].filter((s, i, a) => a.indexOf(s) === i);
  const works = picked.map(s => ({ service_code: s.code, name: s.name, mechanic: mechanics[rnd(8)], hours: s.norm_hours,
                                   price: Math.round(s.norm_hours * s.hour_price) }));
  const total = works.reduce((s, w) => s + w.price, 0);
  const status = n > 79800 ? 'in_progress' : n % 40 === 0 ? 'cancelled' : 'done';
  const doc = { number: 1000 + n, client_id: c._id, client_name: c.full_name,
                car: { vin: car.vin, plate: car.plate, make: car.make, model: car.model },
                status, opened_at: opened, complaint: complaints[rnd(8)], works, parts: [], total };
  if (status === 'done') {
    doc.closed_at = new Date(opened.getTime() + 864e5);
    doc.payment = { method: ['card', 'cash', 'transfer'][rnd(3)], amount: Math.round(total * (100 - c.loyalty.discount_pct) / 100), paid_at: doc.closed_at };
  }
  batch.push(doc);
  if (batch.length === 5000) { db.orders.insertMany(batch); batch = []; }
}
title('Згенеровано за ' + ((Date.now() - t0) / 1000).toFixed(1) + ' с');
table(['clients', 'services', 'orders'].map(c => ({ 'колекція': c, 'документів': db[c].countDocuments(),
  'розмір даних, МБ': (db[c].stats().size / 1048576).toFixed(1), 'індексів': db[c].getIndexes().length })));
