# Установка и настройка (1.0.3 и 1.1.x)

## Предварительные требования

- Windows 10/11 (проверено на Windows 11 Pro 26300/26200) или Windows Server (x64).
- **1.1.x:** PowerShell на целевом ПК не требуется — `hwcollector.exe`,
  `hwcollector-service.exe` и `hwcollector-setup.exe` собраны как single-file
  self-contained .NET 10 LTS.
  **1.0.3:** требовался системный Windows PowerShell 5.1 (ps2exe); отдельных
  модулей и `.ps1`-скриптов на целевом ПК тоже не было.
- Права локального администратора (или запуск от `SYSTEM` через GPO/SCCM/Intune).
- Zabbix Server 7.0 / 7.4 / 8.0 (для каждой ветки — свой YAML из `deploy\`).
- Zabbix Agent 2 на целевом хосте; установщик запускает службу, если она остановлена,
  и перезапускает её после изменения UserParameter.
- Свободный входящий TCP 10050 от Zabbix Server/Proxy к агенту (пассивные проверки).
- Каталог установки — только ASCII-путь. По умолчанию `C:\ProgramData\HWCollector`;
  кириллица в пути к `LibreHardwareMonitorLib.dll` приводит к ошибке загрузки
  `0x80131515`, а `TargetRoot` с не-ASCII символами отклоняется установщиком.
  Сам setup exe также запускается из ASCII-каталога (например, `C:\Dist`):
  Встроенный payload распаковывается ps2exe через `%TEMP%\HwCollectorSetup`, и запуск
  из каталога с кириллицей может завершиться ошибкой
  `Error creating '...\Temp\HwCollectorSetup\payload.zip'`.
- Служба Windows `HwCollector` (`hwcollector-service.exe`) — планировщик задач
  Windows не используется.
- Доступ в интернет не требуется: драйвер PawnIO и `smartctl.exe` входят в
  поставку (`tools\pawnio\PawnIO_setup.exe`, `tools\smartctl\smartctl.exe`).
  Драйвер PawnIO необходим для сенсоров платы LibreHardwareMonitor 0.9.6
  (вентиляторы, напряжения CMOS/Vcore/+12/+5/+3,3 В, температуры платы).

## 1. Установка через единый setup exe

> **Актуальная версия — 1.1.1.** Пакеты: `HwCollector-Setup-1.1.1.exe`,
> `HwCollector-1.1.1-x64.msi` и `HwCollector-1.1.1-x64.intunewin` (подробности,
> ProductCode и проверенные сценарии — раздел 9). Команды для 1.1.1:
>
> ```powershell
> cd C:\Dist
> .\HwCollector-Setup-1.1.1.exe                                   # интерактивно
> .\HwCollector-Setup-1.1.1.exe -Quiet -NoPause `
>     -StateIntervalMinutes 15 -InventoryIntervalHours 12         # тихо
> msiexec /i "HwCollector-1.1.1-x64.msi" /qn                       # MSI
> ```
>
> Параметры setup exe в 1.1.1 совместимы с 1.0.3 (таблица ниже). Далее в этом
> разделе подробно описана механика установщика 1.0.3 (`setup.ps1` + `payload.zip`
> + `install.exe`/`uninstall.exe`); в 1.1.x её заменяет `hwcollector-setup.exe`
> с глаголами `install`/`prepare`/`deploy`/`configure`/`uninstall`/`uninstall-finish`
> и self-relocate из путей с кириллицей, а внешние результаты (служба, файлы,
> UserParameter, самопроверка) те же.

Ниже для справки — детали установщика 1.0.3 (ps2exe). Скачайте
`HwCollector-Setup-1.0.3.exe` из GitHub Releases (артефакты сборки
не хранятся в git; локальная сборка создаёт файл в `dist\`) — 6 182 912 Б,
SHA256 `6803A7645A6F628E6775C8BCA18BB6A856FA7722D63676B78F8091CDF7EB93DA`
— скопируйте в ASCII-каталог (например, `C:\Dist`) и запустите от имени администратора
(двойным щелчком с повышением прав или из консоли PowerShell, запущенной от
администратора):

```powershell
cd C:\Dist
.\HwCollector-Setup-1.0.3.exe
```

Для автоматической установки на парк без диалогов и паузы:

```powershell
.\HwCollector-Setup-1.0.3.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12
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
| `-SkipPawnIO` | — | Не раскладывать и не устанавливать драйвер PawnIO из поставки |
| `-SkipSmartCtl` | — | Не раскладывать `tools\smartctl\smartctl.exe` из поставки |
| `-SkipServiceStart` | — | Зарегистрировать службу, но не запускать её |
| `-Uninstall` | — | Запустить удаление (`uninstall.exe` из payload) |
| `-RemoveData` | — | При удалении удалить также каталог `TargetRoot` |
| `-Quiet` | — | Без интерактивных сообщений (для массового развёртывания) |
| `-NoPause` | — | Не ждать нажатия Enter в конце |

Код возврата: `0` — успех, `1` — ошибка. В тихом режиме (`-Quiet`) сообщения
подавляются; при ошибке setup выводит код и оставляет распакованный payload в
`%TEMP%\HwCollectorSetup` для диагностики. При успехе временный каталог удаляется.

### Как устроен setup exe

`HwCollector-Setup-1.0.3.exe` — скомпилированный `deploy\setup.ps1` со встроенным
`payload.zip` (6 152 760 Б, SHA256
`F7BC865A2CC042BCD35A6F27A9D9DDB633978DDC1F43F753AFA037B4E420872C`). При запуске он:

1. Проверяет наличие прав администратора.
2. Распаковывает `%TEMP%\HwCollectorSetup\payload.zip` в
   `%TEMP%\HwCollectorSetup\pkg`.
3. Запускает `install.exe` (или `uninstall.exe` при `-Uninstall`) с переданными
   параметрами (включая `-SkipPawnIO` и `-SkipSmartCtl`).
4. Возвращает его код возврата и при успехе удаляет `%TEMP%\HwCollectorSetup`.

`payload.zip` содержит: `hwcollector.exe`, `hwcollector-service.exe`,
`install.exe`, `uninstall.exe`, `config\hwcollector.json`, `lib\*.dll` (runtime
LibreHardwareMonitorLib и зависимости), `tools\pawnio\PawnIO_setup.exe`,
`tools\smartctl\smartctl.exe` и **оба** шаблона:
`zabbix_template_hwcollector_state.yaml`,
`zabbix_template_hwcollector_inventory.yaml`.

### Что делает установщик (`install.exe`)

1. Проверяет права администратора и ASCII-путь `TargetRoot`.
2. Находит payload рядом с собой, в `dist\` проекта или в `deploy\bin\`; требует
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
6. Проверяет SHA256 встроенных `smartctl.exe` и `PawnIO_setup.exe` (закреплённые
   значения), а для `PawnIO_setup.exe` дополнительно Authenticode-подпись
   (`Valid`). Непрошедшие проверку инструменты не раскладываются и не
   запускаются. Затем раскладывает встроенные инструменты (1.0.3):
   - если не указан `-SkipSmartCtl`: копирует `tools\smartctl\smartctl.exe` в
     `TargetRoot\tools\smartctl\smartctl.exe` (`Bundled smartctl.exe deployed
     (tools\smartctl\smartctl.exe).`); если файла нет в payload — предупреждение
     `Bundled smartctl.exe is missing in the payload; native SMART providers
     will be used.`;
   - если не указан `-SkipPawnIO`: копирует `tools\pawnio\PawnIO_setup.exe` в
     `TargetRoot\tools\pawnio\PawnIO_setup.exe` и проверяет службу `PawnIO`:
     - служба `Running` — `PawnIO driver is already installed and running.`;
     - служба существует, но остановлена — `Start-Service` →
       `PawnIO driver started.`;
     - службы нет — запускает `PawnIO_setup.exe -install -silent -Wait` и ждёт
       появления службы до 20 с → `PawnIO driver installed.`;
     - ненулевой код установщика PawnIO или отсутствие службы — предупреждение
       (`PawnIO installer exited with code N; ...` / `PawnIO installer returned
       0, but the PawnIO service is still missing.`), установка продолжается;
     - нет `PawnIO_setup.exe` в payload — предупреждение
       `Bundled PawnIO_setup.exe is missing in the payload; LHM SuperIO sensors
       may stay empty.`.
7. Объединяет существующую конфигурацию с упакованными значениями по умолчанию
   (значения пользователя сохраняются), затем выравнивает:
   - `LhmLibraryPath = <TargetRoot>\lib\LibreHardwareMonitorLib.dll`;
   - `SmartCtlPath = <TargetRoot>\tools\smartctl\smartctl.exe` (абсолютный путь),
     если `tools\smartctl\smartctl.exe` присутствует в `TargetRoot`;
     `SmartCtlOnlyIfNeeded` по умолчанию `true` (из `config\hwcollector.json`);
   - `StateOutputPath = out\hw_state.json` и `InventoryOutputPath = out\hw_inventory.json`
     (если пустые);
   - `Service.StateIntervalMinutes`, `Service.InventoryIntervalHours`,
     `Service.StartupDelaySeconds` — из параметров установщика (по умолчанию
     15 минут / 12 часов / 3 секунды).
8. Удаляет устаревшие артефакты 1.0.1: шаблон `zabbix_template_hwcollector.yaml`,
   каталог `src`, кэши `out\hw_metrics.json`, `out\hw_state.json`,
   `out\hw_inventory.json`. Удаление кэшей гарантирует немедленный первый сбор
   обоих документов после старта службы, не дожидаясь границы 15 минут / 12 часов.
9. Регистрирует службу Windows `HwCollector`:

   ```
   New-Service: "<TargetRoot>\hwcollector-service.exe", Automatic, LocalSystem
   sc.exe description HwCollector "HwCollector hardware metrics collector for Zabbix: state every 15 min, inventory twice a day."
   sc.exe failure HwCollector reset=86400 actions=restart/60000/restart/60000/restart/60000
   ```

10. Если не указан `-SkipServiceStart`: запускает службу и ждёт до 180 с появления
    обоих свежих файлов — `out\hw_state.json` и `out\hw_inventory.json` (mtime не
    старше времени запуска с запасом 2 с). На стендах служба пишет State за
    ~11–18 с, Inventory за ~11–16 с (плюс `StartupDelaySeconds`); полная установка
    setup exe на stand-01 заняла ~52 с.
11. Если не указан `-SkipAgent`: создаёт `zabbix_agent2.d\hwmetrics.conf`:

    ```ini
    # Managed by HwCollector 1.0.3 deploy\install.ps1
    UserParameter=hwmetrics.state.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetState
    UserParameter=hwmetrics.inventory.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetInventory
    ```

12. Запускает службу `Zabbix Agent 2`, если она остановлена, или перезапускает её,
    чтобы применить новые UserParameter. Создаёт правило firewall
    `Zabbix Agent 2 (TCP 10050)` (входящее, TCP 10050, профили Domain/Private),
    если правила ещё нет.
13. Выполняет самопроверку обоих UserParameter через
    `zabbix_agent2.exe -c <zabbix_agent2.conf> -t <ключ>`: ожидается JSON с
    `"schema":2` и `"mode":"State"` / `"mode":"Inventory"`. При неожиданном ответе
    выводится предупреждение (установка продолжается).
14. Удаляет оставшиеся `*.old.*` от предыдущих обновлений, если они уже не заняты.

Ожидаемый финал интерактивной установки (пример для стенда stand-01; строки про
службу, legacy-задачу и драйвер PawnIO зависят от состояния ПК до установки):

```
[hh:mm:ss] Unpacking HwCollector 1.0.3 payload...
[hh:mm:ss] Installing HwCollector 1.0.3 from ...\pkg to C:\ProgramData\HWCollector
[hh:mm:ss] Previous service 'HwCollector' removed.
[hh:mm:ss] Legacy scheduled task 'HWCollector' removed (Task Scheduler is no longer used).
[hh:mm:ss] Bundled smartctl.exe deployed (tools\smartctl\smartctl.exe).
[hh:mm:ss] Installing PawnIO driver (LibreHardwareMonitor SuperIO sensors)...
[hh:mm:ss] PawnIO driver installed.
[hh:mm:ss] Configuration aligned: state every 15 min, inventory every 12 h, startup delay 3 s.
[hh:mm:ss] Windows service 'HwCollector' registered (automatic start, failure restart).
[hh:mm:ss] Service running; first files: state 13 000 bytes, inventory 11 399 bytes.
[hh:mm:ss] Zabbix user parameters written: C:\Program Files\Zabbix Agent 2\zabbix_agent2.d\hwmetrics.conf (state + inventory)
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

При повторной установке на ПК, где драйвер PawnIO уже стоит, вместо строк
`Installing PawnIO driver...`/`PawnIO driver installed.` выводится
`PawnIO driver is already installed and running.` (или `PawnIO driver started.`).

### Прямой запуск `install.exe`

Если setup-обёртка не нужна, `dist\install.exe` можно запустить напрямую
(поддерживаются `-TargetRoot`, `-ServiceName`, `-LegacyTaskName`,
`-AgentServiceName`, `-AgentConfDir`, `-StateIntervalMinutes`,
`-InventoryIntervalHours`, `-StartupDelaySeconds`, `-SkipAgent`,
`-SkipPawnIO`, `-SkipSmartCtl`, `-SkipServiceStart`, `-Quiet`; параметров
`-Uninstall`, `-RemoveData`, `-NoPause` у него нет):

```powershell
.\install.exe -Quiet -StateIntervalMinutes 15 -InventoryIntervalHours 12
```

`install.exe` ищет payload в своём каталоге (`dist\`), в `dist\` относительно
`deploy\` или в `deploy\bin\`; для работы нужны `hwcollector.exe`,
`hwcollector-service.exe`, `config\`, `lib\`, `tools\pawnio\`, `tools\smartctl\`
и оба YAML-шаблона рядом.

## 2. Проверка на хосте

```powershell
# Метаданные exe
(Get-Item C:\ProgramData\HWCollector\hwcollector.exe).VersionInfo |
    Select-Object FileVersion, ProductName, CompanyName, LegalCopyright

# Службы: HwCollector и драйвер PawnIO
Get-Service HwCollector, PawnIO | Select-Object Name, Status, StartType
sc.exe qc HwCollector
sc.exe qfailure HwCollector

# Встроенные инструменты и конфигурация
Get-Item C:\ProgramData\HWCollector\tools\pawnio\PawnIO_setup.exe,
         C:\ProgramData\HWCollector\tools\smartctl\smartctl.exe |
    Select-Object FullName, Length
Get-Content C:\ProgramData\HWCollector\config\hwcollector.json -Raw -Encoding UTF8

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
    "   platform={0}/{1}/{2}/{3}" -f $j.platform.kind, $j.platform.confidence,
        $j.platform.chassis_type, $j.platform.chassis_code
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

Ожидается: `FileVersion = 1.1.1.0` (в 1.0.3 — `1.0.3.0`), `CompanyName = Andrey Shikov`,
`ProductName = HwCollector`, службы `HwCollector` и `PawnIO` в состоянии
`Running` (`HwCollector` — `StartType = Automatic` с восстановлением
`restart/60000` x3), `schema=2`, `version=1.1.1` (в 1.0.3 — `1.0.3`), `mode=State` у `hw_state.json`
и `mode=Inventory` у `hw_inventory.json`, `errors=0` (в State также
`summary.health_status = ok` и пустой `issues`), в `platform` — класс платформы
(`desktop`, `laptop`, `thin_client`, `mini_pc`, `server` или `unknown`), а
`zabbix_agent2.exe -c <zabbix_agent2.conf> -t <ключ>` для обоих ключей возвращает
строку с `"schema":2` и соответствующим `"mode"`. Признак штатной службы в
`logs\hwcollector-service.log`: строки `Collection finished: mode=State, exit=0,
duration=..., fresh=True` и `mode=Inventory`. В установленном каталоге не должно
быть legacy-файлов `out\hw_metrics.json`, `zabbix_template_hwcollector.yaml` и
каталога `src`. В `config\hwcollector.json` должно быть
`"SmartCtlOnlyIfNeeded": true` и абсолютный `SmartCtlPath`
(`C:\ProgramData\HWCollector\tools\smartctl\smartctl.exe`).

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
Рядом в поставке 1.1.1 лежат копии для Zabbix 7.4 и 7.0 —
`zabbix_template_hwcollector_state_7.4.yaml`, `..._7.0.yaml` и
`zabbix_template_hwcollector_inventory_7.4.yaml`, `..._7.0.yaml` (отличаются
только строкой версии в заголовке; импорт проверен на 7.4 и 8.0). Состав:

| Шаблон | Items (вкл. master) | Триггеры | LLD-правила | Прототипы items | Прототипы триггеров | Макросы |
|---|---|---|---|---|---|---|
| `HwCollector Hardware State` | 80 (master `hwmetrics.state.get` + 79) | 21 | 8 | 43 | 21 | 22 |
| `HwCollector Hardware Inventory` | 51 (master `hwmetrics.inventory.get` + 50) | 20 | 3 | 39 | 8 | 3 |

В State-шаблоне 1.0.3 добавлены 4 зависимых item платформы
(`hwmetrics.platform.kind`, `.confidence`, `.chassis_type`, `.chassis_code`) и
`hwmetrics.cooling.cpu_fan_present` (всего 72 → 77). В Inventory добавлено поле
`platform` в JSON (состав items 1.0.3 — 48). В 1.1.1 добавлены метрики драйвера
GPU: State — `hwmetrics.gpu.driver_state`, `hwmetrics.gpu.basic_count`,
`hwmetrics.gpu.vendor_count`, прототипы LLD `driver_kind`/`basic_driver` и триггер
«GPU работает на базовом драйвере Майкрософт» (`last(...hwmetrics.gpu.basic_count)>0`);
Inventory — `hwmetrics.inv.gpu.driver_state`/`basic_count`/`vendor_count`,
прототипы LLD `driver_kind`, `driver_provider`, `driver_inf`.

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

- State: `hwmetrics.collector.version` = `1.1.1` (в 1.0.3 — `1.0.3`),
  `hwmetrics.summary.health` = `ok`,
  `hwmetrics.platform.kind` / `.confidence` / `.chassis_type` / `.chassis_code`
  (например, `desktop` / `high` / `Desktop` / `3`),
  `hwmetrics.board.chipset` (например, `Intel Z690`),
  `hwmetrics.cooling.cpu_fan_present` и `hwmetrics.cooling.cpu_fan_rpm`,
  `hwmetrics.cpu.load` (HwCollector: загрузка CPU),
  `hwmetrics.cpu.temperature` (HwCollector: температура CPU),
  `hwmetrics.storage.disks_total` (на стенде stand-01 — 4),
  `hwmetrics.collected_at` (unixtime);
- Inventory: `hwmetrics.inv.collector.version` = `1.1.1` (в 1.0.3 — `1.0.3`),
  `hwmetrics.inv.config_hash` (8-символьный хеш),
  `hwmetrics.inv.system.uuid`, `hwmetrics.inv.board.serial`,
  `hwmetrics.inv.cpu.processor_id`, `hwmetrics.inv.collected_at`;
- обнаруженные LLD-items: `hwmetrics.disk.health[disk0]`,
  `hwmetrics.gpu.item.temperature[gpu0]`, `hwmetrics.ram.size[...]`,
  `hwmetrics.fan.rpm[...]`, `hwmetrics.inv.ram.serial[...]`,
  `hwmetrics.inv.gpu.pn[gpu0]`, `hwmetrics.inv.disk.firmware[disk3]`.

**Важно (первое обнаружение LLD):** LLD-правила и прототипы Inventory —
зависимые items от master `hwmetrics.inventory.get` (интервал 12 ч). При первом
опросе master создаются обнаруженные items (`RAM [...]`, `Диск [...]`,
`GPU [...]`), но их значения появляются только при следующем опросе master
(до 12 ч): новые зависимые items не получают значение из уже обработанного
опроса. Это поведение Zabbix (так же в 1.0.3), а не ошибка сбора. Чтобы
заполнить их сразу, выполните Check now (`task.create`, `type: 6`) для
`hwmetrics.inventory.get` **ещё раз** после появления LLD-items или дождитесь
следующего цикла Inventory.

Контрольные числа приёмки 1.0.3 (после Check now обоих master-items; для
Inventory — повторный Check now после создания LLD-items):

- **stand-01:** 314 items с ключами `hwmetrics.*` (125 шаблонных: 77 State + 48
  Inventory; 189 обнаруженных LLD: 107 State + 82 Inventory), 0 unsupported,
  0 ошибок items; 11 LLD-правил без ошибок; 109 триггеров HwCollector (40 обычных
  + 69 обнаруженных LLD: 50 State + 19 Inventory), всего на хосте 118 триггеров
  (ещё 9 — от посторонних шаблонов ORTP), PROBLEM HwCollector — 0.
- **stand-02:** 260 items с ключами `hwmetrics.*` (125 шаблонных + 135 LLD:
  65 State + 70 Inventory), 0 unsupported, 0 ошибок items; 11 LLD-правил без
  ошибок; 79 триггеров HwCollector (40 обычных + 39 LLD: 23 State + 16 Inventory),
  PROBLEM — 0.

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

1. Генерирует объектные модели обоих шаблонов → `tools\template_source.json`
   (1 138 568 Б, SHA256
   `2E3C1998385108B06DA1966D99284DABD1C76AC62234DBE7DEE623E8766149DD`).
2. Удаляет существующие шаблоны `HwCollector Hardware State` и
   `HwCollector Hardware Inventory` (предварительно отвязывая их от хостов).
3. Импортирует оба шаблона через `configuration.import` (`format=json`).
4. Экспортирует канонические YAML в
   `deploy\zabbix_template_hwcollector_state.yaml` (131 235 Б, SHA256
   `32B639C22C8260A07E8DA8A28DE27B2FA6B5972A23010DDDBD1A046EA3EDC351`) и
   `deploy\zabbix_template_hwcollector_inventory.yaml` (97 300 Б, SHA256
   `E94427ACE9DF96770BA97B6CE58A5C19B2420C05FCD80BB58F18D54105E7C7A9`).
   Копии для 7.4 (`*_7.4.yaml`) и 7.0 (`*_7.0.yaml`) отличаются от 8.0 только
   строкой `version:` в заголовке (хеши, соответственно, свои; см.
   `tools\checksums.sha256`/git).

Параметры подключения: `-Server`, `-User`, `-Password` (или переменные
окружения `ZABBIX_URL`, `ZABBIX_USER`, `ZABBIX_PASSWORD`), `-StateTemplateName`,
`-InventoryTemplateName`, `-SkipImport` (только генерация source и YAML без
обращения к Zabbix), `-InPlace` (in-place импорт без удаления шаблонов с
автоматическим удалением дублей триггеров). Значения по умолчанию для адреса и
учётных данных не заданы; пароль и внутренние адреса в репозитории не хранятся.

Важно: полный запуск `build_template.ps1` пересоздаёт шаблоны с новыми
`templateid`, снимает привязку с хостов, а обнаруженные LLD-items пересоздадутся
при следующем цикле LLD. Для обновления уже привязанных шаблонов на работающем
стенде используйте **in-place импорт** из `tools\template_source.json` через
`configuration.import` по стабильным UUID (без удаления шаблонов), затем экспорт
YAML через `configuration.export`; подробности — в
[04-zabbix-template.md](04-zabbix-template.md). Импорт YAML через API на стенде
зависает (>45 с), поэтому автоматизация использует JSON-импорт, а YAML — для
ручного импорта и резервной копии. После пересборки шаблонов пересоберите
дистрибутив 1.1.1 (`tests\build_dotnet.ps1`, затем `tests\build_msi.ps1` и
`tests\build_intune.ps1`), чтобы обновить YAML внутри setup/MSI/Intune; для
legacy-поставки 1.0.3 используется `tests\build_exe.ps1`.

## 5. Обновление

> **1.1.1:** обновление с 1.0.3 или 1.1.0 — запустить пакет 1.1.1 поверх (`msiexec /i`
> для MSI или `HwCollector-Setup-1.1.1.exe`); для MSI работает
> major upgrade (ProductCode выводится из версии, UpgradeCode постоянный).
> `config\hwcollector.json` и `out\` сохраняются, `hwmetrics.conf`
> перезаписывается на коллектор этого каталога. Удаление:
> `msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn [REMOVEDATA=1]`.

Единый setup exe идемпотентен. Повторный запуск обновляет exe, службу,
UserParameter, шаблоны на диске и встроенные инструменты, сохраняя пользовательские
значения `config\hwcollector.json` (кроме выравниваемых `LhmLibraryPath`,
`SmartCtlPath`, `Service.*Interval*`, `Service.StartupDelaySeconds`).

```powershell
# Обновление с сохранением интервалов 15 мин / 12 ч
.\HwCollector-Setup-1.1.1.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12

# Обновление с другими интервалами
.\HwCollector-Setup-1.1.1.exe -Quiet -NoPause -StateIntervalMinutes 5 -InventoryIntervalHours 6

# Обновление без немедленного запуска службы
.\HwCollector-Setup-1.1.1.exe -Quiet -NoPause -SkipServiceStart

# То же через MSI (для будущих версий — тем же /i с новым MSI)
msiexec /i HwCollector-1.1.1-x64.msi /qn STATEINTERVALMINUTES=15 INVENTORYINTERVALHOURS=12
```

### Обновление с 1.0.2 на 1.0.3

Что делает установщик:

- останавливает и перерегистрирует службу 1.0.2, заменяет `hwcollector.exe` /
  `hwcollector-service.exe` (одинаковые по SHA256 файлы пропускаются);
- раскладывает `tools\pawnio\PawnIO_setup.exe` и `tools\smartctl\smartctl.exe`,
  устанавливает/запускает драйвер PawnIO, если служба `PawnIO` ещё не `Running`;
- дописывает в `config\hwcollector.json` абсолютный `SmartCtlPath` и сохраняет
  пользовательские значения (на стенде stand-01 конфиг 1 284 Б, SHA256
  `EB14340D932E64D9CF7F4E71FF7565438F841B2A1C8B017365DF7C97B42504AB`);
- перезаписывает оба YAML-шаблона и `hwmetrics.conf` (шапка
  `# Managed by HwCollector 1.0.3 deploy\install.ps1`), перезапускает
  `Zabbix Agent 2`, удаляет старые кэши для немедленного первого сбора и
  проверяет оба UserParameter.

Что нужно сделать в Zabbix после установки 1.0.3:

1. Импортировать `tools\template_source.json` in-place через
   `configuration.import` (`format=json`, `rules.templates.updateExisting=true`)
   и экспортировать YAML через `configuration.export`; при ручном обновлении
   через UI — импортировать обновлённые YAML из `C:\ProgramData\HWCollector\`.
   Шаблон State получит 5 новых items (77 вместо 72), Inventory — прежние 48
   items (в JSON добавлено поле `platform`).
2. **Удалить старый триггер «HwCollector: вентилятор CPU не вращается»** на
   шаблоне State (старое выражение `last(...cooling.cpu_fan_rpm)<{$HW.FAN.MIN.RPM}`
   без `cpu_fan_present`): Zabbix 8 при `updateExisting=true` обновляет items по
   UUID, но триггер с изменённым выражением создаёт заново с новым `triggerid`.
   После импорта в шаблоне окажутся два триггера с таким именем — удалить старый
   (у него в выражении нет `hwmetrics.cooling.cpu_fan_present`), оставить новый
   (`last(...cooling.cpu_fan_present)=1 and
   last(...cooling.cpu_fan_rpm)<{$HW.FAN.MIN.RPM}`).
3. Выполнить Check now (`task.create` с `type: 6` для master-items
   `hwmetrics.state.get` и `hwmetrics.inventory.get`) и убедиться: 0 unsupported
   items и ошибок LLD, `hwmetrics.collector.version = 1.0.3`, заполнены
   `platform.*`, `cooling.cpu_fan_present`, `board.chipset`; триггеров HwCollector
   на stand-01 — 109 (50 State LLD + 19 Inventory LLD + 40 обычных), на stand-02 —
   79 (23 State LLD + 16 Inventory LLD + 40 обычных), 0 PROBLEM.

### Обновление с 1.0.1

Что происходит при обновлении с 1.0.1:

- служба 1.0.2 и старая задача `HWCollector` (если есть) останавливаются, файлы
  копируются с пропуском одинаковых по SHA256, заблокированные заменяются через
  rename-aside/отложенное удаление;
- `config\hwcollector.json` сохраняется и дополняется секцией `Service`;
  выравниваются `LhmLibraryPath`, `SmartCtlPath`, `StateOutputPath`,
  `InventoryOutputPath`, `Service.StateIntervalMinutes`,
  `Service.InventoryIntervalHours`, `Service.StartupDelaySeconds`;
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

**1.1.1** (setup exe или MSI):

```powershell
# Удалить службу, legacy-задачу, UserParameter и перезапустить агент; данные сохранить
.\HwCollector-Setup-1.1.1.exe -Uninstall -Quiet -NoPause
msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn

# Полное удаление без диалогов, включая C:\ProgramData\HWCollector
.\HwCollector-Setup-1.1.1.exe -Uninstall -RemoveData -Quiet -NoPause
msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn REMOVEDATA=1
```

Напрямую `hwcollector-setup.exe` (1.1.x, глагол `uninstall`) или `dist\uninstall.exe` (1.0.3):

```powershell
.\hwcollector-setup.exe uninstall --remove-data --quiet
.\uninstall.exe -Quiet -RemoveData
```

Что удаляется:

- служба `HwCollector` (останавливается и удаляется через `sc.exe delete`);
- legacy-задача `HWCollector`, если она ещё существует;
- процессы коллектора, запущенные из `TargetRoot`;
- файл `zabbix_agent2.d\hwmetrics.conf`;
- запущенный агент перезапускается, чтобы сбросить UserParameter;
- при `-RemoveData` — каталог `TargetRoot` целиком (включая `tools\pawnio` и
  `tools\smartctl`, с повторами и остановкой процессов, которые могли быть
  запущены агентом);
- временный каталог setup.

Что **не** удаляется автоматически:

- драйвер PawnIO, установленный в систему (служба `PawnIO` остаётся; при
  необходимости удалите его отдельно);
- шаблоны `HwCollector Hardware State` и `HwCollector Hardware Inventory`,
  привязка к хосту и элементы данных в Zabbix (удалите вручную или через API);
- правило firewall `Zabbix Agent 2 (TCP 10050)`, созданное установщиком (удалите
  вручную, если оно больше не нужно);
- сам setup exe в каталоге распространения.

## 7. Настройка агента

Рекомендуемые параметры `zabbix_agent2.conf`:

```ini
Server=zabbix.example.local
ServerActive=zabbix.example.local
Hostname=stand-01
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
| `Error creating '...\Temp\HwCollectorSetup\payload.zip'` | Запуск setup exe 1.0.3 (ps2exe) из каталога с кириллицей (например, из папки репозитория) | Скопировать `HwCollector-Setup-1.0.3.exe` в ASCII-каталог (`C:\Dist`) и запустить оттуда; setup 1.1.x перезапускает себя из ASCII-копии сам |
| `Setup payload not found` / `HwCollector payload not found near ...` | Повреждён или переименован setup exe / запущен `install.exe` вне `dist\` без файлов payload | Использовать setup exe из `dist\` (в 1.1.x `hwcollector-setup.exe` содержит все файлы); для `install.exe` держать рядом `hwcollector.exe`, `hwcollector-service.exe`, `config\`, `lib\`, `tools\` и оба YAML |
| `0x80131515` при загрузке LHM | Кириллица в пути к DLL | Разместить в `C:\ProgramData\HWCollector\lib`; установщик выравнивает `LhmLibraryPath` |
| Пустые `cooling`/`voltages`, нет сенсоров `Motherboard` | Не установлен/не запущен драйвер PawnIO (LHM 0.9.6 без него не отдаёт SuperIO/EC-сенсоры) | Проверить `Get-Service PawnIO`; установить повторно без `-SkipPawnIO` или вручную `C:\ProgramData\HWCollector\tools\pawnio\PawnIO_setup.exe -install -silent`, затем `Start-Service PawnIO` |
| `PawnIO installer exited with code N; LHM SuperIO sensors ... may stay empty` / `PawnIO installer returned 0, but the PawnIO service is still missing` | Установщик PawnIO не смог зарегистрировать драйвер (политика, антивирус, права) | Установить драйвер вручную из `tools\pawnio\PawnIO_setup.exe`, проверить службу `PawnIO` и журнал установки |
| `PawnIO service exists but could not be started` | Служба PawnIO есть, но не запускается | Проверить `Get-Service PawnIO`, запустить `Start-Service PawnIO` вручную, перезагрузить ПК |
| `Bundled PawnIO_setup.exe is missing in the payload` | Повреждён/неполный payload или нестандартная сборка | Пересобрать `dist\` (`tests\build_exe.ps1`) и переустановить пакет |
| `Bundled PawnIO_setup.exe failed integrity check` / `Bundled smartctl.exe SHA256 mismatch` | Подменён/повреждён бинарник в payload | Не использовать такой пакет; пересобрать из проверенных исходников и сверить `tools\checksums.sha256` |
| `Bundled smartctl.exe is missing in the payload; native SMART providers will be used` | `smartctl.exe` отсутствует в payload (или сборка с `-SkipSmartCtl`) | Сбор работает на нативных источниках (ATA WMI, LHM NVMe); для полного SMART пересобрать пакет с `tools\smartctl\smartctl.exe` и установить без `-SkipSmartCtl` |
| В логе коллектора `smartctl skipped: native SMART coverage ... covers ... disk(s).` | `SmartCtlOnlyIfNeeded=true`, нативные источники покрывают все диски | Штатное поведение (DEBUG-запись), действий не требуется |
| `Service 'HwCollector' did not stop` / `could not be removed` | Служба зависла или удаляется | Дождаться завершения `sc.exe delete`/перезагрузки, повторить установку |
| Служба `Zabbix Agent 2` не найдена | Нестандартное имя службы/каталог | Передать `-AgentServiceName` и `-AgentConfDir` или установить агент стандартно |
| `zabbix_get` с localhost отклонён | `Server=` не содержит 127.0.0.1 | Проверять через `zabbix_agent2.exe -c <zabbix_agent2.conf> -t hwmetrics.state.get` / `-t hwmetrics.inventory.get` |
| `Service started but both JSON files were not refreshed within 180 seconds` | Служба не смогла запустить коллектор или он падает | Проверить `logs\hwcollector-service.log`, `logs\hwcollect.log`, `config\hwcollector.json`, права на `out\`; запустить `hwcollector.exe -Mode State` вручную |
| Нет данных в Zabbix, агент работает | Шаблоны не привязаны / привязан только один / не тот интерфейс | Привязать **оба** шаблона, проверить IP/порт интерфейса и `Server=` |
| После пересборки шаблонов нет данных | Потеряна привязка к хосту (новый templateid) | Привязать оба шаблона заново |
| После обновления шаблона State два триггера «вентилятор CPU не вращается» (или ложное срабатывание на плате без CPU-вентилятора) | Остался старый триггер с выражением без `cpu_fan_present` | Удалить старый триггер (в выражении нет `hwmetrics.cooling.cpu_fan_present`), оставить новый с `cpu_fan_present=1 and cpu_fan_rpm<...` |
| Сразу после установки/смены интервала сработал «снимок … устарел» | Интервал службы больше `{$HW.STATE.DATA.AGE.MAX}` / `{$HW.INVENTORY.DATA.AGE.MAX}` или макрос не обновлён | Согласовать `Service.*` и макросы шаблонов по таблице раздела 3.3 |
| После обновления интервал стал 15 мин / 12 ч | setup без параметров перезаписал `Service.*` значениями по умолчанию | Запустить setup с нужными `-StateIntervalMinutes` / `-InventoryIntervalHours` |
| В `out\` остался `hw_metrics.json` или `zabbix_template_hwcollector.yaml` | Установка не завершилась | Повторить установку (1.1.1 или 1.0.3); legacy-файлы удаляются установщиком |
| `ERROR: ... used by another process` при обновлении | Файл занят процессом вне `TargetRoot` или антивирусом | Установщик делает rename-aside и отложенное удаление; перезапустить setup или перезагрузить ПК, проверить антивирус |
| Антивирус блокирует exe | Эвристика к ps2exe-упакованным exe | Подписать exe (Authenticode) и добавить в исключения после пилотного теста |

Массовое развёртывание (GPO, SCCM, Intune), Zabbix proxies, подписание exe и
совместимость с AV/EDR описаны в [06-roadmap.md](06-roadmap.md).

## 9. Корпоративная доставка 1.1: MSI, Intune и SCCM

Версия 1.1.x переведена на C#/.NET 10 (single-file `.exe`) при сохранении
параметров и поведения установщика 1.0.3. Помимо единого
`HwCollector-Setup-1.1.1.exe` доступны MSI-пакет и Intune Win32-пакет; все три
варианта вызывают один и тот же `hwcollector-setup.exe` и создают ту же службу
`HwCollector`, UserParameter и правило брандмауэра.

### 9.1. MSI (WiX 5.0.2)

Сборка: сначала `tests\build_dotnet.ps1` (готовит `dist\`), затем
`tests\build_msi.ps1`. Результат — `dist\HwCollector-1.1.1-x64.msi` (107 216 896 Б,
SHA256 `6EFA7D93155332CE5E5C2D08C4BFCB9BC8C875AC216AAD7F9D48955B37BC78EA`).
UpgradeCode `{2F1C8C31-9D4E-4B5F-9C2A-6B0E2E7A5D11}` постоянный, ProductCode
выводится из версии (`tests\msi_common.ps1`; для 1.1.1 —
`{15189946-0E72-1A5C-A80A-4E1A31576BB3}`), иначе `MajorUpgrade` считает новую
версию переустановкой того же продукта.

```powershell
# Тихая установка (по умолчанию C:\ProgramData\HWCollector, служба HwCollector)
msiexec /i HwCollector-1.1.1-x64.msi /qn

# Установка с параметрами, совместимыми с 1.0.3
msiexec /i HwCollector-1.1.1-x64.msi /qn TARGETROOT="C:\ProgramData\HWCollector" `
    SERVICENAME=HwCollector STATEINTERVALMINUTES=15 INVENTORYINTERVALHOURS=12 `
    STARTUPDELAYSECONDS=3 SKIPAGENT=0 SKIPPAWNIO=0 SKIPSMARTCTL=0

# Обновление поверх предыдущей версии — тем же /i с новым MSI
# Удаление: данные и config\hwcollector.json сохраняются
msiexec /x HwCollector-1.1.1-x64.msi /qn
msiexec /x {15189946-0E72-1A5C-A80A-4E1A31576BB3} /qn REMOVEDATA=1
```

Глаголы установщика (`prepare`, `deploy`, `configure`, `uninstall`,
`uninstall-finish`) вызываются пятью отложенными custom actions;
`hwcollector-setup.exe` встроен как MSI `Binary`, поэтому доступен и после
`RemoveFiles`. `config\hwcollector.json`, `out\` и `logs\` не принадлежат MSI:
пользовательская конфигурация и собранные данные переживают upgrade и uninstall
(кроме `REMOVEDATA=1`). Значения `TargetRoot`, имя службы, legacy-задача и
координаты агента сохраняются в `HKLM\SOFTWARE\HwCollector\Install` (включая
`Version`) и читаются через `AppSearch`, поэтому удаление и обновление работают и
при нестандартных параметрах установки. Общий `hwmetrics.conf` удаляется только
если ссылается на коллектор именно этого каталога — установка 1.0.3 рядом не
затрагивается.

### 9.2. Intune Win32 (.intunewin)

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_intune.ps1
```

Скрипт проверяет SHA256 `IntuneWinAppUtil.exe` по `tools\checksums.sha256` и
заворачивает MSI в `dist\HwCollector-1.1.1-x64.intunewin` (102 002 231 Б, SHA256
`C4BE7F788246116FD9208CBAC7DA6C7E54F17387B1C31226EE8FA3B656867780`).
`IntuneWinAppUtil.exe` падает на пути с кириллицей, поэтому каталог-источник и его
копия размещаются в ASCII-пути `%ProgramData%\hwcollector-intune-work`.

| Поле Intune | Значение |
|---|---|
| Install command | `msiexec /i "HwCollector-1.1.1-x64.msi" /qn` |
| Uninstall command | `msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn` |
| Install behavior | System |
| Detection rule | Registry `HKLM\SOFTWARE\HwCollector\Install`, `Version` (String) = `1.1.1` |
| Return codes | 0, 3010, 1641 — success |

`ProductCode`, `ProductVersion` и `MsiExecutionContext = System` попадают в
`Detection.xml` пакета. Для setup bundle (`-Package dist\HwCollector-Setup-1.1.1.exe`)
команда установки — `HwCollector-Setup-1.1.1.exe -Quiet -NoPause`, правило
обнаружения то же.

### 9.3. SCCM

MSI импортируется как Windows Installer deployment type без дополнительной
обёртки: установка — `msiexec /i "HwCollector-1.1.1-x64.msi" /qn`, удаление — по
ProductCode или самому MSI, метод обнаружения — значение
`HKLM\SOFTWARE\HwCollector\Install\Version = 1.1.1`. Setup bundle используется
как Script Installer deployment type с той же командой и тем же правилом
обнаружения.

### 9.4. Проверенные сценарии 1.1.x

На изолированном каталоге (`TARGETROOT=C:\ProgramData\hwcollector-msi-*`,
отдельное имя службы, `SKIPAGENT=1 SKIPPAWNIO=1 SKIPSERVICESTART=1`) проверены:
установка, удаление с сохранением данных, удаление с `REMOVEDATA=1`, обновление
1.1.0 → 1.1.1 (остаётся один продукт, `config\hwcollector.json` и `out\`
сохраняются, `UninstallFinishCA` старого продукта пропускается по
`UPGRADINGPRODUCTCODE`, запись `Version` в реестре обновляется). Живая установка
1.0.3 при этом не затрагивается.
