# Мониторинг практики 6

Отдельный Compose-проект `practice6-monitoring` наблюдает за существующим приложением из `C:/Dev_Ops_Project` и контейнерами Mattermost. Рабочие сети: `dev_ops_project_app_net` и `mattermost_migration_network`. Внешние сети должны существовать до запуска.

## Подготовка и запуск из PowerShell

В корне репозитория выполните:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\monitoring\prepare.ps1
docker compose --env-file monitoring/.env -f monitoring/docker-compose.monitoring.yml up -d
docker compose --env-file monitoring/.env -f monitoring/docker-compose.monitoring.yml ps
```

Скрипт подготовки сохраняет случайные пароли в игнорируемом `monitoring/.env`, создает в PostgreSQL приложения роль `exporter` с `pg_read_all_stats` и проверяет Compose и правила Prometheus. Данные приложения не меняются. Повторный запуск сохраняет те же пароли.

Исходные YAML-файлы находятся в `prometheus/` и `grafana/provisioning/`. Скрипт копирует их в отдельный том `practice6_monitoring_config`, который подключается только для чтения. Это позволяет передавать файлы через `docker cp`, в том числе из контейнерного runner: bind mounts из его рабочего каталога недоступны Docker daemon на Windows-хосте. После изменения YAML повторите подготовку. Для загрузки обновленного конфига Prometheus используется HTTP POST `http://localhost:9090/-/reload`.

## Что проверяем

- Prometheus: `http://localhost:9090/targets`. Четыре job: prometheus, node, cadvisor и postgres.
- Grafana: `http://localhost:3000`. Пользователь `admin`; пароль задан полем `GRAFANA_PASSWORD` в локальном `.env`.
- `pg_up{job="postgres"}` должен быть равен 1. Доступность HTTP endpoint экспортера (`up`) и доступность самой базы (`pg_up`) проверяются отдельно.
- Показатели node_exporter относятся к Linux-среде Docker Desktop, а не к Windows-хосту.
- В нашей среде Docker Desktop раздел данных Linux смонтирован в `/var/lib`; алерт свободного места учитывает этот раздел и обычный корневой раздел `/` для Linux-хостов.
- cAdvisor используется в версии `ghcr.io/google/cadvisor:0.55.1` с поддержкой современного Docker. У экспортеров нет опубликованных портов.

История Prometheus и данные Grafana хранятся в именованных томах. Prometheus собирает метрики каждые 15 секунд и хранит их 15 дней. Data source Grafana с UID `prometheus` задается файлом provisioning.

## Дашборды и оповещения

Три дашборда хранятся в `grafana/dashboards/` и загружаются файловым провайдером Grafana. Это Node Exporter Full (1860), Cadvisor exporter (14282) и адаптированный PostgreSQL Database (9628). Указанный в задании ID 11003 относится к Metasploit dashboard, поэтому для cAdvisor использован 14282. Панели PostgreSQL адаптированы к Docker: фильтры Kubernetes удалены, старые singlestat заменены на stat.

В интерфейсе Grafana созданы правила `PostgresDown` (`pg_up < 1`) и `MonitoringTargetDown` (`up < 1`), группа `monitoring`, интервал 10 секунд и pending 1 минута. Получатель `mattermost-ops` использует Slack-совместимый Incoming Webhook Mattermost. Секретный URL задаётся только в Grafana; настройки и правила сохраняются в её томе. Живая остановка и восстановление БД приложения подтверждены сообщениями FIRING и RESOLVED в `ops-alerts`.

## GitHub Actions на контейнерном runner

Один раз перед запуском workflow скопируйте уже созданный локальный `.env` в постоянный том зарегистрированного runner:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\monitoring\configure-runner.ps1
```

Файл `/runner/.monitoring/monitoring.env` имеет права 0600, находится вне checkout и не попадает в Git или вывод команд. Пароли существующего стенда сохраняются. Workflow не создаёт заново роль exporter: она подготавливается `prepare.ps1` на исходном стенде.

Workflow `.github/workflows/monitoring.yml` запускается при push в `monitoring`. Он использует существующий runner `syspulse-lab`, устанавливает Compose 5.1.2 с проверкой закреплённого SHA256 и использует Node 24, поставляемый runner. Из контейнера runner опубликованные интерфейсы доступны через `host.docker.internal`.

`validate.sh` проверяет external-сети, Compose, три JSON-дашборда и Prometheus с шестью файловыми правилами в отдельном временном томе. Рабочая конфигурация в этой фазе не меняется. Только после успеха `deploy.sh` публикует проверенные файлы в рабочий том, выполняет `up -d --remove-orphans` и HTTP POST reload Prometheus. `verify.mjs` загружает provider дашбордов и проверяет четыре UP-цели, `pg_up = 1`, healthy Grafana, три дашборда, оба правила Normal, контейнеры приложения и Mattermost и дисковые метрики Linux. `cleanup.sh` удаляет только временный том кандидата. Именованные тома данных сохраняются.

Для проверки идемпотентности повторно запустите тот же workflow через Re-run all jobs. Конфигурация не создаёт дубликаты источника и дашбордов. Контейнеры с неизменённой конфигурацией сохраняют идентификаторы.

Grafana 11 читает список файловых провайдеров при старте. `common.sh` вычисляет SHA256 файлов provisioning и передаёт его в метку контейнера Grafana. Изменение провайдеров вызывает её пересоздание с сохранением тома данных; повторный деплой тех же файлов контейнер не пересоздаёт. Верификация проверяет не только наличие дашбордов, но и точное имя исходного JSON в `meta.provisionedExternalId` для каждого из трёх UID. При `allowUiUpdates: true` поле `meta.provisioned` в Grafana 11 остаётся false, поэтому оно не используется как признак файлового происхождения.
