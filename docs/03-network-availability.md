# Мониторинг доступности сети: шлюзы, DNS, HTTP/HTTPS

Цель — быстро отвечать на вопросы «интернет упал или только один сервис?»,
«доступен ли шлюз?», «резолвится ли имя?», «не оборвалось ли соединение через
UserGate?». Все проверки нетяжёлые и идут с интервалом 10 секунд.

## Узел `Net-Gateways-Internet`

Создайте хост `Net-Gateways-Internet` в группе `Routers` с интерфейсом
**Zabbix agent** на `127.0.0.1`. Агент на нём не нужен: интерфейс служит
контейнером для simple-check элементов (простые проверки выполняет сам
Zabbix-сервер или прокси).

| Элемент (simple check) | Что проверяет | Интервал |
| --- | --- | --- |
| `icmpping[192.0.2.254]`, `icmppingloss[192.0.2.254]`, `icmppingsec[192.0.2.254]` | ICMP до шлюза/UserGate | 10 с |
| `icmpping[198.51.100.1]`, `icmppingloss[198.51.100.1]`, `icmppingsec[198.51.100.1]` | внешний ориентир (публичный DNS) | 10 с |
| `net.tcp.service[https,example.org,443]` | HTTPS до внешнего сайта через шлюз | 10 с |
| `net.tcp.service[http,example.org,80]` | HTTP до внешнего сайта через шлюз | 10 с |

Адреса и домены — примеры. Для внешнего ориентира берите стабильный публичный
адрес (например, публичный DNS), а для HTTP/HTTPS — сайт, который должен
открываться из вашей сети.

## DNS-проверка

Элемент создаётся на узле `Zabbix server` (тип Zabbix agent, интервал 10 с):

```text
Ключ:  net.dns[192.0.2.53,example.org,A,2,1]
```

Параметры: DNS-сервер `192.0.2.53` (контроллер домена/резолвер), имя
`example.org`, тип записи `A`, таймаут 2 с, количество попыток 1. Значение `1` —
имя резолвится, `0` — ошибка. Тип значения — числовой (unsigned).

Пример создания через API (идентификаторы подставьте свои):

```json
{
  "jsonrpc": "2.0", "method": "item.create",
  "params": {
    "hostid": "<hostid Zabbix server>",
    "interfaceid": "<interfaceid>",
    "name": "DNS 192.0.2.53: example.org A",
    "key_": "net.dns[192.0.2.53,example.org,A,2,1]",
    "type": 0, "value_type": 3, "delay": "10s"
  },
  "auth": "<токен>", "id": 1
}
```

## Триггеры доступности

У всех триггеров тег `scope=network` — по нему действие выбирает получателей
уведомлений (см. `docs/05-actions-and-verification.md`).

| Триггер | Выражение (PROBLEM) | Recovery | Важность |
| --- | --- | --- | --- |
| Шлюз 192.0.2.254 недоступен (ICMP loss ≥ 50 %) | `min(/Net-Gateways-Internet/icmppingloss[192.0.2.254],#2) >= 50` | `max(/Net-Gateways-Internet/icmppingloss[192.0.2.254],#2) < 50` | High |
| Внешний ориентир 198.51.100.1 недоступен (ICMP loss ≥ 50 %) | `min(/Net-Gateways-Internet/icmppingloss[198.51.100.1],#2) >= 50` | `max(/Net-Gateways-Internet/icmppingloss[198.51.100.1],#2) < 50` | Average |
| HTTPS example.org:443 недоступен | `max(/Net-Gateways-Internet/net.tcp.service[https,example.org,443],#2) = 0` | `min(/Net-Gateways-Internet/net.tcp.service[https,example.org,443],#2) = 1` | Warning |
| HTTP example.org:80 недоступен | `max(/Net-Gateways-Internet/net.tcp.service[http,example.org,80],#2) = 0` | `min(/Net-Gateways-Internet/net.tcp.service[http,example.org,80],#2) = 1` | Warning |
| DNS 192.0.2.53 не резолвит example.org | `last(/Zabbix server/net.dns[192.0.2.53,example.org,A,2,1]) = 0` | `last(/Zabbix server/net.dns[192.0.2.53,example.org,A,2,1]) = 1` | High |

Два подряд неудачных замера (`#2`) отсекают случайную потерю одного пакета
ICMP; recovery срабатывает по двум успешным замерам.

## Триггеры на UserGate

- Внутренний элемент `zabbix[host,snmp,available]` (интервал 10 с).
- Триггер **`UserGate: SNMP недоступен`**: `max(/UserGate/zabbix[host,snmp,available],20s)=0`,
  важность High, recovery `last(/UserGate/zabbix[host,snmp,available])=1`.
- Триггер **`UserGate: резкое падение активных пользователей`**:
  `max(/UserGate/usersCounter,1m)-min(/UserGate/usersCounter,1m) > 25`, High,
  recovery — разница `< 10`. Порог 25 подберите по своей сети: он должен ловить
  обрыв, но не срабатывать на естественный вечерний спад.

## Грабли

- **Проверки `net.tcp.service` и `icmpping` идут не с агента**, а с Zabbix-сервера
  (или прокси). Если узел за межсетевым экраном — проверяйте с той точки, откуда
  реально ходит трафик.
- **DNS-элемент должен быть на хосте с интерфейсом агента** (например, `Zabbix server`),
  иначе элемент не создастся или будет неподдерживаемым.
- **ICMP может быть запрещён на внешнем узле** — тогда loss = 100 % без реальной
  аварии. Берите внешний ориентир, который отвечает на ping, и дублируйте его
  HTTP-проверкой.
- **Массовые алерты при обрыве**: если интернет пропал, сработают сразу несколько
  триггеров (ICMP + HTTP + HTTPS + DNS). Это нормально, но в действии стоит
  использовать теги и, при необходимости, зависимости триггеров, чтобы не
  заваливать получателей десятком сообщений.
