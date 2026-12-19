# Установка и настройка

## Предварительные требования

- Windows 10/11 (проверено на Windows 11 Pro 26300) или Windows Server (x64).
- Windows PowerShell 5.1 — системный компонент Windows, необходимый для работы
  скомпилированных через ps2exe exe. Отдельные модули и `.ps1`-скрипты на целевом
  ПК не требуются и не устанавливаются.
- Права локального администратора (или запуск от `SYSTEM` через GPO/SCCM/Intune).
- Zabbix Server 8.0 (оба шаблона рассчитаны на этот формат).
- Zabbix Agent 2 на целевом хосте; установщик запускает службу, если она остановлена,
  и перезапускает её после изменения UserParameter.
- Свободный входящий TCP 10050 от Zabbix Server/Proxy к агенту (пассивные проверки).
- Каталог установки — только ASCII-путь. По умолчанию `C:\ProgramData\HWCollector`;
  кириллица в пути к `LibreHardwareMonitorLib.dll` приводит к ошибке загрузки
  `0x80131515`, а `TargetRoot` с не-ASCII символами отклоняется установщиком.
- Служба Windows `HwCollector` (`hwcollector-service.exe`) — планировщик задач
  Windows не используется.

## 1. Установка через единый setup exe

Скопируйте на целевой ПК один файл — `dist\HwCollector-Setup-1.0.2.exe` — и
запустите его от имени администратора (двойным щелчком с повышением прав или из
консоли PowerShell, запущенной от администратора):

```powershell
cd C:\Dist
.\HwCollector-Setup-1.0.2.exe
```

Для автоматической установки на парк без диалогов и паузы:

```powershell
.\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12
```

Параметры setup exe:

| Параметр | По умолчанию | Назначение |
|---|---|---|
| `-TargetRoot` | `C:\ProgramData\HWCollector` | Каталог установки, кэша и логов (только ASCII-путь) |
| `-ServiceName` | `HwCollector` | Имя службы Windows |
| `-LegacyTaskName` | `HWCollector` | Имя legacy-задачи планировщика, удаляемой при обновлении |
| `-StateIntervalMinutes` | `15` | Интервал сбора State, 1..1440 минут (`out\hw_state.json`) |
| `-InventoryIntervalHours` | `12` | Интервал сбора Inventory, 1..168 часов (`out\hw_inventory.json`) |
| `-StartupDelaySeconds` | `3` | Задержка первого цикла после старта службы, 0..300 с |
| `-AgentServiceName` | `Zabbix Agent 2` | Имя службы Zabbix Agent 2 |
| `-AgentConfDir` | `C:\Program Files\Zabbix Agent 2\zabbix_agent2.d` | Каталог UserParameter-файлов |
| `-SkipAgent` | — | Не создавать UserParameter, не трогать агент и firewall |
| `-SkipServiceStart` | — | Зарегистрировать службу, но не запускать её |
| `-Uninstall` | — | Запустить удаление (`uninstall.exe` из payload) |
| `-RemoveData` | — | При удалении удалить также каталог `TargetRoot` |
| `-Quiet` | — | Без интерактивных сообщений (для массового развёртывания) |
| `-NoPause` | — | Не ждать нажатия Enter в конце |

Код возврата: `0` — успех, `1` — ошибка. В тихом режиме (`-Quiet`) сообщения
подавляются; при ошибке setup выводит код и оставляет распакованный payload в
`%TEMP%\HwCollectorSetup` для диагностики. При успехе временный каталог удаляется.

### Как устроен setup exe

`HwCollector-Setup-1.0.2.exe` — скомпилированный `deploy\setup.ps1` со встроенным
`payload.zip`. При запуске он:

1. Проверяет наличие прав администратора.
2. Распаковывает `%TEMP%\HwCollectorSetup\payload.zip` в
   `%TEMP%\HwCollectorSetup\pkg`.
3. Запускает `install.exe` (или `uninstall.exe` при `-Uninstall`) с переданными
   параметрами.
4. Возвращает его код возврата и при успехе удаляет `%TEMP%\HwCollectorSetup`.

`payload.zip` содержит: `hwcollector.exe`, `hwcollector-service.exe`,
`install.exe`, `uninstall.exe`, `config\hwcollector.json`, `lib\*.dll` (runtime
LibreHardwareMonitorLib и зависимости) и **оба** шаблона:
`zabbix_template_hwcollector_state.yaml`,
`zabbix_template_hwcollector_inventory.yaml`.

### Что делает установщик (`install.exe`)

1. Проверяет права администратора и ASCII-путь `TargetRoot`.
2. Находит payload рядом с собой, в `dist\` проекта или `deploy\bin\`; требует
   наличия `hwcollector.exe` и `hwcollector-service.exe`.
3. Создаёт каталоги `config`, `lib`, `out`, `logs` в `TargetRoot`.
4. Удаляет ранее зарегистрированную службу `-ServiceName` (останавливает и
   выполняет `sc.exe delete`), удаляет legacy-задачу планировщика
   `-LegacyTaskName` (если осталась от 1.0.1) и завершает процессы коллектора,
   запущенные из `TargetRoot`.
5. Копирует `hwcollector.exe`, `hwcollector-service.exe`, `config\hwcollector.json`,
   `lib\*.dll` и оба YAML-шаблона. Файлы с совпадающим SHA256 пропускаются; при
   блокировке файл переименовывается в `*.old.<id>` на том же томе, копируется
   новый, а старый удаляется или помечается на удаление при перезагрузке
   (`MoveFileEx`).
6. Объединяет существующую конфигурацию с упакованными значениями по умолчанию
   (значения пользователя сохраняются), затем выравнивает:
   - `LhmLibraryPath = <TargetRoot>\lib\LibreHardwareMonitorLib.dll`;
   - `StateOutputPath = out\hw_state.json` и `InventoryOutputPath = out\hw_inventory.json`
     (если пустые);
   - `Service.StateIntervalMinutes`, `Service.InventoryIntervalHours`,
     `Service.StartupDelaySeconds` — из параметров установщика (по умолчанию
     15 минут / 12 часов / 3 секунды).
7. Удаляет устаревшие артефакты 1.0.1: шаблон `zabbix_template_hwcollector.yaml`,
   каталог `src`, кэши `out\hw_metrics.json`, `out\hw_state.json`,
   `out\hw_inventory.json`. Удаление кэшей гарантирует немедленный первый сбор
   обоих документов после старта службы, не дожидаясь границы 15 минут / 12 часов.
8. Регистрирует службу Windows `HwCollector`:

   ```
   New-Service: "<TargetRoot>\hwcollector-service.exe", Automatic, LocalSystem
   sc.exe description HwCollector "HwCollector hardware metrics collector for Zabbix: state every 15 min, inventory twice a day."
   sc.exe failure HwCollector reset=86400 actions=restart/60000/restart/60000/restart/60000
   ```

9. Если не указан `-SkipServiceStart`: запускает службу и ждёт до 180 с появления
   обоих свежих файлов — `out\hw_state.json` и `out\hw_inventory.json` (mtime не
   старше времени запуска с запасом 2 с). На стенде служба пишет State за ~15–17 с,
   Inventory за ~17–18 с (плюс `StartupDelaySeconds`).
10. Если не указан `-SkipAgent`: создаёт `zabbix_agent2.d\hwmetrics.conf`:

    ```ini
    # Managed by HwCollector 1.0.2 deploy\install.ps1
    UserParameter=hwmetrics.state.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetState
    UserParameter=hwmetrics.inventory.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetInventory
    ```

11. Запускает службу `Zabbix Agent 2`, если она остановлена, или перезапускает её,
    чтобы применить новые UserParameter. Создаёт правило firewall
    `Zabbix Agent 2 (TCP 10050)` (входящее, TCP 10050, профили Domain/Private),
    если правила ещё нет.
12. Выполняет самопроверку обоих UserParameter через
    `zabbix_agent2.exe -c <zabbix_agent2.conf> -t <ключ>`: ожидается JSON с
    `"schema":2` и `"mode":"State"` / `"mode":"Inventory"`. При неожиданном ответе
    выводится предупреждение (установка продолжается).
13. Удаляет оставшиеся `*.old.*` от предыдущих обновлений, если они уже не заняты.

Ожидаемый финал интерактивной установки (стенд RABST02):

```
[hh:mm:ss] Unpacking HwCollector 1.0.2 payload...
[hh:mm:ss] Installing HwCollector 1.0.2 from ...\pkg to C:\ProgramData\HWCollector
[hh:mm:ss] Previous service 'HwCollector' removed.
[hh:mm:ss] Legacy scheduled task 'HWCollector' removed (Task Scheduler is no longer used).
[hh:mm:ss] Configuration aligned: state every 15 min, inventory every 12 h, startup delay 3 s.
[hh:mm:ss] Windows service 'HwCollector' registered (automatic start, failure restart).
[hh:mm:ss] Service running; first files: state 12 805 bytes, inventory 11 152 bytes.
[hh:mm:ss] Zabbix user parameters written: ...\zabbix_agent2.d\hwmetrics.conf (state + inventory)
[hh:mm:ss] Service 'Zabbix Agent 2' is Running.
[hh:mm:ss] Agent check OK: hwmetrics.state.get returned ... chars (schema 2, mode State).
[hh:mm:ss] Agent check OK: hwmetrics.inventory.get returned ... chars (schema 2, mode Inventory).
[hh:mm:ss] Installation complete.

Next steps:
  1. Import BOTH Zabbix templates:
       C:\ProgramData\HWCollector\zabbix_template_hwcollector_state.yaml
       C:\ProgramData\HWCollector\zabbix_template_hwcollector_inventory.yaml
  2. Link both templates to the host (interface pointing to this machine, TCP 10050).
     On upgrade from 1.0.1: unlink/delete the old HwCollector Hardware Metrics template.
  3. Check Latest data for hwmetrics.state.get (every 15 min) and hwmetrics.inventory.get (every 12 h).
```

### Прямой запуск `install.exe`

Если setup-обёртка не нужна, `dist\install.exe` можно запустить напрямую
(поддерживаются `-TargetRoot`, `-ServiceName`, `-LegacyTaskName`,
`-AgentServiceName`, `-AgentConfDir`, `-StateIntervalMinutes`,
`-InventoryIntervalHours`, `-StartupDelaySeconds`, `-SkipAgent`,
`-SkipServiceStart`, `-Quiet`; параметров `-Uninstall`, `-RemoveData`, `-NoPause`
у него нет):

```powershell
.\install.exe -Quiet -StateIntervalMinutes 15 -InventoryIntervalHours 12
```

`install.exe` ищет payload в своём каталоге (`dist\`), в `dist\` относительно
`deploy\` или в `deploy\bin\`; для работы нужны `hwcollector.exe`,
`hwcollector-service.exe`, `config\`, `lib\` и оба YAML-шаблона рядом.

## 2. Проверка на хосте

```powershell
# Метаданные exe
(Get-Item C:\ProgramData\HWCollector\hwcollector.exe).VersionInfo |
    Select-Object FileVersion, ProductName, CompanyName, LegalCopyright

# Служба: состояние, тип запуска, восстановление при сбое
Get-Service HwCollector | Select-Object Name, Status, StartType
sc.exe qc HwCollector
sc.exe qfailure HwCollector

# Оба JSON-документа и их размеры
Get-Item C:\ProgramData\HWCollector\out\hw_state.json,
         C:\ProgramData\HWCollector\out\hw_inventory.json |
    Select-Object Name, Length, LastWriteTime

# Валидность JSON и ключевые поля
foreach ($name in 'hw_state.json', 'hw_inventory.json') {
    $j = Get-Content "C:\ProgramData\HWCollector\out\$name" -Raw -Encoding UTF8 |
        ConvertFrom-Json
    "{0}: schema={1} version={2} mode={3} duration_ms={4} errors={5}" -f `
        $name, $j.schema, $j.collector.version, $j.collector.mode,
        $j.collector.duration_ms, @($j.collector.errors).Count
}

# Логи службы и коллектора
Get-Content C:\ProgramData\HWCollector\logs\hwcollector-service.log -Tail 20 -Encoding UTF8
Get-Content C:\ProgramData\HWCollector\logs\hwcollect.log -Tail 20 -Encoding UTF8

# Проверка именно через агент (локальный zabbix_get будет отклонён allow-list)
$agent = 'C:\Program Files\Zabbix Agent 2'
foreach ($key in 'hwmetrics.state.get', 'hwmetrics.inventory.get') {
    $raw = & "$agent\zabbix_agent2.exe" -c "$agent\zabbix_agent2.conf" -t $key
    "$key : " + (($raw -join "`n").Substring(0, 120))
}
```

Ожидается: `FileVersion = 1.0.2.0`, `CompanyName = Andrey Shikov`,
`ProductName = HwCollector`, служба `Running` с `StartType = Automatic` и
восстановлением `restart/60000` x3, `schema=2`, `version=1.0.2`,
`mode=State` у `hw_state.json` и `mode=Inventory` у `hw_inventory.json`,
`errors=0` (в State также `summary.health_status = ok` и пустой `issues`), а
`zabbix_agent2.exe -c <zabbix_agent2.conf> -t <ключ>` для обоих ключей возвращает строку с `"schema":2` и
соответствующим `"mode"`. Признак штатной службы в
`logs\hwcollector-service.log`: строки `Collection finished: mode=State, exit=0,
duration=..., fresh=True` и `mode=Inventory`. В установленном каталоге не должно
быть legacy-файлов `out\hw_metrics.json`, `zabbix_template_hwcollector.yaml` и
каталога `src`.

Локальный `zabbix_get -s 127.0.0.1` не подходит: агент принимает пассивные
подключения только с адресов из `Server=`, поэтому такой запрос отклоняется.

## 3. Настройка Zabbix

### 3.1. Импорт обоих шаблонов

UI: **Data collection → Templates → Import** — по очереди импортировать:

- `C:\ProgramData\HWCollector\zabbix_template_hwcollector_state.yaml` →
  `HwCollector Hardware State`;
- `C:\ProgramData\HWCollector\zabbix_template_hwcollector_inventory.yaml` →
  `HwCollector Hardware Inventory`.

Оба файла — канонический экспорт из Zabbix 8.0 (они же в `dist\` и `deploy\`).
Состав:

| Шаблон | Items (вкл. master) | Триггеры | LLD-правила | Прототипы items | Прототипы триггеров | Макросы |
|---|---|---|---|---|---|---|
| `HwCollector Hardware State` | 72 (master `hwmetrics.state.get` + 71) | 20 | 8 | 41 | 21 | 22 |
| `HwCollector Hardware Inventory` | 48 (master `hwmetrics.inventory.get` + 47) | 20 | 3 | 36 | 8 | 3 |

Все отображаемые наименования items, LLD-правил, триггеров, описания и opdata —
на русском языке; технические ключи `hwmetrics.*`, `hwmetrics.inv.*`, JSONPath и
имена макросов `{$HW.*}` остаются латинскими.

### 3.2. Привязка к хосту

1. Убедиться, что у хоста есть интерфейс **Zabbix agent** с IP целевой машины и
   портом 10050.
2. **Data collection → Hosts → <хост> → Templates**, добавить **оба** шаблона:
   `HwCollector Hardware State` и `HwCollector Hardware Inventory`.
3. Проверить, что макросы `{$HW.*}` видны на хосте (наследуются из шаблонов) и при
   необходимости переопределить пороги и интервальные макросы на уровне хоста.

### 3.3. Согласование интервалов

Расписание задаётся в `config\hwcollector.json` (`Service.StateIntervalMinutes`,
`Service.InventoryIntervalHours`, `Service.StartupDelaySeconds`) и параметрами
установщика `-StateIntervalMinutes` / `-InventoryIntervalHours` /
`-StartupDelaySeconds`. В Zabbix интервалы опроса master-items и контроль
устаревания настраиваются макросами шаблонов:

| Контур | Интервал сбора (по умолчанию) | Макрос интервала опроса | Макрос `nodata()` | Макрос возраста снимка |
|---|---|---|---|---|
| State | 15 мин (`Service.StateIntervalMinutes=15`) | `{$HW.STATE.INTERVAL}=15m` | `{$HW.STATE.NODATA.PERIOD}=45m` | `{$HW.STATE.DATA.AGE.MAX}=1800` с (30 мин) |
| Inventory | 12 ч (`Service.InventoryIntervalHours=12`) | `{$HW.INVENTORY.INTERVAL}=12h` | `{$HW.INVENTORY.NODATA.PERIOD}=26h` | `{$HW.INVENTORY.DATA.AGE.MAX}=129600` с (36 ч) |

Правила согласования:

- `Service.StateIntervalMinutes` и `{$HW.STATE.INTERVAL}` должны совпадать,
  `Service.InventoryIntervalHours` и `{$HW.INVENTORY.INTERVAL}` — тоже; иначе
  Zabbix лишний раз опрашивает неизменённый кэш.
- `{$HW.STATE.NODATA.PERIOD}` / `{$HW.INVENTORY.NODATA.PERIOD}` — с запасом больше
  интервала (45 мин = 3 × 15 мин; 26 ч для 12 ч), `{$HW.STATE.DATA.AGE.MAX}` /
  `{$HW.INVENTORY.DATA.AGE.MAX}` — также с запасом (1800 с = 2 × 900 с;
  129600 с = 3 × 43200 с).
- При смене интервала передайте новые `-StateIntervalMinutes` и/или
  `-InventoryIntervalHours` при запуске setup exe и обновите
  `{$HW.STATE.INTERVAL}`/`{$HW.INVENTORY.INTERVAL}` и пару
  `{$HW.STATE.NODATA.PERIOD}`/`{$HW.STATE.DATA.AGE.MAX}` или
  `{$HW.INVENTORY.NODATA.PERIOD}`/`{$HW.INVENTORY.DATA.AGE.MAX}` для соответствующего
  шаблона на хосте или в его копии.
  **Если параметры не переданы, установщик выставит значения по умолчанию: 15 мин /
  12 ч / 3 с.**

### 3.4. Первые данные

В течение первого цикла (обычно 15–40 с после запуска службы; установщик ждёт до
180 с) появляются оба файла. После привязки шаблонов и первого опроса master-items
в **Latest data** по фильтру `hwmetrics.` должны появиться значения:

- State: `hwmetrics.collector.version` = `1.0.2`,
  `hwmetrics.summary.health` = `ok`,
  `hwmetrics.cpu.load` (HwCollector: загрузка CPU),
  `hwmetrics.cpu.temperature` (HwCollector: температура CPU),
  `hwmetrics.storage.disks_total` = 4 (на стенде),
  `hwmetrics.collected_at` (unixtime);
- Inventory: `hwmetrics.inv.collector.version` = `1.0.2`,
  `hwmetrics.inv.config_hash` (8-символьный хеш),
  `hwmetrics.inv.system.uuid`, `hwmetrics.inv.board.serial`,
  `hwmetrics.inv.cpu.processor_id`, `hwmetrics.inv.collected_at`;
- обнаруженные LLD-items: `hwmetrics.disk.health[disk0]`,
  `hwmetrics.gpu.item.temperature[gpu0]`, `hwmetrics.ram.size[...]`,
  `hwmetrics.fan.rpm[...]`, `hwmetrics.inv.ram.serial[...]`,
  `hwmetrics.inv.gpu.pn[gpu0]`, `hwmetrics.inv.disk.firmware[disk3]`.

На стенде после привязки обоих шаблонов: 309 items с ключами `hwmetrics.*`
(120 шаблонных + 189 обнаруженных LLD: 180 в State, 129 в Inventory),
0 unsupported, 0 ошибок items; 11 LLD-правил без ошибок; 109 триггеров
HwCollector (40 обычных + 69 обнаруженных LLD), 0 PROBLEM.

Особенность: master-items `hwmetrics.state.get` и `hwmetrics.inventory.get` имеют
`history=0`, поэтому их `lastclock` может оставаться `0`; наличие данных
проверяйте по dependent items `hwmetrics.collected_at` и
`hwmetrics.inv.collected_at`.

## 4. Автоматическая пересборка шаблонов

Если нужно изменить состав items/триггеров, правится `tests\build_template.ps1` и
запускается:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_template.ps1
```

Скрипт:

1. Генерирует объектные модели обоих шаблонов → `tools\template_source.json`.
2. Удаляет существующие шаблоны `HwCollector Hardware State` и
   `HwCollector Hardware Inventory` (предварительно отвязывая их от хостов).
3. Импортирует оба шаблона через `configuration.import` (`format=json`).
4. Экспортирует канонические YAML в
   `deploy\zabbix_template_hwcollector_state.yaml` и
   `deploy\zabbix_template_hwcollector_inventory.yaml`.

Параметры подключения: `-Server`, `-User`, `-Password`, `-StateTemplateName`,
`-InventoryTemplateName`, `-SkipImport` (только генерация source и YAML без
обращения к Zabbix). По умолчанию используются
`http://192.168.0.166/api_jsonrpc.php`, `Admin`/`zabbix`. **Для production смените
пароль и не храните его в скрипте.**

Важно: полный запуск `build_template.ps1` пересоздаёт шаблоны с новыми
`templateid`, снимает привязку с хостов, а обнаруженные LLD-items пересоздадутся
при следующем цикле LLD. Для обновления уже привязанных шаблонов на работающем
стенде используйте **in-place импорт** из `tools\template_source.json` через
`configuration.import` по стабильным UUID (без удаления шаблонов), затем экспорт
YAML через `configuration.export`; подробности — в
[04-zabbix-template.md](04-zabbix-template.md). Импорт YAML через API на стенде
зависает (>45 с), поэтому автоматизация использует JSON-импорт, а YAML — для
ручного импорта и резервной копии. После пересборки шаблонов пересоберите
дистрибутив (`tests\build_exe.ps1`), чтобы обновить YAML внутри `payload.zip` и
setup exe.

## 5. Обновление

Единый setup exe идемпотентен. Повторный запуск обновляет exe, службу,
UserParameter и шаблоны на диске, сохраняя пользовательские значения
`config\hwcollector.json` (кроме выравниваемых `LhmLibraryPath`,
`Service.*Interval*`, `Service.StartupDelaySeconds`).

```powershell
# Обновление с сохранением интервалов 15 мин / 12 ч
.\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12

# Обновление с другими интервалами
.\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -StateIntervalMinutes 5 -InventoryIntervalHours 6

# Обновление без немедленного запуска службы
.\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -SkipServiceStart
```

Что происходит при обновлении с 1.0.1:

- служба 1.0.2 и старая задача `HWCollector` (если есть) останавливаются, файлы
  копируются с пропуском одинаковых по SHA256, заблокированные заменяются через
  rename-aside/отложенное удаление;
- `config\hwcollector.json` сохраняется и дополняется секцией `Service`;
  выравниваются `LhmLibraryPath`, `StateOutputPath`, `InventoryOutputPath`,
  `Service.StateIntervalMinutes`, `Service.InventoryIntervalHours`,
  `Service.StartupDelaySeconds`;
- регистрируется служба `HwCollector` (`Automatic`, `LocalSystem`, перезапуск при
  сбое); **если параметры не переданы, интервалы сбрасываются на 15 мин / 12 ч /
  3 с**;
- удаляются legacy-задача `HWCollector`, шаблон
  `C:\ProgramData\HWCollector\zabbix_template_hwcollector.yaml`, каталог `src`,
  кэш `out\hw_metrics.json` и оба новых кэша (для немедленного первого сбора);
- `hwmetrics.conf` перезаписывается: вместо одного `hwmetrics.get` прописываются
  `hwmetrics.state.get` и `hwmetrics.inventory.get`; агент перезапускается;
- служба запускается, установщик ждёт оба новых JSON-файла и проверяет оба
  UserParameter.

Обновление Zabbix при переходе с 1.0.1:

1. В старом шаблоне `HwCollector Hardware Metrics` отвязать хост(ы) и удалить
   шаблон (или оставить отвязанным до проверки); ключ `hwmetrics.get` больше не
   существует.
2. Импортировать `zabbix_template_hwcollector_state.yaml` и
   `zabbix_template_hwcollector_inventory.yaml` (раздел 3.1).
3. Привязать **оба** новых шаблона к хосту (раздел 3.2).
4. Проверить unsupported items, триггеры и отсутствие ошибок LLD.

Обновление шаблонов без пересоздания (для уже привязанных хостов): импортировать
актуальный `tools\template_source.json` через `configuration.import` с
`updateExisting=true` и экспортировать YAML; либо, если шаблон уже привязан и
менять состав не нужно, пересобрать дистрибутив и переустановить пакет.

## 6. Удаление

Через setup exe:

```powershell
# Удалить службу, legacy-задачу, UserParameter и перезапустить агент; данные сохранить
.\HwCollector-Setup-1.0.2.exe -Uninstall

# Полное удаление без диалогов, включая C:\ProgramData\HWCollector
.\HwCollector-Setup-1.0.2.exe -Uninstall -RemoveData -Quiet -NoPause
```

Или напрямую `dist\uninstall.exe`:

```powershell
.\uninstall.exe -Quiet -RemoveData
```

Что удаляется:

- служба `HwCollector` (останавливается и удаляется через `sc.exe delete`);
- legacy-задача `HWCollector`, если она ещё существует;
- процессы коллектора, запущенные из `TargetRoot`;
- файл `zabbix_agent2.d\hwmetrics.conf`;
- запущенный агент перезапускается, чтобы сбросить UserParameter;
- при `-RemoveData` — каталог `TargetRoot` целиком (с повторами и остановкой
  процессов, которые могли быть запущены агентом);
- временный каталог setup.

Что **не** удаляется автоматически:

- шаблоны `HwCollector Hardware State` и `HwCollector Hardware Inventory`,
  привязка к хосту и элементы данных в Zabbix (удалите вручную или через API);
- правило firewall `Zabbix Agent 2 (TCP 10050)`, созданное установщиком (удалите
  вручную, если оно больше не нужно);
- сам setup exe в каталоге распространения.

## 7. Настройка агента

Рекомендуемые параметры `zabbix_agent2.conf`:

```ini
Server=192.168.0.166
ServerActive=192.168.0.166
Hostname=RABST02
Timeout=30
```

Режимы `GetState`/`GetInventory` только читают готовые файлы и никогда не запускают
сбор, поэтому штатный ответ занимает доли секунды (запуск exe + чтение JSON).
`Timeout=30` оставляется с запасом на случай холодного старта/антивирусной
проверки; если файла ещё нет, getter возвращает валидный JSON `schema=2` с
`collected_at_unix=0` и `error`, а не запускает сбор. UserParameter-файлы из
`zabbix_agent2.d` подключаются автоматически; после изменения файла службу нужно
перезапустить.

## 8. Частые ошибки установки

| Симптом | Причина | Решение |
|---|---|---|
| `Administrator privileges are required` | Запуск без повышения прав | Запустить setup exe от имени администратора |
| `TargetRoot must contain ASCII characters only` | Кириллица/не-ASCII в `-TargetRoot` | Использовать ASCII-путь (по умолчанию `C:\ProgramData\HWCollector`) |
| `Setup payload not found` | Повреждён или переименован setup exe / запущен `install.exe` без payload рядом | Использовать `HwCollector-Setup-1.0.2.exe` из `dist\`; для `install.exe` держать рядом `hwcollector.exe`, `hwcollector-service.exe`, `config\`, `lib\` и оба YAML |
| `HwCollector payload not found near ...` | Запущен `install.exe` вне `dist\` без файлов payload | Скопировать `dist\` целиком или использовать setup exe |
| `0x80131515` при загрузке LHM | Кириллица в пути к DLL | Разместить в `C:\ProgramData\HWCollector\lib`; установщик выравнивает `LhmLibraryPath` |
| `Service 'HwCollector' did not stop` / `could not be removed` | Служба зависла или удаляется | Дождаться завершения `sc.exe delete`/перезагрузки, повторить установку |
| Служба `Zabbix Agent 2` не найдена | Нестандартное имя службы/каталог | Передать `-AgentServiceName` и `-AgentConfDir` или установить агент стандартно |
| `zabbix_get` с localhost отклонён | `Server=` не содержит 127.0.0.1 | Проверять через `zabbix_agent2.exe -c <zabbix_agent2.conf> -t hwmetrics.state.get` / `-t hwmetrics.inventory.get` |
| `Service started but both JSON files were not refreshed within 180 seconds` | Служба не смогла запустить коллектор или он падает | Проверить `logs\hwcollector-service.log`, `logs\hwcollect.log`, `config\hwcollector.json`, права на `out\`; запустить `hwcollector.exe -Mode State` вручную |
| Нет данных в Zabbix, агент работает | Шаблоны не привязаны / привязан только один / не тот интерфейс | Привязать **оба** шаблона, проверить IP/порт интерфейса и `Server=` |
| После пересборки шаблонов нет данных | Потеряна привязка к хосту (новый templateid) | Привязать оба шаблона заново |
| Сразу после установки/смены интервала сработал «снимок … устарел» | Интервал службы больше `{$HW.STATE.DATA.AGE.MAX}` / `{$HW.INVENTORY.DATA.AGE.MAX}` или макрос не обновлён | Согласовать `Service.*` и макросы шаблонов по таблице раздела 3.3 |
| После обновления интервал стал 15 мин / 12 ч | setup без параметров перезаписал `Service.*` значениями по умолчанию | Запустить setup с нужными `-StateIntervalMinutes` / `-InventoryIntervalHours` |
| В `out\` остался `hw_metrics.json` или `zabbix_template_hwcollector.yaml` | Установка 1.0.2 не завершилась | Повторить установку 1.0.2; legacy-файлы удаляются установщиком |
| `ERROR: ... used by another process` при обновлении | Файл занят процессом вне `TargetRoot` или антивирусом | Установщик делает rename-aside и отложенное удаление; перезапустить setup или перезагрузить ПК, проверить антивирус |
| Антивирус блокирует exe | Эвристика к ps2exe-упакованным exe | Подписать exe (Authenticode) и добавить в исключения после пилотного теста |

Массовое развёртывание (GPO, SCCM, Intune), Zabbix proxies и профили интервалов
описаны в [06-roadmap.md](06-roadmap.md).
