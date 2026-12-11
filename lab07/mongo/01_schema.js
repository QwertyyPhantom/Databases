// Перевірка схеми: колекції, правила $jsonSchema, спроби вставити некоректні документи
const c = db.getCollectionInfos({ name: { $in: ['users', 'posts', 'categories'] } });
print('=== Колекції з валідацією ===');
c.forEach(x => {
  const s = x.options.validator.$jsonSchema;
  print(x.name.padEnd(11) + ' обов’язкові: ' + s.required.join(', '));
});
print('\n=== Документів ===');
['users', 'posts', 'categories', 'post_versions', 'notifications', 'post_views_daily'].forEach(n =>
  print(n.padEnd(18) + String(db[n].countDocuments()).padStart(6)));
print('коментарів у постах:' + String(db.posts.aggregate([{ $project: { n: { $size: '$comments' } } }, { $group: { _id: null, s: { $sum: '$n' } } }]).next().s).padStart(5));

function tryInsert(label, coll, doc) {
  try { db[coll].insertOne(doc); print('✔ ' + label); }
  catch (e) {
    const d = e.errInfo && e.errInfo.details && e.errInfo.details.schemaRulesNotSatisfied[0];
    const f = d && d.propertiesNotSatisfied ? d.propertiesNotSatisfied[0] : d;
    print('✘ ' + label + ' — ' + (f ? (f.propertyName || '') + ' ' + JSON.stringify(f.details ? f.details[0].operatorName : f.missingProperties) : e.message.slice(0, 80)));
  }
}
print('\n=== Валідація ===');
const u = db.users.findOne({ role: 'author' });
const base = { slug: 'test-post', content: 'Текст тестового поста достатньої довжини', author: { user_id: u._id, username: u.username },
  category: { category_id: ObjectId(), name: 'Двигун' }, tags: [], status: 'published', comments: [],
  statistics: { views: 0, likes: 0, dislikes: 0, comments_count: 0 }, created_at: new Date() };
tryInsert('заголовок з 2 символів', 'posts', { ...base, title: 'ОК' });
tryInsert('невідомий статус', 'posts', { ...base, title: 'Тест', status: 'hidden' });
tryInsert('slug з кирилицею', 'posts', { ...base, title: 'Тест', slug: 'тест' });
tryInsert('коментар зі статусом spam', 'posts', { ...base, title: 'Тест',
  comments: [{ comment_id: ObjectId(), author: { user_id: u._id, username: u.username }, text: 'спам', created_at: new Date(), status: 'spam' }] });
tryInsert('користувач з роллю guest', 'users', { username: 'guest1', email: 'g@x.ua', password_hash: 'x', role: 'guest',
  profile: { full_name: 'Гість' }, statistics: {}, created_at: new Date(), status: 'active' });
tryInsert('дубль логіна admin', 'users', { username: 'admin', email: 'a2@x.ua', password_hash: 'x', role: 'reader',
  profile: { full_name: 'Двійник' }, statistics: {}, created_at: new Date(), status: 'active' });
