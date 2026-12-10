# ЛР4. Інформаційна система СТО «АвтоДрайв»

Козачук Максим, ІПЗ-31. PostgreSQL 17 + консольний застосунок + вебзастосунок (FastAPI) + REST API.

## Запуск

Потрібен лише Docker Desktop (Windows, macOS Intel / Apple Silicon, Linux).

```bash
docker compose up -d --build
```

| Що | Адреса / команда |
|---|---|
| Вебзастосунок | http://localhost:8000 |
| Документація API (Swagger) | http://localhost:8000/docs |
| Консольний застосунок | `docker compose run --rm console` |
| psql | `docker compose exec db psql -U postgres -d sto` |
| PostgreSQL з комп'ютера (DBeaver тощо) | `localhost:5434`, користувач і пароль `postgres` |

Облікові записи:

| Логін | Пароль | Роль |
|---|---|---|
| `admin` | `admin123` | адміністратор |
| `savchuk`, `levchuk` | `manager123` | менеджер |
| `danyliuk`, `hnatiuk` та інші майстри | `mechanic123` | майстер |

## Запити

```bash
docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/queries.sql     # рівень 1
docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/analytics.sql   # аналітика
docker compose exec db psql -U postgres -d sto -f /docker-entrypoint-initdb.d/queries/explain.sql     # індекси
```

## Резервні копії

Резервні копії зберігаються в папці `backups/`. Їх створює:

- контейнер `backup` автоматично щодня о 02:00;
- кнопка на сторінці «Резервні копії» у вебзастосунку;
- скрипт: `bash scripts/backup.sh`.

Перевірка відновлення: `bash scripts/restore.sh backups/<файл>.dump`.

## Повторна ініціалізація бази

```bash
docker compose down -v && docker compose up -d --build
```

## Структура

```
database/        01–06: схема, процедури, тригери, представлення, індекси, дані; queries/ — запити
console/         консольний застосунок (Python, psycopg 3)
web/app/         вебзастосунок: views.py (сторінки), api.py (REST), reports.py (Excel/PDF), auth.py, validation.py
scripts/         резервне копіювання й відновлення
docs/            звіт, логічна схема, ER-діаграма, скріншоти
```
