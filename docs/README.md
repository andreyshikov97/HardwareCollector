# HwCollector 1.0.2 — аппаратные метрики Windows для Zabbix

**Автор:** Andrey Shikov

`HwCollector` — фоновая служба Windows, которая собирает состояние оборудования
(температуры, напряжения, загрузка, вентиляторы, модели узлов, SMART) и
инвентаризацию комплектующих (S/N, P/N, артикулы, прошивки, UUID/CPUID) и
публикует результат в виде двух независимых JSON-документов. Два шаблона Zabbix
превращают документы в обычные и LLD-метрики, пороговые триггеры и триггеры
замены комплектующих. Все отображаемые наименования items, LLD-правил и
триггеров — на русском языке; технические ключи `hwmetrics.*`, `hwmetrics.inv.*`
и JSONPath остаются латинскими для совместимости.

Версия 1.0.2 поставляется скомпилированными `.exe`-файлами и единым установочным
пакетом `HwCollector-Setup-1.0.2.exe`, который не требует исходных скриптов на
целевом ПК. Планировщик задач Windows больше не используется.

## Что собирается

- **Контур State (каждые 15 минут, `out\hw_state.json`, `schema=2`):**
  модели системы/платы/CPU/RAM/GPU/дисков, загрузка CPU/GPU/RAM/дисков, объёмы
  и занятость томов, температуры (CPU package и ядра, GPU core/hotspot/VRAM,
  HDD/SSD, VRM, PCH, плата, сокет, DIMM), напряжения (CMOS, Vcore, DIMM,
  +12/+5/+3,3 В), обороты и управление вентиляторами, помпа и признаки СЖО,
  SMART-статусы и счётчики, сводка `summary` и список `issues`. S/N, P/N,
  артикулы, прошивки и полные SMART-атрибуты в State не входят.
- **Контур Inventory (каждые 12 часов, `out\hw_inventory.json`, `schema=2`):**
  система (S/N, UUID), материнская плата (P/N, S/N, BIOS), CPU (P/N, S/N,
  CPUID, частоты), модули RAM (производитель, P/N, S/N, SPD/рабочая частота,
  напряжение, слоты), GPU (производитель платы, P/N и источник, S/N, UUID,
  PnP ID, VBIOS, драйверы), накопители (модель, производитель, P/N, S/N,
  прошивка, интерфейс, объём, тома, health/SMART-идентичность), а также 8-символьные
  SHA-256-хеши конфигурации `config_hash`, `system_hash`, `motherboard_hash`,
  `cpu_hash`, `memory_hash`, `gpu_hash`, `storage_hash` и счётчики
  `components_total`, `memory_modules`, `gpus`, `disks`.
- **Шаблоны Zabbix 8.0:**
  - `HwCollector Hardware State`: 72 item (master `hwmetrics.state.get` + 71
    dependent), 20 триггеров, 8 LLD-правил, 41 прототип items, 21 прототип
    триггеров, 22 макроса `{$HW.*}`;
  - `HwCollector Hardware Inventory`: 48 item (master `hwmetrics.inventory.get`
    + 47 dependent), 20 триггеров, 3 LLD-правила, 36 прототипов items,
    8 прототипов триггеров, 3 макроса `{$HW.*}`.

## Стенд

Проверено на:

| Параметр | Значение |
|---|---|
| Хост | `RABST02`, Windows 11 Pro 26300 |
| CPU | Intel Core i7-12700KF |
| Материнская плата | MSI MEG Z690 ACE (MS-7D27) |
| GPU | NVIDIA GeForce RTX 4080 SUPER |
| RAM | 2 × 16 ГБ DDR5-6000, 4 слота |
| Накопители | 3 × HDD SATA + 1 × NVMe SSD |
| Zabbix | 8.0, `192.168.0.166` |
| Агент | Zabbix Agent 2, пассивные проверки, TCP 10050 |

Результат приёмочного прогона версии 1.0.2: **309 items `hwmetrics.*` на хосте
(120 шаблонных + 189 обнаруженных LLD), 0 unsupported, 0 ошибок items, 0 PROBLEM**.
Триггеров HwCollector на хосте: 40 общих + 69 обнаруженных LLD = 109 без ошибок
вычисления после очистки дублей LLD. Размеры документов: `hw_state.json` ~12,8 КБ,
`hw_inventory.json` ~11,2 КБ. Длительность сбора: State 15–17 с, Inventory 17–18 с;
отдача из кэша через `GetState`/`GetInventory` — доли секунды (запуск exe).

## Быстрый старт

Скопировать на целевой хост `dist\HwCollector-Setup-1.0.2.exe` и запустить от
имени администратора:

```powershell
cd dist
.\HwCollector-Setup-1.0.2.exe
```

Для автоматической установки на парк без диалогов:

```powershell
.\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12
```

Установщик распаковывает встроенный payload, раскладывает файлы в
`C:\ProgramData\HWCollector`, регистрирует и запускает службу Windows
`HwCollector` (`hwcollector-service.exe`, автозапуск, `LocalSystem`), прописывает
UserParameter `hwmetrics.state.get` и `hwmetrics.inventory.get`, перезапускает
Zabbix Agent 2, выполняет самопроверку обоих ключей и ждёт появления обоих
свежих JSON-файлов. Код возврата: `0` — успех, `1` — ошибка.

В Zabbix:

1. Импортировать оба шаблона (Zabbix 8.0):
   `zabbix_template_hwcollector_state.yaml` → `HwCollector Hardware State` и
   `zabbix_template_hwcollector_inventory.yaml` → `HwCollector Hardware Inventory`.
   Файлы входят в установочный пакет и устанавливаются в
   `C:\ProgramData\HWCollector\`.
2. Привязать оба шаблона к хосту или группе хостов, у которых интерфейс Zabbix
   agent указывает на этот компьютер.
3. Для интервалов, отличных от 15 минут / 12 часов, согласовать параметры
   установщика, `config\hwcollector.json` и макросы шаблонов:
   State — `{$HW.STATE.INTERVAL}`, `{$HW.STATE.NODATA.PERIOD}`, `{$HW.STATE.DATA.AGE.MAX}`;
   Inventory — `{$HW.INVENTORY.INTERVAL}`, `{$HW.INVENTORY.NODATA.PERIOD}`,
   `{$HW.INVENTORY.DATA.AGE.MAX}`.
4. Проверить `Latest data` по master-ключам `hwmetrics.state.get`,
   `hwmetrics.inventory.get` и зависимым items `hwmetrics.*` / `hwmetrics.inv.*`.

При обновлении с 1.0.1: старый шаблон `HwCollector Hardware Metrics` нужно
отвязать от хостов и удалить; импортировать и привязать оба новых шаблона.
Legacy-задача `HWCollector`, старый шаблон в `C:\ProgramData\HWCollector`,
каталог `src` и кэш `out\hw_metrics.json` удаляются установщиком автоматически.

## Документация

| Документ | Содержание |
|---|---|
| [01-architecture.md](01-architecture.md) | Архитектура службы, двух контуров, exe-поставки, поток данных, режимы, кэш, масштабирование |
| [02-installation.md](02-installation.md) | Установка через setup exe, параметры, настройка Zabbix, обновление и миграция с 1.0.1, удаление |
| [03-metrics.md](03-metrics.md) | Каталог метрик, две JSON-схемы `schema=2`, SMART и расчёт ресурса, СЖО |
| [04-zabbix-template.md](04-zabbix-template.md) | Оба шаблона, master/dependent items, preprocessing, макросы, триггеры, LLD, обновление |
| [05-operations.md](05-operations.md) | Эксплуатация, диагностика, типовые проблемы, API-проверки |
| [06-roadmap.md](06-roadmap.md) | Масштабирование на тысячи устройств, развёртывание, ограничения и развитие |
| [CHANGELOG.md](../CHANGELOG.md) | История версий 1.0.2, 1.0.1, 1.0.0 (для GitHub Releases) |

## Версии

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
  dist\                      готовый дистрибутив
    HwCollector-Setup-1.0.2.exe  единый установочный/удаляющий пакет
    hwcollector.exe          скомпилированный коллектор (режимы State/Inventory/GetState/GetInventory + legacy)
    hwcollector-service.exe  служба Windows, два независимых расписания
    install.exe              установщик без setup-обёртки
    uninstall.exe            деинсталлятор
    config\hwcollector.json  конфигурация по умолчанию
    lib\*.dll                LibreHardwareMonitor и зависимости
    zabbix_template_hwcollector_state.yaml      шаблон State (Zabbix 8.0)
    zabbix_template_hwcollector_inventory.yaml  шаблон Inventory (Zabbix 8.0)
  src\HwCollector.ps1        главный сценарий коллектора (компилируется в hwcollector.exe)
  src\service\HwCollectorService.cs  служба Windows (компилируется в hwcollector-service.exe)
  src\lib\Common.ps1         конфигурация, логи, JSON, процессы
  src\lib\Profiles.ps1       проекции State/Inventory (schema=2) и хеши конфигурации
  src\lib\Smbios.ps1         разбор сырых таблиц SMBIOS
  src\lib\Sensors.Lhm.ps1    загрузка LibreHardwareMonitorLib и сенсоры
  src\lib\Smart.ps1          SMART-провайдеры и расчёт ресурса
  src\lib\Providers.ps1      инвентаризация, GPU/RAM/диски/вентиляторы
  deploy\setup.ps1           bootstrap единого установочного exe
  deploy\install.ps1         установка (payload, служба, UserParameter, самопроверка)
  deploy\uninstall.ps1       удаление
  deploy\zabbix_template_hwcollector_state.yaml      канонический шаблон State
  deploy\zabbix_template_hwcollector_inventory.yaml  канонический шаблон Inventory
  tests\build_exe.ps1        сборка exe, службы, payload.zip и setup exe
  tests\build_template.ps1   генерация, импорт и экспорт обоих шаблонов
  tools\template_source.json актуальная объектная модель шаблонов
  config\hwcollector.json    рабочая конфигурация
  logs\                      логи коллектора и службы (на установленном ПК)
  docs\                      документация
  presentation\              презентация
```

## Требования и масштабирование

- Windows 10/11 или Windows Server (x64) с Windows PowerShell 5.1.
- Права администратора для установки (или запуск от `SYSTEM` через GPO/SCCM/Intune).
- Zabbix 8.0 и Zabbix Agent 2 на целевом хосте.
- Свободный TCP 10050 для пассивных проверок либо Zabbix proxy в сегменте.
- Для NVMe и сенсоров используется LibreHardwareMonitorLib 0.9.6 (входит в
  комплект и встраивается в setup payload).
- `smartctl.exe` и `nvidia-smi.exe` опциональны: без них работают нативные источники
  и LHM, часть полей может быть недоступна.

Жёстких ограничений по числу хостов в коде, шаблонах или установщике нет. Два
контура снижают нагрузку: inventory-документ объёмом ~11 КБ и 48 item опрашивается
раз в 12 часов, а state-документ (~13 КБ) — раз в 15 минут. Интервалы задаются
параметрами установщика `-StateIntervalMinutes` и `-InventoryIntervalHours`,
секцией `Service` в `config\hwcollector.json` и макросами
`{$HW.STATE.INTERVAL}` / `{$HW.INVENTORY.INTERVAL}`. Для тысяч устройств
предусмотрены Zabbix proxies и централизованное развёртывание. Расчёты нагрузки и
рекомендации — в [06-roadmap.md](06-roadmap.md).

## Совместимость

- Шаблоны рассчитаны на Zabbix 8.0; для 7.4 потребуется адаптация формата.
- `LibreHardwareMonitorLib.dll` должен лежать на пути **без кириллицы**
  (`C:\ProgramData\HWCollector\lib`), иначе загрузка сборки падает с `0x80131515`;
  установщик использует именно этот ASCII-путь по умолчанию.
- Полный запуск `tests\build_template.ps1` удаляет шаблоны и создаёт их заново:
  templateid меняется, привязку к хостам нужно восстановить. Для обновления уже
  привязанных шаблонов используйте in-place `configuration.import` из
  `tools\template_source.json` по стабильным UUID без удаления.
- Master-items `hwmetrics.state.get` и `hwmetrics.inventory.get` имеют
  `history=0`; у них нет собственной истории, поэтому `nodata()` и контроль
  возраста снимков выполняются по `hwmetrics.collected_at` и
  `hwmetrics.inv.collected_at`.
- `smartmontools` не входит в поставку; используются нативный ATA SMART, LHM для
  NVMe и `Get-StorageReliabilityCounter` как резерв.
