// Агрегаційні запити рівня 1: топ авторів, популярні рубрики, статистика коментарів
const pub = { $match: { status: 'published' } };
const show = (title, rows) => { print('\n=== ' + title + ' ==='); rows.forEach(r => print('  ' + Object.values(r).join('  |  '))); };

show('Топ-10 авторів за кількістю постів (логін | ім’я | постів | переглядів | сер. переглядів)', db.posts.aggregate([
  pub, { $group: { _id: '$author.username', name: { $first: '$author.full_name' }, posts: { $sum: 1 }, views: { $sum: '$statistics.views' } } },
  { $sort: { posts: -1, views: -1 } }, { $limit: 10 },
  { $project: { _id: 1, name: 1, posts: 1, views: 1, avg: { $round: [{ $divide: ['$views', '$posts'] }, 0] } } }]).toArray());

show('Популярні рубрики (рубрика | постів | переглядів | лайків)', db.posts.aggregate([
  pub, { $group: { _id: '$category.name', posts: { $sum: 1 }, views: { $sum: '$statistics.views' }, likes: { $sum: '$statistics.likes' } } },
  { $sort: { posts: -1, views: -1 } }]).toArray());

print('\n=== Статистика коментарів ===');
const cs = db.posts.aggregate([
  pub, { $project: { c: '$comments', n: { $size: '$comments' } } },
  { $group: { _id: null, total: { $sum: '$n' }, avg: { $avg: '$n' }, max: { $max: '$n' }, all: { $push: '$c' } } },
  { $project: { _id: 0, total: 1, avg: { $round: ['$avg', 2] }, max: 1, flat: { $reduce: { input: '$all', initialValue: [], in: { $concatArrays: ['$$value', '$$this'] } } } } },
  { $project: { total: 1,
      approved: { $size: { $filter: { input: '$flat', cond: { $eq: ['$$this.status', 'approved'] } } } },
      pending: { $size: { $filter: { input: '$flat', cond: { $eq: ['$$this.status', 'pending'] } } } },
      rejected: { $size: { $filter: { input: '$flat', cond: { $eq: ['$$this.status', 'rejected'] } } } },
      replies: { $size: { $filter: { input: '$flat', cond: { $ne: ['$$this.parent_id', null] } } } }, avg: 1, max: 1 } }]).next();
print('  усього ' + cs.total + ', схвалено ' + cs.approved + ', на модерації ' + cs.pending + ', відхилено ' + cs.rejected +
      ', відповідей на коментарі ' + cs.replies + ', у середньому на пост ' + cs.avg + ', максимум ' + cs.max);

show('Найактивніші коментатори ($unwind коментарів)', db.posts.aggregate([
  { $unwind: '$comments' }, { $group: { _id: '$comments.author.username', comments: { $sum: 1 } } },
  { $sort: { comments: -1 } }, { $limit: 5 }]).toArray());
