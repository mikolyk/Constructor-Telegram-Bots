# Деплой на tg-bots.vfxalert.com (159.69.60.235)

Сервер продакшена vfxalert. На нём уже работает много чужих контейнеров,
поэтому правило одно: **мы трогаем только свой compose-проект
`constructor-telegram-bots`, свою папку `/www/tg-bots` и свой server block
в общем nginx**. Никаких `docker system prune`, `docker compose down` в чужих
папках и перезапусков чужих контейнеров.

## Что где лежит

- Репозиторий на сервере: `/www/tg-bots` (форк `mikolyk/Constructor-Telegram-Bots`)
- Compose-проект: `constructor-telegram-bots`
- Сеть приложения: `constructor-telegram-bots-net` (изолирована)
- Общая сеть vfxalert: в неё подключён только наш `nginx` с алиасом
  `tg-bots-web`, чтобы общий `site-nginx-1` мог проксировать на него трафик
- Порт приложения: `127.0.0.1:8000` (наружу не торчит)
- Публичный вход: общий `site-nginx-1` (порты 80/443) по `server_name
  tg-bots.vfxalert.com` (см. `nginx-tg-bots.conf`)

## Первичная настройка (уже сделана)

1. Клонировать форк и сабмодули:
   ```bash
   sudo -u mikolyuk git clone https://github.com/mikolyk/Constructor-Telegram-Bots.git /www/tg-bots
   cd /www/tg-bots
   git submodule update --init --recursive
   ```
2. Создать `.env` из `deploy/env.example`, заполнить секреты и токены.
   Для базового запуска нужны только `TELEGRAM_LOGIN_CLIENT_ID` и
   `TELEGRAM_LOGIN_CLIENT_SECRET` (BotFather → любой существующий бот →
   Login Widget; новый бот создавать не обязательно). `platform-bot`
   (оплата Telegram Stars / сервисные сообщения) по умолчанию выключен;
   чтобы включить его позже, задайте `PLATFORM_BOT_TELEGRAM_TOKEN` и
   запускайте compose с `--profile nginx --profile platform-bot`.
3. Создать каталоги: `mkdir -p logs sockets static media`.
4. Выпустить сертификат: `./deploy/issue-cert.sh`.
5. Добавить server block из `deploy/nginx-tg-bots.conf` в
   `/www/site/nginx-ssl.conf`, обязательно сделать бэкап и проверить:
   ```bash
   cp -a /www/site/nginx-ssl.conf /www/site/nginx-ssl.conf.bak.$(date +%F-%H%M%S)
   # дописать блок В КОНЕЦ файла (in-place, не заменяя inode)
   docker exec site-nginx-1 nginx -t
   docker exec site-nginx-1 nginx -s reload
   ```
   Если `nginx -t` не прошёл — вернуть бэкап и не делать reload.

## Обновление (штатный деплой)

```bash
cd /www/tg-bots
./deploy/update.sh
```

Скрипт делает `git pull --ff-only`, обновляет сабмодули, пересобирает и
перезапускает **только сервисы проекта `constructor-telegram-bots`**, затем
ждёт готовности приложения и проверяет, что ключевые сервисы запущены.
Флаг `--remove-orphans` действует только внутри нашего compose-проекта.

## Откат

```bash
cd /www/tg-bots
git log --oneline -5
git checkout <предыдущий_коммит>
git submodule update --init --recursive
docker compose --profile nginx up -d --build
```

Важно: откат кода не откатывает миграции БД. Если обновление содержит
несовместимые миграции, предпочтительнее восстановить дамп
`constructor-telegram-bots_postgres_data` (том нашего проекта).

## Безопасность

- Приложение по своей архитектуре требует Docker API (создаёт контейнеры
  hub-микросервисов). Чтобы не отдавать контейнерам хостовый
  `/var/run/docker.sock`, используется `tecnativa/docker-socket-proxy` с
  доступом только к containers/images/build. Настоящий сокет в контейнеры
  не монтируется (вместо него пустой файл `.docker-socket-disabled`).
- Прокси доступен только внутри сети `constructor-telegram-bots-net`.
- Наружу открыт только общий `site-nginx-1`.
