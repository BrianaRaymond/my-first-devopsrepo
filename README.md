# SysPulse Debian package pipeline

Практическая работа 5: сборка программы на Go, упаковка в `.deb`, публикация в Nexus APT и проверка установки в чистом контейнере Ubuntu 22.04.

## Программа

`syspulse` выводит сведения из `/proc`: uptime, load average и память. Команда `syspulse --version` показывает версию из константы `Version` в `main.go`. Эту же версию использует пакет.

## Окружение

Nexus и self-hosted Linux runner запускаются через Docker Compose:

```powershell
docker compose -f infra/compose.yaml up -d nexus
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\register-runner.ps1
```

Скрипт регистрации использует сохранённый вход `BrianaRaymond` в Git Credential Manager. Он запрашивает временный токен регистрации и передаёт его контейнеру через stdin. Токены GitHub в файлы проекта не записываются.

Веб-интерфейс Nexus доступен на `http://localhost:18181`. В Docker-сети `syspulse-lab` runner обращается к `http://syspulse-nexus:8081`.

В Nexus необходим APT hosted репозиторий `syspulse` с distribution `stable`, компонентом `main`, политикой `Allow redeploy` и ключом подписи. Пользователь `deployer` должен иметь права `add`, `edit`, `browse` и `read` на этот репозиторий, а также `nx-component-upload`.

## Настройки GitHub

Repository secrets:

| Имя | Значение |
| --- | --- |
| `NEXUS_HOST` | `syspulse-nexus` |
| `NEXUS_USER` | `deployer` |
| `NEXUS_PASSWORD` | Пароль пользователя Nexus |

Repository variable `VERIFY_DOCKER_NETWORK` должна иметь значение `syspulse-lab`.

## Этапы workflow

Workflow `.github/workflows/publish-deb.yml` запускается при push в `release`. Метки исполнителя: `self-hosted`, `Linux`, `X64`, `syspulse-lab`.

1. `scripts/build.sh` собирает статический бинарник `linux/amd64` с `CGO_ENABLED=0`.
2. `scripts/package.sh` извлекает версию из `main.go` и создаёт `dist/syspulse_<версия>_amd64.deb`. Бинарник устанавливается в `/usr/bin/syspulse`. Внешние библиотеки для статического бинарника не требуются.
3. `scripts/publish.sh` публикует `.deb` HTTP POST-запросом на корень APT hosted репозитория Nexus и ожидает появления подписанных метаданных с SHA256 загруженного пакета. Это учитывает асинхронное обновление APT индекса Nexus и повторную публикацию одной версии.
4. `scripts/verify.sh` запускает новый `ubuntu:22.04`, подключает репозиторий с `signed-by`, обновляет его APT индекс, устанавливает точную версию пакета через `apt` и проверяет версию и запуск программы. Обновляется только индекс Nexus: статическому пакету не нужны дополнительные зависимости Ubuntu.
5. `.deb`, сведения о пакете и лог проверки сохраняются как артефакт GitHub Actions на 7 дней.

APT получает учётные данные через файл `/etc/apt/auth.conf.d/syspulse.conf` с правами `0600` внутри одноразового контейнера. Пароль для этого формата не должен содержать пробельные символы. Значения учётных данных не выводятся скриптами.

Публичный ключ находится в `infra/syspulse-archive-keyring.asc`. Отпечаток: `6D60 E585 F046 67E0 0645 A4A9 F6EA FD89 F9B5 18E6`. Закрытый ключ хранится вне Git-репозитория.

## Повторный запуск

Политика Nexus `Allow redeploy` позволяет повторно опубликовать ту же версию пакета. Каждый шаг проверки установки использует новый контейнер, удаляемый после завершения. Для проверки повторяемости можно повторно запустить завершённый workflow через `Re-run all jobs`.

## Документация

- [APT в Nexus Repository](https://help.sonatype.com/en/apt-repositories.html)
- [Подключение self-hosted runner](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners)
