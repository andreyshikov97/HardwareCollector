# Архитектура HwCollector 1.0.3 и 1.1.x

**Автор:** Andrey Shikov

## Общая схема

```
┌──────────────────────────── Windows-хост ──────────────────────────────────────┐
│ Служба Windows «HwCollector» (hwcollector-service.exe, Automatic, LocalSystem) │
│   два независимых расписания по config\hwcollector.json:                       │
│   ├─ State     каждые Service.StateIntervalMinutes (15)                        │
│   │    hwcollector.exe -Mode State  → out\hw_state.json (~10–13 КБ, schema=2) │
│   └─ Inventory каждые Service.InventoryIntervalHours (12)                      │
│        hwcollector.exe -Mode Inventory → out\hw_inventory.json (~9,5–11,4 КБ) │
│                                                                                 │
│ Коллектор (один внутренний документ → две проекции):                           │
│   ├─ SMBIOS (GetSystemFirmwareTable, RSMB; типы 0/1/2/3/4/16/17)                │
│   ├─ WMI/CIM (CPU, плата, BIOS, RAM, диски, тома, PnP)                         │
│   ├─ Win32_PnPSignedDriver (DISPLAY): driver_kind (vendor/basic/remote/unknown) │
│   ├─ LibreHardwareMonitorLib 0.9.6 + драйвер PawnIO (сенсоры SuperIO/EC)        │
│   ├─ SMART: ATA WMI + LHM NVMe → smartctl (если нативного покрытия мало)      │
│   ├─ nvidia-smi (опционально) и PerfDisk                                        │
│   └─ Projection: State (метрики/модели/платформа) | Inventory (S/N, P/N, …)     │
│                                                                                 │
│ Zabbix Agent 2                                                                  │
│   UserParameter=hwmetrics.state.get     → hwcollector.exe -Mode GetState       │
│   UserParameter=hwmetrics.inventory.get → hwcollector.exe -Mode GetInventory   │
└───────────────────────────────┬─────────────────────────────────────────────────┘
                                │ TCP 10050, пассивные проверки:
                                │ State раз в {$HW.STATE.INTERVAL}=15m
                                │ Inventory раз в {$HW.INVENTORY.INTERVAL}=12h
                     ┌──────────▼──────────┐
                     │ Zabbix 8.0 / proxy  │
                     │ HwCollector State   │  master hwmetrics.state.get (TEXT, history=0)
                     │  ├─ 79 dependent    │  JSONPath по out\hw_state.json
                     │  ├─ 8 LLD-правил    │  диски/SATA/NVMe, GPU, RAM, вентиляторы, помпа
                     │  └─ 42 триггера     │  21 общий + 21 прототип
                     │ HwCollector Inventory│  master hwmetrics.inventory.get (TEXT, history=0)
                     │  ├─ 50 dependent    │  JSONPath по out\hw_inventory.json
                     │  ├─ 3 LLD-правила   │  RAM, GPU, накопители (S/N, P/N, артикулы)
                     │  └─ 28 триггеров    │  20 общих + 8 прототипов замены
                     └─────────────────────┘
```

Ключевая идея 1.0.3: тяжёлая сборка выполняется фоновой **службой Windows** по
двум независимым расписаниям, а Zabbix забирает готовые кэшированные JSON.
Короткий интервал (State, 15 минут) не пересобирает инвентарь с S/N и P/N, а
редкий инвентарь (Inventory, 12 часов) не нагружает Zabbix историей переменных
метрик. Планировщик задач Windows не используется. В 1.0.3 в сборку добавлены
профиль платформы, классификация сенсоров для ноутбуков/тонких клиентов/
неттопов, драйвер PawnIO (сенсоры платы LHM) и `smartctl.exe` (SMART при
неполном нативном покрытии дисков).

## Архитектура 1.1.x: C#/.NET 10

В 1.1.0 коллектор, CLI, служба и установщик переписаны на C#/.NET 10 LTS
(single-file, self-contained) с сохранением внешнего контракта 1.0.3. Схема
данных, ключи `hwmetrics.*` / `hwmetrics.inv.*`, режимы, `config\hwcollector.json`,
имя службы `HwCollector` и каталог `C:\ProgramData\HWCollector` не изменились;
эквивалентность выводов подтверждена golden-гейтом
([08-golden-gate.md](08-golden-gate.md)). В 1.1.1 добавлена аддитивная
классификация драйвера GPU (`Win32_PnPSignedDriver`): `gpus.driver_state`,
`gpus.gpus[].driver_kind` (`vendor`/`basic`/`remote`/`unknown`),
`gpus.gpus[].basic_driver`, `name_canonical`, `basic_driver_count`,
`vendor_driver_count`, `driver_provider`/`driver_inf` в Inventory; адаптер
`Microsoft Basic Display Adapter` остаётся в `gpus[]`, issue `gpu_basic_driver`.
Новые поля/items/триггер перечислены в [03-metrics.md](03-metrics.md) и
[04-zabbix-template.md](04-zabbix-template.md).

| Проект / каталог | Ответственность |
|---|---|
| `src\dotnet\HwCollector.Core` | JSON-хелперы, проекции `schema=2`, `ProfileProjector`, повтор семантики PowerShell 5.1 (регистронезависимые сравнения и regex, инвариантное округление, фильтрация заглушек) |
| `src\dotnet\HwCollector.Cli` | `hwcollector.exe`: сборка (`State`/`Inventory`), геттеры (`GetState`/`GetInventory`), legacy-режимы (`Stdout`/`File`/`Send`/`GetCached`), мьютекс `Global\HwCollectorCollect` |
| `src\dotnet\HwCollector.Service` | `hwcollector-service.exe`: Windows-служба с двумя расписаниями (15 мин / 12 ч), политикой перезапуска и журналом `logs\hwcollector-service.log` |
| `src\dotnet\HwCollector.Installer` | `hwcollector-setup.exe`: глаголы `install`/`prepare`/`deploy`/`configure`/`uninstall`/`uninstall-finish`, параметры 1.0.3, self-relocate из путей с кириллицей |
| `src\wix\HwCollector.Msi` | MSI-пакет (WiX 5.0.2): `Package.wxs`, пять отложенных custom actions, сохранение параметров установки в `HKLM\SOFTWARE\HwCollector\Install` |
| `tests\build_dotnet.ps1` | `dotnet publish` CLI/службы/установщика, staging `dist\`, сборка единого `HwCollector-Setup-1.1.1.exe`, smoke-тест |
| `tests\build_msi.ps1` | Сборка MSI через WiX CLI; `ProductCode` выводится из версии (`tests\msi_common.ps1`), `UpgradeCode` неизменен |
| `tests\build_intune.ps1` | Упаковка MSI в `.intunewin` через `IntuneWinAppUtil.exe` (SHA256 в `tools\checksums.sha256`) |

Состав поставки 1.1.1:

| Файл | Размер | SHA256 | Назначение |
|---|---|---|---|
| `HwCollector-Setup-1.1.1.exe` | 108 817 450 Б | `74764802…63B1E90` | Единый установочный/удаляющий пакет |
| `HwCollector-1.1.1-x64.msi` | 107 216 896 Б | `6EFA7D93…7BC78EA` | MSI для GPO/SCCM/Intune (WiX 5.0.2) |
| `HwCollector-1.1.1-x64.intunewin` | 102 002 231 Б | `C4BE7F78…6867780` | Intune Win32 app (обёртка MSI) |
| `hwcollector.exe` | 39 284 927 Б | `268A72CF…A5B2C12` | Коллектор и CLI (.NET 10 single-file) |
| `hwcollector-service.exe` | 37 917 384 Б | `478E7499…C943574` | Служба Windows (.NET 10 single-file) |
| `hwcollector-setup.exe` | 37 753 779 Б | `13906473…1E7425D` | Установщик (вызывается setup/MSI) |

MSI: `UpgradeCode {2F1C8C31-9D4E-4B5F-9C2A-6B0E2E7A5D11}` постоянный,
`ProductCode` детерминированно выводится из версии (`1.1.1` →
`{15189946-0E72-1A5C-A80A-4E1A31576BB3}`), поэтому работает `MajorUpgrade`
(`afterInstallInitialize`). `config\hwcollector.json`, `out\` и `logs\` не
принадлежат MSI и переживают upgrade/uninstall (кроме `REMOVEDATA=1`). Общий
`hwmetrics.conf` удаляется, только если ссылается на коллектор этого каталога.
Проверенные сценарии и команды — раздел 9 в [02-installation.md](02-installation.md).

Шаблоны Zabbix собираются из одного источника
(`tests\build_template.ps1`) и поставляются в `deploy\` и `dist\` в трёх
ветках — 8.0, 7.4 и 7.0 (шесть YAML); импорт проверен на стендах 7.4 и 8.0.

## Поставка 1.0.3: скомпилированные exe

> Раздел описывает исходную сборку 1.0.3 на PowerShell 5.1 + ps2exe;
> в 1.1.x она заменена на C#/.NET 10 (см. раздел выше), а скрипты
> `tests\build_exe.ps1` и `deploy\*.ps1` остаются для сравнения и golden-гейта.

На целевом ПК не требуется наличие PowerShell-скриптов: все исполняемые компоненты
поставляются в виде `.exe`, собранных через **ps2exe 1.0.17** (`-x64`,
`-noConfigFile`), а служба — через `csc.exe` (.NET Framework 4.x).

| Файл | Размер | SHA256 | Назначение |
|---|---|---|---|
| `HwCollector-Setup-1.0.3.exe` | 6 182 912 Б | `6803A764…F7EB93DA` | Единый установочный/удаляющий пакет. Внутри — `payload.zip` |
| `hwcollector.exe` | 210 432 Б | `0525E95C…1DBC8B28` | Коллектор: объединённый `src\HwCollector.ps1` + `src\lib\*.ps1`; режимы `State`, `Inventory`, `GetState`, `GetInventory` + legacy `Stdout`, `File`, `Send`, `GetCached` |
| `hwcollector-service.exe` | 12 800 Б | `7DC383B0…2F685DE9` | Служба Windows: два расписания, запуск `hwcollector.exe -Mode State|Inventory`, контроль свежести файлов, лог `logs\hwcollector-service.log` |
| `install.exe` | 54 784 Б | `6A2269F1…A69C008C` | Установка/обновление: payload, `tools\`, драйвер PawnIO, служба `HwCollector`, UserParameter, агент, самопроверка |
| `uninstall.exe` | 30 720 Б | `6DF1A6E9…A7DE68B3` | Удаление службы, legacy-задачи, коллектора и UserParameter, опционально каталога данных |
| `tools\smartctl\smartctl.exe` | 1 165 312 Б | `B5DB94E5…95EA27D` | smartmontools 7.5 (r5714), без подписи; в payload и `dist\` |
| `tools\pawnio\PawnIO_setup.exe` | 3 410 960 Б | `1F519A22…FBA3032` | PawnIO 2.2.0, подпись Authenticode Valid (`CN=namazso.eu`); в payload и `dist\` |

Полные хеши: setup — `6803A7645A6F628E6775C8BCA18BB6A856FA7722D63676B78F8091CDF7EB93DA`;
`hwcollector.exe` — `0525E95C713A88AB44892E1D3E90E6C23F5149E2150143D3E1A269D11DBC8B28`;
`hwcollector-service.exe` — `7DC383B0C3E29D2B01232058F59EDDE56AB8D752219811E78F7E6FDA2F685DE9`;
`install.exe` — `6A2269F164205A41FA1A6BABD1A78243A2582CCBEFE2E3DC68980AF5A69C008C`;
`uninstall.exe` — `6DF1A6E9232DB77B18BCBE6C274A1EC6716E99A1845D239460724FE2A7DE68B3`;
`smartctl.exe` — `B5DB94E5082C042BE44994B7A4FA8F7B5C8E713B2AB1C9A560D8F7A7995EA27D`;
`PawnIO_setup.exe` — `1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032`.
`payload.zip` — 6 152 760 Б, SHA256 `F7BC865A2CC042BCD35A6F27A9D9DDB633978DDC1F43F753AFA037B4E420872C`.

`payload.zip` содержит `hwcollector.exe`, `hwcollector-service.exe`, `install.exe`,
`uninstall.exe`, `config\hwcollector.json`, `lib\*.dll` (runtime
LibreHardwareMonitorLib и зависимости), `tools\pawnio\PawnIO_setup.exe`,
`tools\smartctl\smartctl.exe` и оба YAML-шаблона. `install.exe`/`uninstall.exe`
в `TargetRoot` не копируются — они нужны только в payload/`dist\`.
Из runtime LHM исключены неиспользуемые `System.Text.Json.dll` и
`System.Text.Encodings.Web.dll` (замечания ASPM); ни одна DLL LHM на них не ссылается.

Метаданные ps2exe-exe: версия файла `1.0.3.0`, Company/Copyright `Andrey Shikov`,
Product `HwCollector`. В скомпилированном exe `$PSScriptRoot`, `$PSCommandPath` и
`$MyInvocation.MyCommand.Path` пустые, поэтому корень поставки определяется через
`[Diagnostics.Process]::GetCurrentProcess().MainModule.FileName`.

После установки в `C:\ProgramData\HWCollector` находятся только:

```
hwcollector.exe
hwcollector-service.exe
config\hwcollector.json            (1 284 Б на стенде: абсолютный SmartCtlPath)
lib\*.dll                          (LibreHardwareMonitorLib и зависимости)
tools\smartctl\smartctl.exe        (если не указан -SkipSmartCtl)
tools\pawnio\PawnIO_setup.exe      (если не указан -SkipPawnIO)
out\hw_state.json                  (создаётся службой)
out\hw_inventory.json              (создаётся службой)
logs\hwcollect.log                 (лог коллектора)
logs\hwcollector-service.log       (лог службы; ротация .1 при 5 МБ)
zabbix_template_hwcollector_state.yaml
zabbix_template_hwcollector_inventory.yaml
```

Устаревшие каталог `src`, шаблон `zabbix_template_hwcollector.yaml` и кэш
`out\hw_metrics.json` удаляются установщиком при обновлении с 1.0.1. Исходные
`.ps1`/`.cs` в `src\`, `deploy\` и `tests\` нужны только для сборки и разработки.
Драйвер PawnIO ставится в систему (служба `PawnIO`, `Running`) и деинсталлятором
HwCollector не удаляется.

Сборка выполняется скриптом `tests\build_exe.ps1`:

1. Очищает `dist\`.
2. Собирает объединённый скрипт коллектора, компилирует `dist\hwcollector.exe`,
   `dist\install.exe`, `dist\uninstall.exe` (ps2exe).
3. Компилирует `src\service\HwCollectorService.cs` через
   `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe` (ссылки
   `System.ServiceProcess.dll`, `System.Web.Extensions.dll`) в
   `dist\hwcollector-service.exe`.
4. Копирует `config\`, `lib\` (LHM runtime), `tools\pawnio\PawnIO_setup.exe`
   (из `tools\pawnio\` или `tools\downloads\`) и `tools\smartctl\smartctl.exe`
   (из `tools\smartctl\`, `tools\downloads\` или установленного smartmontools) и
   оба YAML-шаблона из `deploy\`. Перед копированием SHA256 LHM runtime DLL,
   smartctl.exe и PawnIO_setup.exe сверяются с `tools\checksums.sha256`;
   несовпадение останавливает сборку.
5. Упаковывает payload в `build\payload.zip` и компилирует `deploy\setup.ps1` с
   встроенным payload в `dist\HwCollector-Setup-1.0.3.exe`.
6. При `-TestCollector` выполняет smoke-тест: `State`, `Inventory`, `GetState`,
   `GetInventory` и проверяет `schema=2` и `mode`.

Каталоги `dist\`, `build\`, `logs\` и `out\` являются локальными и исключены
через `.gitignore`; готовые exe/setup публикуются в GitHub Releases.

## Служба Windows `HwCollector`

`hwcollector-service.exe` (`ServiceBase`, работает от `LocalSystem`, тип запуска
`Automatic`) читает `config\hwcollector.json` рядом с собой:

| Параметр | По умолчанию | Смысл |
|---|---|---|
| `StateOutputPath` | `out\hw_state.json` | файл состояния |
| `InventoryOutputPath` | `out\hw_inventory.json` | файл инвентаря |
| `CollectorExePath` | `hwcollector.exe` | коллектор (относительно корня) |
| `Service.StateIntervalMinutes` | `15` | интервал State (1..1440) |
| `Service.InventoryIntervalHours` | `12` | интервал Inventory (1..168) |
| `Service.StartupDelaySeconds` | `3` | задержка первого цикла (0..300) |
| `Service.LogPath` | `logs\hwcollector-service.log` | лог службы |

Рабочий цикл:

1. При старте служба проверяет время последней записи обоих файлов. Если файла
   нет или он старше интервала, сбор выполняется **немедленно** (после
   `StartupDelaySeconds`), не дожидаясь границы 15 минут / 12 часов.
2. Для каждой ветки запускается `hwcollector.exe -Mode State` (таймаут 180 с) или
   `-Mode Inventory` (таймаут 300 с) с рабочим каталогом корня установки.
3. Успехом считается `exit=0` и свежий файл результата (mtime не старше начала
   запуска с запасом 2 с); в лог пишутся `duration` и `fresh=True|False`.
4. При ошибке State повторяется через `min(60, интервал)` секунд (не менее 10 с),
   Inventory — через `min(300, интервал)` секунд (не менее 30 с). При успехе
   следующий запуск планируется через полный интервал от фактического времени
   завершения/записи.
5. Служба зарегистрирована с `sc.exe failure reset=86400 actions=
   restart/60000/restart/60000/restart/60000`; при остановке службы текущий
   дочерний процесс коллектора завершается вместе с деревом процессов.

Лог службы — UTF-8 без BOM, строки `yyyy-MM-ddTHH:mm:sszzz [INFO] ...`; при
достижении 5 МБ файл переименовывается в `hwcollector-service.log.1`.

## Поток данных

1. **Сбор.** Служба запускает `hwcollector.exe -Mode State` или `-Mode Inventory`.
   Коллектор каждый раз выполняет единый внутренний сбор (SMBIOS, WMI/CIM, LHM
   + PawnIO, SMART, GPU, диски, вентиляторы) и строит из него нужную проекцию
   через `src\lib\Profiles.ps1`.
2. **Источники.** Каждый этап изолирован: ошибка этапа попадает в
   `collector.errors[]` и не останавливает остальные.
3. **Проекции (`schema=2`).**
   - **State** (`collector.mode="State"`): `system`, `motherboard`, `platform`
     (`kind`, `confidence`, `chassis_type`, `chassis_code`, `reasons`), `cpu`,
     `memory` (сводка + модули без S/N/P/N), `gpus` (модели и текущие сенсоры без
     идентификаторов), `storage` (диски с health/SMART-счётчиками без S/N, P/N,
     прошивки и полных атрибутов), `cooling` (+ `cpu_fan_present`, `fan_map`),
     `temperatures`, `voltages`, `summary`, `issues`.
   - **Inventory** (`collector.mode="Inventory"`): `system` (S/N, UUID),
     `motherboard` (P/N, S/N, BIOS), `platform` (`kind`, `confidence`,
     `chassis_type`, `chassis_code`, `manufacturer`, `model`, `board`, `reasons`),
     `cpu` (P/N, S/N, CPUID, частоты), `memory` (модули и слоты с производителем,
     P/N, S/N, SPD/рабочей частотой, напряжением), `gpus` (P/N и источник, S/N,
     UUID, PnP ID, VBIOS, драйверы), `storage` (диски с P/N, S/N, прошивкой,
     томами, health/SMART), `inventory` (хеши и счётчики).
4. **Публикация.** Документ сериализуется в компактный JSON (UTF-8 без BOM) и
   атомарно заменяет `out\hw_state.json` или `out\hw_inventory.json` (временный
   файл + `Move-Item`, повторы).
5. **Чтение агентом.** `GetState`/`GetInventory` только читают готовый файл и
   печатают его в stdout; никогда не запускают сбор. Если файла нет, возвращается
   служебный JSON `schema=2` с `collector.mode=State|Inventory`, `error` и
   `collected_at_unix=0`, код возврата 0. Возраст кэша контролируют триггеры
   `now()-last(collected_at)` и `nodata(collected_at)` в Zabbix.
6. **Разбор в Zabbix.** Master `hwmetrics.state.get` и `hwmetrics.inventory.get`
   (Text, `history=0`, интервалы `{$HW.STATE.INTERVAL}` / `{$HW.INVENTORY.INTERVAL}`)
   получают JSON. Зависимые items извлекают значения JSONPath-шагами; LLD-правила
   строят items и триггеры для дисков, GPU, модулей RAM, вентиляторов и помпы.
   Inventory использует отдельный префикс ключей `hwmetrics.inv.*`.

## Модули и скрипты сборки

| Файл | Ответственность |
|---|---|
| `src\HwCollector.ps1` | Оркестрация сбора, режимы, мьютекс сбора, проверка `SmartCtlOnlyIfNeeded`, запись State/Inventory и legacy-режимов, сводка `summary`, issues, логирование, обработка ошибок; компилируется в `hwcollector.exe` |
| `src\lib\Common.ps1` | Конфигурация и значения по умолчанию (версия `1.0.3`, `SmartCtlPath`, `SmartCtlOnlyIfNeeded`), разрешение путей, логи, атомарная запись JSON, запуск процессов, CIM-хелперы |
| `src\lib\Profiles.ps1` | Проекции `Get-HwStateDocument` и `Get-HwInventoryDocument` (`schema=2`), включая `platform` и `cooling.cpu_fan_present`, 8-символьные SHA-256-хеши конфигурации и счётчики |
| `src\lib\Smbios.ps1` | Чтение сырой таблицы SMBIOS через `GetSystemFirmwareTable('RSMB')`, разбор структур Type 0/1/2/3/4/16/17, типы корпусов (`Get-HwSmbiosChassisTypeName`), типы памяти и форм-факторы |
| `src\lib\Sensors.Lhm.ps1` | Загрузка `LibreHardwareMonitorLib.dll` в процесс, один снимок `Computer` с CPU/GPU/платой/памятью/дисками (через драйвер PawnIO), выбор сенсоров, проверка правдоподобия температур/напряжений |
| `src\lib\Smart.ps1` | Источники SMART (smartctl JSON, `MSStorageDriver_ATAPISmartData`, LHM NVMe, `Get-StorageReliabilityCounter`), декодирование атрибутов, расчёт остаточного ресурса |
| `src\lib\Providers.ps1` | `Get-HwPlatformProfile`, `Get-HwChipset`, инвентаризация системы/платы/CPU/RAM/GPU/дисков, карты `*_map` для LLD, вентиляторы и СЖО, температуры и напряжения, сводные значения |
| `src\service\HwCollectorService.cs` | Служба Windows: загрузка конфигурации, два расписания, запуск коллектора с таймаутами, контроль `fresh`, лог с ротацией, обработка остановки/завершения; компилируется в `hwcollector-service.exe` |
| `deploy\setup.ps1` | Bootstrap единого setup exe: проверка прав, распаковка встроенного payload в `%TEMP%\HwCollectorSetup`, вызов `install.exe` или `uninstall.exe` с параметрами (включая `-SkipPawnIO`, `-SkipSmartCtl`), очистка временного каталога при успехе |
| `deploy\install.ps1` | Установка/обновление payload, `tools\pawnio\PawnIO_setup.exe`, `tools\smartctl\smartctl.exe`, установка/запуск драйвера PawnIO, конфигурация (абсолютный `SmartCtlPath`), служба `HwCollector`, UserParameter, агент, firewall, самопроверка; компилируется в `install.exe` |
| `deploy\uninstall.ps1` | Удаление службы, legacy-задачи, процессов коллектора и UserParameter, перезапуск запущенного агента, опциональное удаление каталога (драйвер PawnIO не удаляется); компилируется в `uninstall.exe` |
| `tests\build_exe.ps1` | Сборка `hwcollector.exe`, `hwcollector-service.exe`, `install.exe`, `uninstall.exe`, `payload.zip` и `HwCollector-Setup-1.0.3.exe`; staging `tools\` в `dist\`; раскладка `dist\`; smoke-тест |
| `tests\build_template.ps1` | Генерация объектной модели двух шаблонов (`tools\template_source.json`), импорт JSON через `configuration.import`, экспорт канонических YAML State/Inventory |

## Режимы `hwcollector.exe`

| Режим | Назначение | Результат |
|---|---|---|
| `State` | Штатный режим службы | Полный сбор → проекция State → атомарная запись `StateOutputPath` |
| `Inventory` | Штатный режим службы | Полный сбор → проекция Inventory → атомарная запись `InventoryOutputPath` |
| `GetState` | UserParameter `hwmetrics.state.get` | Печать кэша `out\hw_state.json` без сбора |
| `GetInventory` | UserParameter `hwmetrics.inventory.get` | Печать кэша `out\hw_inventory.json` без сбора |
| `Stdout` | Ручная проверка/отладка | Legacy: полный внутренний документ в stdout |
| `File` | Legacy-режим | Запись полного внутреннего документа в `OutputPath` (`out\hw_metrics.json`, не используется службой) |
| `Send` | Legacy-режим | Запись + отправка через `zabbix_sender -i` |
| `GetCached` | Legacy-режим | Кэш `OutputPath` до `CollectorMaxAgeSec`, stale-снимок или синхронный сбор |

Параметры: `-Mode`, `-ConfigPath`, `-OutputPath`, `-Pretty`, `-MaxAgeSec`,
`-CollectOnMiss`, `-NoLog`. Код возврата `0` — успех, `1` — ошибка (для
`GetState`/`GetInventory` ошибка отсутствия файла возвращается JSON с кодом 0,
чтобы агент получил валидный `schema=2`).

## Кэш и конкурентность

- Все режимы сбора (`State`, `Inventory`, `Stdout`, `File`, `Send`, `GetCached`)
  берут глобальный мьютекс `Global\HwCollectorCollect` (fallback
  `Local\HwCollectorCollect` без прав администратора) с ожиданием до 240 с.
  Одновременно выполняется только один сбор — служба и ручной запуск не мешают
  друг другу.
- Запись атомарная (временный файл + замена): читатель видит либо старый, либо
  новый полный JSON. Getter-режимы файл не изменяют.
- `State` и `Inventory` — независимые файлы: сбой или задержка одного контура не
  портит второй документ.
- В `config\hwcollector.json` сохранены legacy-ключи (`OutputPath`,
  `CollectorMaxAgeSec`, `CollectOnCacheMiss`, `Zabbix.*`), но новая служба и
  getter-режимы их не используют. `CollectorMaxAgeSec`/`CollectOnCacheMiss`
  применяются только в legacy-режиме `GetCached`.

## Источники данных и приоритеты

| Данные | Основной источник | Резерв |
|---|---|---|
| Система, плата, BIOS, CPU, слоты RAM, тип корпуса (SMBIOS type 3) | SMBIOS (raw) + WMI/CIM | — |
| Температуры, напряжения, вентиляторы, мощности, сенсоры платы | LibreHardwareMonitor 0.9.6 + драйвер PawnIO (SuperIO/EmbeddedController) | ACPI-температура CPU, WMI |
| Профиль платформы (`platform.*`) | SMBIOS type 3 (код корпуса) + модель/производитель/плата | `unknown`/`low` |
| Чипсет платы | `Win32_PnPEntity` (`pnp`, `pnp_name`) | модель платы (`board_model`) |
| GPU | NVML/`nvidia-smi` + LHM + PnP | WMI `Win32_VideoController` |
| SMART SATA | `MSStorageDriver_ATAPISmartData` (ATA WMI) | `smartctl` (если нативного покрытия недостаточно) |
| SMART NVMe | LHM Storage | `smartctl`, `Get-StorageReliabilityCounter` |
| Загрузка дисков | `Win32_PerfFormattedData_PerfDisk_PhysicalDisk` | LHM |
| Объёмы | WMI/CIM `Win32_LogicalDisk` / `Get-Volume` | LHM `Used Space` |

`smartctl.exe` входит в поставку 1.0.3 (`SmartCtlPath` по умолчанию
`tools\smartctl\smartctl.exe`, установщик прописывает абсолютный путь), но при
`SmartCtlOnlyIfNeeded=true` коллектор запускает его **только если**
`(ataCount + lhmCount) < driveCount`, где `driveCount` — число физических дисков
`Win32_DiskDrive`, `ataCount` — диски с данными ATA WMI SMART, `lhmCount` — уникальные
устройства `Storage` в снимке LHM. При полном нативном покрытии в лог пишется
DEBUG-строка `smartctl skipped: native SMART coverage (N ATA + M LHM) covers K disk(s).`
Приоритет слияния данных SMART: `smartctl` (когда запускался) → `ata-wmi` →
`lhm-nvme` → `reliability`. Для SATA-диска с недоступными отдельными атрибутами
счётчики публикуются как `0`, чтобы dependent items не становились unsupported;
поле `source` показывает, откуда получены данные.

Драйвер **PawnIO** (подписанный установщик `PawnIO_setup.exe` 2.2.0 в
`tools\pawnio\`, служба `PawnIO`) необходим LibreHardwareMonitor 0.9.6 для
доступа к сенсорам SuperIO/EmbeddedController на платах: вентиляторы, CMOS/VBat,
напряжения +12/+5/+3,3 В, температуры платы/VRM/PCH/сокета. Без драйвера LHM
отдаёт CPU/GPU/RAM/NVMe, но `Motherboard`-сенсоры остаются пустыми.

## Решения по шаблонам

- **Два независимых шаблона.** State содержит только переменные метрики и модели
  (опрос 15m), Inventory — идентификаторы и хеши (опрос 12h, history 1d, trends 0).
  Общие триггеры замены и пороговые триггеры не смешиваются с быстрыми метриками.
- **Русские наименования.** Все отображаемые имена 131 item (80 State + 51
  Inventory в шаблонах 1.1.1; 125 — в 1.0.3), 11 LLD-правил, 41 общего триггера,
  82 прототипов items и 29 прототипов триггеров — на русском языке; описания,
  opdata и описания макросов также переведены. Технические ключи `hwmetrics.*`,
  `hwmetrics.inv.*` и JSONPath остаются латинскими.
- **Раздельные master-items и префиксы.** `hwmetrics.state.get` обслуживает
  State-шаблон, `hwmetrics.inventory.get` — Inventory-шаблон; ключи Inventory
  начинаются с `hwmetrics.inv.*`, что исключает пересечения и позволяет вести
  разную историю (7d/7d для State-метрик, 1d/0 для инвентаря).
- **JSONPath и защита от `null`.** Зависимые items извлекают значения через
  JSONPath с `DISCARD_VALUE` для отсутствующих путей. Для CHAR/TEXT выполняется
  `STR_REPLACE 'null' → ''`, для FLOAT/UNSIGNED — `STR_REPLACE 'null' → '0'`;
  булевы поля (`cooling.cpu_fan_present`, `cooling.pump_present`,
  `cooling.liquid_present`, `fan.running`, `gpu.basic_driver`) дополнительно
  проходят `BOOL_TO_DECIMAL`. Это защищает от ошибок `Value "null" is not suitable for
  Numeric` на любой платформе.
- **LLD-карты.** Провайдеры и проекции формируют `storage_map`, `gpu_map`,
  `modules_map`, `fan_map` с безопасными ID (`disk0`, `gpu0`, `controller0_dimma2`,
  `cpu_fan`). LLD получает макросы `{#DISK_ID}`, `{#GPU_ID}`, `{#RAM_ID}`,
  `{#FAN_ID}` и подставляет их в JSONPath и ключи items.
- **История.** Inventory: все items и прототипы — history 1d/trends 0 (снижено с 30d, чтобы не хранить S/N, UUID, CPUID, P/N и прошивки дольше необходимого; `change()`-триггерам достаточно предыдущего значения при опросе 12h). State: числовые метрики — history 7d/trends 7d, часть счётчиков
  (ядра, слоты, объёмы) — 7d/0, текстовые и `platform.kind/confidence/chassis_type`
  — 1d/0, `platform.chassis_code` — 7d/0, master — 0/0. Inventory: все items —
  history 1d/trends 0, master — 0/0. Строковые/идентификационные items
  дополнительно имеют `DISCARD_UNCHANGED_HEARTBEAT` (1d в State и в Inventory).
- **Макросы порогов и интервалов.** Вынесены в `{$HW.*}` на уровне шаблонов и
  переопределяются на хосте без правки шаблона:
  State — `{$HW.STATE.INTERVAL}=15m`, `{$HW.STATE.NODATA.PERIOD}=45m`,
  `{$HW.STATE.DATA.AGE.MAX}=1800`, пороги температур/загрузок/ресурса/CMOS/вентиляторов
  (22 макроса); Inventory — `{$HW.INVENTORY.INTERVAL}=12h`,
  `{$HW.INVENTORY.NODATA.PERIOD}=26h`, `{$HW.INVENTORY.DATA.AGE.MAX}=129600` (3 макроса).
- **Триггеры замены комплектующих.** Inventory сравнивает `change(...)<>0` по
  хешам (`config_hash`, `hash.*`), счётчикам (`components_total`, `memory_modules`,
  `gpus`, `disks`), серийникам/артикулам/CPUID/UUID, а LLD-прототипы — по P/N,
  S/N и прошивке каждой RAM/GPU/диска. Общий триггер `config_hash` имеет HIGH,
  остальные — WARNING.
- **Триггер вентилятора CPU.** В 1.0.3 «HwCollector: вентилятор CPU не вращается»
  вычисляется как `last(...cpu_fan_present)=1 and last(...cpu_fan_rpm)<{$HW.FAN.MIN.RPM}`:
  на платах и устройствах без сенсора CPU-вентилятора (например, stand-02, где
  вентиляторы названы `Fan 1..5` и относятся к `case`) ложных срабатываний нет.

## Производительность

| Операция | Время/размер |
|---|---|
| Сбор State (`-Mode State`) | 11,2–18,3 с на стендах (stand-01 18,3 с; stand-02 11,2 с) |
| Сбор Inventory (`-Mode Inventory`) | 11,3–16,1 с на стендах (stand-01 16,1 с; stand-02 11,3 с) |
| `out\hw_state.json` | 10 308–13 000 Б на стендах (лимит значения Zabbix Text — 64 КБ) |
| `out\hw_inventory.json` | 9 512–11 399 Б на стендах |
| `GetState`/`GetInventory` из кэша | доли секунды (запуск exe + чтение файла) |
| Период State | 15 мин по умолчанию (`Service.StateIntervalMinutes`, 1..1440) |
| Период Inventory | 12 ч по умолчанию (`Service.InventoryIntervalHours`, 1..168) |
| Размер setup exe 1.0.3 | 6 182 912 Б (~6,2 МБ; payload 6 152 760 Б встроен) |
| Размер setup exe 1.1.1 | 108 817 450 Б (~108,8 МБ, self-contained .NET 10) |
| Состав стенда stand-01 (1.0.3) | 314 items `hwmetrics.*`: 125 шаблонных (в шаблонах 1.1.1 — 131: 80 State + 51 Inventory) + 189 LLD; 109 триггеров HwCollector (в 1.1.1 +1 триггер State) |
| Состав стенда stand-02 (1.0.3) | 260 items `hwmetrics.*`: 125 шаблонных + 135 LLD; 79 триггеров HwCollector |

Основное время уходит на LHM (инициализация и опрос сенсоров) и WMI/CIM. Если
документ приблизится к 64 КБ, в первую очередь отключают `IncludeSmartAttributes`
или `CollectVolumes`. Оба JSON-документа значительно меньше лимита.

## Масштабирование

В коде, шаблонах и установщике нет ограничений на число хостов: установщик
идемпотентен и поддерживает тихий режим, служба работает от `SYSTEM`, шаблоны
применимы к любому числу хостов через группы и Zabbix proxies. Разделение на
State (15m) и Inventory (12h) снижает нагрузку на БД и сеть по сравнению с
монолитным снимком каждую минуту. Расчёт нагрузки, профили интервалов,
подписание exe и совместимость с AV/EDR описаны в [06-roadmap.md](06-roadmap.md).
