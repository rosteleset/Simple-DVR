# Установка Sesame DVR Trial

Trial/evaluation установка использует `bootstrap-trial-install.sh` только как
удобный wrapper над protected bootstrap. Несмотря на слово `trial` в URL,
инсталлятор выбирает текущий `protected/release` artifact из:

```text
https://license.sesameware.com/sesame-dvr-artifacts/protected/index.json
```

Отдельный `/sesame-dvr-artifacts/trial/` registry для этой команды не нужен.

## Требования к серверу

Поддерживаются:

- Ubuntu 22.04 / 24.04 / 26.04 или Debian 12 / 13;
- архитектура `amd64 / x86_64`;
- `systemd`;
- доступ `sudo`;
- исходящий HTTPS-доступ к:
  - `https://license.sesameware.com`;
  - `https://license-2.sesameware.com`.

Для публичной публикации:

- открытый входящий TCP `80`;
- для HTTPS/Let's Encrypt также TCP `443`;
- DNS A/AAAA запись домена должна указывать на этот сервер до запуска установки.

Nginx ставится и настраивается самим инсталлятором. Отдельно готовить nginx не
нужно. Если nginx уже установлен и содержит пользовательские сайты, инсталлятор
не должен перезаписывать чужие site-файлы: укажите явный
`--publish-server-name <domain>`, чтобы Sesame DVR получил отдельный managed
site.

## Установка с публичным HTTPS

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- \
      --license-key SDVR-TRIAL-DTAQC-CCDR6-GTZB4-QEH3J \
      --locale ru \
      --publish-service \
      --publish-server-name dvr.example.com \
      --publish-acme \
      --acme-email admin@example.com
```

Замените:

- `dvr.example.com` на ваш домен;
- `admin@example.com` на email администратора для Let's Encrypt.

## Установка с публичным HTTP без сертификата

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- \
      --license-key SDVR-TRIAL-DTAQC-CCDR6-GTZB4-QEH3J \
      --locale ru \
      --publish-service \
      --publish-server-name dvr.example.com
```

Параметр `--locale` задаёт начальный язык web-интерфейса в `config.json`
через поле `interfaceLanguage`. Если параметр не передан, используется default
Sesame DVR. Поддерживаются языки: `ru`, `en`, `de`, `fr`, `es`, `it`, `pt`,
`bg`, `pl`, `zh`, `ja`, `ko`, `ar`, `hy`.

## Что делает инсталлятор

Инсталлятор:

- устанавливает зависимости;
- устанавливает Sesame DVR как `systemd` service;
- активирует лицензию через license server;
- создаёт default DVR root `/var/dvr`;
- устанавливает `nginx` для публичного доступа;
- проксирует приложение на внутренний `127.0.0.1:3000`;
- отдаёт DVR-сегменты через nginx напрямую с диска:
  - default layout `/dvr/<camera>/...` из `/var/dvr/segments`;
  - MultiVolume layout `/dvr/v/<volume_id>/<camera>/...` из настроенных
    storage volumes;
- при `--publish-acme` выпускает Let's Encrypt сертификат через `certbot`;
- устанавливает support tools: `sesame-dvr-update`, `sesame-dvr-repair`,
  `sesame-dvr-license`, `sesame-dvr-storage`,
  `sesame-dvr-support-diagnostics`, `sesame-dvr-offline-install`;
- генерирует management token и выводит ссылку для первого входа.

## Первый вход

В конце установки будет напечатана ссылка вида:

```text
https://dvr.example.com/admin?token=...
```

Откройте её в браузере. `token=...` даёт bootstrap-доступ к management UI и
позволяет задать постоянный пароль панели. Если UI запросит пароль при
локальном доступе или при уже переданном management token, временный пароль:

```text
admin / admin
```

После первого входа интерфейс потребует сменить пароль администратора; новый
пароль не может быть `admin`.
Ссылку с `token=...` считайте секретной: она даёт bootstrap-доступ к
management UI.

## Важные пути

- приложение: `/opt/sesame-dvr/current`;
- конфигурация: `/var/lib/sesame-dvr/config.json`;
- license state: `/var/lib/sesame-dvr/license.json`;
- env/token: `/var/lib/sesame-dvr/sesame-dvr.env`;
- default архив видео: `/var/dvr/segments`;
- preview cache: `/var/dvr/previews`;
- ONVIF events: `/var/dvr/onvif-events`;
- дополнительные MultiVolume roots: задаются в `Настройки -> Тома хранения`;
- nginx site: `/etc/nginx/sites-available/sesame-dvr.conf`.

## Проверка

```bash
sudo systemctl status sesame-dvr --no-pager
sudo systemctl status nginx --no-pager
sudo nginx -t
sudo sesame-dvr-license status
sudo sesame-dvr-storage smoke
```

Для HTTPS:

```bash
sudo certbot certificates
```

## Обновление

```bash
sudo sesame-dvr-update
```

Если публичный доступ был настроен инсталлятором, updater автоматически
обновляет managed nginx site вместе с приложением, включая новые location'ы для
MultiVolume архива `/dvr/v/...`.

## Если установка не открывается снаружи

Проверьте:

- DNS домена указывает на IP сервера;
- firewall/cloud security group пропускает TCP `80` и `443`;
- `nginx -t` проходит без ошибок;
- `systemctl status sesame-dvr nginx` показывает active;
- playlist открывается, а segment URL из него возвращает `200 OK`.

## Что читать дальше

- руководство пользователя: `docs/sesame-dvr-user-guide.ru.md`;
- настройка SingleVolume/MultiVolume хранилища:
  `docs/dvr-storage-configuration.ru.md`;
- описание продукта: `docs/PRODUCT-DESCRIPTION.ru.md`.
