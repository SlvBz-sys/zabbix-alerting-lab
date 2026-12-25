# Действие для уведомлений, сквозная проверка и откат

## 1. Действие `Network alerts`

| Поле | Значение |
| --- | --- |
| Name | `Network alerts` |
| Event source | Triggers |
| Status | Enabled (`status=0`) |
| Default operation step duration | `1h` |
| Условие | Event tag value: `scope` = `network` |
| Операции проблемы | шаг 1: Email (`Exchange SMTP`) → получатель; шаг 1: Webhook (`ntfy`) → send to `zabbix-alerts` |
| Recovery-операции | Email + Webhook с темой `[OK] {HOST.NAME}: {EVENT.NAME}` |
| Default message | `default_msg=0` (использовать тему и текст ниже) |

Тема:

```text
[{EVENT.SEVERITY}] {HOST.NAME}: {EVENT.NAME}
```

Текст:

```text
Время: {EVENT.DATE} {EVENT.TIME}
Хост: {HOST.NAME}
Триггер: {EVENT.NAME}
Важность: {EVENT.SEVERITY}
Событие: {EVENT.ID}
```

Recovery-операции с такой же темой/текстом (важно: `default_msg=0`, иначе
Zabbix выдаст `No message defined for media type`). Сейчас в действие попадают
триггеры доступности (`scope=network`), триггеры MikroTik из шаблона (ICMP/SNMP
и т.п.) и интерфейсные триггеры UserGate с тегом `scope=network`.

## 2. Сквозная проверка

1. Создайте **временный** триггер на тестовом элементе с тегом `scope=network`
   (например, `icmppingloss` до заведомо недоступного адреса из
   документационного диапазона) и переведите его в PROBLEM.
2. Через API `alert.get` проверьте, что появились две строки:
   - `Exchange SMTP` — письмо отправлено;
   - `ntfy` — webhook отправлен.
3. Убедитесь, что письмо пришло на почту, а push — на устройство/в клиент ntfy.
4. Верните триггер в OK: должны появиться ещё две строки с темой `[OK] ...`.
5. Удалите временный триггер; тестовые сообщения из кэша ntfy очистите (остановить
   ntfy, удалить `/var/lib/ntfy/cache.db`, запустить снова).

Проверка без триггера — только доставка в ntfy:

```bash
NTFY_TOKEN='<токен zabbix>' scripts/test-ntfy.sh \
  --url http://127.0.0.1:2586 --topic zabbix-alerts
```

## 3. Если не сработало

| Симптом | Куда смотреть |
| --- | --- |
| `No message defined for media type` | В операции не заданы тема/текст (`default_msg=0`) или шаблоны в медиатипе |
| `user media disabled` | У медиа `active=1` — это отключено; нужно `active=0` |
| `alert.get` пуст | Триггер без тега `scope=network`, условие действия не совпадает, действие отключено (`status=1`) |
| Email не уходит | SMTP relay, порт 25 с Zabbix-сервера, receive connector, HELO/From |
| ntfy пуст, ошибок нет | Проверьте `curl http://127.0.0.1:2586/v1/health`, `systemctl status ntfy`, что порт 2586 слушается (`ss -ltnp`) |
| ntfy отвечает 403/401 | Токен, права `zabbix` на топик (`wo`), `auth-default-access: deny-all` |
| Сообщение в ntfy без заголовка | POST отправлен на `/zabbix-alerts` вместо корня `/` с полем `topic` |
| Уведомления не приходят при обрыве интернета | Self-hosted ntfy живёт в LAN: вне офиса нужен VPN или публичный ntfy с TLS |
| Нет данных UserGate после включения | IP SNMP-интерфейса, `snmpget` с Zabbix-сервера, community |

## 4. Откат

- Отключить действие `Network alerts` (`status=1`).
- Отключить медиатипы `Exchange SMTP` и `ntfy`.
- `systemctl disable --now ntfy`; удалить задачу/клиент ntfy на рабочих местах.
- На UserGate вернуть исходные настройки SNMP/интерфейса, если они менялись.
