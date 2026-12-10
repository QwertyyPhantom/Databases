#!/bin/sh
# Виконується в контейнері backup: копія щодня о 02:00 і за запитом (файл /backups/.request від вебзастосунку).
# Формат -Fc (custom) — стиснений, відновлюється командою pg_restore. Зберігаються 7 останніх копій.
make_backup() {
    f="/backups/sto_$(date +%Y%m%d_%H%M%S).dump"
    if pg_dump -h db -U postgres -d sto -Fc -f "$f"; then
        echo "$(date '+%F %T') створено $f ($(du -h "$f" | cut -f1))"
        ls -1t /backups/sto_*.dump | tail -n +8 | xargs -r rm -f        # ротація
    else
        echo "$(date '+%F %T') ПОМИЛКА резервного копіювання"
    fi
}
echo "Сервіс резервного копіювання запущено"
last_day=""
while true; do
    if [ -f /backups/.request ]; then
        echo "$(date '+%F %T') запит від $(cat /backups/.request)"
        rm -f /backups/.request
        make_backup
    fi
    if [ "$(date +%H)" = "02" ] && [ "$(date +%F)" != "$last_day" ]; then
        last_day=$(date +%F)
        make_backup
    fi
    sleep 5
done
