// Індекси для пошуку постів за автором, рубрикою і датою; перевірка планів виконання
print('=== Індекси колекції posts ===');
db.posts.getIndexes().forEach(i => print('  ' + i.name.padEnd(28) + JSON.stringify(i.key).slice(0, 70)));
const author = db.users.findOne({ username: 'danyliuk' })._id;
const cat = db.categories.findOne({ name: 'Гальма' })._id;
const plan = (label, cur) => {
  const e = cur.explain('executionStats'), s = e.executionStats, st = [];
  (function w(p) { if (!p) return; st.push(p.stage + (p.indexName ? '(' + p.indexName + ')' : '')); w(p.inputStage); })(s.executionStages);
  print('\n' + label + '\n  план: ' + st.join(' ← ') + '\n  повернуто ' + s.nReturned + ', переглянуто документів ' + s.totalDocsExamined +
        ' з ' + db.posts.countDocuments() + ', ключів ' + s.totalKeysExamined);
};
print('\n=== Плани запитів ===');
plan('1. Пости автора, нові спочатку', db.posts.find({ 'author.user_id': author }).sort({ published_at: -1 }));
plan('2. Пости рубрики «Гальма», нові спочатку', db.posts.find({ 'category.category_id': cat }).sort({ published_at: -1 }));
plan('3. Опубліковані за листопад 2026 (стрічка)', db.posts.find({ status: 'published', published_at: { $gte: ISODate('2026-11-01'), $lt: ISODate('2026-12-01') } }).sort({ published_at: -1 }));
plan('4. Пости з тегом «зима» (multikey)', db.posts.find({ tags: 'зима' }));
plan('5. Без підходящого індексу — пошук за кількістю лайків', db.posts.find({ 'statistics.likes': { $gt: 10 } }));
