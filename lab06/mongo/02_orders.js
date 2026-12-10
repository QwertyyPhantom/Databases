// Крок 4. Наряди: вкладені масиви робіт і запчастин, знімок даних авто, посилання на клієнта
load('/mongo/lib/out.js');
const svc = Object.fromEntries(db.services.find().toArray().map(s => [s.code, s]));
function work(code, mechanic, hours) {
  const s = svc[code]; hours = hours || s.norm_hours;
  return { service_code: code, name: s.name, mechanic, hours, price: Math.round(hours * s.hour_price) };
}
function order(num, clientId, plate, opened, status, complaint, works, parts, method) {
  const c = db.clients.findOne({ _id: clientId });
  const car = c.cars.find(a => a.plate === plate);
  const total = works.reduce((s, w) => s + w.price, 0) + parts.reduce((s, p) => s + p.qty * p.price, 0);
  const doc = { number: num, client_id: clientId, client_name: c.full_name,
    car: { vin: car.vin, plate: car.plate, make: car.make, model: car.model },
    status, opened_at: ISODate(opened), complaint, works, parts, total };
  if (status === 'done') {
    doc.closed_at = new Date(doc.opened_at.getTime() + 26 * 3600e3);
    doc.payment = { method, amount: Math.round(total * (100 - c.loyalty.discount_pct) / 100), paid_at: doc.closed_at };
  }
  return doc;
}
const P = (sku, name, qty, price) => ({ sku, name, qty, price });

db.orders.insertMany([
  order(1, 'CL-001', 'AC1234BK', '2026-06-03T09:15:00Z', 'done', 'Планове ТО, скрип при гальмуванні',
        [work('OIL', 'Петро Данилюк'), work('BRK-PAD', 'Микола Гнатюк')],
        [P('OIL-5W30-4', 'Олива моторна 5W-30, 4 л', 1, 1650), P('OF-1001', 'Фільтр оливний', 1, 280), P('BP-F-220', 'Колодки гальмівні передні', 1, 1450)], 'card'),
  order(2, 'CL-002', 'AC5678CE', '2026-06-10T10:00:00Z', 'done', 'Вібрація керма на швидкості, стук спереду',
        [work('BRK-DISC', 'Микола Гнатюк'), work('ALIGN', 'Петро Данилюк')],
        [P('BD-F-310', 'Диск гальмівний передній', 2, 2100)], 'cash'),
  order(3, 'CL-003', 'AC0011AA', '2026-06-21T08:30:00Z', 'done', 'Горить Check Engine',
        [work('DIAG-PC', 'Андрій Сидорук')], [], 'card'),
  order(4, 'CL-004', 'AC7777HH', '2026-07-02T12:40:00Z', 'done', 'Стук у підвісці на нерівностях',
        [work('SUSP-DIAG', 'Василь Ковальчук'), work('SHOCK', 'Василь Ковальчук')],
        [P('SA-F-11', 'Амортизатор передній', 2, 2900)], 'card'),
  order(5, 'CL-005', 'AC2468MO', '2026-07-15T07:50:00Z', 'done', 'Не заводиться зранку, слабкий акумулятор',
        [work('BATT', 'Андрій Сидорук'), work('ALT', 'Тарас Олійник', 2.2)],
        [P('BAT-74AH', 'Акумулятор 74 Аг', 1, 4300)], 'transfer'),
  order(6, 'CL-007', 'AC9001EB', '2026-07-28T09:00:00Z', 'done', 'Регламентне ТО автопарку, 280 тис. км',
        [work('OIL', 'Петро Данилюк'), work('TIMING', 'Дмитро Кузьмич')],
        [P('OIL-5W30-4', 'Олива моторна 5W-30, 4 л', 2, 1650), P('TB-KIT-77', 'Комплект ГРМ з помпою', 1, 5200)], 'transfer'),
  order(7, 'CL-006', 'AC1357KC', '2026-08-09T11:20:00Z', 'done', 'Не холодить кондиціонер',
        [work('AC', 'Тарас Олійник')], [P('R134-1', 'Фреон R134a, 1 кг', 1, 900)], 'card'),
  order(8, 'CL-007', 'AC9002EB', '2026-08-19T08:10:00Z', 'done', 'Скрип гальм на вантажі',
        [work('BRK-PAD', 'Микола Гнатюк')], [P('BP-F-220', 'Колодки гальмівні передні', 1, 1450)], 'transfer'),
  order(9, 'CL-008', 'AC4321IA', '2026-10-14T13:00:00Z', 'done', 'Подряпина на передньому крилі',
        [work('PAINT', 'Юрій Бойчук')], [P('PNT-BASE', 'Фарба базова, 1 л', 1, 1800)], 'cash'),
  order(10, 'CL-009', 'AC8642BT', '2026-11-28T12:36:00Z', 'in_progress', 'Стукіт у двигуні на холодну, заміна ГРМ',
        [work('TIMING', 'Дмитро Кузьмич')], [P('TB-KIT-77', 'Комплект ГРМ з помпою', 1, 5200)]),
  order(11, 'CL-003', 'AC0012AA', '2026-12-01T13:49:00Z', 'waiting_parts', 'Заміна задніх гальмівних колодок',
        [work('BRK-PAD', 'Микола Гнатюк')], []),
  order(12, 'CL-010', 'AC7070TX', '2026-12-04T07:02:00Z', 'new', 'Таксі: планове ТО і перевірка ходової', [], [])
]);
title('Наряди (коротко)');
table(db.orders.find({}, { _id: 0, number: 1, 'car.plate': 1, client_name: 1, status: 1, total: 1, 'payment.amount': 1 }).sort({ number: 1 }),
      ['number', 'car.plate', 'client_name', 'status', 'total', 'payment.amount']);
title('Повний документ наряду № 1');
printjson(db.orders.findOne({ number: 1 }, { _id: 0 }));
