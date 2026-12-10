// Крок 9 (рівень 2). Текстовий пошук з індексом типу text (з вагами полів)
load('/mongo/lib/out.js');
// Для української мови стемінгу в MongoDB немає, тому default_language: 'none' — слова індексуються без змін
db.services.createIndex({ name: 'text', description: 'text', tags: 'text' },
                        { name: 'txt_services', weights: { name: 10, tags: 5, description: 1 }, default_language: 'none' });

const search = s => db.services.find({ $text: { $search: s } }, { _id: 0, code: 1, name: 1, score: { $meta: 'textScore' } })
                               .sort({ score: { $meta: 'textScore' } });
title('1. Пошук за кількома словами (АБО): «гальмівних дисків»');
table(search('гальмівних дисків'), ['code', 'name', 'score']);
title('2. Фраза в лапках: «ременя газорозподільного»');
table(search('"ременя газорозподільного"'), ['code', 'name', 'score']);
title('3. Виключення слова (мінус): «заміна -гальмівних»');
table(search('заміна -гальмівних'), ['code', 'name', 'score']);
title('4. Обмеження: «колодка» не знаходить «колодок» — без стемінгу інші відмінки слова не збігаються');
table(search('колодка'), ['code', 'name', 'score']);
print('Рішення для українських словоформ — у кроці 17 (власна нормалізація слів).');
