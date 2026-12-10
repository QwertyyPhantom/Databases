# ЛР5. Керування БД, оптимізація продуктивності та автоматизація — СТО «АвтоДрайв»

Козачук Максим, ІПЗ-31. Звіт — `lab05-report.md`.

## Запуск (потрібен лише Docker)

```bash
docker compose up -d
docker compose exec db psql -U postgres -d sto -f /sql/01_bulk_data.sql
docker compose exec db psql -U postgres -d sto -f /sql/02_explain_before.sql
# … далі файли з папки sql/ за номерами
```

Скрипти: `bash scripts/backup.sh`, `bash scripts/restore_check.sh backups/<файл>.dump`,
`bash scripts/maintenance.sh`, `bash scripts/monitor.sh`.

Повторити роботу з нуля: `docker compose down -v && docker compose up -d`.
