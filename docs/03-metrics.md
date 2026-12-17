# Каталог метрик

## Формат снимка

`HwCollector` 1.0.1 формирует один JSON-документ (`schema=1`). Числа передаются
числами, недоступные значения — `null`. В Zabbix текстовые `null` заменяются пустой
строкой, а счётчики SMART при отсутствии атрибута публикуются как `0`.

Отображаемые имена items, LLD-правил и триггеров в Zabbix — на русском языке
(например, «HwCollector: артикул материнской платы», «HwCollector: температура
горячей точки GPU», «Обнаружение NVMe-дисков (SMART)»). Технические ключи
`hwmetrics.*`, имена полей JSON и JSONPath остаются латинскими для совместимости.

| Поле | Тип | Назначение |
|---|---|---|
| `schema` | int | Версия схемы (сейчас `1`) |
| `collector` | object | Имя, версия (`1.0.1`), режим, хост, FQDN, длительность, ошибки этапов |
| `collected_at` | string | Время снимка, ISO 8601 с часовым поясом |
| `collected_at_unix` | int | Время снимка, Unix UTC |
| `uptime_seconds` | int | Аптайм ОС |
| `system` | object | ОС, модель, серийный номер, UUID |
| `cpu` | object | Инвентаризация и текущие показатели CPU |
| `motherboard` | object | Плата, BIOS, чипсет, артикул и серийный номер |
| `memory` | object | Суммарная память, слоты, модули |
| `gpus` | object | `count`, массив `gpus`, карта `gpu_map` |
| `storage` | object | Массив `disks`, карта `storage_map`, `smart_summary` |
| `cooling` | object | Вентиляторы, помпа, СЖО, карта `fan_map` |
| `temperatures` | object | Температуры по компонентам |
| `voltages` | object | Напряжения |
| `summary` | object | Сводные значения и общий статус |
| `issues` | array | Найденные проблемы (`code`, `severity`, `message`) |

Пример (сокращённо):

```json
{
  "schema": 1,
  "collector": { "name": "HwCollector", "version": "1.0.1", "mode": "File" },
  "collected_at": "2026-12-17T08:32:41+03:00",
  "collected_at_unix": 1797485561,
  "cpu": { "name": "12th Gen Intel(R) Core(TM) i7-12700KF", "load_pct": 11.87,
           "temperature_c": 44, "power_w": 34.61 },
  "gpu_count": 1,
  "storage": {
    "storage_map": {
      "disk3": {
        "model": "KINGSTON SA2000M8250G", "part_number": "...", "serial_number": "...",
        "bus_type": "NVMe",
        "health": { "percent": 74, "status": "good" },
        "smart": { "percentage_used": 26, "available_spare": 100,
                   "media_errors": 0, "critical_warning": 0 }
      }
    }
  },
  "summary": { "health_status": "ok", "disk_health_min_pct": 74 }
}
```

## Основные items

Все ключи ниже — dependent items шаблона `HwCollector Hardware Metrics` (кроме
master `hwmetrics.get`); источник — JSONPath по снимку. История: числовые — 7d/7d,
если не указано иное; текстовые — 1d/0. Названия в Zabbix — русские, например
«HwCollector: время сбора», «HwCollector: общий статус оборудования».

### Коллектор и система

| Ключ | Ед. | JSONPath | Описание |
|---|---|---|---|
| `hwmetrics.get` | — | — | Master-item «HwCollector: исходный JSON», сырой JSON (Text, history=0, `{$HW.COLLECT.INTERVAL}`) |
| `hwmetrics.collected_at` | unixtime | `$.collected_at_unix` | Время снимка |
| `hwmetrics.collector.duration` | ms | `$.collector.duration_ms` | Длительность сборки |
| `hwmetrics.collector.host` | — | `$.collector.host` | Имя хоста |
| `hwmetrics.collector.version` | — | `$.collector.version` | Версия коллектора (`1.0.1`) |
| `hwmetrics.system.uptime` | uptime | `$.uptime_seconds` | Аптайм ОС |
| `hwmetrics.system.os` | — | `$.system.os_name` | Название ОС |
| `hwmetrics.system.os_version` | — | `$.system.os_version` | Версия/сборка ОС |
| `hwmetrics.system.model` | — | `$.system.model` | Модель компьютера |
| `hwmetrics.system.serial` | — | `$.system.serial_number` | Серийный номер системы |
| `hwmetrics.system.uuid` | — | `$.system.uuid` | UUID системы |

### Материнская плата, CPU, память

| Ключ | Ед. | JSONPath | Описание |
|---|---|---|---|
| `hwmetrics.board.product` | — | `$.motherboard.product` | Модель платы |
| `hwmetrics.board.part_number` | — | `$.motherboard.part_number` | Артикул материнской платы |
| `hwmetrics.board.serial` | — | `$.motherboard.serial_number` | Серийный номер материнской платы |
| `hwmetrics.board.chipset` | — | `$.motherboard.chipset` | Чипсет |
| `hwmetrics.board.bios_version` | — | `$.motherboard.bios_version` | Версия BIOS |
| `hwmetrics.cpu.name` | — | `$.cpu.name` | Модель CPU |
| `hwmetrics.cpu.part_number` | — | `$.cpu.part_number` | Артикул CPU (если есть в SMBIOS) |
| `hwmetrics.cpu.serial` | — | `$.cpu.serial_number` | Серийный номер CPU (если есть) |
| `hwmetrics.cpu.socket` | — | `$.cpu.socket` | Сокет |
| `hwmetrics.cpu.cores` | — | `$.cpu.cores` | Физические ядра |
| `hwmetrics.cpu.threads` | — | `$.cpu.threads` | Потоки |
| `hwmetrics.cpu.load` | % | `$.cpu.load_pct` | Загрузка CPU |
| `hwmetrics.cpu.temperature` | °C | `$.cpu.temperature_c` | Температура CPU Package |
| `hwmetrics.cpu.temperature.max` | °C | `$.cpu.temperature_max_core_c` | Максимум по ядрам |
| `hwmetrics.cpu.power` | W | `$.cpu.power_w` | Пакетная мощность |
| `hwmetrics.cpu.voltage` | V | `$.cpu.voltage_v` | Напряжение ядра (сенсор) |
| `hwmetrics.cpu.clock` | MHz | `$.cpu.current_clock_mhz` | Текущая частота |
| `hwmetrics.memory.total` | GB | `$.memory.total_gb` | Объём RAM |
| `hwmetrics.memory.used_pct` | % | `$.memory.used_pct` | Занято RAM |
| `hwmetrics.memory.type` | — | `$.memory.type` | DDR4/DDR5 |
| `hwmetrics.memory.speed` | MHz | `$.memory.speed_mts` | Эффективная частота |
| `hwmetrics.memory.slots_total` | — | `$.memory.slots_total` | Всего слотов |
| `hwmetrics.memory.slots_used` | — | `$.memory.slots_used` | Занято слотов |
| `hwmetrics.memory.slots_free` | — | `$.memory.slots_free` | Свободно слотов |
| `hwmetrics.memory.temperature` | °C | `$.memory.temperature_max_c` | Максимум по DIMM |

`slots_total` учитывает все слоты, включая пустые; `slots_used` — модули с
`installed=true`; `slots_free = total - used`.

### GPU (сводные items)

| Ключ | Ед. | JSONPath | Описание |
|---|---|---|---|
| `hwmetrics.gpu.count` | — | `$.gpus.count` | Число GPU |
| `hwmetrics.gpu.load` | % | `$.summary.gpu_load_pct` | Максимальная загрузка |
| `hwmetrics.gpu.temperature` | °C | `$.summary.gpu_temperature_c` | Максимальная температура ядра |
| `hwmetrics.gpu.hotspot` | °C | `$.temperatures.gpu_hotspot_c` | Температура горячей точки GPU |
| `hwmetrics.gpu.memory_temperature` | °C | `$.temperatures.gpu_memory_c` | Температура VRAM |

### Накопители (сводные items)

| Ключ | Ед. | JSONPath | Описание |
|---|---|---|---|
| `hwmetrics.storage.disks_total` | — | `$.storage.smart_summary.disks_total` | Всего дисков |
| `hwmetrics.storage.hdd_count` | — | `$.storage.smart_summary.disks_hdd` | HDD |
| `hwmetrics.storage.ssd_count` | — | `$.storage.smart_summary.disks_ssd` | SSD |
| `hwmetrics.storage.capacity_total` | GB | `$.storage.smart_summary.total_capacity_gb` | Суммарный объём |
| `hwmetrics.storage.health_min` | % | `$.summary.disk_health_min_pct` | Минимальный остаточный ресурс |
| `hwmetrics.storage.health_status` | — | `$.summary.disk_status_worst` | Худший статус (`good`/`warning`/`caution`/`bad`) |
| `hwmetrics.storage.temperature_max` | °C | `$.summary.disk_temperature_max_c` | Максимальная температура |
| `hwmetrics.storage.load_max` | % | `$.summary.disk_load_pct` | Максимальная загрузка |
| `hwmetrics.storage.smart_failed` | — | `$.summary.smart_failed` | Дисков с SMART `FAILED` |

### Температуры и напряжения

| Ключ | Ед. | JSONPath | Описание |
|---|---|---|---|
| `hwmetrics.temperature.vrm` | °C | `$.temperatures.vrm_c` | VRM MOS |
| `hwmetrics.temperature.chipset` | °C | `$.temperatures.chipset_c` | PCH |
| `hwmetrics.temperature.motherboard` | °C | `$.temperatures.motherboard_c` | Плата |
| `hwmetrics.temperature.cpu_socket` | °C | `$.temperatures.cpu_socket_c` | Сокет |
| `hwmetrics.voltage.cmos` | V | `$.voltages.cmos_battery_v` | CMOS-батарейка |
| `hwmetrics.voltage.vcore` | V | `$.voltages.cpu_core_v` | Vcore |
| `hwmetrics.voltage.dimm` | V | `$.voltages.dimm_v` | DIMM |
| `hwmetrics.voltage.12v` | V | `$.voltages.rail_12v_v` | Линия +12 В |
| `hwmetrics.voltage.5v` | V | `$.voltages.rail_5v_v` | Линия +5 В |
| `hwmetrics.voltage.3v3` | V | `$.voltages.rail_3v3_v` | Линия +3,3 В |

### Охлаждение и сводка

| Ключ | Ед. | JSONPath | Описание |
|---|---|---|---|
| `hwmetrics.cooling.cpu_fan_rpm` | rpm | `$.cooling.cpu_fan_rpm` | CPU-вентилятор |
| `hwmetrics.cooling.pump_rpm` | rpm | `$.cooling.pump_rpm` | Помпа |
| `hwmetrics.cooling.liquid_present` | 0/1 | `$.cooling.liquid_cooling_present` | СЖО обнаружена |
| `hwmetrics.cooling.liquid_status` | — | `$.cooling.liquid_cooling_status` | `running`/`stopped`/`not_detected` |
| `hwmetrics.cooling.case_fans_running` | — | `$.cooling.case_fans_running` | Работающих корпусных |
| `hwmetrics.cooling.fans_total` | — | `$.summary.fans_total` | Всего вентиляторов |
| `hwmetrics.cooling.fans_running` | — | `$.summary.fans_running` | Работающих |
| `hwmetrics.summary.health` | — | `$.summary.health_status` | `ok`/`warning`/`critical` |
| `hwmetrics.summary.issues` | — | `$.summary.issues_total` | Всего проблем |
| `hwmetrics.summary.issues_critical` | — | `$.summary.issues_critical` | Критических |
| `hwmetrics.summary.issues_warning` | — | `$.summary.issues_warning` | Предупреждений |

## LLD-метрики

Карты и макросы используют безопасные ID, поэтому имена моделей и слотов с
пробелами/кириллицей не ломают ключи items. Отображаемые имена LLD-правил и
прототипов items/триггеров в Zabbix — русские.

### Диски

Макросы: `{#DISK_ID}`, `{#DISK_INDEX}`, `{#DISK_MODEL}`, `{#DISK_SERIAL}`,
`{#DISK_MEDIA}`, `{#DISK_BUS}`, `{#DISK_CAPACITY}`, `{#DISK_VOLUME}`.

| Правило (имя в Zabbix) | Ключ | Прототипы items | Ключи прототипов |
|---|---|---|---|
| Обнаружение дисков | `hwmetrics.discovery.disks` | 10 | `health`, `health_status`, `smart_status`, `temperature`, `load`, `used_pct`, `read_bps`, `write_bps`, `power_on_hours`, `capacity` |
| Обнаружение SATA-дисков (SMART) | `hwmetrics.discovery.disks.sata` (фильтр `{#DISK_BUS} MATCHES_REGEX SATA`) | 5 | `reallocated`, `pending`, `uncorrectable`, `reported_uncorrect`, `crc_errors` |
| Обнаружение NVMe-дисков (SMART) | `hwmetrics.discovery.disks.nvme` (фильтр `{#DISK_BUS} MATCHES_REGEX NVMe`) | 6 | `percentage_used`, `available_spare`, `media_errors`, `critical_warning`, `data_written`, `data_read` |

Полные ключи: `hwmetrics.disk.<метрика>[{#DISK_ID}]`. Пути — по
`$.storage.storage_map.{#DISK_ID}.*`. Для счётчиков SMART при отсутствии значения
используется `CUSTOM_VALUE=0`; для NVMe `media_errors`/`critical_warning` значение
`0` также формируется коллектором.

`hwmetrics.disk.used_pct` — доля занятого места на томе(ах), сопоставленных
физическому диску; `capacity` — паспортный объём; `load_pct`, `read_bps`,
`write_bps` — из счётчиков производительности.

Прототипы триггеров (имена в Zabbix): «Диск [{#DISK_MODEL}]: низкий ресурс»,
«…: критический ресурс», «…: ошибка SMART», «…: высокая температура»,
«…: критическая температура», «…: том почти заполнен»; для SATA — «…: рост
переназначенных секторов», «…: обнаружены нестабильные сектора», «…: обнаружены
некорректируемые сектора», «…: рост сообщённых некорректируемых ошибок», «…: рост
ошибок UDMA CRC»; для NVMe — «…: высокий износ NVMe», «…: низкий доступный резерв
NVMe», «…: обнаружены ошибки носителя NVMe», «…: NVMe критическое предупреждение».

### GPU

Макросы: `{#GPU_ID}`, `{#GPU_NAME}`, `{#GPU_VENDOR}`, `{#GPU_PARTNER}`, `{#GPU_PN}`.
Правило «Обнаружение GPU» (`hwmetrics.discovery.gpus`), 14 прототипов:
`load`, `temperature`, `hotspot`, `memory_temperature`, `vram_total`,
`vram_used_pct`, `fan_pct`, `fan_rpm`, `power`, `vram_type`, `pn`, `serial`,
`driver`, `vbios`.

Ключи: `hwmetrics.gpu.item.<метрика>[{#GPU_ID}]`; пути —
`$.gpus.gpu_map.{#GPU_ID}.*`. Прототипы триггеров: «GPU [{#GPU_NAME}]: высокая
температура», «GPU [{#GPU_NAME}]: критическая температура горячей точки»,
«GPU [{#GPU_NAME}]: высокое использование VRAM».

### RAM

Макросы: `{#RAM_ID}`, `{#RAM_SLOT}`, `{#RAM_PART}`, `{#RAM_SERIAL}`,
`{#RAM_MANUFACTURER}`. Правило «Обнаружение модулей RAM»
(`hwmetrics.discovery.ram`), 7 прототипов: `size`, `temperature`, `speed`, `type`,
`manufacturer`, `part_number`, `serial`.

Ключи: `hwmetrics.ram.<метрика>[{#RAM_ID}]`; пути —
`$.memory.modules_map.{#RAM_ID}.*`. Обнаруживаются только установленные модули;
пустые слоты видны в сводных `slots_*`, но не создают items. Прототип триггера:
«RAM [{#RAM_SLOT}]: высокая температура».

### Вентиляторы и помпа

Макросы: `{#FAN_ID}`, `{#FAN_NAME}`, `{#FAN_TYPE}`.

| Правило (имя в Zabbix) | Ключ | Фильтр | Прототипы |
|---|---|---|---|
| Обнаружение вентиляторов | `hwmetrics.discovery.fans` | — | `hwmetrics.fan.rpm[{#FAN_ID}]`, `hwmetrics.fan.control[{#FAN_ID}]` |
| Обнаружение вентилятора CPU | `hwmetrics.discovery.cpu_fan` | `{#FAN_TYPE} MATCHES_REGEX cpu` | `hwmetrics.fan.cpu.rpm[{#FAN_ID}]` |
| Обнаружение помпы | `hwmetrics.discovery.pump` | `{#FAN_TYPE} MATCHES_REGEX pump` | `hwmetrics.fan.pump.rpm[{#FAN_ID}]` |

Пути — `$.cooling.fan_map.{#FAN_ID}.rpm` и `.control_pct`. Прототипы триггеров:
«Вентилятор CPU [{#FAN_NAME}]: вентилятор не вращается» и «Помпа [{#FAN_NAME}]:
помпа не работает».

## SMART и расчёт остаточного ресурса

### Источники

1. `smartctl` (если `SmartCtlPath` доступен и `EnableSmartCtl=true`) — JSON-вывод.
   `smartmontools` в поставку не входит и опционален.
2. Нативный ATA SMART через WMI `MSStorageDriver_ATAPISmartData` (SATA).
3. LHM NVMe (`percentage_used`, `available_spare`, температура, часы, запись/чтение).
4. `Get-StorageReliabilityCounter` как резерв (Wear, PowerOnHours, температура).

Поле `storage_map.<id>.smart.source` показывает фактический источник:
`smartctl`, `ata-wmi`, `lhm-nvme`, `reliability`.

### Атрибуты SATA

| Атрибут | ID | Смысл |
|---|---|---|
| Reallocated_Sector_Ct | 5 | Переназначенные сектора |
| Current_Pending_Sector | 197 | Кандидаты на переназначение |
| Offline_Uncorrectable | 198 | Офлайн-некорректируемые |
| Reported_Uncorrect | 187 | Сообщённые некорректируемые ошибки |
| Reallocated_Event_Count | 196 | События переназначения |
| Command_Timeout | 188 | Таймауты команд (3 × 16 бит: total/read/write) |
| Spin_Retry_Count | 10 | Повторы раскрутки |
| End-to-End_Error | 184 | Сквозные ошибки |
| UDMA_CRC_Error_Count | 199 | Ошибки интерфейса/кабеля |

Атрибут 188 декодируется как три 16-битных счётчика, а не как одно 48-битное
число: `(raw & 0xFFFF) + ((raw >> 16) & 0xFFFF) + ((raw >> 32) & 0xFFFF)`.

### Формула остаточного ресурса

**NVMe:**

- база: `100 - percentage_used`;
- `available_spare < available_spare_threshold` → ресурс не выше 10;
- media errors: штраф `min(30, 5 + 5*log10(n+1))`;
- critical warning > 0 → ресурс не выше 20;
- SMART `FAILED` → 0.

**SATA SSD:** берётся минимум из life-атрибутов `231, 202, 233, 169, 177, 232`
(значения 0–100). Если данных нет — ресурс неизвестен.

**HDD:** штрафы за счётчики:

| Атрибут | База | За единицу | Максимум |
|---|---|---|---|
| 5 Reallocated | 5 | 0.5 | 40 |
| 197 Pending | 10 | 2.0 | 40 |
| 198 Uncorrectable | 10 | 2.0 | 40 |
| 187 Reported uncorrect | 5 | 1.0 | 20 |
| 196 Realloc events | 2 | 1.0 | 15 |
| 188 Command timeouts | 2 | 0.5 | 10 |
| 10 Spin retry | 10 | 10.0 | 20 |
| 184 End-to-end | 5 | 1.0 | 15 |
| 199 UDMA CRC | 1 | 0.2 | 10 |

Итог ограничивается диапазоном 0–100 и округляется. Статусы:

| Ресурс, % | Статус |
|---|---|
| ≥ 70 | `good` |
| ≥ 50 | `warning` |
| ≥ 30 | `caution` |
| < 30 | `bad` |
| нет данных | `unknown` |

`storage.smart_summary.smart_failed` считает диски с общим статусом SMART
`FAILED`; `summary.disk_health_min_pct` — минимум по всем дискам с известным
ресурсом.

## Определение СЖО

Признаки СЖО:

- в системе есть сенсор/устройство помпы (`pump_present`, тип `pump` в `fan_map`);
- помпа или связанные вентиляторы имеют ненулевые обороты;
- эвристика по имени устройства (AIO, pump, liquid) и количеству вентиляторов.

Результат:

- `liquid_cooling_present` — флаг;
- `liquid_cooling_status` — `running`, `stopped` или `not_detected`;
- `liquid_cooling_confidence` — `low`/`medium`/`high`;
- `liquid_cooling_devices[]` — найденные устройства.

Если помпа есть, но её RPM равен нулю при `liquid_cooling_present=true`,
срабатывает триггер «HwCollector: помпа СЖО не работает» (`last(...liquid_present)=1
and min(...pump_rpm,3m)<{$HW.FAN.MIN.RPM}`). На стенде СЖО не обнаружена
(используется воздушное охлаждение), поэтому `liquid_present=0`, `pump_rpm=0` и
триггер не активен.

## Единицы и точность

- Температуры — °C, округление до 0,1/0,01 в зависимости от сенсора.
- Напряжения — В, 3 знака.
- Частоты — MHz, обороты — rpm, объёмы — GB (десятичные, 1024³).
- JSONPath `$.summary.*` — агрегаты по всем компонентам; используйте их для
  обзорных дашбордов, а LLD-items — для детализации.
