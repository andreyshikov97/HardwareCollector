# HwCollector 1.1.1 — аппаратные метрики Windows для Zabbix

**Автор:** Andrey Shikov

`HwCollector` — фоновая служба Windows, которая собирает состояние оборудования
(температуры, напряжения, загрузка, вентиляторы, модели узлов, SMART) и
инвентаризацию комплектующих (S/N, P/N, артикулы, прошивки, UUID/CPUID) и
публикует результат в виде двух независимых JSON-документов. Два шаблона Zabbix
превращают документы в обычные и LLD-метрики, пороговые триггеры и триггеры
замены комплектующих. Все отображаемые наименования items, LLD-правил и
триггеров — на русском языке; технические ключи `hwmetrics.*`, `hwmetrics.inv.*`
и JSONPath остаются латинскими для совместимости.

Версия 1.1.1 переведена на C#/.NET 10 LTS (single-file `.exe`:
`hwcollector.exe`, `hwcollector-service.exe`, `hwcollector-setup.exe`) при
сохранении внешнего контракта 1.0.3; в 1.1.1 добавлена диагностика драйвера GPU
(базовый драйвер Майкрософт vs драйвер производителя). Поставка — три
равнозначных пакета: единый `HwCollector-Setup-1.1.1.exe` (108 817 450 Б, SHA256
`747648029823A19DFCE001482F114FE3C207A522D2317835C9505F11663B1E90`), MSI
`HwCollector-1.1.1-x64.msi` (107 216 896 Б, SHA256
`6EFA7D93155332CE5E5C2D08C4BFCB9BC8C875AC216AAD7F9D48955B37BC78EA`, WiX 5.0.2)
и Intune Win32 `HwCollector-1.1.1-x64.intunewin` (102 002 231 Б, SHA256
`C4BE7F788246116FD9208CBAC7DA6C7E54F17387B1C31226EE8FA3B656867780`).
Исходные скрипты на целевом ПК не требуются, планировщик задач Windows не
используется; в состав поставки входят подписанный установщик драйвера PawnIO
2.2.0 и `smartctl.exe` (smartmontools 7.5).

## Что собирается

- **Контур State (каждые 15 минут, `out\hw_state.json`, `schema=2`):**
  модели системы/платы/CPU/RAM/GPU/дисков, профиль платформы
  (`platform.kind`, `confidence`, `chassis_type`, `chassis_code`, `reasons`),
  загрузка CPU/GPU/RAM/дисков, объёмы и занятость томов, температуры (CPU
  package и ядра, GPU core/hotspot/VRAM, HDD/SSD, VRM, PCH, плата, сокет, DIMM),
  напряжения (CMOS, Vcore, DIMM, +12/+5/+3,3 В), обороты и управление
  вентиляторами, признак `cooling.cpu_fan_present`, помпа и признаки СЖО,
  SMART-статусы и счётчики, сводка `summary` и список `issues`. S/N, P/N,
  артикулы, прошивки и полные SMART-атрибуты в State не входят.
  С 1.1.1 в разделе `gpus` есть диагностика драйвера: `driver_state`
  (`none`/`basic`/`vendor`/`unknown`), `basic_driver_count`,
  `vendor_driver_count`; у каждой карты — `driver_kind` (`vendor`/`basic`/
  `remote`/`unknown`), `basic_driver`, `name_canonical`. Адаптер на базовом
  драйвере Майкрософт (`Microsoft Basic Display Adapter`) остаётся в `gpus[]` и
  `gpu_map`, а не отбрасывается; в `issues[]` появляется `gpu_basic_driver`.
- **Контур Inventory (каждые 12 часов, `out\hw_inventory.json`, `schema=2`):**
  система (S/N, UUID), материнская плата (P/N, S/N, BIOS), профиль платформы
  (`platform` с производителем, моделью и платой), CPU (P/N, S/N, CPUID,
  частоты), модули RAM (производитель, P/N, S/N, SPD/рабочая частота,
  напряжение, слоты), GPU (производитель платы, P/N и источник, S/N, UUID,
  PnP ID, VBIOS, драйверы, а с 1.1.1 — `driver_kind`, `driver_provider`,
  `driver_inf`, `basic_driver`, `name_canonical`), накопители (модель, производитель, P/N, S/N,
  прошивка, интерфейс, объём, тома, health/SMART-идентичность), а также
  8-символьные SHA-256-хеши конфигурации `config_hash`, `system_hash`,
  `motherboard_hash`, `cpu_hash`, `memory_hash`, `gpu_hash`, `storage_hash` и
  счётчики `components_total`, `memory_modules`, `gpus`, `disks`.
- **Матрица платформ 1.0.3:** Intel Core i с 1-го поколения (LGA1156) и новее —
  полностью; LGA775 — частично (инвентарь, нативный SMART, чипсет; сенсоры
  SuperIO зависят от платы); ноутбуки HP; тонкие клиенты HP t520/t540; неттопы
  HP ProDesk/EliteDesk mini 6–10 поколений (Intel). `platform.kind` ∈
  `thin_client` / `laptop` / `mini_pc` / `server` / `desktop` / `unknown`,
  `confidence` ∈ `high` / `medium` / `low`.
- **Шаблоны Zabbix 7.0 / 7.4 / 8.0** (один источник, шесть YAML в поставке):
  - `HwCollector Hardware State`: 80 items (master `hwmetrics.state.get` + 79
    dependent), 21 триггер, 8 LLD-правил, 43 прототипа items, 21 прототип
    триггеров, 22 макроса `{$HW.*}`; в 1.1.1 добавлены `hwmetrics.gpu.driver_state`,
    `hwmetrics.gpu.basic_count`, `hwmetrics.gpu.vendor_count`, прототипы
    `driver_kind`/`basic_driver` и триггер «GPU работает на базовом драйвере
    Майкрософт»;
  - `HwCollector Hardware Inventory`: 51 item (master `hwmetrics.inventory.get`
    + 50 dependent), 20 триггеров, 3 LLD-правила, 39 прототипов items,
    8 прототипов триггеров, 3 макроса `{$HW.*}`; в 1.1.1 добавлены
    `hwmetrics.inv.gpu.driver_state`/`basic_count`/`vendor_count` и прототипы
    `driver_kind`, `driver_provider`, `driver_inf` (history 1d/0).

## Стенды

Проверено на:

| Параметр | stand-01 | stand-02 |
|---|---|---|
| Windows | Windows 11 Pro 26300 | Windows 11 Pro 26200 |
| CPU | Intel Core i7-12700KF (12 ядер / 20 потоков) | Intel Xeon E3-1270 V2 @ 3.50 ГГц (4 / 8, LGA1155) |
| Материнская плата | MSI MEG Z690 ACE (MS-7D27) | ASUSTeK P8H77-M PRO (BIOS 1101, 2013-02-04) |
| Чипсет (источник) | Intel Z690 (`pnp`) | Intel H77 (`board_model`) |
| GPU | NVIDIA GeForce RTX 4080 SUPER (16 ГБ) | AMD Radeon RX 580 Series (8 ГБ, GDDR5) |
| RAM | 2 × 16 ГБ DDR5-6000, 4 слота | 2 × 8 ГБ DDR3-1600 Hynix, 4 слота |
| Накопители | 3 × HDD SATA + 1 × NVMe SSD | ADATA SU650 (SSD) + 2 × MB1000GCWCV (HDD) |
| Платформа | `desktop` / `high` / Desktop (3) | `desktop` / `high` / Desktop (3) |
| Zabbix | 8.0, `zabbix.example.local` | 8.0, `zabbix.example.local` |
| Агент | Zabbix Agent 2, пассивные проверки, TCP 10050 | Zabbix Agent 2, пассивные проверки, TCP 10050 |

Результат приёмочного прогона версии 1.0.3 (в 1.1.x структура и значения
воспроизведены golden-гейтом; отличается `collector.version`, а в 1.1.1 добавлены
аддитивные метрики драйвера GPU; в шаблонах 1.1.1 — 131 шаблонный item: 80 State
+ 51 Inventory, и 21 триггер State; контрольные числа стендов 1.0.3 — 125
шаблонных items):

- **stand-01:** 314 items `hwmetrics.*` (125 шаблонных: 77 State +
  48 Inventory; 189 обнаруженных LLD: 107 State + 82 Inventory), 0 unsupported,
  0 ошибок items, 11 LLD-правил без ошибок. Триггеров HwCollector — 109
  (40 обычных + 69 обнаруженных LLD: 50 State + 19 Inventory), всего на хосте
  118 триггеров (109 HwCollector + 9 посторонних шаблонов), 0 PROBLEM.
- **stand-02:** 260 items `hwmetrics.*` (125 шаблонных + 135
  обнаруженных: 65 State + 70 Inventory), 0 unsupported, 0 ошибок items,
  11 LLD-правил без ошибок. Триггеров — 79 (40 обычных + 39 LLD: 23 State +
  16 Inventory), 0 PROBLEM.
- Размеры документов: stand-01 — `hw_state.json` 13 000 Б, `hw_inventory.json`
  11 399 Б; stand-02 — 10 308 Б и 9 512 Б. Длительность сбора: stand-01 —
  State 18,3 с, Inventory 16,1 с; stand-02 — 11,2 с и 11,3 с. Отдача из кэша
  через `GetState`/`GetInventory` — доли секунды (запуск exe).
- Ключевые значения stand-01: `collector.version=1.0.3` (в 1.1.0 — `1.1.0`, в 1.1.1 — `1.1.1`),
  `platform.kind=desktop`, `confidence=high`, `chassis_type=Desktop`,
  `chassis_code=3`, `board.chipset=Intel Z690`, `cooling.cpu_fan_present=1`,
  `cooling.cpu_fan_rpm=934`, `cooling.fans_total=7`, `cooling.fans_running=1`,
  `cooling.pump_present=0`, `cooling.liquid_present=0`,
  `voltage.cmos=3.16`, `voltage.vcore=1.2`, `voltage.dimm=1.288`,
  `voltage.12v=12.168`, `voltage.5v=4.99`, `voltage.3v3=3.344`,
  `inv.config_hash=998f4f70e843be64`, `inv.components_total=10`.
- Ключевые значения stand-02: `collector.version=1.0.3` (в 1.1.0 — `1.1.0`, в 1.1.1 — `1.1.1`),
  `platform.kind=desktop`, `confidence=high`, `chassis_type=Desktop`,
  `chassis_code=3`, `board.chipset=Intel H77`,
  `cooling.cpu_fan_present=0`, `cooling.cpu_fan_rpm=0` (null → 0),
  `cooling.fans_total=5`, `cooling.fans_running=1` (fan_2 = 1029 об/мин),
  `cooling.pump_present=0`, `voltage.cmos=3.296`, `voltage.vcore=1.066`,
  `voltage.3v3=3.328`, `temperature.vrm/chipset/motherboard/cpu_socket=0`
  (плата не отдаёт эти сенсоры), `cpu.temperature=42`,
  `inv.config_hash=b14f80a481b77393`, `inv.components_total=9`.

## Быстрый старт

Скачать пакет 1.1.1 из **GitHub Releases** (артефакты сборки не хранятся в git;
локальная сборка создаёт их в `dist\`) и скопировать в ASCII-путь (например,
`C:\Dist`):

| Пакет | Когда использовать |
|---|---|
| `HwCollector-1.1.1-x64.msi` | SCCM, Intune, GPO — централизованная доставка |
| `HwCollector-1.1.1-x64.intunewin` | Intune Win32 app (внутри тот же MSI) |
| `HwCollector-Setup-1.1.1.exe` | ручная установка и удаление без MSI |

Ручная установка от имени администратора:

```powershell
cd C:\Dist
.\HwCollector-Setup-1.1.1.exe
```

Тихая установка и централизованное развёртывание:

```powershell
# setup exe — параметры совместимы с 1.0.3
.\HwCollector-Setup-1.1.1.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12

# MSI (WiX 5.0.2): установка и удаление; major upgrade — тем же /i с новым MSI
msiexec /i "HwCollector-1.1.1-x64.msi" /qn
msiexec /x "{15189946-0E72-1A5C-A80A-4E1A31576BB3}" /qn REMOVEDATA=1
```

Правило обнаружения для Intune/SCCM: `HKLM\SOFTWARE\HwCollector\Install`,
значение `Version` (String) = `1.1.1`; коды возврата `0`, `3010`, `1641` —
успех. ProductCode 1.1.1 — `{15189946-0E72-1A5C-A80A-4E1A31576BB3}` (выводится
из версии), UpgradeCode `{2F1C8C31-9D4E-4B5F-9C2A-6B0E2E7A5D11}` постоянный.
Подробности — раздел 9 [02-installation.md](02-installation.md).

Все три пакета вызывают один `hwcollector-setup.exe`: он раскладывает файлы в
`C:\ProgramData\HWCollector` (включая `tools\pawnio\PawnIO_setup.exe` и
`tools\smartctl\smartctl.exe`), при необходимости устанавливает и запускает
драйвер PawnIO, регистрирует и запускает службу Windows `HwCollector`
(`hwcollector-service.exe`, автозапуск, `LocalSystem`), прописывает
UserParameter `hwmetrics.state.get` и `hwmetrics.inventory.get`, перезапускает
Zabbix Agent 2, выполняет самопроверку обоих ключей и ждёт появления обоих
свежих JSON-файлов. Код возврата: `0` — успех, `1` — ошибка. Флаги
`-SkipPawnIO` и `-SkipSmartCtl` отключают установку драйвера/раскладку smartctl.

В Zabbix:

1. Импортировать оба шаблона: `zabbix_template_hwcollector_state.yaml` →
   `HwCollector Hardware State` и `zabbix_template_hwcollector_inventory.yaml` →
   `HwCollector Hardware Inventory`. Файлы входят в установочный пакет и
   устанавливаются в `C:\ProgramData\HWCollector\`. Для Zabbix 7.4 и 7.0
   используйте копии `*_7.4.yaml` и `*_7.0.yaml` (импорт проверен на стендах
   7.4 и 8.0).
2. Привязать оба шаблона к хосту или группе хостов, у которых интерфейс Zabbix
   agent указывает на этот компьютер.
3. Для интервалов, отличных от 15 минут / 12 часов, согласовать параметры
   установщика, `config\hwcollector.json` и макросы шаблонов:
   State — `{$HW.STATE.INTERVAL}`, `{$HW.STATE.NODATA.PERIOD}`, `{$HW.STATE.DATA.AGE.MAX}`;
   Inventory — `{$HW.INVENTORY.INTERVAL}`, `{$HW.INVENTORY.NODATA.PERIOD}`,
   `{$HW.INVENTORY.DATA.AGE.MAX}`.
4. Проверить `Latest data` по master-ключам `hwmetrics.state.get`,
   `hwmetrics.inventory.get` и зависимым items `hwmetrics.*` / `hwmetrics.inv.*`.

Обновление и миграция:

- **с 1.0.3 / 1.1.0:** запустить пакет 1.1.1 (MSI — `msiexec /i`, либо setup exe) —
  служба останавливается, файлы обновляются, `config\hwcollector.json`
  сохраняется; `hwmetrics.conf` удаляется только если ссылается на коллектор
  этого каталога;
- **шаблоны:** обновлять in-place импортом `tools\template_source.json`
  (`tests\build_template.ps1 -InPlace`), который автоматически удаляет дубли
  триггеров и прототипов;
- **с 1.0.2 и ранее:** старый триггер «вентилятор CPU не вращается» (без
  `cpu_fan_present`) удаляется скриптом `-InPlace`; при обновлении с 1.0.1
  дополнительно отвязать/удалить шаблон `HwCollector Hardware Metrics` —
  legacy-задача, старый шаблон на диске, каталог `src` и кэш
  `out\hw_metrics.json` удаляются установщиком автоматически.

## Документация

| Документ | Содержание |
|---|---|
| [01-architecture.md](01-architecture.md) | Архитектура службы, двух контуров, exe-поставки, поток данных, режимы, кэш, источники (PawnIO, smartctl) |
| [02-installation.md](02-installation.md) | Установка через setup exe, параметры, драйвер PawnIO и smartctl, настройка Zabbix, обновление и миграция, удаление |
| [03-metrics.md](03-metrics.md) | Каталог метрик, две JSON-схемы `schema=2`, профиль платформы, SMART и расчёт ресурса, СЖО |
| [04-zabbix-template.md](04-zabbix-template.md) | Оба шаблона, master/dependent items, preprocessing, макросы, триггеры, LLD, обновление |
| [05-operations.md](05-operations.md) | Эксплуатация, диагностика, типовые проблемы, API-проверки |
| [06-roadmap.md](06-roadmap.md) | Масштабирование, развёртывание, ограничения, подписание exe и AV/EDR, план развития |
| [07-development-plan.md](07-development-plan.md) | Согласованный план развития: 1.1 (C#/.NET и поставка) закрыта, 1.2 — новые датчики |
| [08-golden-gate.md](08-golden-gate.md) | Golden JSON: снятие эталонов, автопроверка эквивалентности 1.0.3 → 1.1, обезличенные фикстуры |
| [CHANGELOG.md](../CHANGELOG.md) | История версий 1.1.1, 1.1.0, 1.0.3, 1.0.2, 1.0.1, 1.0.0 (для GitHub Releases) |

## Версии

### 1.1.1 (25.12.2026)

- **Диагностика драйвера GPU:** классификация по `Win32_PnPSignedDriver`
  (`DeviceClass='DISPLAY'`): `driver_kind` (`vendor`/`basic`/`remote`/`unknown`),
  `driver_state` (`none`/`basic`/`vendor`/`unknown`), `basic_driver`,
  `name_canonical`, `basic_driver_count`/`vendor_driver_count`;
  `driver_provider`/`driver_inf` в Inventory. Базовый адаптер Microsoft
  (`Microsoft Basic Display Adapter`) остаётся в `gpus[]` и `gpu_map`
  (`gpus.count = 1` на АРМ без драйвера Intel), issue `gpu_basic_driver`, ошибки
  WMI GPU — в `collector.errors[]` (этап `gpu`); `gpu_hash` считается по
  `name_canonical`. Шаблоны Zabbix дополнены метриками и триггером «GPU работает
  на базовом драйвере Майкрософт» (State 80 items / 21 триггер / 43 прототипа;
  Inventory 51 item / 39 прототипов). Артефакты и ProductCode —
  `HwCollector-Setup-1.1.1.exe`, `HwCollector-1.1.1-x64.msi`,
  `HwCollector-1.1.1-x64.intunewin` / `{15189946-0E72-1A5C-A80A-4E1A31576BB3}`.

### 1.1.0 (24.12.2026)

- **Коллектор, CLI, служба и установщик на C#/.NET 10 LTS** (single-file
  `.exe`, self-contained): `hwcollector.exe`, `hwcollector-service.exe`,
  `hwcollector-setup.exe`. PowerShell 5.1 на целевом ПК не требуется.
  Внешний контракт 1.0.3 сохранён, эквивалентность подтверждена
  golden-компаратором.
- **Корпоративная доставка:** единый `HwCollector-Setup-1.1.0.exe`, MSI (WiX
  5.0.2) и Intune Win32 `.intunewin`; параметры установки совместимы с 1.0.3,
  ProductCode выводится из версии, major upgrade сохраняет конфигурацию и
  данные.
- **Шаблоны Zabbix 7.0 / 7.4 / 8.0** из одного источника (6 YAML в поставке).

### 1.0.3 (20.12.2026)

- **Матрица платформ и профиль `platform`:** Intel Core i с 1-го поколения
  (LGA1156) и новее — полностью; LGA775 — частично; ноутбуки HP, тонкие клиенты
  HP t520/t540, неттопы HP ProDesk/EliteDesk mini 6–10 поколений. В State и
  Inventory добавлен раздел `platform`; исправлен разбор SMBIOS type 3.
- **PawnIO и smartmontools 7.5 в поставке:** подписанный драйвер PawnIO 2.2.0
  (`tools\pawnio\PawnIO_setup.exe`) ставится установщиком (`-install -silent`);
  `tools\smartctl\smartctl.exe` запускается только при неполном нативном
  покрытии дисков (`SmartCtlOnlyIfNeeded=true`); флаги `-SkipPawnIO`,
  `-SkipSmartCtl`.
- **Шаблон State — 77 items** (master + 76; добавлены `hwmetrics.platform.*` и
  `hwmetrics.cooling.cpu_fan_present`), 20 триггеров, 8 LLD-правил, 41 прототип
  item, 21 прототип триггера, 22 макроса. Inventory — 48 items (в JSON добавлен
  `platform`).
- **Исправления:** триггер «вентилятор CPU не вращается» требует
  `cpu_fan_present=1`; `pump_present=true` только при вращающейся помпе/AIO;
  сенсоры платы читаются и из `EmbeddedController`; для
  laptop/thin_client/mini_pc вентиляторы `Fan`/`Fan #N`/`System` относятся к
  `cpu`; DDR3 1.2–1.45 В → `DDR3L`; расширена карта типов памяти; `Get-HwChipset`
  покрывает Intel 5–300 серий, legacy Intel/AMD и источники
  `pnp`/`pnp_name`/`board_model`.
- **Поставка:** `HwCollector-Setup-1.0.3.exe` 6 182 912 Б; `hwcollector.exe`
  210 432 Б, `hwcollector-service.exe` 12 800 Б, `install.exe` 54 784 Б,
  `uninstall.exe` 30 720 Б.
- **Приёмка:** stand-01 — 314 items (125 + 189), 109 триггеров HwCollector
  (40 + 69 LLD), всего на хосте 118 триггеров, 0 ошибок, 0 PROBLEM; stand-02 —
  260 items (125 + 135), 79 триггеров (40 + 39 LLD), 0 ошибок, 0 PROBLEM.

### 1.0.2 (19.12.2026)

- **Два независимых контура сбора:** состояние — каждые 15 минут
  (`out\hw_state.json`), инвентаризация — каждые 12 часов
  (`out\hw_inventory.json`); оба — JSON `schema=2`.
- **Два шаблона Zabbix 8.0:** `HwCollector Hardware State` (72 item, 20 триггеров,
  8 LLD-правил, 41 прототип items, 21 прототип триггера, 22 макроса) и
  `HwCollector Hardware Inventory` (48 item, 20 триггеров, 3 LLD-правила, 36
  прототипов items, 8 прототипов триггеров, 3 макроса).
- **Служба Windows `HwCollector`** вместо задачи планировщика: два независимых
  расписания, автозапуск, перезапуск при сбое; master-items `hwmetrics.state.get`
  и `hwmetrics.inventory.get` читают только готовый кэш.
- **Параметры установщика** `-StateIntervalMinutes` и `-InventoryIntervalHours`
  (вместо `-IntervalMinutes`); макросы `{$HW.STATE.INTERVAL}` / `{$HW.INVENTORY.INTERVAL}`.
- **Триггеры замены комплектующих** по изменению 8-символьных SHA-256-хешей
  конфигурации (`config_hash`, `system_hash`, `motherboard_hash`, `cpu_hash`,
  `memory_hash`, `gpu_hash`, `storage_hash`).
- **Поставка:** скомпилированные `.exe` (`hwcollector.exe`, `hwcollector-service.exe`,
  `install.exe`, `uninstall.exe`) и единый пакет `HwCollector-Setup-1.0.2.exe`.
- На стенде: 309 items (120 шаблонных + 189 LLD), 109 триггеров (40 общих + 69 LLD),
  0 unsupported, 0 ошибок, 0 PROBLEM.

### 1.0.1 (17.12.2026)

- **Скомпилированные `.exe`** и единый установочный пакет
  `HwCollector-Setup-1.0.1.exe` (~2,9 МБ); на целевом ПК нет PowerShell-скриптов.
- **Один JSON-снимок** (`schema=1`, `out\hw_metrics.json`) → master-item
  `hwmetrics.get` → dependent items и LLD в Zabbix.
- **Один шаблон Zabbix 8.0** `HwCollector Hardware Metrics`: 71 item, 19 общих
  триггеров, 8 LLD-правил, 46 прототипов items, 21 прототип триггера, 22 макроса.
- **Сбор по расписанию задачи планировщика** от `SYSTEM`, настраиваемый интервал
  `-IntervalMinutes` (1..1440) и `CollectorMaxAgeSec`.
- Макросы `{$HW.COLLECT.INTERVAL}`, `{$HW.NODATA.PERIOD}`, `{$HW.DATA.AGE.MAX}`.
- На стенде: 176 items (71 шаблонных + 105 LLD), 69 триггеров (19 общих + 50 LLD),
  0 unsupported, 0 ошибок, 0 PROBLEM.

### 1.0.0

- Первая версия: универсальный коллектор аппаратных метрик и инвентаризации для
  Zabbix — температуры, напряжения, загрузка CPU/GPU/RAM/дисков, вентиляторы, СЖО,
  модели узлов, SMART и остаточный ресурс дисков. Один JSON-снимок, один шаблон
  Zabbix, сбор по расписанию.

## Состав проекта

```
HardwareCollector\
  dist\                      локальная сборка (не в git); готовый дистрибутив публикуется в GitHub Releases
    HwCollector-Setup-1.1.1.exe      единый установочный/удаляющий пакет (108 817 450 Б)
    HwCollector-1.1.1-x64.msi        MSI для SCCM/Intune/GPO (107 216 896 Б, WiX 5.0.2)
    HwCollector-1.1.1-x64.intunewin  Intune Win32 app — обёртка MSI (102 002 231 Б)
    hwcollector.exe          коллектор .NET 10 (State/Inventory/GetState/GetInventory + legacy)
    hwcollector-service.exe  служба Windows, два независимых расписания
    hwcollector-setup.exe    установщик (вызывается setup/MSI)
    config\hwcollector.json  конфигурация по умолчанию
    lib\*.dll                LibreHardwareMonitor и зависимости
    tools\pawnio\PawnIO_setup.exe   подписанный установщик драйвера PawnIO 2.2.0
    tools\smartctl\smartctl.exe     smartctl 7.5 (smartmontools)
    zabbix_template_hwcollector_state.yaml      шаблон State (8.0) + копии *_7.4 / *_7.0
    zabbix_template_hwcollector_inventory.yaml  шаблон Inventory (8.0) + копии *_7.4 / *_7.0
  src\dotnet\HwCollector.Core\       JSON-хелперы, проекции schema=2, сборщик, классификация GPU
  src\dotnet\HwCollector.Cli\        hwcollector.exe
  src\dotnet\HwCollector.Service\    hwcollector-service.exe
  src\dotnet\HwCollector.Installer\  hwcollector-setup.exe
  src\wix\HwCollector.Msi\           MSI-пакет (WiX 5.0.2)
  src\HwCollector.ps1, src\lib\      эталон 1.0.3 для golden-гейта и legacy-сборки
  src\service\HwCollectorService.cs  служба 1.0.3 (эталон)
  deploy\setup.ps1           bootstrap единого установочного exe 1.0.3
  deploy\install.ps1         установка 1.0.3 (payload, tools, PawnIO, служба, UserParameter, самопроверка)
  deploy\uninstall.ps1       удаление 1.0.3
  deploy\zabbix_template_hwcollector_state.yaml      канонический шаблон State (+ копии *_7.4 / *_7.0)
  deploy\zabbix_template_hwcollector_inventory.yaml  канонический шаблон Inventory (+ копии *_7.4 / *_7.0)
  tests\build_dotnet.ps1     сборка .NET single-file exe, staging dist\, setup exe 1.1.1, smoke-тест
  tests\build_msi.ps1        сборка MSI (WiX 5.0.2), ProductCode из версии
  tests\build_intune.ps1     упаковка MSI в .intunewin (IntuneWinAppUtil.exe)
  tests\build_exe.ps1        legacy-сборка 1.0.3 (PowerShell + ps2exe)
  tests\build_template.ps1   генерация, импорт и экспорт обоих шаблонов
  tests\capture_golden.ps1   снятие локального golden-эталона (все режимы)
  tests\compare_golden.py    сверка old-vs-new golden JSON и аудит контракта
  tests\anonymize_golden.py  обезличивание эталона для публичных фикстур
  tests\test_golden_tools.py самопроверка инструментов golden JSON
  tests\fixtures\golden\sample\ обезличенный пример эталона (9 артефактов)
  tools\template_source.json актуальная объектная модель шаблонов (1 138 568 Б)
  tools\pawnio\PawnIO_setup.exe      копия PawnIO 2.2.0 для сборки payload
  tools\smartctl\smartctl.exe        smartctl 7.5 для сборки payload
  tools\downloads\           исходные дистрибутивы (LHM, PawnIO, smartmontools 7.5)
  tools\checksums.sha256     SHA256-манифест сторонних бинарников и дистрибутивов
  tests\verify_checksums.ps1 проверка SHA256 по манифесту
  config\hwcollector.json    рабочая конфигурация
  .gitignore                 исключает dist\, build\, logs\, out\, golden\ и служебные файлы
  docs\                      документация
  presentation\              презентация (PDF)
```

## Требования и масштабирование

- Windows 10/11 или Windows Server (x64). С 1.1.0 PowerShell на целевом ПК не
  нужен: exe — single-file, self-contained .NET 10.
- Права администратора для установки (или запуск от `SYSTEM` через GPO/SCCM/Intune).
- Zabbix 7.0 / 7.4 / 8.0 и Zabbix Agent 2 на целевом хосте.
- Свободный TCP 10050 для пассивных проверок либо Zabbix proxy в сегменте.
- Драйвер PawnIO (ставится установщиком из поставки) — без него LHM 0.9.6 не
  отдаёт сенсоры `Motherboard`/`SuperIO` (вентиляторы, CMOS, часть напряжений,
  температуры платы).
- LibreHardwareMonitorLib 0.9.6 входит в комплект и встраивается в setup payload.
- `smartctl.exe` (smartmontools 7.5) входит в поставку с 1.0.3 и запускается
  только при неполном нативном покрытии дисков; `nvidia-smi.exe` опционален.

Жёстких ограничений по числу хостов в коде, шаблонах или установщике нет. Два
контура снижают нагрузку: inventory-документ объёмом ~9,5–11,4 КБ и 51 item
опрашивается раз в 12 часов, а state-документ (~10,3–13 КБ) и 80 items — раз в
15 минут. Интервалы задаются параметрами установщика `-StateIntervalMinutes` и
`-InventoryIntervalHours`, секцией `Service` в `config\hwcollector.json` и
макросами `{$HW.STATE.INTERVAL}` / `{$HW.INVENTORY.INTERVAL}`. Для тысяч
устройств предусмотрены Zabbix proxies и централизованное развёртывание. Расчёты
нагрузки и рекомендации — в [06-roadmap.md](06-roadmap.md).

## Совместимость

- Шаблоны собираются из одного источника для Zabbix 8.0, 7.4 и 7.0 (копии
  `*_7.4.yaml` / `*_7.0.yaml` отличаются только строкой версии в заголовке).
  Импорт проверен на стендах 7.4 и 8.0; живого стенда 7.0 нет — для него только
  генерация и статическая проверка.
- Метрики драйвера GPU в 1.1.1 аддитивны: существующие поля JSON и ключи items
  не меняются; адаптер на базовом драйвере Майкрософт (`Microsoft Basic Display
  Adapter`) остаётся в `gpus[]`/`gpu_map` и получает `driver_kind = basic`,
  `basic_driver = true`; `gpu_hash` считается по `name_canonical` (для `vendor` —
  `name`, поэтому прежние хеши не меняются).
- Матрица платформ: Intel Core i с 1-го поколения (LGA1156) и новее — полностью;
  LGA775 — частично (инвентарь, нативный SMART, чипсет; сенсоры SuperIO зависят
  от конкретной платы); ноутбуки HP, тонкие клиенты HP t520/t540, неттопы HP
  ProDesk/EliteDesk mini 6–10 поколений. На старых платах часть сенсоров может
  отсутствовать (`null` → `0` в Zabbix) — это штатное поведение.
- `LibreHardwareMonitorLib.dll` должен лежать на пути **без кириллицы**
  (`C:\ProgramData\HWCollector\lib`), иначе загрузка сборки падает с `0x80131515`;
  установщик использует именно этот ASCII-путь по умолчанию. Setup exe также
  запускается из ASCII-пути.
- Полный запуск `tests\build_template.ps1` удаляет шаблоны и создаёт их заново:
  templateid меняется, привязку к хостам нужно восстановить. Для обновления уже
  привязанных шаблонов используйте in-place `configuration.import` из
  `tools\template_source.json` по стабильным UUID без удаления.
- Master-items `hwmetrics.state.get` и `hwmetrics.inventory.get` имеют
  `history=0`; у них нет собственной истории, поэтому `nodata()` и контроль
  возраста снимков выполняются по `hwmetrics.collected_at` и
  `hwmetrics.inv.collected_at`.
- `smartmontools` 7.5 входит в поставку с 1.0.3 (`tools\smartctl\smartctl.exe`),
  но в сборе опционален: при полном покрытии дисков нативными источниками
  (ATA WMI SMART + LHM NVMe) не запускается; `Get-StorageReliabilityCounter`
  остаётся резервом.
- exe, MSI и setup не подписаны (кроме стороннего `PawnIO_setup.exe`); подпись
  Authenticode — обязательное требование релиза, предложения по AV/EDR — в
  [06-roadmap.md](06-roadmap.md).
