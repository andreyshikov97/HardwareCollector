# Шаблоны Zabbix 7.0 / 7.4 / 8.0 (1.1.1)

## 1. Состав поставки

| Шаблон | UUID | Items (вкл. master) | Триггеры | LLD-правила | Прототипы items | Прототипы триггеров | Макросы |
|---|---|---|---|---|---|---|---|
| `HwCollector Hardware State` | `8ed0127e8c234617896211295f0da253` | 80 | 21 | 8 | 43 | 21 | 22 |
| `HwCollector Hardware Inventory` | `78863074df1e4c0bb5bc3f521b907fd0` | 51 | 20 | 3 | 39 | 8 | 3 |

В 1.1.1 добавлены метрики драйвера GPU: State — `hwmetrics.gpu.driver_state`, `hwmetrics.gpu.basic_count`, `hwmetrics.gpu.vendor_count`, прототипы LLD `driver_kind` и `basic_driver` и триггер «GPU работает на базовом драйвере Майкрософт»; Inventory — `hwmetrics.inv.gpu.driver_state`, `hwmetrics.inv.gpu.basic_count`, `hwmetrics.inv.gpu.vendor_count` и прототипы LLD `driver_kind`, `driver_provider`, `driver_inf`.

- Группа шаблонов — `Templates/Hardware`.
- Файлы (6 YAML в `deploy\`, `dist\` и `C:\ProgramData\HWCollector\`):
  `zabbix_template_hwcollector_state.yaml` и
  `zabbix_template_hwcollector_inventory.yaml` (Zabbix 8.0), их копии
  `*_7.4.yaml` и `*_7.0.yaml` — тот же экспорт с `version: '7.4'` / `'7.0'`
  в заголовке; канонический источник — 8.0, копии синхронизируются заменой
  строки версии.
- Источник объектной модели — `tools\template_source.json` (генерируется `tests\build_template.ps1`).
- Все отображаемые наименования items, LLD-правил, триггеров, описания и opdata — на русском; технические ключи `hwmetrics.*`, `hwmetrics.inv.*`, JSONPath и имена макросов `{$HW.*}` — латинские.

## 2. Схема master + dependent

| Шаблон | Master-ключ | Имя | Тип значения | Delay | History/Trends |
|---|---|---|---|---|---|
| State | `hwmetrics.state.get` | HwCollector: состояние оборудования (JSON) | TEXT | `{$HW.STATE.INTERVAL}` | 0 / 0 |
| Inventory | `hwmetrics.inventory.get` | HwCollector: инвентарь оборудования (JSON) | TEXT | `{$HW.INVENTORY.INTERVAL}` | 0 / 0 |

Master-items имеют `history = 0`, поэтому их `lastclock` может оставаться `0` — свежесть контролируется по dependent `hwmetrics.collected_at` и `hwmetrics.inv.collected_at` (триггеры `nodata`/«устарел»). Один запрос к агенту на весь шаблон снижает нагрузку и упрощает таймаут.

## 3. Preprocessing

Для каждого dependent item цепочка:

1. `JSONPATH` — извлечение значения; `error_handler: DISCARD_VALUE` (нет пути — нет ошибки, пустое значение);
2. `STR_REPLACE` — `null` → `0` (числовые) или `null` → `` (CHAR/TEXT);
3. `DISCARD_UNCHANGED_HEARTBEAT` `1d` — для идентификаторов, моделей, версий и статусов (не пишем историю без изменений);
4. `BOOL_TO_DECIMAL` — для булевых: `hwmetrics.cooling.cpu_fan_present`, `hwmetrics.cooling.pump_present`, `hwmetrics.cooling.liquid_present`, прототип `hwmetrics.fan.running[{#FAN_ID}]`, прототип `hwmetrics.gpu.item.basic_driver[{#GPU_ID}]`.

Примеры (как в `template_source.json`):

```
hwmetrics.collected_at            : JSONPATH $.collected_at_unix → STR_REPLACE [null, 0]
hwmetrics.collector.version       : JSONPATH $.collector.version → STR_REPLACE [null, ""] → HEARTBEAT 1d
hwmetrics.platform.kind           : JSONPATH $.platform.kind → STR_REPLACE [null, ""] → HEARTBEAT 1d
hwmetrics.platform.chassis_code   : JSONPATH $.platform.chassis_code → STR_REPLACE [null, 0]
hwmetrics.cooling.cpu_fan_present : JSONPATH $.cooling.cpu_fan_present → STR_REPLACE [null, 0] → BOOL_TO_DECIMAL
hwmetrics.cooling.liquid_present  : JSONPATH $.cooling.liquid_cooling_present → STR_REPLACE [null, 0] → BOOL_TO_DECIMAL
hwmetrics.fan.running[{#FAN_ID}]  : JSONPATH $.cooling.fan_map.{#FAN_ID}.running → STR_REPLACE [null, 0] → BOOL_TO_DECIMAL
hwmetrics.gpu.driver_state        : JSONPATH $.gpus.driver_state → STR_REPLACE [null, ""] → HEARTBEAT 1d
hwmetrics.gpu.item.basic_driver[{#GPU_ID}] : JSONPATH $.gpus.gpu_map.{#GPU_ID}.basic_driver → STR_REPLACE [null, 0] → BOOL_TO_DECIMAL
```

Ошибки item в 1.0.3: на стендах `stand-01` — 0 unsupported, 0 ошибок (314 items `hwmetrics.*`: 125 шаблонных + 189 LLD), `stand-02` — 0 ошибок (260 items: 125 + 135 LLD).

## 4. Макросы

### State (22)

| Макрос | Значение | Назначение |
|---|---|---|
| `{$HW.STATE.INTERVAL}` | `15m` | Интервал опроса `hwmetrics.state.get`; согласовать с `Service.StateIntervalMinutes` |
| `{$HW.STATE.NODATA.PERIOD}` | `45m` | Период отсутствия данных для аварийного триггера (3 × интервал) |
| `{$HW.STATE.DATA.AGE.MAX}` | `1800` | Максимальный допустимый возраст снимка State, с (30 мин = 2 × 900 с) |
| `{$HW.CPU.TEMP.MAX}` | `95` | Порог температуры CPU, °C |
| `{$HW.CPU.LOAD.MAX}` | `90` | Порог средней загрузки CPU (`avg` по 3 сборам), % |
| `{$HW.RAM.USED.MAX}` | `90` | Порог среднего использования RAM, % |
| `{$HW.RAM.TEMP.MAX}` | `65` | Порог температуры модулей DIMM, °C |
| `{$HW.GPU.TEMP.MAX}` | `85` | Порог температуры ядра GPU, °C |
| `{$HW.GPU.HOTSPOT.MAX}` | `95` | Порог температуры горячей точки GPU, °C |
| `{$HW.GPU.VRAM.MAX}` | `95` | Порог использования VRAM (`avg` × 3), % |
| `{$HW.VRM.TEMP.MAX}` | `95` | Порог температуры VRM MOS, °C |
| `{$HW.CHIPSET.TEMP.MAX}` | `80` | Порог температуры чипсета (PCH), °C |
| `{$HW.DISK.TEMP.WARN}` | `55` | Предупреждение о температуре диска, °C |
| `{$HW.DISK.TEMP.CRIT}` | `65` | Критическая температура диска, °C |
| `{$HW.DISK.HEALTH.WARN}` | `70` | Предупреждение о ресурсе диска, % |
| `{$HW.DISK.HEALTH.CRIT}` | `40` | Критический ресурс диска, % |
| `{$HW.DISK.USED.MAX}` | `90` | Порог заполнения тома (`avg` × 3), % |
| `{$HW.NVME.WEAR.MAX}` | `90` | Порог износа NVMe, % |
| `{$HW.NVME.SPARE.MIN}` | `10` | Минимальный доступный резерв NVMe, % |
| `{$HW.CMOS.MIN}` | `2.8` | Минимальное напряжение батарейки CMOS, В |
| `{$HW.FAN.MIN.RPM}` | `200` | Минимальные ожидаемые обороты вентилятора/помпы, об/мин |
| `{$HW.SMART.FAIL.MAX}` | `0` | Допустимое число дисков с ошибкой SMART |

### Inventory (3)

| Макрос | Значение | Назначение |
|---|---|---|
| `{$HW.INVENTORY.INTERVAL}` | `12h` | Интервал опроса `hwmetrics.inventory.get`; согласовать с `Service.InventoryIntervalHours` |
| `{$HW.INVENTORY.NODATA.PERIOD}` | `26h` | Период отсутствия данных инвентаризации (12 ч с запасом) |
| `{$HW.INVENTORY.DATA.AGE.MAX}` | `129600` | Максимальный возраст inventory-снимка, с (36 ч = 3 × 12 ч) |

## 5. Триггеры State (21 обычный)

| № | Имя | Выражение |
|---|---|---|
| 1 | HwCollector: нет данных о состоянии оборудования | `nodata(/HwCollector Hardware State/hwmetrics.collected_at,{$HW.STATE.NODATA.PERIOD})=1` |
| 2 | HwCollector: снимок состояния устарел | `now()-last(/HwCollector Hardware State/hwmetrics.collected_at)>{$HW.STATE.DATA.AGE.MAX}` |
| 3 | HwCollector: служба сбора не работает | `last(/HwCollector Hardware State/hwmetrics.collected_at)<1` |
| 4 | HwCollector: высокая загрузка CPU | `avg(/HwCollector Hardware State/hwmetrics.cpu.load,#3)>{$HW.CPU.LOAD.MAX}` |
| 5 | HwCollector: критическая температура CPU | `last(/HwCollector Hardware State/hwmetrics.cpu.temperature)>{$HW.CPU.TEMP.MAX}` |
| 6 | HwCollector: высокая загрузка RAM | `avg(/HwCollector Hardware State/hwmetrics.memory.used_pct,#3)>{$HW.RAM.USED.MAX}` |
| 7 | HwCollector: высокая температура GPU | `last(/HwCollector Hardware State/hwmetrics.gpu.temperature)>{$HW.GPU.TEMP.MAX}` |
| 8 | HwCollector: критическая температура горячей точки GPU | `last(/HwCollector Hardware State/hwmetrics.gpu.hotspot)>{$HW.GPU.HOTSPOT.MAX}` |
| 9 | HwCollector: GPU работает на базовом драйвере Майкрософт | `last(/HwCollector Hardware State/hwmetrics.gpu.basic_count)>0` |
| 10 | HwCollector: низкий ресурс диска | `last(...hwmetrics.storage.health_min)<{$HW.DISK.HEALTH.WARN}` |
| 11 | HwCollector: критический ресурс диска | `last(...hwmetrics.storage.health_min)<{$HW.DISK.HEALTH.CRIT}` |
| 12 | HwCollector: высокая температура диска | `last(...hwmetrics.storage.temperature_max)>{$HW.DISK.TEMP.WARN}` |
| 13 | HwCollector: критическая температура диска | `last(...hwmetrics.storage.temperature_max)>{$HW.DISK.TEMP.CRIT}` |
| 14 | HwCollector: зафиксирована ошибка SMART | `last(...hwmetrics.storage.smart_failed)>{$HW.SMART.FAIL.MAX}` |
| 15 | HwCollector: высокая температура VRM | `last(...hwmetrics.temperature.vrm)>{$HW.VRM.TEMP.MAX}` |
| 16 | HwCollector: высокая температура чипсета | `last(...hwmetrics.temperature.chipset)>{$HW.CHIPSET.TEMP.MAX}` |
| 17 | HwCollector: низкое напряжение батарейки CMOS | `last(...hwmetrics.voltage.cmos)<{$HW.CMOS.MIN}` |
| 18 | HwCollector: вентилятор CPU не вращается | `last(...hwmetrics.cooling.cpu_fan_present)=1 and last(...hwmetrics.cooling.cpu_fan_rpm)<{$HW.FAN.MIN.RPM}` |
| 19 | HwCollector: помпа СЖО не работает | `last(...hwmetrics.cooling.liquid_present)=1 and last(...hwmetrics.cooling.pump_rpm)<{$HW.FAN.MIN.RPM}` |
| 20 | HwCollector: состояние оборудования не в норме | `last(...hwmetrics.summary.health)<>"ok"` |
| 21 | HwCollector: обнаружены критические проблемы оборудования | `last(...hwmetrics.summary.issues_critical)>0` |

`...` = `/HwCollector Hardware State/`; в opdata используется `{ITEM.LASTVALUE1}` (или `{ITEM.LASTVALUE2}` для составного выражения: триггер 18 — `Обороты: {ITEM.LASTVALUE2} об/мин` (HIGH), триггер 19 — `Помпа: {ITEM.LASTVALUE2} об/мин` (HIGH)). Триггеры 1–3 висят на `hwmetrics.collected_at`, поэтому реально отражают остановку службы, а не потерю отдельного сенсора. Триггер 18 срабатывает только при наличии cpu-сенсора (`cpu_fan_present=1`): на платах без CPU-вентилятора (stand-02) он остаётся в OK. Триггер 9 (WARNING, opdata `GPU без драйвера: {ITEM.LASTVALUE1}`) срабатывает, когда хотя бы один видеоадаптер работает на базовом драйвере Майкрософт (`Microsoft Basic Display Adapter`, `driver_kind = basic`): драйвер производителя Intel/AMD/NVIDIA не установлен или не загружен, поэтому метрики датчиков GPU недоступны.

## 6. Триггеры Inventory (20 обычных)

| № | Имя | Выражение |
|---|---|---|
| 1 | HwCollector Инвентарь: нет данных инвентаризации | `nodata(/HwCollector Hardware Inventory/hwmetrics.inv.collected_at,{$HW.INVENTORY.NODATA.PERIOD})=1` |
| 2 | HwCollector Инвентарь: данные инвентаризации устарели | `now()-last(/HwCollector Hardware Inventory/hwmetrics.inv.collected_at)>{$HW.INVENTORY.DATA.AGE.MAX}` |
| 3–4 | изменился S/N системы / изменился UUID системы | `change(...hwmetrics.inv.system.serial)<>0`, `change(...hwmetrics.inv.system.uuid)<>0` |
| 5–6 | изменился P/N и S/N материнской платы | `change(...hwmetrics.inv.board.part_number)<>0`, `change(...hwmetrics.inv.board.serial)<>0` |
| 7–9 | изменился P/N CPU, S/N CPU, идентификатор CPU (CPUID) | `change(...hwmetrics.inv.cpu.part_number)<>0`, `...cpu.serial...`, `...cpu.processor_id...` |
| 10 | изменилась конфигурация оборудования | `change(...hwmetrics.inv.config_hash)<>0` |
| 11–15 | изменилась система (S/N/UUID), материнская плата, процессор, конфигурация памяти, конфигурация GPU, конфигурация накопителей | `change(...hwmetrics.inv.hash.system)<>0`, `...hash.motherboard...`, `...hash.cpu...`, `...hash.memory...`, `...hash.gpu...`, `...hash.storage...` |
| 16–20 | изменилось количество комплектующих / модулей памяти / GPU / накопителей | `change(...hwmetrics.inv.components_total)<>0`, `...memory_modules...`, `...gpus...`, `...disks...` |

`...` = `/HwCollector Hardware Inventory/`; в opdata выводится `S/N: {ITEM.LASTVALUE1}`, `P/N: {ITEM.LASTVALUE1}`, `CPUID: ...`, `Комплектующих: ...` и т. п. Всего 20 обычных триггеров (2 на `collected_at` + 18 на `change()`).

## 7. LLD-правила State (8) и прототипы

| Правило (ключ) | Имя | Предобработка LLD | Фильтр | Прототипы items | Прототипы триггеров |
|---|---|---|---|---|---|
| `hwmetrics.discovery.disks` | Обнаружение дисков | JSONPath `$.storage.disks` | — | 10 | 6 |
| `hwmetrics.discovery.disks.sata` | Обнаружение SATA-дисков (SMART) | JSONPath `$.storage.disks` | `{#DISK_BUS} MATCHES_REGEX SATA` | 5 | 5 |
| `hwmetrics.discovery.disks.nvme` | Обнаружение NVMe-дисков (SMART) | JSONPath `$.storage.disks` | `{#DISK_BUS} MATCHES_REGEX NVMe` | 6 | 4 |
| `hwmetrics.discovery.gpus` | Обнаружение GPU (сенсоры) | JSONPath `$.gpus.gpus` | — | 12 | 3 |
| `hwmetrics.discovery.ram` | Обнаружение модулей RAM | JSONPath `$.memory.modules` | — | 5 | 1 |
| `hwmetrics.discovery.fans` | Обнаружение вентиляторов | JSONPath `$.cooling.fans` | — | 3 | 0 |
| `hwmetrics.discovery.cpu_fan` | Обнаружение вентилятора CPU | JSONPath `$.cooling.fans` | `{#FAN_TYPE} MATCHES_REGEX cpu` | 1 | 1 |
| `hwmetrics.discovery.pump` | Обнаружение помпы | JSONPath `$.cooling.fans` | `{#FAN_TYPE} MATCHES_REGEX pump` | 1 | 1 |

Макросы LLD для дисков: `{#DISK_ID}`, `{#DISK_INDEX}`, `{#DISK_MODEL}`, `{#DISK_MEDIA}`, `{#DISK_BUS}`, `{#DISK_CAPACITY}`, `{#DISK_VOLUME}`; GPU: `{#GPU_ID}`, `{#GPU_NAME}`, `{#GPU_VENDOR}`, `{#GPU_PARTNER}`; RAM: `{#RAM_ID}`, `{#RAM_SLOT}`, `{#RAM_BANK}`, `{#RAM_TYPE}`, `{#RAM_FORMFACTOR}`, `{#RAM_SIZE}`; вентиляторы: `{#FAN_ID}`, `{#FAN_NAME}`, `{#FAN_TYPE}`. Все фильтры — `evaltype: AND`.

Прототипы items:

- диски (10): `hwmetrics.disk.health`, `.health_status`, `.smart_status`, `.temperature`, `.load`, `.used_pct`, `.read_bps`, `.write_bps`, `.power_on_hours`, `.capacity`; пути `$.storage.storage_map.{#DISK_ID}.*`;
- SATA (5): `.reallocated`, `.pending`, `.uncorrectable`, `.reported_uncorrect`, `.crc_errors` — все с триггерами (рост `change()>0` / `>0`);
- NVMe (6): `.percentage_used`, `.available_spare`, `.media_errors`, `.critical_warning`, `.data_written`, `.data_read` — 4 триггера;
- GPU (12): `hwmetrics.gpu.item.load|temperature|hotspot|memory_temperature|vram_total|vram_used_pct|fan_pct|fan_rpm|power|vram_type|driver_kind|basic_driver[{#GPU_ID}]` — 3 триггера (температура, горячая точка, VRAM). `driver_kind` — CHAR (`vendor` / `basic` / `remote` / `unknown`) с heartbeat 1d, `basic_driver` — UNSIGNED Boolean (`BOOL_TO_DECIMAL`), оба читаются из `$.gpus.gpu_map.{#GPU_ID}.*`;
- RAM (5): `hwmetrics.ram.size|temperature|speed|type|form_factor[{#RAM_ID}]` — 1 триггер (температура);
- вентиляторы (3): `hwmetrics.fan.rpm|control|running[{#FAN_ID}]` (`running` — `BOOL_TO_DECIMAL`);
- CPU-вентилятор (1): `hwmetrics.fan.cpu.rpm[{#FAN_ID}]` — прототип триггера «Вентилятор CPU [{#FAN_NAME}]: вентилятор не вращается» остаётся в правиле `hwmetrics.discovery.cpu_fan` (включается только для плат с сенсором типа `cpu`); общий триггер № 17 использует `cpu_fan_present` + `cpu_fan_rpm`;
- помпа (1): `hwmetrics.fan.pump.rpm[{#FAN_ID}]` — триггер «Помпа [{#FAN_NAME}]: помпа не работает» (`last(liquid_present)=1 and last(pump_rpm)<{$HW.FAN.MIN.RPM}`).

## 8. LLD-правила Inventory (3) и прототипы

| Правило (ключ) | Имя | JSONPath | Прототипы items | Прототипы триггеров |
|---|---|---|---|---|
| `hwmetrics.inv.discovery.ram` | Инвентарь: модули RAM (S/N, P/N, артикулы) | `$.memory.modules` | 10 | 2 |
| `hwmetrics.inv.discovery.gpus` | Инвентарь: GPU (S/N, P/N, UUID, VBIOS) | `$.gpus.gpus` | 17 | 3 |
| `hwmetrics.inv.discovery.disks` | Инвентарь: накопители (S/N, P/N, прошивки) | `$.storage.disks` | 12 | 3 |

Макросы LLD Inventory: RAM — `{#RAM_ID}`, `{#RAM_SLOT}`, `{#RAM_BANK}`, `{#RAM_TYPE}`, `{#RAM_MANUFACTURER}`, `{#RAM_PART}`, `{#RAM_SERIAL}`, `{#RAM_SIZE}`; GPU — `{#GPU_ID}`, `{#GPU_NAME}`, `{#GPU_VENDOR}`, `{#GPU_PARTNER}`, `{#GPU_PN}`, `{#GPU_SERIAL}`, `{#GPU_UUID}`; диски — `{#DISK_ID}`, `{#DISK_INDEX}`, `{#DISK_MODEL}`, `{#DISK_MEDIA}`, `{#DISK_BUS}`, `{#DISK_CAPACITY}`, `{#DISK_VOLUME}`, `{#DISK_PART}`, `{#DISK_SERIAL}`. Ключи прототипов — `hwmetrics.inv.ram.*`, `hwmetrics.inv.gpu.*`, `hwmetrics.inv.disk.*`.

Все 8 прототипов триггеров — `change(<...>)<>0` по артикулу, серийному номеру, UUID, прошивке (замена комплектующего).

Прототипы items GPU в Inventory (17): `name`, `vendor`, `partner`, `pn`, `pn_source`, `serial`, `uuid`, `pnp_device_id`, `vram_total`, `vram_type`, `driver`, `driver_windows`, `driver_date`, `vbios`, `driver_kind`, `driver_provider`, `driver_inf`. Все строковые, кроме `vram_total` (FLOAT); `history: 1d`, `trends: 0`. `driver_kind` (`vendor`/`basic`/`remote`/`unknown`), `driver_provider` и `driver_inf` добавлены в 1.1.1 для диагностики драйвера GPU; в State эти же сведения доступны без версии/поставщика/INF — через `hwmetrics.gpu.driver_state`, `...basic_count`, `...vendor_count` и прототипы `driver_kind`/`basic_driver`.

## 9. История и тренды

| Контур | История | Тренды | Примечание |
|---|---|---|---|
| Master `hwmetrics.state.get` / `hwmetrics.inventory.get` | 0 | 0 | Свежесть — по dependent `collected_at` |
| State: числовые метрики (температуры, напряжения, загрузки, объёмы) | 7d | 7d | Есть триггеры порогов |
| State: строки и идентификаторы (модели, версии, статусы) | 1d | 0 | `DISCARD_UNCHANGED_HEARTBEAT` |
| State: счётчики-структуры (`cpu.cores`, `threads`, `slots_*`, `gpu.count`, `fans_total`) | 7d | 0 | |
| Inventory: все items и прототипы | 1d | 0 | Снижено с 30d для S/N, UUID, CPUID, P/N, прошивок и хешей; `change()`-триггеры работают |

## 10. Импорт, обновление и привязка

1. Импорт через UI: **Data collection → Templates → Import** — по очереди оба YAML.
2. Привязка: **Data collection → Hosts → <хост> → Templates** — добавить **оба** шаблона; у хоста должен быть интерфейс **Zabbix agent** (TCP 10050) на целевой ПК.
3. Обновление уже привязанных шаблонов на работающем стенде — **in-place импорт** через `tests\build_template.ps1 -InPlace` (или вручную `tools\template_source.json` через API `configuration.import` с `format=json`, `rules.templates.updateExisting=true`). Скрипт импортирует модель по стабильным UUID, **автоматически удаляет дубли обычных триггеров и прототипов** (оставляет объект с UUID из модели), затем экспортирует канонический YAML в `deploy\`. Для Zabbix 7.0/7.4 копии `*_7.0.yaml` синхронизируются заменой `version: '8.0'` на `'7.0'`. Импорт YAML через API на стенде зависает (>45 с) — YAML использовать для UI и резервной копии. **Важно (Zabbix 8):** при `updateExisting=true` items обновляются по UUID, но триггер с изменённым выражением может создаться заново с новым `triggerid`, а старый остаться; `-InPlace` удаляет такие дубли автоматически (например, старый «HwCollector: вентилятор CPU не вращается» без `cpu_fan_present`). Если импорт выполнялся без скрипта — удалите старый триггер вручную, оставив один триггер с выражением `last(...cooling.cpu_fan_present)=1 and last(...cooling.cpu_fan_rpm)<{$HW.FAN.MIN.RPM}`.
4. **Не запускать** полный `tests\build_template.ps1` на production-стенде: скрипт удаляет шаблоны и создаёт их заново с новыми `templateid`, привязка к хостам теряется, обнаруженные LLD-items пересоздаются. Для обновления существующих шаблонов используйте `-InPlace`; для офлайн-генерации `tools\template_source.json` — `-SkipImport`. Параметры подключения (`-Server`, `-User`, `-Password` или `ZABBIX_URL`, `ZABBIX_USER`, `ZABBIX_PASSWORD`) в репозитории не заданы.
5. После пересборки шаблонов пересобрать дистрибутив (`tests\build_exe.ps1`), чтобы обновить YAML внутри `payload.zip` и setup exe.

Проверка привязки (API): `host.get` с `selectParentTemplates: [templateid, name]` — должны присутствовать оба шаблона. Параметр `selectTemplates` в Zabbix 8.0 не используется.

## 11. Контрольные числа приёмки 1.0.3

Стенд `stand-01`:

- Items с ключами `hwmetrics.*`: **314** = **125 шаблонных** (77 State + 48 Inventory) + **189 обнаруженных LLD** (State 107, Inventory 82).
- Ошибок/unsupported items: **0**; LLD-правил с ошибками: **0** (11 правил).
- Триггеры HwCollector: **40 обычных** (20 State + 20 Inventory) + **69 обнаруженных LLD** (50 State + 19 Inventory) = **109**; всего триггеров на хосте 118 (ещё 9 — от посторонних шаблонов ORTP); PROBLEM: **0**.
- Значения: `hwmetrics.collector.version = 1.0.3`, `hwmetrics.cpu.max_clock` — числовой, `hwmetrics.fan.running[cpu_fan] = 1`, `hwmetrics.cooling.cpu_fan_present = 1`, `hwmetrics.cooling.cpu_fan_rpm = 934`, `hwmetrics.cooling.fans_total = 7`, `hwmetrics.cooling.fans_running = 1`, `hwmetrics.cooling.pump_present = 0`, `hwmetrics.platform.kind = desktop`, `hwmetrics.platform.confidence = high`, `hwmetrics.platform.chassis_type = Desktop`, `hwmetrics.platform.chassis_code = 3`, `hwmetrics.board.chipset = Intel Z690`, `hwmetrics.inv.disks = 4`, `hwmetrics.inv.gpus = 1`, `hwmetrics.inv.memory_modules = 2`, `hwmetrics.inv.components_total = 10`, `hwmetrics.inv.config_hash = 998f4f70e843be64`.

Стенд `stand-02`:

- Items с ключами `hwmetrics.*`: **260** = 125 шаблонных + **135 LLD** (State 65, Inventory 70); ошибок items и LLD — **0**.
- Триггеры HwCollector: **79** = 40 обычных + **39 LLD** (State 23, Inventory 16); PROBLEM: **0**.
- Значения: `hwmetrics.cooling.cpu_fan_present = 0`, `hwmetrics.cooling.cpu_fan_rpm = 0`, `hwmetrics.cooling.fans_total = 5`, `hwmetrics.platform.kind = desktop`, `hwmetrics.board.chipset = Intel H77`, `hwmetrics.inv.config_hash = b14f80a481b77393`, `hwmetrics.inv.disks = 3`, `hwmetrics.inv.components_total = 9`.

Проверочное ускорение: `task.create` с `type: 6` (check now) для master-items `hwmetrics.state.get` и `hwmetrics.inventory.get` (`request.itemid` — id master-item на конкретном хосте). При первом привязке Inventory-шаблона или пересоздании LLD-items Check now для `hwmetrics.inventory.get` может потребоваться **дважды**: первый опрос создаёт зависимые items из прототипов (LLD), второй — заполняет их значения; без второго опроса значения остаются пустыми до следующего опроса master через `{$HW.INVENTORY.INTERVAL}` (12 ч). Новые зависимые items не получают значение из уже обработанного опроса master.
