# Установка Sesame DVR Trial

## Требования к серверу

Поддерживаются:

- Ubuntu 22.04 / 24.04 или Debian 12 / 13;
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

## Установка с публичным HTTPS

```bash
curl -fsSL https://license.sesameware.com/sesame-dvr-artifacts/bootstrap-trial-install.sh \
  | sudo bash -s -- \
      --license-key SDVR-TRIAL-DTAQC-CCDR6-GTZB4-QEH3J \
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
      --publish-service \
      --publish-server-name dvr.example.com
```

## Что делает инсталлятор

Инсталлятор:

- устанавливает зависимости;
- устанавливает Sesame DVR как `systemd` service;
- активирует лицензию через license server;
- устанавливает `nginx` для публичного доступа;
- проксирует приложение на внутренний `127.0.0.1:3000`;
- отдаёт HLS-сегменты через nginx напрямую из `/var/dvr/segments`;
- при `--publish-acme` выпускает Let's Encrypt сертификат через `certbot`;
- генерирует management token и выводит ссылку для первого входа.

## Первый вход

В конце установки будет напечатана ссылка вида:

```text
https://dvr.example.com/admin?token=...
```

Откройте её в браузере. Если UI запросит логин, используйте:

```text
admin / admin
```

После первого входа интерфейс потребует сменить пароль администратора.

## Важные пути

- приложение: `/opt/sesame-dvr/current`;
- конфигурация: `/var/lib/sesame-dvr/config.json`;
- license state: `/var/lib/sesame-dvr/license.json`;
- env/token: `/var/lib/sesame-dvr/sesame-dvr.env`;
- архив видео: `/var/dvr/segments`;
- nginx site: `/etc/nginx/sites-available/sesame-dvr.conf`.

## Проверка

```bash
sudo systemctl status sesame-dvr --no-pager
sudo systemctl status nginx --no-pager
sudo nginx -t
sudo sesame-dvr-license status
```

Для HTTPS:

```bash
sudo certbot certificates
```

## Обновление

```bash
sudo sesame-dvr-update
```

## Если установка не открывается снаружи

Проверьте:

- DNS домена указывает на IP сервера;
- firewall/cloud security group пропускает TCP `80` и `443`;
- `nginx -t` проходит без ошибок;
- `systemctl status sesame-dvr nginx` показывает active.
