#!/usr/bin/env bash
# Автоматизоване резервне копіювання БД autodrive: стиснений архів mongodump + експорт каталогу робіт у JSON.
# Зберігаються 7 останніх архівів. Для щоденного запуску додайте в crontab:
#   0 2 * * *  cd /шлях/до/lab06 && bash scripts/backup.sh >> backups/backup.log 2>&1
set -euo pipefail
cd "$(dirname "$0")/.."
stamp=$(date +%Y%m%d_%H%M%S)
docker compose exec -T mongo1 mongodump --quiet --db autodrive --gzip --archive="/backups/autodrive_$stamp.archive.gz"
docker compose exec -T mongo1 mongoexport --quiet --db autodrive --collection services --jsonArray --pretty \
  --out="/backups/services_$stamp.json"
# ротація: лишаємо 7 найновіших (виконується в контейнері, тому однаково працює на macOS, Linux і Windows)
docker compose exec -T mongo1 sh -c 'ls -1t /backups/autodrive_*.archive.gz | tail -n +8 | xargs -r rm -f'
echo "Створено копію $stamp:"
ls -lh backups/autodrive_$stamp.archive.gz backups/services_$stamp.json
