// Крок 8 (рівень 2). Складені індекси: правило «рівність → сортування → діапазон» (ESR) і покриваючий запит
load('/mongo/lib/out.js');
const q = { status: 'done', 'car.make': 'BMW', total: { $gte: 2500 } };
const sort = { opened_at: -1 };
const run = () => planSummary(db.orders.find(q).sort(sort).limit(20).explain('executionStats'));
['idx_status_opened', 'idx_esr_status_make_opened_total'].forEach(n => { try { db.orders.dropIndex(n); } catch (e) {} });
const rows = [];
rows.push({ 'варіант': 'без складеного індексу', ...run() });

db.orders.createIndex({ status: 1, opened_at: -1 }, { name: 'idx_status_opened' });
rows.push({ 'варіант': '{status, opened_at}', ...run() });

// ESR: поля рівності (status, car.make) → поле сортування (opened_at) → поле діапазону (total)
db.orders.createIndex({ status: 1, 'car.make': 1, opened_at: -1, total: 1 }, { name: 'idx_esr_status_make_opened_total' });
rows.push({ 'варіант': 'ESR {status, make, opened_at, total}', ...run() });
title('20 найновіших виконаних нарядів BMW від 2500 грн');
table(rows, ['варіант', 'stages', 'returned', 'docsExamined', 'keysExamined', 'ms']);
print('SORT у плані означає сортування в пам’яті; з ESR-індексом документи вже йдуть з індексу в потрібному порядку.');

title('Покриваючий запит: усі потрібні поля є в індексі — документи не читаються (docsExamined = 0)');
const cov = planSummary(db.orders.find({ status: 'in_progress', 'car.make': 'BMW' }, { _id: 0, status: 1, 'car.make': 1, opened_at: 1, total: 1 })
                          .hint('idx_esr_status_make_opened_total').explain('executionStats'));
table([cov], ['stages', 'returned', 'docsExamined', 'keysExamined', 'ms']);

title('Індекси колекції orders');
table(db.orders.getIndexes().map(i => ({ name: i.name, key: JSON.stringify(i.key) })));
