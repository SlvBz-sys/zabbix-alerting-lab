# Push-уведомления через self-hosted ntfy

Почему ntfy: лёгкий push-сервер без внешних зависимостей, работает внутри
периметра, клиенты есть для Windows, Android и Linux, сообщение можно
опубликовать обычным HTTP POST. В лаборатории ntfy живёт на том же хосте, что и
Zabbix-сервер, и слушает порт `2586`.

## Установка и конфигурация сервера

```bash
sudo apt-get update
sudo apt-get install -y ntfy     # пакет из репозитория дистрибутива; проверьте версию
```

Конфигурация `/etc/ntfy/server.yml` (пример — в `config/ntfy/server.yml`):

```yaml
base-url: "http://192.0.2.10:2586"
listen-http: ":2586"
cache-file: "/var/lib/ntfy/cache.db"
cache-duration: "48h"
auth-file: "/var/lib/ntfy/user.db"
auth-default-access: "deny-all"
behind-proxy: false
enable-signup: false
attachment-cache-dir: "/var/lib/ntfy/attachments"
```

Права: каталог `/var/lib/ntfy` принадлежит пользователю сервиса (`_ntfy`),
конфиг — `root:_ntfy` с режимом `640`. После правок — `systemctl restart ntfy`
и проверка `curl http://127.0.0.1:2586/v1/health` → `{"healthy":true}`.

`auth-default-access: deny-all` означает, что без явного ACL никто ничего не
увидит. Это правильный режим по умолчанию.

## Пользователи, права и токены

Нужны две роли:

- `zabbix` — публикация (write-only) в топик `zabbix-alerts` + токен для Zabbix;
- `monitor` — чтение (read-only) этого топика для устройств.

Пароли задаются через переменную окружения, чтобы не попали в shell history;
сами пароли и токены храните в менеджере секретов.

```bash
# zabbix: только запись в топик
sudo -u _ntfy env NTFY_PASSWORD='<пароль zabbix>' ntfy user add --role=user zabbix
sudo -u _ntfy ntfy access zabbix zabbix-alerts wo
sudo -u _ntfy ntfy token add zabbix          # выводит токен tk_... — сохранить в менеджер секретов

# monitor: только чтение топика
sudo -u _ntfy env NTFY_PASSWORD='<пароль monitor>' ntfy user add --role=user monitor
sudo -u _ntfy ntfy access monitor zabbix-alerts ro
```

Проверка публикации и чтения:

```bash
NTFY_TOKEN='<токен zabbix>' scripts/test-ntfy.sh \
  --url http://127.0.0.1:2586 --topic zabbix-alerts

NTFY_TOKEN='<токен zabbix>' NTFY_USER=monitor NTFY_PASS='<пароль monitor>' \
  scripts/test-ntfy.sh --url http://127.0.0.1:2586 --topic zabbix-alerts --read
```

Вручную то же самое:

```bash
curl -X POST -H "Authorization: Bearer <токен zabbix>" \
  -H "Content-Type: application/json" \
  -d '{"topic":"zabbix-alerts","title":"Test","message":"Hello","priority":3,"tags":["zabbix"]}' \
  http://127.0.0.1:2586/

curl -u monitor:<пароль monitor> \
  "http://127.0.0.1:2586/zabbix-alerts/json?poll=1&since=5m"
```

> JSON публикуется POST-ом на **корень** URL (`/`) с полем `topic` в теле.
> POST на `/zabbix-alerts` без поля `topic` работает иначе: JSON сохранится как
> текст сообщения. Это главная причина «уведомление пришло, но без заголовка».

## Webhook-медиатип в Zabbix

Создайте медиатип типа **Webhook** (имя, например, `ntfy`), таймаут 10 с,
следующие параметры и скрипт из `zabbix/ntfy-webhook.js`:

| Параметр | Значение |
| --- | --- |
| `url` | `http://127.0.0.1:2586/` |
| `topic` | `zabbix-alerts` |
| `token` | `<токен zabbix>` (макрос медиатипа или секрет) |
| `subject` | `{ALERT.SUBJECT}` |
| `message` | `{ALERT.MESSAGE}` |
| `severity` | `{EVENT.SEVERITY}` |
| `zabbix_url` | `http://192.0.2.10/` |

Скрипт:

- формирует JSON с `topic`, `title`, `message`, `priority`, `tags`, ссылкой
  `click` и кнопкой «Open Zabbix»;
- выставляет приоритет по важности: disaster → 5, high → 4, average/warning → 3,
  information → 2; для recovery-сообщения (`[OK] ...`) — 2 и тег `ok`;
- добавляет заголовок `Authorization: Bearer <token>`, если параметр `token` задан;
- проверяет HTTP-код ответа: всё, кроме `200`, выбрасывает ошибку (она попадёт
  в лог доставки Zabbix).

Затем добавьте медиа `ntfy` пользователю `Admin` (send to: `zabbix-alerts`,
все важности, период `1-7,00:00-24:00`).

## Клиенты

- **Windows:** ntfy CLI + всплывающие уведомления через BurntToast (PowerShell)
  или приложение ntfy; подписка на топик `zabbix-alerts` пользователем `monitor`.
- **Android/iOS:** приложение ntfy с тем же топиком и пользователем `monitor`.
- **Проверка:** отправить тест из `scripts/test-ntfy.sh` — уведомление должно
  появиться на устройстве.

Не публикуйте топик в интернет без TLS и reverse proxy: `http://` допустим
только во внутренней сети. Для уведомлений вне офиса используйте VPN или
публичный ntfy с TLS и авторизацией.
