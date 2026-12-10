# ЛР6. MongoDB — СТО «АвтоДрайв»

Козачук Максим, ІПЗ-31. Звіт — `lab06-report.md`, порівняльний аналіз — `docs/comparison.md`.

## Запуск (потрібен лише Docker)

```bash
docker compose up -d                       # три вузли набору реплік sto-rs + автоматична ініціалізація
docker compose exec mongo1 mongosh autodrive --quiet -f /mongo/01_create.js
# … далі скрипти з папки mongo/ за номерами (01–17)
docker compose exec mongo1 mongosh "mongodb://mongo1,mongo2,mongo3/autodrive?replicaSet=sto-rs" --quiet -f /mongo/18_replication.js
bash scripts/backup.sh
bash scripts/restore_check.sh backups/<файл>.archive.gz
```

MongoDB Compass: `mongodb://localhost:27020/?directConnection=true`.
Повторити з нуля: `docker compose down -v && docker compose up -d`.
