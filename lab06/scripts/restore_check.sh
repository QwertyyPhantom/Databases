#!/usr/bin/env bash
# Перевірка копії: відновлення архіву в окрему базу autodrive_check і порівняння кількості документів.
# Запуск: bash scripts/restore_check.sh backups/autodrive_YYYYMMDD_HHMMSS.archive.gz
set -euo pipefail
cd "$(dirname "$0")/.."
file=$(basename "${1:?Вкажіть файл архіву}")
docker compose exec -T mongo1 mongorestore --quiet --gzip --archive="/backups/$file" \
  --nsFrom='autodrive.*' --nsTo='autodrive_check.*' --drop
docker compose exec -T mongo1 mongosh --quiet --eval '
  const a = db.getSiblingDB("autodrive"), b = db.getSiblingDB("autodrive_check");
  a.getCollectionInfos({ type: "collection" }).map(c => c.name).sort().forEach(n => {
    const x = a[n].countDocuments(), y = b[n].countDocuments();
    print(n.padEnd(16) + String(x).padStart(8) + String(y).padStart(8) + "   " + (x === y ? "збігається" : "РІЗНИЦЯ"));
  });
  print("Представлення в копії: " + b.getCollectionInfos({ type: "view" }).map(v => v.name).join(", "));'
