#!/usr/bin/env bash
# Моніторинг продуктивності БД СТО: використання індексів, послідовні сканування, кеш, повільні запити.
# Запуск з папки лабораторної:  bash scripts/monitor.sh
set -euo pipefail
cd "$(dirname "$0")/.."
echo "Звіт моніторингу БД sto — $(date '+%d.%m.%Y %H:%M:%S')"
docker compose exec -T db psql -U postgres -d sto -f /sql/15_monitoring.sql
