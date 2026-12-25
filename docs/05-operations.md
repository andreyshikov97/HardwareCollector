# Эксплуатация и диагностика (1.0.3 и 1.1.1)

> Версия 1.1.1 сохраняет внешний контракт 1.0.3: те же файлы `out\hw_state.json` /
> `out\hw_inventory.json`, ключи `hwmetrics.*` / `hwmetrics.inv.*`, имена
> `hwcollector.exe` и службы `HwCollector`. Отличия — поставка (единый setup exe,
> MSI и Intune вместо `install.exe`/`uninstall.exe`), номер версии в
> `hwmetrics.collector.version` (`1.1.1`) и аддитивные метрики драйвера GPU
> (`gpus.driver_state`, `driver_kind`, `basic_driver`, `basic_driver_count`,
> `vendor_driver_count`; триггер «GPU работает на базовом драйвере Майкрософт»).
> Команды установки/удаления для 1.1
> приведены в разделе 9 [02-installation.md](02-installation.md).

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
- `hw_state.json` ~10,3–13 КБ, `hw_inventory.json` ~9,5–11,4 КБ (stand-01: 13 000 / 11 399 Б; stand-02: 10 308 / 9 512 Б), `summary.health_status = ok`, `issues = []`, `platform.kind` заполнен (`desktop` на обоих стендах).

Полезно в ежедневную проверку добавить состояние драйвера PawnIO и наличие встроенных инструментов:

```powershell
Get-Service HwCollector, PawnIO | Select-Object Name, Status, StartType
Get-Item C:\ProgramData\HWCollector\tools\pawnio\PawnIO_setup.exe,
         C:\ProgramData\HWCollector\tools\smartctl\smartctl.exe -ErrorAction SilentlyContinue |
    Select-Object FullName, Length
```

`PawnIO` должен быть `Running` — без него LHM 0.9.6 не отдаёт сенсоры платы (`cooling`/`voltages` пустые). `smartctl.exe` может отсутствовать, если установка выполнена с `-SkipSmartCtl` или пакет собран без него: при `SmartCtlOnlyIfNeeded = true` нативные источники (`ata-wmi`, `lhm-nvme`) покрывают диски и без `smartctl`.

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
  "InventoryOutputPath": "out\\hw_inventory.json",
  "SmartCtlPath": "C:\\ProgramData\\HWCollector\\tools\\smartctl\\smartctl.exe",
  "SmartCtlOnlyIfNeeded": true
}
```

- `StateIntervalMinutes` — 1..1440 (по умолчанию 15), `InventoryIntervalHours` — 1..168 (по умолчанию 12), `StartupDelaySeconds` — 0..300 (по умолчанию 3).
- `SmartCtlPath` — путь к `smartctl.exe`; в `dist\config\hwcollector.json` он относительный (`tools\smartctl\smartctl.exe`), установщик (`install.ps1` в 1.0.3, `hwcollector-setup.exe` в 1.1.x) выравнивает его на абсолютный `<TargetRoot>\tools\smartctl\smartctl.exe`, если файл разложен. `SmartCtlOnlyIfNeeded = true` (по умолчанию) — `smartctl` запускается только когда нативные источники (`ata-wmi` + `lhm-nvme`) не покрывают все диски; иначе в `logs\hwcollect.log` пишется `DEBUG: smartctl skipped: native SMART coverage (N ATA + M LHM) covers K disk(s).` При `SmartCtlOnlyIfNeeded = false` `smartctl` опрашивается всегда (если файл доступен).
- Драйвер `PawnIO` устанавливается/запускается установщиком (`PawnIO_setup.exe -install -silent`), служба `PawnIO` должна быть `Running`: `Get-Service PawnIO`; если остановлена — `Start-Service PawnIO`, если отсутствует — `C:\ProgramData\HWCollector\tools\pawnio\PawnIO_setup.exe -install -silent`. Флаги `-SkipPawnIO` / `-SkipSmartCtl` отключают соответствующую часть при установке.
- После правки конфигурации перезапустить службу: `Restart-Service HwCollector`. При отсутствии или устаревании файлов служба выполняет немедленный первый сбор, не дожидаясь границы интервала.
- При смене интервалов **согласовать макросы шаблонов**: `{$HW.STATE.INTERVAL}` = `Service.StateIntervalMinutes` (в минутах), `{$HW.INVENTORY.INTERVAL}` = `Service.InventoryIntervalHours` (в часах), `{$HW.STATE.NODATA.PERIOD}` / `{$HW.STATE.DATA.AGE.MAX}` и `{$HW.INVENTORY.NODATA.PERIOD}` / `{$HW.INVENTORY.DATA.AGE.MAX}` — с запасом (45m / 1800 и 26h / 129600 при 15 мин / 12 ч). Несогласованные значения дают ложные срабатывания «снимок устарел» или лишние опросы неизменённого кэша.
- Проще всего менять интервалы повторным запуском установщика: `.\HwCollector-Setup-1.1.1.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12` (для 1.0.3 — `.\HwCollector-Setup-1.0.3.exe` с теми же параметрами; в MSI — свойства `STATEINTERVALMINUTES`/`INVENTORYINTERVALHOURS`) — он выровняет секцию `Service` и перезапустит службу. **Если параметры не переданы, установщик выставит значения по умолчанию 15 мин / 12 ч / 3 с.**

## 3. Ручные запуски коллектора

```powershell
cd C:\ProgramData\HWCollector
.\hwcollector.exe -Mode State        # выполнить сбор State и переписать out\hw_state.json
.\hwcollector.exe -Mode Inventory    # выполнить сбор Inventory и переписать out\hw_inventory.json
.\hwcollector.exe -Mode GetState     # только прочитать кэш (без сбора) и вывести JSON в stdout
.\hwcollector.exe -Mode GetInventory
```

- Глобальный мьютекс `Global\HwCollectorCollect` (fallback `Local\`) не даёт двум сборкам идти одновременно: ручной запуск во время планового сбора подождёт или завершится без перезаписи файла. На стендах ручной `-Mode State` занимает ~11–18 с (stand-01 ~18,3 с при 4 дисках и RTX 4080 SUPER, stand-02 ~11,2 с), `Inventory` ~11–16 с (stand-01 ~16,1 с, stand-02 ~11,3 с).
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

Токен: `user.login` (учётная запись с правами API) → `auth`; запросы —
`POST http://<zabbix-server>/api_jsonrpc.php` с `Content-Type: application/json-rpc`.
Адрес, логин и пароль задавайте через параметры или переменные окружения
(`ZABBIX_URL`, `ZABBIX_USER`, `ZABBIX_PASSWORD`); в репозитории они не хранятся.

Типовые запросы (замените `<hostid>`, `<templateid-*>`, `<itemid-*>` на реальные id):

| Что проверить | Метод | Ключевые параметры |
|---|---|---|
| Привязанные шаблоны хоста | `host.get` | `output: [hostid, host]`, `selectParentTemplates: [templateid, name]` |
| Items хоста | `item.get` | `hostids: [<hostid>]`, `output: [itemid, key_, name, state, error, flags, lastclock]` |
| Ошибки items | `item.get` | фильтр по `hwmetrics.*`, затем `state != 0` или `error != ""` |
| Обычные триггеры HwCollector | `trigger.get` | `hostids`, `selectItems: [key_]`, `flags = 0` |
| Обнаруженные LLD-триггеры | `trigger.get` | `flags = 4`, группировка по (description, набор items) — поиск дублей |
| Актуальные прототипы триггеров | `triggerprototype.get` | `hostids: [<templateid-state>, <templateid-inventory>]`, `expandExpression: true` |
| Проблемы | `problem.get` | `hostids: [<hostid-1>, <hostid-2>]`, `output: [eventid, name, severity, clock]` |
| Ускоренный сбор | `task.create` | `type: 6`, `request: {itemid: <itemid-state>}` или `{itemid: <itemid-inventory>}` |

Проверка «всё ли живо» без сбора:

```powershell
# оба master-ключа и dependent-метка времени
# hwmetrics.state.get / hwmetrics.inventory.get — history=0, lastclock может быть 0;
# реальную свежесть смотрите по hwmetrics.collected_at и hwmetrics.inv.collected_at.
```

После `task.create` (type 6) на стенде stand-01: **314 items `hwmetrics.*`** (125 шаблонных + 189 LLD; в шаблонах 1.1.1 шаблонных items 131 = 80 State + 51 Inventory), 0 ошибок/unsupported HwCollector, `hwmetrics.collector.version = 1.0.3` (в 1.1.0 — `1.1.0`, в 1.1.1 — `1.1.1`; остальные значения 1.0.3 совпадают, плюс новые метрики драйвера GPU), `hwmetrics.platform.kind = desktop`, `hwmetrics.platform.confidence = high`, `hwmetrics.platform.chassis_type = Desktop`, `hwmetrics.platform.chassis_code = 3`, `hwmetrics.board.chipset = Intel Z690`, `hwmetrics.cooling.cpu_fan_present = 1`, `hwmetrics.cooling.cpu_fan_rpm = 934`, `hwmetrics.cooling.fans_total = 7`, `hwmetrics.cooling.fans_running = 1`, `hwmetrics.cooling.pump_present = 0`, `hwmetrics.fan.running[cpu_fan] = 1`, `hwmetrics.inv.cpu.max_clock = 0`, `hwmetrics.inv.disks = 4`, `hwmetrics.inv.gpus = 1`, `hwmetrics.inv.memory_modules = 2`, `hwmetrics.inv.components_total = 10`, `hwmetrics.inv.config_hash = 998f4f70e843be64`; триггеры HwCollector — 109 (40 обычных + 69 LLD: 50 State + 19 Inventory), всего на хосте 118, `problem.get` по stand-01/stand-02 пуст. На стенде stand-02 — 260 items (125 + 135 LLD), 79 триггеров HwCollector (40 + 39), 0 ошибок.

Посторонние ошибки на stand-01 (не HwCollector): items `hwmon_fan_rpms` / `hwmon_mb_temp` / `hwmon_volts_avcc3` и триггер `<triggerid>` «Проблема с кулером CPU» из шаблона ORTP (ошибка `item is not supported`), item `net.if.MACAddress`, LLD-правила `net.if.MACAddress.discavery*` и `smart.disk.discovery` — к HwCollector не относятся; все 11 LLD-правил HwCollector и все 125 шаблонных + LLD items HwCollector — без ошибок. На stand-02 посторонних ошибок и правил нет.

## 6. Диагностика дублей LLD-триггеров

В 1.0.2 дубли LLD-триггеров появлялись после in-place импорта/пересборки шаблонов, когда прототип менял выражение (`min(...,5m)` → `last()`), а осиротевший обнаруженный триггер с `templateid=0` оставался на хосте. После удаления осиротевших прототипов (на приёмке 1.0.2 удалены 19 дублей) и in-place обновления шаблонов 1.0.3 дубли не появляются. Для in-place импорта используйте `build_template.ps1 -InPlace`: после импорта скрипт автоматически удаляет дубли обычных триггеров и прототипов, оставляя объект, UUID которого совпадает с моделью шаблона. Если дубли всё же обнаружены (например, после ручных экспериментов с шаблонами), диагностика:

```python
trs = get("trigger.get", {"hostids": [<hostid>], "flags": 4,
                          "output": ["triggerid","description","expression","value","lastchange"],
                          "selectItems": ["key_"], "expandExpression": True})
g = {}
for t in trs:
    if any(i["key_"].startswith("hwmetrics.") for i in t["items"]):
        g.setdefault((t["description"], tuple(sorted(i["key_"] for i in t["items"]))), []).append(t)
dups = {k: v for k, v in g.items() if len(v) > 1}
```

- У дублей различаются `expression` (старые — `min(...,5m)`/`avg(...,5m)`/`min(...,30m)`/`min(...,3m)` или выражения без актуальных условий, актуальные — `last()`, `avg(...,#3)`, `last(...)`) и `triggerid`. Удалять только старые, предварительно убедившись, что они `flags=4`, `value=0`, `lastchange=0` и висят на `hwmetrics.*`-items; актуальные прототипы сверять через `triggerprototype.get` (`hostids`: id шаблонов State/Inventory, `expandExpression=true`).
- Удаление: `trigger.delete` со списком `triggerid`.
- Контрольные числа после обновления 1.0.3: на `stand-01` — 69 обнаруженных LLD-триггеров HwCollector (50 State + 19 Inventory) и 0 дублей; на `stand-02` — 39 (23 State + 16 Inventory) и 0 дублей. После удаления повторить `trigger.get` и `task.create` (type 6) и убедиться, что удалённые не пересоздались.
- Отдельно: после in-place импорта шаблона State 1.0.3 с изменённым выражением общего триггера «HwCollector: вентилятор CPU не вращается» Zabbix создаёт новый триггер, оставляя старый (без `cpu_fan_present`). Скрипт `build_template.ps1 -InPlace` удаляет такой дубль автоматически; вручную старый удалять нужно только при импорте без скрипта. В шаблоне должен остаться один триггер с выражением `last(...cooling.cpu_fan_present)=1 and last(...cooling.cpu_fan_rpm)<{$HW.FAN.MIN.RPM}`.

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
| Сразу после привязки шаблона/пересоздания LLD пусты значения `RAM [...]`, `Диск [...]`, `GPU [...]` (Inventory), хотя скалярные `hwmetrics.inv.*` заполнены | Обнаруженные items созданы после первого опроса master `hwmetrics.inventory.get` и ждут следующего опроса (до 12 ч): новые зависимые items не получают значение из уже обработанного опроса master | Проверить у LLD-items `lastclock = 0`/нет данных; выполнить Check now (`task.create`, `type: 6`) для `hwmetrics.inventory.get` **ещё раз** после появления LLD-items или дождаться следующего цикла Inventory. Если после повторного опроса значения пустые — сверить `out\hw_inventory.json` (`memory.modules[]`, `storage.disks[]`): для RAM поля могут отсутствовать в SMBIOS/WMI платы (заглушки `Unknown`/`Not Specified`/`00000000` отфильтровываются), для диска `part_number`/`manufacturer` не пусты при непустой `model` |
| Пустые `cooling`/`voltages` (`fans = []`, нет сенсоров `Motherboard`) | Не установлен или не запущен драйвер PawnIO (LHM 0.9.6 без него не отдаёт SuperIO/EC-сенсоры) | `Get-Service PawnIO`; при необходимости `C:\ProgramData\HWCollector\tools\pawnio\PawnIO_setup.exe -install -silent`, `Start-Service PawnIO`; переустановить setup без `-SkipPawnIO` |
| `hwmetrics.cooling.cpu_fan_present = 0` / `cpu_fan_rpm = 0` | На плате нет отдельного сенсора CPU-вентилятора (например, stand-02: 5 системных вентиляторов) | Штатное поведение: общий триггер «вентилятор CPU не вращается» не срабатывает; сенсоры видны в `hwmetrics.fan.rpm[*]` |
| `hwmetrics.gpu.driver_state = basic`, `hwmetrics.gpu.basic_count = 1`, триггер «GPU работает на базовом драйвере Майкрософт» | Видеоадаптер (встроенная или дискретная графика) работает на базовом драйвере Майкрософт (`Microsoft Basic Display Adapter`, INF `display.inf`); драйвер производителя Intel/AMD/NVIDIA не установлен или не загружен, поэтому датчики GPU (температура, загрузка, VRAM) недоступны и равны `0` | Штатная диагностика: установить драйвер графики производителя (для встроенной Intel — драйвер Intel HD Graphics / Iris Xe, для дискретной — AMD/NVIDIA) и перезагрузить ПК; до установки карта остаётся в `gpus[]` с `driver_kind = basic`, `basic_driver = true`, `name_canonical = Microsoft Basic Display Adapter`. Проверить: `Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" | Select-Object DeviceName, DriverProviderName, InfName`; в Inventory — `hwmetrics.inv.gpu.driver_kind`, `...driver_provider`, `...driver_inf` |
| `gpus.count = 0` и `gpu.driver_state = none` | Видеоадаптеры не найдены или все отфильтрованы как удалённые/виртуальные (RDP, Hyper-V, VMware SVGA, Parsec и т. п.) | Проверить `Win32_VideoController` и `collector.errors[]`/`gpus.error` (ошибки WMI теперь попадают в `collector.errors[]` с этапом `gpu`); для физического ПК установить драйвер видеоадаптера |
| `hwmetrics.cooling.pump_present = 0`, `liquid_present = 0` | Пустой разъём помпы (0 об/мин) или СЖО отсутствует | Штатное поведение: `pump_present = true` только при вращении помпы либо AIO-устройстве при наличии сенсора помпы |
| `hwmetrics.board.chipset = Unknown` (source `none`) | Код чипсета не распознан ни в PnP-именах, ни в модели платы | Проверить `Win32_PnPEntity` (LPC/eSPI/ISA bridge/FCH/PCH) и `motherboard.product`; при необходимости дополнить списки в `Get-HwChipset` (`src\lib\Providers.ps1`) |
| В логе `smartctl skipped: native SMART coverage ...` | `SmartCtlOnlyIfNeeded = true`, нативные ATA WMI + LHM NVMe покрывают все диски | Штатное DEBUG-сообщение, действий не требуется |
| `ERROR: ... being used by another process` при обновлении | Файл занят процессом вне `TargetRoot` или антивирусом | Установщик делает rename-aside и отложенное удаление; перезапустить setup или ПК, проверить антивирус |
| В `out\` остался `hw_metrics.json` | Установка не завершилась | Повторить установку (1.1.1 или 1.0.3); legacy-файлы удаляются установщиком |
| Антивирус блокирует exe | Эвристика к ps2exe-упакованным exe | Подписать exe (Authenticode), добавить в исключения после пилотного теста |

## 8. Логи, ротация и очистка

- `logs\hwcollect.log` — лог коллектора (этапы сбора, ошибки провайдеров), ротация при 5 МБ в `hwcollect.log.1`.
- `logs\hwcollector-service.log` — лог службы (запуск расписаний, коды возврата, `fresh=True`), ротация по тому же принципу.
- Логи накапливают персональные только технические данные (модели, серийные номера в отладочных строках) — при передаче в поддержку обезличивайте.
- Удаление кэша (форсировать немедленный сбор после запуска): остановить службу, удалить `out\hw_state.json` и `out\hw_inventory.json`, запустить службу — она соберёт оба документа сразу.

## 9. Удаление и полная очистка

```powershell
# Служба, legacy-задача, UserParameter; данные и встроенные tools сохраняются
.\HwCollector-Setup-1.1.1.exe -Uninstall -Quiet -NoPause
msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn

# Полное удаление, включая C:\ProgramData\HWCollector (в т. ч. tools\pawnio и tools\smartctl)
.\HwCollector-Setup-1.1.1.exe -Uninstall -RemoveData -Quiet -NoPause
msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn REMOVEDATA=1
```

Для 1.0.3 — те же команды с `HwCollector-Setup-1.0.3.exe` (без MSI-строк).

Не удаляется автоматически: драйвер PawnIO, установленный в систему (служба `PawnIO` остаётся — при необходимости удалите его отдельно); шаблоны Zabbix, их привязка к хосту, элементы данных и история; правило firewall `Zabbix Agent 2 (TCP 10050)`; сам setup exe. Шаблоны и историю удаляйте в Zabbix вручную (или через API `template.delete` после отвязки хостов).

## 10. Регламент после изменений

1. Правки в `src\dotnet\` (ветка 1.1, C#/.NET 10): `tests\build_dotnet.ps1` → `tests\build_msi.ps1` → `tests\build_intune.ps1`; при любых изменениях структуры JSON/сенсоров дополнительно golden-сверка old-vs-new по [08-golden-gate.md](08-golden-gate.md).
   Для ветки 1.0.3 (PowerShell 5.1): правки в `src\` → `tests\build_exe.ps1 -TestCollector` (сборка exe, сверка YAML, smoke-тест, пересборка `HwCollector-Setup-1.0.3.exe`).
2. Правки в `tests\build_template.ps1` → генерация `tools\template_source.json` (`-SkipImport`) → in-place импорт через API с автоочисткой дублей (`-InPlace`) → экспорт YAML в `deploy\` и синхронизация копий `*_7.0.yaml` → пересборка дистрибутива (`tests\build_exe.ps1`).
3. После установки на стенд: проверка службы `HwCollector` и `PawnIO`, обоих JSON, обоих UserParameter, `Latest data`, `trigger.get` (0 дублей, 0 ошибок), `problem.get` пуст.
4. Обновить [CHANGELOG.md](../CHANGELOG.md) и документацию при изменении поведения или состава метрик.
