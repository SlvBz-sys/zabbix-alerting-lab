# Email-уведомления через Exchange SMTP

## Медиатип `Exchange SMTP`

Создайте медиатип типа **Email** (пример имени — `Exchange SMTP`):

| Параметр | Значение |
| --- | --- |
| SMTP server | `192.0.2.25` (Exchange или SMTP relay) |
| SMTP port | `25` |
| SMTP helo | `zabbix.example.internal` |
| SMTP email (From) | `zabbix@example.internal` |
| Authentication | none (релей разрешён только с IP Zabbix-сервера) |
| Security | none (внутри доверенного сегмента) |
| Message format | HTML |

Если Exchange требует аутентификацию — включите username/password или
настройте отдельный receive connector, принимающий письма только с адреса
Zabbix-сервера. Пароль храните в менеджере секретов, не в заметках и не в git.

## Получатель

У пользователя `Admin` (или отдельной учётной записи `zabbix-alerts`) добавьте
медиа:

- тип — `Exchange SMTP`;
- send to — `it@example.internal`;
- severity — все;
- период — `1-7,00:00-24:00`.

> **Важно:** в Zabbix у медиа поле `active` инвертировано: `active=0` —
> **включено**, `active=1` — отключено. То же у действий: `status=0` — включено.

Старые тестовые медиатипы (например, с публичной почтой) лучше отключить, чтобы
не было дублей и лишних путей доставки.

## Проверка SMTP до Zabbix

С Zabbix-сервера убедитесь, что relay принимает письмо от имени
`zabbix@example.internal` в адрес получателя:

```bash
nc -v 192.0.2.25 25
EHLO zabbix.example.internal
MAIL FROM:<zabbix@example.internal>
RCPT TO:<it@example.internal>
DATA
Subject: zabbix smtp test

test
.
QUIT
```

Ответы `250` на `MAIL FROM` и `RCPT TO` — релей настроен. Если `550`/`554`,
проверьте receive connector и разрешённые IP.

## Проверка через Zabbix

1. Создайте временный триггер с тегом `scope=network` (например, на
   `icmppingloss` тестового адреса) и переведите его в PROBLEM.
2. Через API `alert.get` посмотрите строки по этому событию:

```json
{
  "jsonrpc": "2.0", "method": "alert.get",
  "params": {
    "output": "extend",
    "selectMediatypes": ["name"],
    "time_from": 1700000000
  },
  "auth": "<токен>", "id": 1
}
```

Ожидаемо: строка `Exchange SMTP` со статусом отправленного сообщения; письмо
приходит на `it@example.internal`.

## Грабли

| Симптом | Что проверить |
| --- | --- |
| `No message defined for media type` | В операции действия не заданы тема/текст (`default_msg=0`) или не выбраны шаблоны сообщения в медиатипе |
| `user media disabled` | У медиа стоит `active=1` — это отключено; нужно `active=0` |
| Письмо не уходит, в логе SMTP-ошибка | Доступность порта 25 с Zabbix-сервера, receive connector, разрешённые IP, корректность HELO/From |
| Письма уходят, но не доходят | Журнал Exchange / антиспам: домен отправителя, SPF, карантин |
| Дубли писем | Остались старые включённые медиатипы или две операции в действии |
