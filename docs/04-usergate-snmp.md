# UserGate UTM в Zabbix по SNMP

Мониторинг межсетевого экрана UserGate UTM через SNMP: CPU, память, uptime,
активные пользователи, vCPU, блоки питания и RAID. В качестве шаблона
используется `Template UserGate company` из комплекта/библиотеки шаблонов.

## 1. Проверка SNMP с Zabbix-сервера

```bash
# sysDescr — должен вернуться "Entensys UTM SNMP Agent" (или похожая строка)
snmpget -v2c -c public -t 2 -r 1 192.0.2.254 1.3.6.1.2.1.1.1.0

# Два OID из ветки UserGate (45741) — проверка, что агент отдаёт метрики
snmpget -v2c -c public -t 2 -r 1 192.0.2.254 1.3.6.1.4.1.45741.2.2.1.4.1.0
snmpget -v2c -c public -t 2 -r 1 192.0.2.254 1.3.6.1.4.1.45741.2.2.1.1.3.0
```

В лаборатории используйте community, отличный от `public`, либо ограничьте
доступ ACL на самом устройстве.

> **Главное:** SNMP-агент UserGate может отвечать не на том IP, на который
> изначально смотрит интерфейс узла в Zabbix. Типичная ситуация: узел создан с
> management-IP, а агент слушает другой интерфейс — `snmpget` по management-IP
> даёт таймаут. Проверьте `snmpget` по всем IP устройства и укажите в Zabbix тот,
> который реально отвечает.

## 2. Исправление интерфейса и включение узла

Через веб-интерфейс: `Сбор данных → Узлы сети → UserGate` — включить узел, в
интерфейсе SNMP указать отвечающий IP, порт `161`, community.

Через API (Zabbix 7.0):

```json
// hostinterface.update — поменять IP SNMP-интерфейса
{"jsonrpc":"2.0","method":"hostinterface.update",
 "params":{"interfaceid":"<interfaceid>","ip":"192.0.2.254"},
 "auth":"<токен>","id":1}

// host.update — включить узел (status=0 — включён, status=1 — отключён)
{"jsonrpc":"2.0","method":"host.update",
 "params":{"hostid":"<hostid>","status":0},
 "auth":"<токен>","id":1}
```

Если включить узел, не поправив IP/маршрут, он останется в статусе
«Недоступен» — сначала добейтесь ответа на `snmpget`.

## 3. Что приходит после включения

Рабочие SNMP-метрики (11 элементов): `sysCpuLoad`, `sysMemoryUsed`,
`sysLogDiskSpace`, `sysUpTime`, `usersCounter`, `vcpuCount`, `vcpuUsage`,
`sysPowerSupply1Status`, `sysPowerSupply2Status`, `sysRaidStatus`, `sysRaidType`.

Проверка: `item.get` по хосту — элементы с `state=0`, `error=""` и свежим
`lastclock`; значения обновляются каждые 5–60 с.

## 4. Известные особенности шаблона

- **12 неподдерживаемых элементов**: `currTCPSessCounter`, `currUDPSessCounter`,
  `currICMPSessCounter`, `secDNSReq`, `secHTTPReq`, `tDnsReq`, `tHTTPReq`,
  `blkDnsReq`, `blkHTTPReq`, `fsDataState`, `currIODisc`, `haClusterState`.
  Агент отвечает `No Such Object available on this agent at this OID` — это
  ограничение версии ПО/агента, а не ошибка подключения. Элементы можно
  отключить в узле, чтобы не копить ошибки.
- **13 trap-элементов** (`snmptrap[...]`) ожидают SNMP-трапы. Пока на UserGate не
  настроена отправка трапов, а в Zabbix — приёмник, они не получают данных.
- **Порог памяти > 60 %** зашит в триггере шаблона, а память UserGate штатно
  держится около 70 %. Либо поднимите порог макросом/триггером, либо отключите
  этот триггер и используйте свой (например, > 85 %).
- **Версия и состав шаблона** отличаются между релизами: сверяйте имена макросов
  и прототипов триггеров в вашем Zabbix.

## 5. Тег `scope=network` для интерфейсных триггеров

Шаблон содержит 12 прототипов триггеров по интерфейсам:

- `Exceeding the limit inbound/outbound unicast/broadcast/multicast pkt per sec
  value on interface [{#SNMPVALUE}]` (4 прототипа);
- `Overload inbound/outbound % on interface` (2 прототипа);
- `Admin/Oper check DOWN/UP status on port` (4 прототипа).

Чтобы они попадали в действие уведомлений, добавьте тег `scope` = `network`
в прототипы триггеров в шаблоне, затем выполните LLD «Сейчас» для правил
обнаружения на узле — уже созданные триггеры получат тег:

```json
// task.create, type 6 = "Check now" для itemid правил LLD
[{"type":6,"request":{"itemid":"<itemid LLD-правила 1>"}},
 {"type":6,"request":{"itemid":"<itemid LLD-правила 2>"}}]
```

После пересоздания триггеров можно перезагрузить кэш конфигурации:
`zabbix_server -R config_cache_reload` (на Zabbix-сервере).

## 6. Пороги интерфейсных триггеров

Дефолтные пороги шаблона рассчитаны на другие нагрузки и дают ложные
срабатывания (например, трафик 0–1 % при пороге в единицы pkt/s). Настройте
макросы на уровне узла `UserGate`:

| Макрос | Типовое значение шаблона | Пример после настройки | Смысл |
| --- | --- | --- | --- |
| `{$IF_UCST_LIM}` | 500 | 50000 | порог unicast, pkt/s |
| `{$IF_BCST_LIM}` | 25 | 1000 | порог broadcast, pkt/s |
| `{$IF_MCST_LIM}` | 50 | 5000 | порог multicast, pkt/s |
| `{$IF_LIMIT}` | 80 | 80 | загрузка интерфейса, % |

Пример API:

```json
{"jsonrpc":"2.0","method":"usermacro.create",
 "params":[
   {"macro":"{$IF_UCST_LIM}","value":"50000","hostid":"<hostid>"},
   {"macro":"{$IF_BCST_LIM}","value":"1000","hostid":"<hostid>"},
   {"macro":"{$IF_MCST_LIM}","value":"5000","hostid":"<hostid>"}
 ],
 "auth":"<токен>","id":1}
```

После изменения макросов — перезагрузка кэша конфигурации.

## 7. Откат

- Вернуть интерфейсу исходный IP (`hostinterface.update`).
- Отключить узел (`host.update` с `status=1`).
- Удалить макросы узла (`usermacro.delete`) — вернутся значения шаблона.
- Убрать теги из прототипов и перезагрузить кэш.
