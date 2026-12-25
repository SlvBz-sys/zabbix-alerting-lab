# zabbix-alerting-lab

Уведомления и мониторинг доступности в **Zabbix 7.0**: доставка алертов по email
через Exchange SMTP и push через self-hosted **ntfy**, проверки доступности сети
(ICMP, DNS, HTTP/HTTPS) и контроль **UserGate UTM** по SNMP. Обезличенный разбор
реального внедрения: что настроить, как проверить и на какие грабли наступили.

> Уведомление — единственное, что видит администратор ночью и в отпуске.
> Поэтому здесь важна не галочка «медиатип создан», а проверенная сквозная цепочка:
> триггер → действие → email и push → recovery.

## Состав

| Файл | О чём |
| --- | --- |
| `docs/01-email-exchange.md` | Медиатип Email через Exchange SMTP, получатель, проверка доставки |
| `docs/02-ntfy.md` | Self-hosted ntfy: установка, ACL, токены, webhook-медиатип в Zabbix |
| `docs/03-network-availability.md` | Узел «шлюзы и интернет»: ICMP, TCP/HTTP, DNS и триггеры с тегом `scope=network` |
| `docs/04-usergate-snmp.md` | Мониторинг UserGate UTM по SNMP: OID, интерфейс, порог памяти, макросы, интерфейсные триггеры |
| `docs/05-actions-and-verification.md` | Действие для `scope=network`, recovery-операции, сквозная проверка и откат |
| `zabbix/ntfy-webhook.js` | Скрипт webhook-медиатипа `ntfy` (JSON в корень ntfy, приоритет по важности) |
| `config/ntfy/server.yml` | Пример конфигурации ntfy-сервера |
| `scripts/test-ntfy.sh` | Проверка публикации/чтения в ntfy из командной строки |

## Схема

```mermaid
flowchart LR
  TR["Триггеры Zabbix<br/>тег scope=network"] --> ACT["Действие<br/>Network alerts"]
  ACT --> EM["Email media type<br/>Exchange SMTP :25"]
  ACT --> NT["Webhook media type<br/>ntfy"]
  NT --> NTFY["ntfy server :2586<br/>topic zabbix-alerts"]
  NTFY --> PC["ntfy client<br/>Windows / phone"]
  EM --> MAIL["it@example.internal"]
  UG["UserGate UTM<br/>SNMP :161"] --> ZBX["Zabbix server 7.0"]
  GW["Шлюзы, DNS, HTTP/HTTPS"] --> ZBX
  ZBX --> TR
```

## Что понадобится

| Роль | Пример значения | Комментарий |
| --- | --- | --- |
| Zabbix server | `192.0.2.10` | Zabbix 7.0, веб-интерфейс `http://192.0.2.10/` |
| Exchange / SMTP relay | `192.0.2.25:25` | релей только для Zabbix-сервера |
| Домен и почта | `example.internal`, `zabbix@example.internal` | адрес отправителя и получатель `it@example.internal` |
| UserGate UTM | `192.0.2.254:161` | SNMP v2c, отвечает только на одном из интерфейсов |
| Внешний ориентир | `198.51.100.1` | публичный DNS/узел для проверки «есть ли интернет» |
| Внутренний DNS | `192.0.2.53` | контроллер домена / DNS |

Все адреса — из документационных диапазонов. Подставьте свои значения и не
публикуйте реальные учётные данные.

## Проверка в двух словах

1. `scripts/test-ntfy.sh --url http://127.0.0.1:2586 --topic zabbix-alerts` с токеном
   `NTFY_TOKEN` в окружении — должно вернуть `publish OK: HTTP 200`.
2. Создать временный триггер с тегом `scope=network` и спровоцировать его.
3. В `alert.get` (API) увидеть две строки: `Exchange SMTP` и `ntfy` со статусом
   отправки; письмо и push должны прийти. При восстановлении — ещё две строки
   с темой `[OK] ...`.
4. Временный триггер удалить, тестовые сообщения из кэша ntfy очистить.

## Границы

- Репозиторий не содержит экспорт шаблона `Template UserGate company` и
  корпоративных данных: только проверенные настройки, OID и последовательность
  шагов. Названия параметров сверяйте с вашей версией Zabbix.
- Пароли и токены в заметках и репозитории не храните: используйте менеджер
  секретов и параметры медиатипов.

## Лицензия

[MIT](LICENSE) © 2026 SlvBz
