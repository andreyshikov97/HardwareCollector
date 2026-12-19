# Эксплуатация и диагностика (1.0.2)

## 1. Ежедневные проверки

```powershell
# Служба: состояние, тип запуска, восстановление при сбое
Get-Service HwCollector | Select-Object Name, Status, StartType
sc.exe qc HwCollector
sc.exe qfailure HwCollector

# Метаданные и версия установленного exe
(Get-Item C:\ProgramData\HWCollector\hwcollector.exe).VersionInfo |
    Select-Object FileVersion, ProductName, CompanyName, LegalCopyright

# Оба JSON-документа: размер и время записи
Get-Item C:\ProgramData\HWCollector\out\hw_state.json,
         C:\ProgramData\HWCollector\out\hw_inventory.json |
    Select-Object Name, Length, LastWriteTime

# Валидность JSON и ключевые поля
foreach ($name in 'hw_state.json','hw_inventory.json') {
    $j = Get-Content "C:\ProgramData\HWCollector\out\$name" -Raw -Encoding UTF8 | ConvertFrom-Json
    '{0}: schema={1} version={2} mode={3} duration_ms={4} errors={5}' -f `
        $name, $j.schema, $j.collector.version, $j.collector.mode,
        $j.collector.duration_ms, @($j.collector.errors).Count
}

# Логи службы и коллектора
Get-Content C:\ProgramData\HWCollector\logs\hwcollector-service.log -Tail 30 -Encoding UTF8
Get-Content C:\ProgramData\HWCollector\logs\hwcollect.log -Tail 30 -Encoding UTF8
```

Признаки штатной работы:

- `Status = Running`, `StartType = Automatic`, `sc.exe qfailure` — `RESTART` через 60000 мс × 3, `RESET` 86400 с;
- в `hwcollector-service.log` есть строки `Collection finished: mode=State, exit=0, duration=..., fresh=True` и `mode=Inventory`;
- оба JSON существуют, `schema=2`, `mode` соответствует документу, `collector.errors` пуст;
- возраст `hw_state.json` не превышает `Service.StateIntervalMinutes` (15 мин) + длительность сбора, `hw_inventory.json` — `Service.InventoryIntervalHours` (12 ч);
- `hw_state.json` ~12,8 КБ, `hw_inventory.json` ~11,2 КБ (на стенде `RABST02`), `summary.health_status = ok`, `issues = []`.

## 2. Настройка службы и интервалов

Параметры находятся в `C:\ProgramData\HWCollector\config\hwcollector.json`:

```json
{
  "Service": {
    "StateIntervalMinutes": 15,
    "InventoryIntervalHours": 12,
    "StartupDelaySeconds": 3
  },
  "StateOutputPath": "out\\hw_state.json",
  "InventoryOutputPath": "out\\hw_inventory.json"
}
```

- `StateIntervalMinutes` — 1..1440 (по умолчанию 15), `InventoryIntervalHours` — 1..168 (по умолчанию 12), `StartupDelaySeconds` — 0..300 (по умолчанию 3).
- После правки конфигурации перезапустить службу: `Restart-Service HwCollector`. При отсутствии или устаревании файлов служба выполняет немедленный первый сбор, не дожидаясь границы интервала.
- При смене интервалов **согласовать макросы шаблонов**: `{$HW.STATE.INTERVAL}` = `Service.StateIntervalMinutes` (в минутах), `{$HW.INVENTORY.INTERVAL}` = `Service.InventoryIntervalHours` (в часах), `{$HW.STATE.NODATA.PERIOD}` / `{$HW.STATE.DATA.AGE.MAX}` и `{$HW.INVENTORY.NODATA.PERIOD}` / `{$HW.INVENTORY.DATA.AGE.MAX}` — с запасом (45m / 1800 и 26h / 129600 при 15 мин / 12 ч). Несогласованные значения дают ложные срабатывания «снимок устарел» или лишние опросы неизменённого кэша.
- Проще всего менять интервалы повторным запуском установщика: `.\\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12` — он выровняет секцию `Service` и перезапустит службу. **Если параметры не переданы, установщик выставит значения по умолчанию 15 мин / 12 ч / 3 с.**

## 3. Ручные запуски коллектора

```powershell
cd C:\ProgramData\HWCollector
.\\hwcollector.exe -Mode State        # выполнить сбор State и переписать out\hw_state.json
.\\hwcollector.exe -Mode Inventory    # выполнить сбор Inventory и переписать out\hw_inventory.json
.\\hwcollector.exe -Mode GetState     # только прочитать кэш (без сбора) и вывести JSON в stdout
.\\hwcollector.exe -Mode GetInventory
```

- Глобальный мьютекс `Global\HwCollectorCollect` (fallback `Local\`) не даёт двум сборкам идти одновременно: ручной запуск во время планового сбора подождёт или завершится без перезаписи файла.
- Режимы `GetState`/`GetInventory` никогда не запускают сбор — они лишь читают готовый файл, поэтому безопасны для отладки UserParameter.
- Legacy-режимы `Stdout`, `File`, `Send`, `GetCached` сохранены для ручной диагностики и пишут/печатают полный внутренний документ без проекции.

## 4. Проверка через Zabbix Agent

```powershell
$agent = 'C:\Program Files\Zabbix Agent 2'
foreach ($key in 'hwmetrics.state.get','hwmetrics.inventory.get') {
    $raw = & "$agent\zabbix_agent2.exe" -c "$agent\zabbix_agent2.conf" -t $key
    "$key : " + (($raw -join "`n").Substring(0, 120))
}
```

Ожидается строка с `"schema":2` и `"mode":"State"` / `"mode":"Inventory"`. Файл UserParameter: `zabbix_agent2.d\hwmetrics.conf`:

```ini
UserParameter=hwmetrics.state.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetState
UserParameter=hwmetrics.inventory.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetInventory
```

- `zabbix_get -s 127.0.0.1` не подходит: агент принимает пассивные проверки только с адресов из `Server=`. Используйте `zabbix_agent2.exe -c <zabbix_agent2.conf> -t <ключ>` или запускайте `zabbix_get` с Zabbix Server/Proxy.
- После правки `hwmetrics.conf` перезапустите `Zabbix Agent 2`; установщик делает это сам.
- Ответ на `GetState`/`GetInventory` занимает доли секунды (запуск exe + чтение JSON). Если файла ещё нет, геттер возвращает валидный JSON `schema=2` с `collected_at_unix=0` и полем `error`, а не запускает сбор.

## 5. Проверки через Zabbix API

Токен: `user.login` (Admin) → `auth`; запросы — `POST http://192.168.0.166/api_jsonrpc.php` с `Content-Type: application/json-rpc`. Пример вспомогательного клиента (не входит в поставку) — `zbx.py` в `%TEMP%\opencode\hwc_dash`: `get(method, params)` и `call(method, params, token)`.

Типовые запросы:

| Что проверить | Метод | Ключевые параметры |
|---|---|---|
| Привязанные шаблоны хоста | `host.get` | `output: [hostid, host]`, `selectParentTemplates: [templateid, name]` |
| Items хоста | `item.get` | `hostids: [10834]`, `output: [itemid, key_, name, state, error, flags, lastclock]` |
| Ошибки items | `item.get` | фильтр по `hwmetrics.*`, затем `state != 0` или `error != ""` |
| Обычные триггеры HwCollector | `trigger.get` | `hostids`, `selectItems: [key_]`, `flags = 0` |
| Обнаруженные LLD-триггеры | `trigger.get` | `flags = 4`, группировка по (description, набор items) — поиск дублей |
| Актуальные прототипы триггеров | `triggerprototype.get` | `hostids: [10860, 10861]` (id шаблонов), `expandExpression: true` |
| Проблемы | `problem.get` | `hostids`, `output: [eventid, name, severity, clock]` |
| Ускоренный сбор | `task.create` | `type: 6`, `request: {itemid: 77419}` (State) / `77420` (Inventory) |

Проверка «всё ли живо» без сбора:

```powershell
# оба master-ключа и dependent-метка времени
# hwmetrics.state.get / hwmetrics.inventory.get — history=0, lastclock может быть 0;
# реальную свежесть смотрите по hwmetrics.collected_at[76807] и hwmetrics.inv.collected_at[77436].
```

После `task.create` (type 6) на стенде: 309 items `hwmetrics.*`, 0 ошибок/unsupported, `hwmetrics.inv.cpu.max_clock = 0`, `hwmetrics.fan.running[cpu_fan] = 1`, `problem.get` пуст. Единственная посторонняя ошибка — триггер `33276` (шаблон `10822 ORTP ARM HWMON ACTIVE`, `hwmon_fan_rpms`), к HwCollector не относится.

## 6. Диагностика дублей LLD-триггеров

Дубли появляются после in-place импорта/пересборки шаблонов, когда прототип сменил выражение (`min(...,5m)` → `last()`), а старый обнаруженный триггер остался на хосте.

```python
trs = get("trigger.get", {"hostids": [10834], "flags": 4,
                          "output": ["triggerid","description","expression","value","lastchange"],
                          "selectItems": ["key_"], "expandExpression": True})
g = {}
for t in trs:
    if any(i["key_"].startswith("hwmetrics.") for i in t["items"]):
        g.setdefault((t["description"], tuple(sorted(i["key_"] for i in t["items"]))), []).append(t)
dups = {k: v for k, v in g.items() if len(v) > 1}
```

- У дублей различаются `expression` (старые — `min(...,5m)`/`avg(...,5m)`/`min(...,30m)`/`min(...,3m)`, актуальные — `last()`, `avg(...,#3)`, `last(...)`) и `triggerid`. Удалять только старые, предварительно убедившись, что они `flags=4`, `value=0`, `lastchange=0` и висят на `hwmetrics.*`-items; актуальные прототипы сверять через `triggerprototype.get` (`hostids` шаблонов, `expandExpression=true`).
- Удаление: `trigger.delete` со списком `triggerid` (на приёмке 1.0.2 так удалено 19 дублей: 34564, 34565, 34566, 34507, 34521–34532, 34570, 34572, 34573).
- После удаления повторить `trigger.get`: ожидается 69 обнаруженных триггеров HwCollector (41 State + 28 Inventory) и 0 дублей; затем `task.create` (type 6) и убедиться, что удалённые не пересоздались.

## 7. Типовые проблемы

| Симптом | Причина | Решение |
|---|---|---|
| `Service 'HwCollector' did not stop` / `could not be removed` | Служба зависла или в состоянии удаления | Дождаться завершения `sc.exe delete`/перезагрузки, повторить установку |
| `Service started but both JSON files were not refreshed within 180 seconds` | Служба не запустила коллектор или он падает | `logs\hwcollector-service.log`, `logs\hwcollect.log`, `hwcollector.exe -Mode State` вручную, права на `out\` |
| Снимок есть, но в Zabbix пусто | Не привязан один из шаблонов, нет интерфейса Zabbix agent или агент не видит ключ | `host.get` с `selectParentTemplates`, `zabbix_agent2.exe -c <zabbix_agent2.conf> -t <ключ>`, проверить `Server=` в `zabbix_agent2.conf` |
| `hwmetrics.state.get`/`inventory.get` ошибка | Нет файла, ошибка в gеттере, кириллица в пути к DLL | Проверить `out\`, `LhmLibraryPath` (только ASCII), `hwcollector.exe -Mode GetState` вручную |
| 0x80131515 при загрузке LHM | Кириллица в пути к `LibreHardwareMonitorLib.dll` | Держать библиотеки в `C:\ProgramData\HWCollector\lib`; установщик выравнивает `LhmLibraryPath` |
| «Снимок устарел» сразу после установки/смены интервала | Интервал службы больше `{$HW.STATE.DATA.AGE.MAX}` / `{$HW.INVENTORY.DATA.AGE.MAX}` или макрос не обновлён | Согласовать `Service.*` и макросы шаблонов (раздел 2) |
| После обновления интервал снова 15 мин / 12 ч | Установщик запущен без `-StateIntervalMinutes`/`-InventoryIntervalHours` | Запустить setup с нужными параметрами |
| Лишние дубли LLD-триггеров после импорта шаблона | Старые обнаруженные триггеры от прежних прототипов | Удалить через `trigger.delete` (раздел 6) |
| `unsupported item` после смены шаблона | Прототип/JSONPath изменён, нет пути или значения | `item.get` с `error`, сверить с `tpl_ref.txt`, in-place импорт обновлённого `template_source.json` |
| `ERROR: ... being used by another process` при обновлении | Файл занят процессом вне `TargetRoot` или антивирусом | Установщик делает rename-aside и отложенное удаление; перезапустить setup или ПК, проверить антивирус |
| В `out\` остался `hw_metrics.json` | Установка 1.0.2 не завершилась | Повторить установку 1.0.2; legacy-файлы удаляются установщиком |
| Антивирус блокирует exe | Эвристика к ps2exe-упакованным exe | Подписать exe (Authenticode), добавить в исключения после пилотного теста |

## 8. Логи, ротация и очистка

- `logs\hwcollect.log` — лог коллектора (этапы сбора, ошибки провайдеров), ротация при 5 МБ в `hwcollect.log.1`.
- `logs\hwcollector-service.log` — лог службы (запуск расписаний, коды возврата, `fresh=True`), ротация по тому же принципу.
- Логи накапливают персональные только технические данные (модели, серийные номера в отладочных строках) — при передаче в поддержку обезличивайте.
- Удаление кэша (форсировать немедленный сбор после запуска): остановить службу, удалить `out\hw_state.json` и `out\hw_inventory.json`, запустить службу — она соберёт оба документа сразу.

## 9. Удаление и полная очистка

```powershell
# Служба, legacy-задача, UserParameter; данные сохраняются
.\\HwCollector-Setup-1.0.2.exe -Uninstall -Quiet -NoPause

# Полное удаление, включая C:\ProgramData\HWCollector
.\\HwCollector-Setup-1.0.2.exe -Uninstall -RemoveData -Quiet -NoPause
```

Не удаляется автоматически: шаблоны Zabbix, их привязка к хосту, элементы данных и история, правило firewall `Zabbix Agent 2 (TCP 10050)`, сам setup exe. Шаблоны и историю удаляйте в Zabbix вручную (или через API `template.delete` после отвязки хостов).

## 10. Регламент после изменений

1. Правки в `src\` → `tests\build_exe.ps1 -TestCollector` (сборка exe, сверка YAML, smoke-тест, пересборка `HwCollector-Setup-1.0.2.exe`).
2. Правки в `tests\build_template.ps1` → генерация `tools\template_source.json` → in-place импорт через API → экспорт YAML в `deploy\` и `dist\` → пересборка дистрибутива.
3. После установки на стенд: проверка службы, обоих JSON, обоих UserParameter, `Latest data`, `trigger.get` (0 дублей, 0 ошибок), `problem.get` пуст.
4. Обновить [CHANGELOG.md](../CHANGELOG.md) и документацию при изменении поведения или состава метрик.
