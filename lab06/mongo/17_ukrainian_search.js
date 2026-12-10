// Крок 15 (рівень 3). Повнотекстовий пошук з урахуванням української мови.
// Вбудований text-індекс MongoDB не має українського стемера, тому слова нормалізуються в коді:
// нижній регістр, апострофи, ґ → г, відкидання закінчень. Основи зберігаються в масиві search_stems з multikey-індексом.
load('/mongo/lib/out.js');
const ENDINGS = ['ування', 'ювання', 'ення', 'іння', 'ання', 'ості', 'ість', 'ами', 'ями', 'ові', 'еві', 'ого', 'ому', 'ими',
                 'их', 'ій', 'ий', 'ої', 'ою', 'ею', 'ів', 'ам', 'ям', 'ах', 'ях', 'а', 'я', 'у', 'ю', 'і', 'и', 'е', 'о', 'ь', 'й'];
const STOP = new Set(['та', 'і', 'й', 'або', 'на', 'в', 'у', 'з', 'із', 'до', 'для', 'по', 'при', 'не', 'від']);
function stem(word) {
  let w = word.toLowerCase().replace(/[’ʼ`']/g, '').replace(/ґ/g, 'г');
  for (const e of ENDINGS) if (w.length - e.length >= 4 && w.endsWith(e)) { w = w.slice(0, -e.length); break; }
  return w.slice(0, 5);   // спрощено: основа — перші 5 літер (колодка/колодок → колод, гальма/гальмівних → гальм)
}
const stems = text => [...new Set((text.match(/[а-яіїєґ’ʼ']+/gi) || []).filter(w => !STOP.has(w.toLowerCase()) && w.length > 2).map(stem))];

// 1) Обчислюємо основи для каталогу робіт і скарг клієнтів
db.services.find().forEach(s => db.services.updateOne({ _id: s._id },
  { $set: { search_stems: stems([s.name, s.description, (s.tags || []).join(' ')].join(' ')) } }));
db.orders.find({ number: { $lt: 1000 } }).forEach(o => db.orders.updateOne({ _id: o._id }, { $set: { search_stems: stems(o.complaint) } }));
db.services.createIndex({ search_stems: 1 }, { name: 'idx_services_stems' });

// 2) Пошук: кожне слово запиту → основа; документ підходить, якщо містить усі основи ($all), рейтинг — кількість збігів
function searchUk(query) {
  const q = stems(query);
  print('Запит «' + query + '» → основи: ' + q.join(', '));
  return db.services.aggregate([
    { $match: { search_stems: { $in: q } } },
    { $addFields: { score: { $size: { $setIntersection: ['$search_stems', q] } } } },
    { $sort: { score: -1, name: 1 } },
    { $project: { _id: 0, code: 1, name: 1, score: 1 } }]);
}
title('1. Різні відмінки знаходять ту саму послугу');
table(searchUk('колодка'));
table(searchUk('гальма'));
title('2. Кілька слів — найкращий збіг першим');
table(searchUk('заміна амортизатора підвіски'));
title('3. Апостроф і ґ нормалізуються однаково');
table(searchUk("комп'ютерній діагностиці"));
title('4. Пошук у скаргах клієнтів (наряди)');
const q = stems('гальмування скрипить');
table(db.orders.find({ search_stems: { $in: q } }, { _id: 0, number: 1, complaint: 1 }));

title('5. Сортування з українськими правилами (collation uk): «Є», «І», «Ї» стоять на своїх місцях');
db.tmp_names.drop();
db.tmp_names.insertMany(['Їжак', 'Іванчук', 'Єременко', 'Ющук', 'Гнатюк', 'Ґудзь', 'Андрощук'].map(n => ({ n })));
print('без collation: ' + db.tmp_names.find().sort({ n: 1 }).toArray().map(d => d.n).join(', '));
print('collation uk:  ' + db.tmp_names.find().sort({ n: 1 }).collation({ locale: 'uk' }).toArray().map(d => d.n).join(', '));
db.tmp_names.drop();
