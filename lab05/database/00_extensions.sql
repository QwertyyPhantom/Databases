-- Розширення для моніторингу запитів (бібліотеку підключено в docker-compose.yml через shared_preload_libraries)
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;
