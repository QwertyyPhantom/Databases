// Ініціалізація набору реплік sto-rs. mongo1 має найвищий пріоритет, тому за нормальної роботи є основним (PRIMARY).
try {
  rs.status();
  print('Набір реплік уже ініціалізовано');
} catch (e) {
  rs.initiate({
    _id: 'sto-rs',
    members: [
      { _id: 0, host: 'mongo1:27017', priority: 2 },
      { _id: 1, host: 'mongo2:27017', priority: 1 },
      { _id: 2, host: 'mongo3:27017', priority: 1 }
    ]
  });
  while (!db.hello().isWritablePrimary) sleep(500);
  print('Набір реплік sto-rs створено, основний вузол: ' + db.hello().primary);
}
