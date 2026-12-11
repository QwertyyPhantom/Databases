# ЛР7. «Журнал АвтоДрайв» — блог СТО на MongoDB

Козачук Максим, ІПЗ-31. Звіт — `lab07-report.md`; схема — `docs/schema.md`; порівняння з PostgreSQL — `docs/comparison.md`.

## Запуск (потрібен лише Docker)

```bash
docker compose up -d --build
docker compose exec web python -m app.seed        # колекції з валідацією, індекси, тестові дані
```

| Що | Адреса / команда |
|---|---|
| Вебзастосунок | http://localhost:8001 |
| REST API (Swagger) | http://localhost:8001/docs |
| mongosh | `docker compose exec mongo mongosh autodrive_blog` |
| Скрипти запитів | `docker compose exec mongo mongosh autodrive_blog --quiet -f /mongo/02_aggregations.js` (01–04) |
| Тест кешу | `docker compose exec web python /srv/compare/cache_bench.py` |
| Порівняння з PostgreSQL | `docker compose exec web python /srv/compare/benchmark.py` |
| MongoDB Compass | `mongodb://localhost:27021/?directConnection=true` |

Демо-облікові записи (пароль `drive2026`): `moder_levchuk` — адміністратор, `hnatiuk` — автор, `m_shevchuk` — читач.
Мапа використовує тайли OpenStreetMap, тому для неї потрібен інтернет.
