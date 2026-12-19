# История версий HwCollector

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/), нумерация версий — по [Semantic Versioning](https://semver.org/lang/ru/). Файл рассчитан на GitHub: используется для описаний Releases и сравнения тегов.

| Версия | Дата | Кратко |
|---|---|---|
| 1.0.2 | 2026-12-19 | Служба Windows, два JSON (`hw_state.json`, `hw_inventory.json`), два шаблона Zabbix 8.0 |
| 1.0.1 | 2026-12 | Один JSON (`hw_metrics.json`, `schema=1`), один шаблон, планировщик задач |
| 1.0.0 | 2026-12 | Первый рабочий выпуск (PowerShell-скрипты, планировщик задач) |

Документация: [docs/README.md](docs/README.md) · Планы и ограничения: [docs/06-roadmap.md](docs/06-roadmap.md)

## [Unreleased]

- Отдельного функционала следующего выпуска в репозитории пока нет; направления и ограничения описаны в [docs/06-roadmap.md](docs/06-roadmap.md).

## [1.0.2] — 2026-12-19

### Добавлено

- **Служба Windows `HwCollector`** (`src\service\HwCollectorService.cs` → `hwcollector-service.exe`, .NET Framework 4.x, `ServiceBase`, запуск `Automatic`/`LocalSystem`, перезапуск при сбое `restart/60000` × 3). Планировщик задач Windows больше не используется.
- **Два независимых JSON-документа** (`schema = 2`): `out\hw_state.json` (метрики, модели, температуры, напряжения, SMART-статусы; по умолчанию каждые 15 минут) и `out\hw_inventory.json` (S/N, P/N, артикулы, прошивки, UUID, CPUID, хеши конфигурации; по умолчанию каждые 12 часов).
- **Проекции State/Inventory** в `src\lib\Profiles.ps1` (`Get-HwStateDocument`, `Get-HwInventoryDocument`) и 8-символьные SHA-256-хеши `config_hash`, `system_hash`, `motherboard_hash`, `cpu_hash`, `memory_hash`, `gpu_hash`, `storage_hash`, а также счётчики `components_total`, `memory_modules`, `gpus`, `disks`.
- **Два шаблона Zabbix 8.0**:
  - `HwCollector Hardware State` (uuid `8ed0127e8c234617896211295f0da253`): 72 item (master `hwmetrics.state.get` + 71 dependent), 20 триггеров, 8 LLD-правил, 41 прототип item, 21 прототип триггера, 22 макроса;
  - `HwCollector Hardware Inventory` (uuid `78863074df1e4c0bb5bc3f521b907fd0`): 48 item (master `hwmetrics.inventory.get` + 47), 20 триггеров, 3 LLD-правила, 36 прототипов item, 8 прототипов триггеров, 3 макроса.
- **Триггеры замены комплектующих** в Inventory: `change()<>0` по серийным номерам, артикулам, CPUID, UUID, хешам конфигурации и счётчикам, плюс LLD-прототипы замены RAM/GPU/накопителей.
- **Режимы коллектора** `State`, `Inventory`, `GetState`, `GetInventory` (геттеры только читают кэш); legacy-режимы `Stdout`, `File`, `Send`, `GetCached` сохранены.
- **UserParameter** `hwmetrics.state.get` (`-Mode GetState`) и `hwmetrics.inventory.get` (`-Mode GetInventory`); legacy `hwmetrics.get` и `out\hw_metrics.json` удалены.
- Параметры установки `-StateIntervalMinutes` (15), `-InventoryIntervalHours` (12), `-StartupDelaySeconds` (3), `-ServiceName`, `-LegacyTaskName`, `-SkipServiceStart`, `-Uninstall`, `-RemoveData`, `-NoPause`.
- Секция `Service` в `config\hwcollector.json`, журнал службы `logs\hwcollector-service.log`, признак свежести `fresh=True` в логе службы.
- Самопроверка установщика по обоим ключам агента (ожидается `"schema":2` и `"mode":"State"` / `"mode":"Inventory"`).

### Изменено

- Версия продукта, шаблонов и документации — `1.0.2`.
- Интервалы сбора вынесены в макросы шаблонов: `{$HW.STATE.INTERVAL}=15m`, `{$HW.INVENTORY.INTERVAL}=12h`; контроль устаревания — `{$HW.STATE.NODATA.PERIOD}` (45m) и `{$HW.STATE.DATA.AGE.MAX}` (1800 с), `{$HW.INVENTORY.NODATA.PERIOD}` (26h) и `{$HW.INVENTORY.DATA.AGE.MAX}` (129600 с); имена макросов не пересекаются между шаблонами.
- Пороговые триггеры State используют `last()` для температур и порогов и `avg(...,#3)` для загрузок CPU/RAM/GPU VRAM и заполнения диска.
- Накопители обнаружены тремя правилами State (`disks`, `disks.sata`, `disks.nvme`) и одним правилом Inventory; GPU — по одному правилу в каждом шаблоне; RAM — `hwmetrics.discovery.ram` / `hwmetrics.inv.discovery.ram`.
- YAML-шаблоны в поставке: `zabbix_template_hwcollector_state.yaml` и `zabbix_template_hwcollector_inventory.yaml`.
- Установщик удаляет артефакты 1.0.1 при обновлении: задачу `HWCollector`, шаблон `zabbix_template_hwcollector.yaml`, каталог `src`, кэши `out\hw_metrics.json`, `out\hw_state.json`, `out\hw_inventory.json`.

### Исправлено

- Прототип `hwmetrics.fan.running[{#FAN_ID}]` объявлен числовым (`BOOL_TO_DECIMAL` после `STR_REPLACE`) — раньше булево значение попадало в UNSIGNED-item.
- Числовые элементы защищены от `null` в JSON: `JSONPATH` (с `DISCARD_VALUE`) + `STR_REPLACE 'null' → '0'` (строковые — `''`), для булевых дополнительно `BOOL_TO_DECIMAL`.
- Идентификаторы без изменений не перезаписывают историю: `DISCARD_UNCHANGED_HEARTBEAT` (1 день) для строковых моделей/версий.

### Удалено

- Задача планировщика `HWCollector` и связанные с ней скрипты `src` на целевом ПК.
- Шаблон 1.0.1 `HwCollector Hardware Metrics` (71 item, master `hwmetrics.get`).
- Документ `out\hw_metrics.json` (`schema=1`) и ключ `hwmetrics.get`.

### Миграция с 1.0.1

1. Отвязать от хостов и удалить шаблон `HwCollector Hardware Metrics` (ключ `hwmetrics.get` больше не существует).
2. Импортировать `zabbix_template_hwcollector_state.yaml` и `zabbix_template_hwcollector_inventory.yaml` и привязать **оба** шаблона к хосту.
3. Переустановить пакет `HwCollector-Setup-1.0.2.exe` (установщик сам удалит legacy-задачу, старый шаблон на диске, каталог `src` и кэш `out\hw_metrics.json`).
4. Проверить: 309 items `hwmetrics.*` на хосте (120 шаблонных + 189 обнаруженных), 0 unsupported, оба master-ключа отвечают `"schema":2`, `Latest data` заполняется; старые дубли LLD-триггеров удалить (`trigger.delete`), ожидается 69 обнаруженных триггеров (41 State + 28 Inventory).

## [1.0.1] — 2026-12

### Добавлено

- Один JSON `out\hw_metrics.json` (`schema=1`): метрики, модели, сенсоры, SMART, сводка и `issues` в одном документе.
- Шаблон `HwCollector Hardware Metrics`: 71 item (master `hwmetrics.get`), 19 триггеров, 8 LLD-правил, 46 прототипов item, 21 прототип триггера, 22 макроса.
- Упаковка в exe (ps2exe): `hwcollector.exe`, `install.exe`, `uninstall.exe`, единый установщик; запуск по расписанию планировщика задач каждые 5 минут.
- Расчёт остаточного ресурса накопителей (NVMe/SATA/HDD) и эвристика определения СЖО.

### Исправлено

- Декодирование атрибута SMART 188 как трёх 16-битных счётчиков.
- Учёт пустых слотов RAM в `slots_total`/`slots_free` без создания items.

## [1.0.0] — 2026-12

### Добавлено

- Первый рабочий выпуск: PowerShell-коллектор (SMBIOS `GetSystemFirmwareTable`, WMI/CIM, LibreHardwareMonitorLib 0.9.6, SMART через ATA WMI и LHM), один JSON `out\hw_metrics.json`, один шаблон Zabbix и запуск по расписанию планировщика задач.
