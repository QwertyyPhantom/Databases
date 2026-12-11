// Рівень 2–3 у mongosh: теги ($all / $in), текстовий пошук, пагінація через $facet, перегляди (Bucket), вкладені коментарі
print('=== Теги: обидва «зима» і «ТО» ($all) проти будь-якого ($in) ===');
print('  $all: ' + db.posts.countDocuments({ tags: { $all: ['зима', 'ТО'] } }) + ' постів;  $in: ' + db.posts.countDocuments({ tags: { $in: ['зима', 'ТО'] } }) + ' постів');

print('\n=== Повнотекстовий пошук «акумулятор мороз» з рейтингом ===');
db.posts.find({ $text: { $search: 'акумулятор морозами' } }, { title: 1, score: { $meta: 'textScore' } })
  .sort({ score: { $meta: 'textScore' } }).limit(4).forEach(p => print('  ' + p.score.toFixed(2) + '  ' + p.title));

print('\n=== Пагінація: сторінка 2 по 5 постів, один запит повертає і сторінку, і загальну кількість ($facet) ===');
const r = db.posts.aggregate([{ $match: { status: 'published' } }, { $sort: { published_at: -1 } },
  { $facet: { items: [{ $skip: 5 }, { $limit: 5 }, { $project: { _id: 0, title: 1 } }], total: [{ $count: 'n' }] } }]).next();
print('  усього ' + r.total[0].n + ', сторінок ' + Math.ceil(r.total[0].n / 5));
r.items.forEach((p, i) => print('  ' + (6 + i) + '. ' + p.title));

print('\n=== Перегляди: лічильник у пості ($inc) + документ-кошик на день (патерн Bucket) ===');
const p = db.posts.findOne({ status: 'published' }, { slug: 1, 'statistics.views': 1 });
db.posts.updateOne({ _id: p._id }, { $inc: { 'statistics.views': 1 } });
db.post_views_daily.updateOne({ post_id: p._id, day: new Date().toISOString().slice(0, 10) }, { $inc: { views: 1 } }, { upsert: true });
print('  ' + p.slug + ': було ' + p.statistics.views + ', стало ' + db.posts.findOne({ _id: p._id }).statistics.views);
print('  кошиків по днях для цього поста: ' + db.post_views_daily.countDocuments({ post_id: p._id }) + ', останні:');
db.post_views_daily.find({ post_id: p._id }).sort({ day: -1 }).limit(3).forEach(b => print('    ' + b.day + ' — ' + b.views));

print('\n=== Вкладені коментарі: дерево з плаского масиву (parent_id), рекурсивний обхід ===');
const post = db.posts.aggregate([{ $match: { status: 'published' } },
  { $addFields: { r: { $size: { $filter: { input: '$comments', cond: { $ne: ['$$this.parent_id', null] } } } } } },
  { $sort: { r: -1 } }, { $limit: 1 }]).next();
const tree = (parent, depth) => post.comments.filter(c => String(c.parent_id) === String(parent) && c.status === 'approved')
  .forEach(c => { print('  ' + '    '.repeat(depth) + '└ ' + c.author.username + ': ' + c.text); tree(c.comment_id, depth + 1); });
print('  «' + post.title + '»'); tree(null, 0);
