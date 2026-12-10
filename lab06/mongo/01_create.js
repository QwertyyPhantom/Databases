// Крок 3–4. База autodrive, колекції та початкові документи (клієнти з авто і каталог робіт)
load('/mongo/lib/out.js');
db.dropDatabase();

db.createCollection('clients');
db.createCollection('services');
db.createCollection('orders');
title('Колекції бази ' + db.getName());
print(db.getCollectionNames().sort().join(', '));

// insertOne — один документ з вкладеними об’єктами (contacts, address) і масивом авто
db.clients.insertOne({
  _id: 'CL-001', full_name: 'Олександр Ковальчук', type: 'person',
  contacts: { phone: '+380671234501', email: 'o.kovalchuk@gmail.com' },
  address: { city: 'Луцьк', street: 'вул. Соборності, 14', location: { type: 'Point', coordinates: [25.3605, 50.7590] } },
  cars: [{ vin: 'WVWZZZ1KZ8W123456', plate: 'AC1234BK', make: 'Volkswagen', model: 'Golf', year: 2008, mileage_km: 214000 }],
  loyalty: { discount_pct: 5, since: ISODate('2023-04-12') }, tags: ['постійний'], registered_at: ISODate('2023-04-12')
});

// insertMany — решта клієнтів; у різних документів різний набір полів (гнучка схема)
db.clients.insertMany([
  { _id: 'CL-002', full_name: 'Марина Шевчук', type: 'person',
    contacts: { phone: '+380502345602', email: 'maryna.shevchuk@ukr.net' },
    address: { city: 'Луцьк', street: 'просп. Волі, 33', location: { type: 'Point', coordinates: [25.3291, 50.7466] } },
    cars: [{ vin: 'VF1BZ0B0H45678901', plate: 'AC5678CE', make: 'Renault', model: 'Megane', year: 2014, mileage_km: 167000 }],
    loyalty: { discount_pct: 0 }, tags: [], registered_at: ISODate('2024-01-20') },
  { _id: 'CL-003', full_name: 'Віктор Бондаренко', type: 'person',
    contacts: { phone: '+380933456703', email: 'v.bondarenko@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Ковельська, 52', location: { type: 'Point', coordinates: [25.3070, 50.7550] } },
    cars: [{ vin: 'JTDBR32E720045678', plate: 'AC0011AA', make: 'Toyota', model: 'Corolla', year: 2012, mileage_km: 78000 },
           { vin: 'JTMBF4DV305123456', plate: 'AC0012AA', make: 'Toyota', model: 'RAV4', year: 2019, mileage_km: 96000 }],
    loyalty: { discount_pct: 10, since: ISODate('2022-09-01') }, tags: ['постійний', 'дві машини'], registered_at: ISODate('2022-09-01') },
  { _id: 'CL-004', full_name: 'Ірина Ткачук', type: 'person',
    contacts: { phone: '+380664567804' },
    address: { city: 'Луцьк', street: 'вул. Рівненська, 101', location: { type: 'Point', coordinates: [25.3800, 50.7390] } },
    cars: [{ vin: 'U5YHN516AHL234567', plate: 'AC7777HH', make: 'Kia', model: 'Ceed', year: 2017, mileage_km: 121000 }],
    loyalty: { discount_pct: 0 }, tags: ['новий'], registered_at: ISODate('2026-07-02') },
  { _id: 'CL-005', full_name: 'Сергій Мельник', type: 'person',
    contacts: { phone: '+380975678905', email: 's.melnyk@i.ua' },
    address: { city: 'Ківерці', street: 'вул. Грушевського, 8', location: { type: 'Point', coordinates: [25.4930, 50.8340] } },
    cars: [{ vin: 'WBA8E5G50HK345678', plate: 'AC2468MO', make: 'BMW', model: '320d', year: 2017, mileage_km: 189000 }],
    loyalty: { discount_pct: 0 }, tags: [], registered_at: ISODate('2025-03-15') },
  { _id: 'CL-006', full_name: 'Тетяна Кравчук', type: 'person',
    contacts: { phone: '+380636789006', email: 'tetiana.k@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Винниченка, 27', location: { type: 'Point', coordinates: [25.3420, 50.7480] } },
    cars: [{ vin: 'TMBJJ7NE8J0456789', plate: 'AC1357KC', make: 'Skoda', model: 'Octavia', year: 2018, mileage_km: 143000 }],
    loyalty: { discount_pct: 5 }, tags: ['постійний'], registered_at: ISODate('2023-11-08') },
  { _id: 'CL-007', full_name: 'ТОВ «Волиньлогістик»', type: 'company', edrpou: '41234567',
    contacts: { phone: '+380332778899', email: 'fleet@volynlogistic.com.ua', manager: 'Андрій Ющук' },
    address: { city: 'Луцьк', street: 'вул. Дубнівська, 26', location: { type: 'Point', coordinates: [25.3720, 50.7290] } },
    cars: [{ vin: 'WF0XXXTTGXKA56789', plate: 'AC9001EB', make: 'Ford', model: 'Transit', year: 2019, mileage_km: 287000 },
           { vin: 'WF0XXXTTGXKA56790', plate: 'AC9002EB', make: 'Ford', model: 'Transit', year: 2019, mileage_km: 301000 },
           { vin: 'WDB9066331S567891', plate: 'AC9003EB', make: 'Mercedes-Benz', model: 'Sprinter', year: 2016, mileage_km: 412000 }],
    loyalty: { discount_pct: 15, contract: 'Д-17/2024' }, tags: ['автопарк', 'безготівка'], registered_at: ISODate('2024-02-01') },
  { _id: 'CL-008', full_name: 'Андрій Поліщук', type: 'person',
    contacts: { phone: '+380507890107', email: 'andrii.pol@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Львівська, 64', location: { type: 'Point', coordinates: [25.3080, 50.7370] } },
    cars: [{ vin: 'SJNFAAJ11U2678912', plate: 'AC4321IA', make: 'Nissan', model: 'X-Trail', year: 2013, mileage_km: 236000 }],
    loyalty: { discount_pct: 0 }, tags: [], registered_at: ISODate('2025-10-14') },
  { _id: 'CL-009', full_name: 'Наталія Гуменюк', type: 'person',
    contacts: { phone: '+380688901208' },
    address: { city: 'Рожище', street: 'вул. Незалежності, 3', location: { type: 'Point', coordinates: [25.2690, 50.9150] } },
    cars: [{ vin: 'VF3LCYHZPHS789123', plate: 'AC8642BT', make: 'Peugeot', model: '308', year: 2016, mileage_km: 158000 }],
    loyalty: { discount_pct: 0 }, tags: ['новий'], registered_at: ISODate('2026-11-25') },
  { _id: 'CL-010', full_name: 'ФОП Литвинчук Д. В.', type: 'company', edrpou: '3012345678',
    contacts: { phone: '+380681112211', email: 'lytvynchuk.taxi@gmail.com' },
    address: { city: 'Луцьк', street: 'вул. Карпенка-Карого, 9', location: { type: 'Point', coordinates: [25.3350, 50.7620] } },
    cars: [{ vin: 'VF1RFA00X61891234', plate: 'AC7070TX', make: 'Renault', model: 'Logan', year: 2015, mileage_km: 398000 }],
    loyalty: { discount_pct: 10 }, tags: ['таксі', 'автопарк'], registered_at: ISODate('2024-06-30') }
]);

db.services.insertMany([
  { code: 'DIAG-PC', name: "Комп'ютерна діагностика", category: 'діагностика', norm_hours: 1.0, hour_price: 600,
    description: 'Зчитування помилок блоків керування, перевірка датчиків двигуна', tags: ['двигун', 'електроніка'] },
  { code: 'OIL', name: 'Заміна моторної оливи та фільтра', category: 'ТО', norm_hours: 0.8, hour_price: 500,
    description: 'Злив старої оливи, заміна оливного фільтра, заливання нової оливи', tags: ['двигун', 'регламент'], parts_needed: ['OIL-5W30-4', 'OF-1001'] },
  { code: 'BRK-PAD', name: 'Заміна гальмівних колодок (вісь)', category: 'гальма', norm_hours: 1.2, hour_price: 550,
    description: 'Заміна передніх або задніх гальмівних колодок, перевірка гальмівних дисків', tags: ['гальма', 'безпека'], parts_needed: ['BP-F-220'] },
  { code: 'BRK-DISC', name: 'Заміна гальмівних дисків (вісь)', category: 'гальма', norm_hours: 1.8, hour_price: 550,
    description: 'Заміна зношених гальмівних дисків разом з колодками', tags: ['гальма', 'безпека'], parts_needed: ['BD-F-310'] },
  { code: 'TIMING', name: 'Заміна ременя ГРМ', category: 'двигун', norm_hours: 3.5, hour_price: 650,
    description: 'Заміна ременя газорозподільного механізму, роликів і помпи', tags: ['двигун', 'регламент'], parts_needed: ['TB-KIT-77'] },
  { code: 'ALIGN', name: 'Розвал-сходження', category: 'ходова', norm_hours: 1.0, hour_price: 600,
    description: 'Регулювання кутів встановлення коліс на стенді', tags: ['ходова', 'шини'] },
  { code: 'SHOCK', name: 'Заміна амортизаторів (вісь)', category: 'ходова', norm_hours: 2.5, hour_price: 600,
    description: 'Заміна амортизаторів і опорних підшипників, усуває стук у підвісці', tags: ['ходова'], parts_needed: ['SA-F-11'] },
  { code: 'SUSP-DIAG', name: 'Діагностика ходової', category: 'діагностика', norm_hours: 0.7, hour_price: 500,
    description: 'Перевірка сайлентблоків, кульових опор, рульових тяг, пошук стуку', tags: ['ходова'] },
  { code: 'BATT', name: 'Заміна акумулятора', category: 'електрика', norm_hours: 0.3, hour_price: 500,
    description: 'Перевірка зарядки, заміна акумуляторної батареї', tags: ['електроніка'], parts_needed: ['BAT-74AH'] },
  { code: 'ALT', name: 'Ремонт генератора', category: 'електрика', norm_hours: 2.0, hour_price: 700,
    description: 'Заміна щіток, регулятора напруги, підшипників генератора', tags: ['електроніка'] },
  { code: 'PAINT', name: 'Фарбування елемента кузова', category: 'кузов', norm_hours: 4.0, hour_price: 700,
    description: 'Підготовка поверхні, фарбування і полірування одного елемента', tags: ['кузов'] },
  { code: 'AC', name: 'Заправка кондиціонера', category: 'клімат', norm_hours: 1.0, hour_price: 600,
    description: 'Перевірка герметичності, заправка фреоном, дезінфекція системи', tags: ['клімат'] }
]);

title('Кількість документів');
table(['clients', 'services', 'orders'].map(c => ({ 'колекція': c, 'документів': db[c].countDocuments() })));
title('Приклад клієнта з двома авто (вкладені документи і масив)');
printjson(db.clients.findOne({ _id: 'CL-003' }));
