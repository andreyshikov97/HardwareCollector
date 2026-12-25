# Каталог метрик и формат JSON (schema 2)

**Версия:** 1.1.1 (контракт 1.0.3 сохранён; в 1.1.1 добавлены аддитивные метрики драйвера GPU)

## 1. Два документа на один сбор

`HwCollector` собирает один внутренний документ и записывает **два независимых JSON-файла по разным расписаниям**. Структура и все поля 1.0.3 сохранены в 1.1.x (эквивалентность подтверждена golden-гейтом); в 1.1.1 аддитивно добавлены поля состояния драйвера GPU. Меняется значение `collector.version` (`1.0.3` или `1.1.1`).

| Документ | Файл | Расписание по умолчанию | UserParameter | Master-item |
|---|---|---|---|---|
| State | `out\hw_state.json` | каждые 15 мин (`Service.StateIntervalMinutes`) | `hwmetrics.state.get` | `hwmetrics.state.get` |
| Inventory | `out\hw_inventory.json` | каждые 12 ч (`Service.InventoryIntervalHours`) | `hwmetrics.inventory.get` | `hwmetrics.inventory.get` |

Общие правила обоих документов:

- `schema` = `2`;
- `collector.mode` = `State` или `Inventory`;
- `collector.name` = `HwCollector`, `collector.version` = `1.0.3` (в 1.1.1 — `1.1.1`);
- `collector.host`, `collector.fqdn`, `collector.duration_ms`, `collector.errors[]`;
- `collected_at` (ISO 8601 с указанием пояса) и `collected_at_unix` (Unix UTC);
- `uptime_seconds`;
- числа передаются числами, недоступные значения — `null`;
- файл пишется атомарно (временный файл и замена), читатель не видит частичный JSON.

Проекции формируются в `src\lib\Profiles.ps1`: `Get-HwStateDocument` (mode `State`) и `Get-HwInventoryDocument` (mode `Inventory`).

### Разделение данных

| Данные | State (`hw_state.json`) | Inventory (`hw_inventory.json`) |
|---|---|---|
| Метрики и модели: загрузка, температуры, напряжения, обороты, объёмы, занятость томов, сводка, проблемы | да | нет |
| S/N, P/N, артикулы, CPUID, прошивки, VBIOS/драйверы, UUID, PnP ID | нет | да |
| SMART: статусы, ресурс, счётчики | статусы/ресурс (`health`, `smart.status`, счётчики-метрики) | полный набор полей `smart` каждого диска |
| Хеши конфигурации и триггеры замены | нет | да (`inventory.*_hash`, `components_total`, `memory_modules`, `gpus`, `disks`) |

## 2. Структура State (`hw_state.json`, `schema = 2`)

Корневые ключи: `schema`, `collector`, `collected_at`, `collected_at_unix`, `uptime_seconds`, `system`, `motherboard`, `platform`, `cpu`, `memory`, `gpus`, `storage`, `cooling`, `temperatures`, `voltages`, `summary`, `issues`.

| Раздел | Поля |
|---|---|
| `system` | `hostname`, `manufacturer`, `model`, `os_name`, `os_version`, `os_build`, `os_architecture`, `last_boot`, `is_admin` |
| `motherboard` | `manufacturer`, `product`, `version`, `chipset`, `chipset_source`, `bios_vendor`, `bios_version`, `bios_date`, `board_type` |
| `platform` | `kind`, `confidence`, `chassis_type`, `chassis_code`, `reasons` |
| `cpu` | `name`, `manufacturer`, `socket`, `cores`, `threads`, `current_clock_mhz`, `load_pct`, `temperature_c`, `temperature_max_core_c`, `power_w`, `voltage_v`, `source` |
| `memory` | `total_gb`, `used_gb`, `free_gb`, `used_pct`, `type`, `speed_mts`, `voltage_v`, `slots_total`, `slots_used`, `slots_free`, `temperature_max_c`, `modules[]`, `modules_map{}` |
| `memory.modules[]` | `id`, `slot`, `bank`, `installed`, `size_gb`, `type`, `form_factor`, `configured_speed_mts`, `temperature_c` |
| `gpus` | `count`, `gpus[]`, `gpu_map{}`, `driver_state`, `vendor_driver_count`, `basic_driver_count` |
| `gpus.gpus[]` | `id`, `index`, `name`, `vendor`, `manufacturer`, `board_partner`, `vram_total_mb`, `vram_used_mb`, `vram_used_pct`, `vram_type`, `load_pct`, `temperature_c`, `hotspot_c`, `memory_temp_c`, `fan_speed_pct`, `fan_speed_rpm`, `power_w`, `virtual`, `driver_kind`, `basic_driver`, `name_canonical` |
| `storage` | `disks[]`, `storage_map{}`, `smart_summary{}` |
| `storage.disks[]` | `id`, `index`, `model`, `manufacturer`, `media_type`, `bus_type`, `interface`, `capacity_gb`, `temperature_c`, `power_on_hours`, `power_cycles`, `load_pct`, `read_bps`, `write_bps`, `queue_length`, `used_pct`, `free_gb`, `used_gb`, `volumes[]`, `health{}`, `smart{}` |
| `storage.disks[].health` | `percent`, `status`, `reasons[]`, `source` |
| `storage.disks[].smart` | `source`, `status`, `temperature_c`, `power_on_hours`, `power_cycles`, `percentage_used`, `available_spare`, `available_spare_threshold`, `media_errors`, `critical_warning`, `data_written_gb`, `data_read_gb`, `reallocated_sectors`, `pending_sectors`, `uncorrectable_sectors`, `crc_errors`, `reported_uncorrect`, `attributes_count` |
| `storage.smart_summary` | `disks_total`, `disks_ssd`, `disks_hdd`, `health_min_pct`, `smart_failed`, `temperature_max_c`, `total_capacity_gb` |
| `cooling` | `cpu_fan_rpm`, `cpu_fan_present`, `pump_rpm`, `pump_present`, `case_fans_rpm[]`, `case_fans_running`, `liquid_cooling_present`, `liquid_cooling_status`, `liquid_cooling_devices[]`, `liquid_cooling_confidence`, `fans_implausible[]`, `fans[]`, `fan_map{}` |
| `cooling.fans[]` | `id`, `name`, `type`, `rpm`, `raw_rpm`, `plausible`, `control_pct`, `running` |
| `temperatures` | `cpu_package_c`, `cpu_core_max_c`, `gpu_core_c`, `gpu_hotspot_c`, `gpu_memory_c`, `vrm_c`, `chipset_c`, `motherboard_c`, `cpu_socket_c`, `storage_max_c` |
| `voltages` | `cmos_battery_v`, `cpu_core_v`, `dimm_v`, `rail_12v_v`, `rail_5v_v`, `rail_3v3_v`, `source` |
| `summary` | `health_status`, `issues_total`, `issues_critical`, `issues_warning`, `cpu_load_pct`, `cpu_temperature_c`, `gpu_load_pct`, `gpu_temperature_c`, `ram_used_pct`, `ram_total_gb`, `disk_load_pct`, `disk_temperature_max_c`, `disk_health_min_pct`, `disk_status_worst`, `smart_failed`, `fans_total`, `fans_running`, `fans_implausible`, `liquid_cooling_present`, `cmos_battery_v`, `uptime_seconds` |
| `issues[]` | `code`, `severity`, `message` |

Фактический снимок стенда `stand-01` (13 000 Б): `cpu.name = 12th Gen Intel(R) Core(TM) i7-12700KF`, `memory.total_gb = 31.8`, `memory.used_pct = 57.5`, `memory.type = DDR5`, `memory.speed_mts = 6000`, `memory.voltage_v = 1.35`, `gpus.count = 1`, `storage.disks` = 4 (3 HDD + 1 NVMe), `storage.smart_summary.health_min_pct = 74`, `cooling.cpu_fan_present = true`, `cooling.cpu_fan_rpm = 934`, `cooling.pump_present = false`, `cooling.fans` = 7 (в том числе `pump_fan` с `running = false`), `platform = {kind: desktop, confidence: high, chassis_type: Desktop, chassis_code: 3}`, `summary.health_status = ok`, `issues = []`.

### Платформенный профиль (`platform`)

`Get-HwPlatformProfile` (`src\lib\Providers.ps1`) определяет класс платформы по SMBIOS chassis (type 3), производителю/модели системы и модели платы. Поля: `kind`, `confidence`, `chassis_type`, `chassis_code`, `manufacturer`, `model`, `board`, `reasons[]`.

| `kind` | Признаки (в порядке проверки) | `confidence` | Причина в `reasons[]` |
|---|---|---|---|
| `thin_client` | производитель HP / Hewlett-Packard / Dell / Wyse / Fujitsu / IGEL / Praim и модель `t###` (HP t520/t540/t620/t640/t730…), `thin client`, `ThinPro`, `Wyse`, `Futro`, `Smart Client` | `high` | `model_matches_thin_client` |
| `laptop` | chassis-коды 8, 9, 10, 14, 30, 31, 32 (Notebook, Laptop, Hand Held, Sub Notebook, Tablet, Convertible, Detachable); либо модель notebook/laptop/elitebook/probook/thinkpad/latitude/inspiron/vostro/folio/chromebook/ideapad/yoga/zenbook/vivobook/surface … | `high` (код) / `medium` (модель) | `notebook_form_factor` |
| `mini_pc` | chassis-коды 15 (Space-saving) / 35 (Mini PC); либо chassis `Space-saving` / `Mini PC` / `Pizza Box`; либо модель NUC, Mini PC, nettop, OptiPlex Micro/MFF, ProDesk/EliteDesk … Mini/DM, ThinkCentre Tiny/M### | `high` (код) / `medium` | `mini_pc_form_factor` |
| `server` | chassis-коды 17, 22, 23, 28, 29; либо модель PowerEdge / ProLiant / ThinkSystem / Supermicro / Primergy / Storage Server | `high` (код) / `medium` | `server_form_factor` |
| `desktop` | chassis-коды 3, 4, 6, 7, 13, 24; либо chassis Desktop / Low Profile Desktop / Mini Tower / Tower / All in One / Sealed-case PC | `high` (код) / `medium` | `desktop_form_factor` |
| `unknown` | ни одно правило не сработало | `low` | — |

Если SMBIOS отдал код корпуса, `reasons[]` всегда начинается с `chassis_code:<N>` (например, `["chassis_code:3","desktop_form_factor"]`). `chassis_type` — человекочитаемое имя кода (0x01 Other … 0x24 Blade), `chassis_code` — числовой код. В State проецируются `kind`, `confidence`, `chassis_type`, `chassis_code`, `reasons`; в Inventory — `kind`, `confidence`, `chassis_type`, `chassis_code`, `manufacturer`, `model`, `board`, `reasons`.

### Определение чипсета (`motherboard.chipset`, `chipset_source`)

`Get-HwChipset` (`src\lib\Providers.ps1`) возвращает `name` (`Intel Z690`, `AMD B650`, `Unknown`), `source` и `generation` (`modern` / `legacy` / `unknown`). Порядок:

1. **PnP-устройства** (`Win32_PnPEntity`, имена с `LPC` / `eSPI` / `ISA bridge` / `FCH` / `chipset` / `PCH`):
   - имя с кодом в скобках, например `Intel(R) Z690 Chipset LPC/eSPI Controller (Z690)` → `source = "pnp"`; код сверяется со списками известных Intel/AMD, неизвестный код начинается с `A`/`B`/`X` → AMD, иначе Intel;
   - имя без скобок, например `Intel(R) H77 Express Chipset LPC Controller` → `source = "pnp_name"`; совпадение по списку известных кодов как отдельного токена; устройства `USB`, `SATA`, `PCI`, `Host Controller`, `SMBus`, `Audio`, `RAID`, `Thermal`, `Management Engine`, `Serial` пропускаются.
2. **Модель платы** (`motherboard.product`): например `P8H77-M PRO` → `Intel H77`, `B650M-DS3H` → `AMD B650`; `source = "board_model"` (код не должен стоять после буквы или перед цифрой).
3. Иначе — `Unknown` / `source = "none"`.

Списки охватывают Intel от LGA775 (945G…975X, G31…X48, X58/X79/X99/X299, ICH7…ICH10) и LGA1156 и новее (H55…QS57, H61…QS67, B75…UM77, H81…QM87, H97/Z97/Q97/C202…C612, H110…C236, B250…C246, H310…B365, H410…W480, H510…W580, H610…W680, B760/H770/Z790/W790, Z890/B860/H810/W880), а также AMD (A320…WRX90 и legacy 690G…A88X). В шаблоне State это item `hwmetrics.board.chipset` (`$.motherboard.chipset`); `chipset_source` присутствует только в JSON. На стендах: stand-01 — `Intel Z690` (`pnp`), stand-02 — `Intel H77` (`board_model`).

### Тип памяти (`memory.type`)

`Get-HwMemoryTypeFromWmi` сопоставляет `Win32_PhysicalMemory.SMBIOSMemoryType`: 20 DDR, 21 DDR2, 22/23 DDR2 FB-DIMM, 24 DDR3, 25 FBD2, 26 DDR4, 27 LPDDR, 28 LPDDR2, 29 LPDDR3, 30 LPDDR4, 31 Logical non-volatile device, 32 HBM, 33 HBM2, 34 DDR5, 35 LPDDR5, 36 HBM3. Для кода 24 (DDR3) при `ConfiguredVoltage` 1200–1450 мВ возвращается `DDR3L`. Если SMBIOS-слоты пусты и тип берётся из WMI, правило DDR3L применяется и по `voltage_v` 1.2–1.45 В. Напряжение модуля `voltage_v` = `ConfiguredVoltage` / 1000 (3 знака), в том числе для слотов; если `ConfiguredVoltage` не отдан, поле `null`.

## 3. Структура Inventory (`hw_inventory.json`, `schema = 2`)

Корневые ключи: `schema`, `collector`, `collected_at`, `collected_at_unix`, `uptime_seconds`, `system`, `motherboard`, `platform`, `cpu`, `memory`, `gpus`, `storage`, `inventory`.

| Раздел | Поля |
|---|---|
| `system` | `hostname`, `manufacturer`, `model`, `serial_number`, `uuid`, `os_name`, `os_version`, `os_build`, `os_architecture`, `last_boot`, `is_admin` |
| `motherboard` | `manufacturer`, `product`, `part_number`, `part_number_source`, `serial_number`, `version`, `chipset`, `chipset_source`, `bios_vendor`, `bios_version`, `bios_date`, `board_type` |
| `platform` | `kind`, `confidence`, `chassis_type`, `chassis_code`, `manufacturer`, `model`, `board`, `reasons` |
| `cpu` | `name`, `manufacturer`, `part_number`, `serial_number`, `processor_id`, `socket`, `cores`, `threads`, `base_clock_mhz`, `max_clock_mhz`, `l2_cache_kb`, `l3_cache_kb` |
| `memory` | `total_gb`, `type`, `speed_mts`, `voltage_v`, `slots_total`, `slots_used`, `slots_free`, `modules[]`, `slots[]`, `modules_map{}` |
| `memory.modules[]`, `memory.slots[]` | `id`, `slot`, `bank`, `installed`, `size_gb`, `type`, `form_factor`, `speed_mts`, `configured_speed_mts`, `voltage_v`, `manufacturer`, `part_number`, `serial_number` |
| `gpus` | `count`, `gpus[]`, `gpu_map{}`, `driver_state`, `vendor_driver_count`, `basic_driver_count` |
| `gpus.gpus[]` | `id`, `index`, `name`, `vendor`, `manufacturer`, `board_partner`, `pn`, `pn_source`, `serial_number`, `uuid`, `pnp_device_id`, `vram_total_mb`, `vram_type`, `driver_version`, `driver_version_windows`, `driver_date`, `vbios_version`, `virtual`, `driver_kind`, `basic_driver`, `driver_provider`, `driver_inf`, `name_canonical` |
| `storage` | `disks[]`, `storage_map{}`, `smart_summary{}` |
| `storage.disks[]` | `id`, `index`, `model`, `manufacturer`, `part_number`, `serial_number`, `firmware`, `media_type`, `bus_type`, `interface`, `capacity_gb`, `volumes[]`, `health{percent,status,reasons,source}`, `smart{source,status,power_on_hours,power_cycles,percentage_used,available_spare,available_spare_threshold,media_errors,critical_warning,data_written_gb,data_read_gb,reallocated_sectors,pending_sectors,uncorrectable_sectors,crc_errors,reported_uncorrect}` |
| `storage.smart_summary` | `disks_total`, `disks_ssd`, `disks_hdd`, `health_min_pct`, `smart_failed`, `total_capacity_gb` |
| `inventory` | `config_hash`, `system_hash`, `motherboard_hash`, `cpu_hash`, `memory_hash`, `gpu_hash`, `storage_hash`, `components_total`, `memory_modules`, `gpus`, `disks` |

Фактический снимок стенда `stand-01` (11 399 Б): `platform = {kind: desktop, confidence: high, chassis_type: Desktop, chassis_code: 3, manufacturer: Micro-Star International Co., Ltd., model: MS-7D27, board: MEG Z690 ACE (MS-7D27)}`, `motherboard.part_number = MS-7D27` (`part_number_source = system_product`), `motherboard.serial_number = M116211086`, `motherboard.chipset = Intel Z690` (`chipset_source = pnp`), `cpu.processor_id = BFEBFBFF00090672`, `cpu.base_clock_mhz = 3600`, `memory.slots_total = 4`, `memory.slots_used = 2`, модули `A-DATA Technology AX5U6000C3616G-DTLAB` (`serial_number` 00195528 / 00195530, `voltage_v = 1.35`), GPU `pn = 10DE:2702-1462:5118` (`pn_source = pci_ids`), `vbios_version = 95.03.44.00.6a`, диски: `TOSHIBA DT01ACA200` (S/N `Y4G8LR1AS`), `KINGSTON SA2000M8250G` (S/N `0026_B768_4941_5AA5.`, прошивка `S5Z42109`), `ST4000VX000-1F4168` (S/N `Z3064ZCL`), `MB1000GCWCV` (S/N `Z1W3MDQS`); `inventory.config_hash = 998f4f70e843be64`, `components_total = 10`.

### Драйвер GPU и базовый адаптер Microsoft

`GetGpuInfo` (`HwCollector.Core\Providers\HardwareProviders.cs`) классифицирует каждый видеоадаптер по установленному драйверу из `Win32_PnPSignedDriver` (`DeviceClass = 'DISPLAY'`) в разрезе `DeviceID` / `PNPDeviceID`:

- `driver_kind = "remote"` — удалённые/виртуальные адаптеры (`Remote Display`, `Parsec`, `Citrix`, `VMware SVGA`, `VirtualBox`, `Hyper-V`, INF `rdpidd.inf` / `indirectkmd.inf`, PnP ID `SWD\REMOTEDISPLAYENUM`); они, как и раньше, не попадают в `gpus[]`;
- `driver_kind = "basic"` — базовый драйвер Microsoft: INF `display.inf` / `basicdisplay.inf` / `vga.inf` / `vgasave.inf`, либо имя `Microsoft Basic Display Adapter` / `Standard VGA` / `Базовый видеоадаптер` / `Базовый адаптер дисплея` / `Стандартный VGA`, либо поставщик `Microsoft` при непустом INF. Такие адаптеры **включаются** в `gpus[]` и `gpus.gpu_map`, чтобы было видно наличие GPU и отсутствие драйвера производителя;
- `driver_kind = "vendor"` — установлен драйвер производителя (Intel/AMD/NVIDIA и т. п.);
- `driver_kind = "unknown"` — драйвер не определён.

Для каждой карты: `basic_driver` = `true` только при `driver_kind = "basic"`; в Inventory дополнительно `driver_provider` (поставщик драйвера) и `driver_inf` (имя INF). `name_canonical` — имя для хеширования без локали: у `basic` это `"Microsoft Basic Display Adapter"`, иначе `name`. Сводные поля `gpus`: `driver_state` = `none` (0 GPU), `basic` (есть хотя бы один `basic`), `vendor` (все `vendor`), иначе `unknown`; `basic_driver_count` и `vendor_driver_count` — число карт соответствующего типа. `gpu_hash` и `config_hash` считаются по `name_canonical` (fallback `name`), поэтому смена языка ОС или имени базового адаптера не меняет хеш.

Ошибки WMI/сбора GPU попадают в `collector.errors[]` (этап `gpu`) и дублируются в `gpus.error`. В `issues[]` добавляется предупреждение `code = "gpu_basic_driver"`, `severity = "warning"`, `message = "{N} GPU(s) run on the Microsoft Basic Display Adapter; the vendor graphics driver is not installed."` при `basic_driver_count > 0`. Пример: АРМ `7700-W5343` (ASUS H81M-K, Intel HD Graphics 4400 без драйвера Intel) — `gpus.count = 1`, `driver_kind = "basic"`, `basic_driver = true`, `driver_state = "basic"`, `basic_driver_count = 1`, `vendor_driver_count = 0`, `name = "Microsoft Basic Display Adapter"`, issue `gpu_basic_driver`; в Zabbix срабатывает триггер «GPU работает на базовом драйвере Майкрософт».

### Хеши конфигурации

Каждый хеш — первые 8 байт SHA-256 (16 hex-символов) от склейки нормализованных частей (`ConvertTo-HwHashPart`: верхний регистр, `Trim`, инвариантная культура):

| Хеш | Из чего собирается |
|---|---|
| `system_hash` | `manufacturer`, `model`, `serial_number`, `uuid` |
| `motherboard_hash` | `manufacturer`, `product`, `serial_number`, `part_number`, `version` |
| `cpu_hash` | `name`, `manufacturer`, `part_number`, `serial_number`, `processor_id`, `socket` |
| `memory_hash` | все модули, отсортированные по `id`: `id`, `slot`, `size_gb`, `type`, `form_factor`, `manufacturer`, `part_number`, `serial_number` |
| `gpu_hash` | все GPU по `index`: `index`, `name_canonical` (fallback `name`), `vendor`, `board_partner`, `pn`, `serial_number`, `uuid`, `vram_total_mb`, `vram_type` |
| `storage_hash` | все диски по `index`: `index`, `model`, `part_number`, `serial_number`, `capacity_gb`, `media_type`, `bus_type` |
| `config_hash` | `system_hash|motherboard_hash|cpu_hash|memory_hash|gpu_hash|storage_hash` |

`components_total = 1 + 1 + 1 + memory_modules + gpus + disks` (система, плата, CPU плюс комплектующие). Изменение любого хеша или счётчика поднимает триггер Inventory (`change()<>0`).

## 4. Items шаблона State (79 + master)

Ключи — dependent items шаблона `HwCollector Hardware State`; master `hwmetrics.state.get` описан в [04-zabbix-template.md](04-zabbix-template.md). Числовые items имеют историю 7d/тренды 7d, если не указано иное; строковые — 1d/0 с `DISCARD_UNCHANGED_HEARTBEAT` (`hb`).

| Ключ | Ед. | JSONPath | История/тренды | Примечание |
|---|---|---|---|---|
| `hwmetrics.collected_at` | unixtime | `$.collected_at_unix` | 7d/7d | 3 триггера: nodata, возраст, служба не работает |
| `hwmetrics.collector.duration` | ms | `$.collector.duration_ms` | 7d/7d | |
| `hwmetrics.collector.host` | — | `$.collector.host` | 1d/0 hb | |
| `hwmetrics.collector.version` | — | `$.collector.version` | 1d/0 hb | |
| `hwmetrics.system.uptime` | uptime | `$.uptime_seconds` | 7d/7d | |
| `hwmetrics.system.hostname` | — | `$.system.hostname` | 1d/0 hb | |
| `hwmetrics.system.manufacturer` | — | `$.system.manufacturer` | 1d/0 hb | |
| `hwmetrics.system.model` | — | `$.system.model` | 1d/0 hb | |
| `hwmetrics.system.os` | — | `$.system.os_name` | 1d/0 hb | TEXT |
| `hwmetrics.system.os_version` | — | `$.system.os_version` | 1d/0 hb | |
| `hwmetrics.platform.kind` | — | `$.platform.kind` | 1d/0 hb | `thin_client` / `laptop` / `mini_pc` / `server` / `desktop` / `unknown` |
| `hwmetrics.platform.confidence` | — | `$.platform.confidence` | 1d/0 hb | `high` / `medium` / `low` |
| `hwmetrics.platform.chassis_type` | — | `$.platform.chassis_type` | 1d/0 hb | имя кода SMBIOS type 3, например `Desktop` |
| `hwmetrics.platform.chassis_code` | — | `$.platform.chassis_code` | 7d/0 | UNSIGNED, числовой код SMBIOS type 3 |
| `hwmetrics.board.manufacturer` | — | `$.motherboard.manufacturer` | 1d/0 hb | |
| `hwmetrics.board.product` | — | `$.motherboard.product` | 1d/0 hb | TEXT |
| `hwmetrics.board.version` | — | `$.motherboard.version` | 1d/0 hb | |
| `hwmetrics.board.chipset` | — | `$.motherboard.chipset` | 1d/0 hb | |
| `hwmetrics.board.bios_version` | — | `$.motherboard.bios_version` | 1d/0 hb | |
| `hwmetrics.board.bios_date` | — | `$.motherboard.bios_date` | 1d/0 hb | |
| `hwmetrics.cpu.name` | — | `$.cpu.name` | 1d/0 hb | TEXT |
| `hwmetrics.cpu.manufacturer` | — | `$.cpu.manufacturer` | 1d/0 hb | |
| `hwmetrics.cpu.socket` | — | `$.cpu.socket` | 1d/0 hb | |
| `hwmetrics.cpu.cores` | — | `$.cpu.cores` | 7d/0 | |
| `hwmetrics.cpu.threads` | — | `$.cpu.threads` | 7d/0 | |
| `hwmetrics.cpu.load` | % | `$.cpu.load_pct` | 7d/7d | триггер `avg(...,#3)>{$HW.CPU.LOAD.MAX}` |
| `hwmetrics.cpu.temperature` | °C | `$.cpu.temperature_c` | 7d/7d | триггер `last()>{$HW.CPU.TEMP.MAX}` |
| `hwmetrics.cpu.temperature.max` | °C | `$.cpu.temperature_max_core_c` | 7d/7d | |
| `hwmetrics.cpu.power` | W | `$.cpu.power_w` | 7d/7d | |
| `hwmetrics.cpu.voltage` | V | `$.cpu.voltage_v` | 7d/7d | |
| `hwmetrics.cpu.clock` | MHz | `$.cpu.current_clock_mhz` | 7d/7d | |
| `hwmetrics.memory.total` | GB | `$.memory.total_gb` | 7d/7d | |
| `hwmetrics.memory.used_pct` | % | `$.memory.used_pct` | 7d/7d | триггер `avg(...,#3)>{$HW.RAM.USED.MAX}` |
| `hwmetrics.memory.type` | — | `$.memory.type` | 1d/0 hb | |
| `hwmetrics.memory.speed` | MHz | `$.memory.speed_mts` | 7d/0 | |
| `hwmetrics.memory.slots_total` | — | `$.memory.slots_total` | 7d/0 | |
| `hwmetrics.memory.slots_used` | — | `$.memory.slots_used` | 7d/0 | |
| `hwmetrics.memory.slots_free` | — | `$.memory.slots_free` | 7d/0 | |
| `hwmetrics.memory.temperature` | °C | `$.memory.temperature_max_c` | 7d/7d | |
| `hwmetrics.gpu.count` | — | `$.gpus.count` | 7d/0 | |
| `hwmetrics.gpu.driver_state` | — | `$.gpus.driver_state` | 1d/0 hb | CHAR; `none` / `basic` / `vendor` / `unknown` |
| `hwmetrics.gpu.basic_count` | — | `$.gpus.basic_driver_count` | 7d/0 | триггер `last(...)>0` «GPU работает на базовом драйвере Майкрософт» |
| `hwmetrics.gpu.vendor_count` | — | `$.gpus.vendor_driver_count` | 7d/0 | GPU с драйвером производителя |
| `hwmetrics.gpu.load` | % | `$.summary.gpu_load_pct` | 7d/7d | |
| `hwmetrics.gpu.temperature` | °C | `$.summary.gpu_temperature_c` | 7d/7d | триггер `last()>{$HW.GPU.TEMP.MAX}` |
| `hwmetrics.gpu.hotspot` | °C | `$.temperatures.gpu_hotspot_c` | 7d/7d | триггер `last()>{$HW.GPU.HOTSPOT.MAX}` |
| `hwmetrics.gpu.memory_temperature` | °C | `$.temperatures.gpu_memory_c` | 7d/7d | |
| `hwmetrics.storage.disks_total` | — | `$.storage.smart_summary.disks_total` | 7d/0 | |
| `hwmetrics.storage.hdd_count` | — | `$.storage.smart_summary.disks_hdd` | 7d/0 | |
| `hwmetrics.storage.ssd_count` | — | `$.storage.smart_summary.disks_ssd` | 7d/0 | |
| `hwmetrics.storage.capacity_total` | GB | `$.storage.smart_summary.total_capacity_gb` | 7d/7d | |
| `hwmetrics.storage.health_min` | % | `$.summary.disk_health_min_pct` | 7d/7d | 2 триггера: `<{$HW.DISK.HEALTH.WARN}` и `<{$HW.DISK.HEALTH.CRIT}` |
| `hwmetrics.storage.health_status` | — | `$.summary.disk_status_worst` | 1d/0 hb | |
| `hwmetrics.storage.temperature_max` | °C | `$.summary.disk_temperature_max_c` | 7d/7d | 2 триггера: `>{$HW.DISK.TEMP.WARN}` и `>{$HW.DISK.TEMP.CRIT}` |
| `hwmetrics.storage.load_max` | % | `$.summary.disk_load_pct` | 7d/7d | |
| `hwmetrics.storage.smart_failed` | — | `$.summary.smart_failed` | 7d/7d | триггер `>{$HW.SMART.FAIL.MAX}` |
| `hwmetrics.temperature.vrm` | °C | `$.temperatures.vrm_c` | 7d/7d | триггер `last()>{$HW.VRM.TEMP.MAX}` |
| `hwmetrics.temperature.chipset` | °C | `$.temperatures.chipset_c` | 7d/7d | триггер `last()>{$HW.CHIPSET.TEMP.MAX}` |
| `hwmetrics.temperature.motherboard` | °C | `$.temperatures.motherboard_c` | 7d/7d | |
| `hwmetrics.temperature.cpu_socket` | °C | `$.temperatures.cpu_socket_c` | 7d/7d | |
| `hwmetrics.voltage.cmos` | V | `$.voltages.cmos_battery_v` | 7d/7d | триггер `last()<{$HW.CMOS.MIN}` |
| `hwmetrics.voltage.vcore` | V | `$.voltages.cpu_core_v` | 7d/7d | |
| `hwmetrics.voltage.dimm` | V | `$.voltages.dimm_v` | 7d/7d | |
| `hwmetrics.voltage.12v` | V | `$.voltages.rail_12v_v` | 7d/7d | |
| `hwmetrics.voltage.5v` | V | `$.voltages.rail_5v_v` | 7d/7d | |
| `hwmetrics.voltage.3v3` | V | `$.voltages.rail_3v3_v` | 7d/7d | |
| `hwmetrics.cooling.cpu_fan_present` | — | `$.cooling.cpu_fan_present` | 7d/7d | `BOOL_TO_DECIMAL`; триггер `last(...cpu_fan_present)=1 and last(...cpu_fan_rpm)<{$HW.FAN.MIN.RPM}` |
| `hwmetrics.cooling.cpu_fan_rpm` | rpm | `$.cooling.cpu_fan_rpm` | 7d/7d | входит в триггер «вентилятор CPU не вращается» вместе с `cpu_fan_present` |
| `hwmetrics.cooling.pump_rpm` | rpm | `$.cooling.pump_rpm` | 7d/7d | |
| `hwmetrics.cooling.pump_present` | — | `$.cooling.pump_present` | 7d/7d | `BOOL_TO_DECIMAL`; `true` только при вращении помпы (`rpm > 0`) или AIO-устройстве при наличии сенсора помпы |
| `hwmetrics.cooling.liquid_present` | — | `$.cooling.liquid_cooling_present` | 7d/7d | `BOOL_TO_DECIMAL`; триггер «помпа СЖО не работает» |
| `hwmetrics.cooling.liquid_status` | — | `$.cooling.liquid_cooling_status` | 1d/0 hb | `ok` / `stopped` / `not_detected` |
| `hwmetrics.cooling.case_fans_running` | — | `$.cooling.case_fans_running` | 7d/7d | |
| `hwmetrics.cooling.fans_total` | — | `$.summary.fans_total` | 7d/0 | |
| `hwmetrics.cooling.fans_running` | — | `$.summary.fans_running` | 7d/7d | |
| `hwmetrics.summary.health` | — | `$.summary.health_status` | 1d/0 hb | триггер `<>"ok"` |
| `hwmetrics.summary.issues` | — | `$.summary.issues_total` | 7d/7d | |
| `hwmetrics.summary.issues_critical` | — | `$.summary.issues_critical` | 7d/7d | триггер `>0` |
| `hwmetrics.summary.issues_warning` | — | `$.summary.issues_warning` | 7d/7d | |

## 5. Items шаблона Inventory (50 + master)

Все items Inventory — 1d/0 (история 1 день, без трендов; снижено с 30 дней для S/N, UUID, CPUID, P/N, прошивок и хешей). 18 items участвуют в триггерах `change()<>0`, `hwmetrics.inv.collected_at` — в триггерах `nodata` и «устарел». Поле `platform` в JSON на 1.0.3 добавлено без новых items; в 1.1.1 добавлены 3 агрегатных item драйвера GPU (состав — 51 = master + 50).

| Ключ | Ед. | JSONPath | Триггер замены |
|---|---|---|---|
| `hwmetrics.inv.collected_at` | unixtime | `$.collected_at_unix` | нет (`nodata`, возраст) |
| `hwmetrics.inv.collector.duration` | ms | `$.collector.duration_ms` | — |
| `hwmetrics.inv.collector.host` | — | `$.collector.host` | — |
| `hwmetrics.inv.collector.version` | — | `$.collector.version` | — |
| `hwmetrics.inv.system.hostname` | — | `$.system.hostname` | — |
| `hwmetrics.inv.system.manufacturer` | — | `$.system.manufacturer` | — |
| `hwmetrics.inv.system.model` | — | `$.system.model` | — |
| `hwmetrics.inv.system.serial` | — | `$.system.serial_number` | `change()<>0` |
| `hwmetrics.inv.system.uuid` | — | `$.system.uuid` | `change()<>0` |
| `hwmetrics.inv.system.os` | — | `$.system.os_name` | — |
| `hwmetrics.inv.system.os_version` | — | `$.system.os_version` | — |
| `hwmetrics.inv.board.manufacturer` | — | `$.motherboard.manufacturer` | — |
| `hwmetrics.inv.board.product` | — | `$.motherboard.product` | — |
| `hwmetrics.inv.board.part_number` | — | `$.motherboard.part_number` | `change()<>0` |
| `hwmetrics.inv.board.serial` | — | `$.motherboard.serial_number` | `change()<>0` |
| `hwmetrics.inv.board.version` | — | `$.motherboard.version` | — |
| `hwmetrics.inv.board.chipset` | — | `$.motherboard.chipset` | — |
| `hwmetrics.inv.board.bios_version` | — | `$.motherboard.bios_version` | — |
| `hwmetrics.inv.board.bios_date` | — | `$.motherboard.bios_date` | — |
| `hwmetrics.inv.cpu.name` | — | `$.cpu.name` | — |
| `hwmetrics.inv.cpu.manufacturer` | — | `$.cpu.manufacturer` | — |
| `hwmetrics.inv.cpu.part_number` | — | `$.cpu.part_number` | `change()<>0` |
| `hwmetrics.inv.cpu.serial` | — | `$.cpu.serial_number` | `change()<>0` |
| `hwmetrics.inv.cpu.processor_id` | — | `$.cpu.processor_id` | `change()<>0` |
| `hwmetrics.inv.cpu.socket` | — | `$.cpu.socket` | — |
| `hwmetrics.inv.cpu.cores` | — | `$.cpu.cores` | — |
| `hwmetrics.inv.cpu.threads` | — | `$.cpu.threads` | — |
| `hwmetrics.inv.cpu.base_clock` | MHz | `$.cpu.base_clock_mhz` | — |
| `hwmetrics.inv.cpu.max_clock` | MHz | `$.cpu.max_clock_mhz` | — |
| `hwmetrics.inv.memory.total` | GB | `$.memory.total_gb` | — |
| `hwmetrics.inv.memory.type` | — | `$.memory.type` | — |
| `hwmetrics.inv.memory.speed` | MHz | `$.memory.speed_mts` | — |
| `hwmetrics.inv.memory.voltage` | V | `$.memory.voltage_v` | — |
| `hwmetrics.inv.memory.slots_total` | — | `$.memory.slots_total` | — |
| `hwmetrics.inv.memory.slots_used` | — | `$.memory.slots_used` | — |
| `hwmetrics.inv.memory.slots_free` | — | `$.memory.slots_free` | — |
| `hwmetrics.inv.gpu.driver_state` | — | `$.gpus.driver_state` | — |
| `hwmetrics.inv.gpu.basic_count` | — | `$.gpus.basic_driver_count` | — |
| `hwmetrics.inv.gpu.vendor_count` | — | `$.gpus.vendor_driver_count` | — |
| `hwmetrics.inv.config_hash` | — | `$.inventory.config_hash` | `change()<>0` |
| `hwmetrics.inv.hash.system` | — | `$.inventory.system_hash` | `change()<>0` |
| `hwmetrics.inv.hash.motherboard` | — | `$.inventory.motherboard_hash` | `change()<>0` |
| `hwmetrics.inv.hash.cpu` | — | `$.inventory.cpu_hash` | `change()<>0` |
| `hwmetrics.inv.hash.memory` | — | `$.inventory.memory_hash` | `change()<>0` |
| `hwmetrics.inv.hash.gpu` | — | `$.inventory.gpu_hash` | `change()<>0` |
| `hwmetrics.inv.hash.storage` | — | `$.inventory.storage_hash` | `change()<>0` |
| `hwmetrics.inv.components_total` | — | `$.inventory.components_total` | `change()<>0` |
| `hwmetrics.inv.memory_modules` | — | `$.inventory.memory_modules` | `change()<>0` |
| `hwmetrics.inv.gpus` | — | `$.inventory.gpus` | `change()<>0` |
| `hwmetrics.inv.disks` | — | `$.inventory.disks` | `change()<>0` |

## 6. LLD-метрики State

Макросы и ключи — по безопасным ID (`{#DISK_ID}`, `{#GPU_ID}`, `{#RAM_ID}`, `{#FAN_ID}`), поэтому пробелы и кириллица в моделях не ломают ключи.

| Правило (имя в Zabbix) | Ключ | Фильтр | Прототипы items | Прототипы триггеров |
|---|---|---|---|---|
| Обнаружение дисков | `hwmetrics.discovery.disks` | — | 10: `health`, `health_status`, `smart_status`, `temperature`, `load`, `used_pct`, `read_bps`, `write_bps`, `power_on_hours`, `capacity` | 6 |
| Обнаружение SATA-дисков (SMART) | `hwmetrics.discovery.disks.sata` | `{#DISK_BUS} MATCHES_REGEX SATA` | 5: `reallocated`, `pending`, `uncorrectable`, `reported_uncorrect`, `crc_errors` | 5 |
| Обнаружение NVMe-дисков (SMART) | `hwmetrics.discovery.disks.nvme` | `{#DISK_BUS} MATCHES_REGEX NVMe` | 6: `percentage_used`, `available_spare`, `media_errors`, `critical_warning`, `data_written`, `data_read` | 4 |
| Обнаружение GPU (сенсоры) | `hwmetrics.discovery.gpus` | — | 12: `load`, `temperature`, `hotspot`, `memory_temperature`, `vram_total`, `vram_used_pct`, `fan_pct`, `fan_rpm`, `power`, `vram_type`, `driver_kind`, `basic_driver` | 3 |
| Обнаружение модулей RAM | `hwmetrics.discovery.ram` | — | 5: `size`, `temperature`, `speed`, `type`, `form_factor` | 1 |
| Обнаружение вентиляторов | `hwmetrics.discovery.fans` | — | 3: `rpm`, `control`, `running` (`BOOL_TO_DECIMAL`) | 0 |
| Обнаружение вентилятора CPU | `hwmetrics.discovery.cpu_fan` | `{#FAN_TYPE} MATCHES_REGEX cpu` | 1: `hwmetrics.fan.cpu.rpm[{#FAN_ID}]` | 1: «Вентилятор CPU [{#FAN_NAME}]: вентилятор не вращается» |
| Обнаружение помпы | `hwmetrics.discovery.pump` | `{#FAN_TYPE} MATCHES_REGEX pump` | 1: `hwmetrics.fan.pump.rpm[{#FAN_ID}]` | 1: «Помпа [{#FAN_NAME}]: помпа не работает» |

Ключи прототипов: `hwmetrics.disk.<метрика>[{#DISK_ID}]`, `hwmetrics.gpu.item.<метрика>[{#GPU_ID}]`, `hwmetrics.ram.<метрика>[{#RAM_ID}]`, `hwmetrics.fan.<метрика>[{#FAN_ID}]`. Пути — по `$.storage.storage_map.{#DISK_ID}.*`, `$.gpus.gpu_map.{#GPU_ID}.*`, `$.memory.modules_map.{#RAM_ID}.*`, `$.cooling.fan_map.{#FAN_ID}.*`. Для счётчиков SMART при отсутствии значения используется `STR_REPLACE 'null' → '0'`.

Прототипы триггеров дисков: «Диск [{#DISK_MODEL}]: низкий ресурс», «…: критический ресурс», «…: ошибка SMART», «…: высокая температура», «…: критическая температура», «…: том почти заполнен»; SATA — рост переназначенных секторов, обнаружены нестабильные сектора, обнаружены некорректируемые сектора, рост сообщённых некорректируемых ошибок, рост ошибок UDMA CRC; NVMe — высокий износ, низкий доступный резерв, обнаружены ошибки носителя, критическое предупреждение.

### Обнаружение СЖО и классификация вентиляторов (1.0.3)

Сенсоры вентиляторов и управления читаются из LHM-устройств с типом `Motherboard`, `SuperIO`, `EmbeddedController`; тип вентилятора:

- `cpu` — имя сенсора `cpu…fan` / `fan…cpu`; а для платформ `laptop`, `thin_client`, `mini_pc` также простые имена `Fan`, `Fan #1`, `System`, `Cooling Fan`, `Processor Fan` (на таких платах один общий вентилятор CPU);
- `pump` — имя содержит `pump`, `aio`, `water`;
- `case` — остальные.

`cpu_fan_present = true` только при наличии правдоподобного (`0..MaxFanRpm`) сенсора типа `cpu` (даже с `rpm = 0`); `cpu_fan_rpm` — обороты первого сенсора CPU. Поэтому плата без CPU-сенсора (например, stand-02: 5 системных вентиляторов) получает `cpu_fan_present = false`, `cpu_fan_rpm = 0`, и общий триггер «HwCollector: вентилятор CPU не вращается» (`cpu_fan_present=1 and cpu_fan_rpm<{$HW.FAN.MIN.RPM}`) не срабатывает ложно.

`pump_present = true` только если сенсор помпы реально вращается (`rpm > 0`) либо найден AIO-девайс (`$aioPattern` по `Win32_PnPEntity`: NZXT/Kraken, Corsair iCUE/Hydro/H1xxi, Arctic Liquid, Liquid Freezer, Thermaltake Water, DeepCool LT/LS/LE, MAG CORELIQUID, Galahad, Ryujin, ROG Strix LC, MasterLiquid, EK-, AIO и др.) **и** в сенсорах присутствует сенсор помпы. Пустой разъём `PUMP_FAN` с 0 об/мин не даёт `pump_present = true` (stand-01: `pump_present = false`, `pump_rpm = null → 0`).

`liquid_cooling_status`: `ok` — помпа вращается (`pump_rpm > 200`); `stopped` — AIO найден, но помпа не вращается; `not_detected` — признаков СЖО нет. `liquid_cooling_confidence`: `high` — найден AIO-девайс или помпа вращается; `medium` — `pump_present` без вращения/AIO; `none` — СЖО не обнаружена. Триггер «помпа СЖО не работает» активен только при `last(...liquid_present)=1` и `last(...pump_rpm)<{$HW.FAN.MIN.RPM}`. На стендах СЖО не обнаружена: stand-01 — `pump_present = 0`, `liquid_present = 0`, `liquid_status = not_detected`, `liquid_cooling_confidence = none`, `fans_implausible = ["System Fan #2"]`; stand-02 — `cpu_fan_present = 0`, `cpu_fan_rpm = 0`, `pump_present = 0`, `liquid_present = 0`, `fans = 5`.

### Температуры и напряжения платы (1.0.3)

Температуры платы (`Get-HwTemperatureInfo`) читаются из LHM-устройств `Motherboard` / `SuperIO` / `EmbeddedController` с проверкой правдоподобия:

| Поле `temperatures` | Сенсор (regex по имени) | Пример stand-01 |
|---|---|---|
| `vrm_c` | `VRM` / `MOS` (максимум из подходящих) | 45.5 °C |
| `chipset_c` | `PCH` / `Chipset` | 50 °C |
| `motherboard_c` | `^System$` / `^Motherboard$` | 44.5 °C |
| `cpu_socket_c` | `CPU Socket` | 41.5 °C |

Напряжения (`Get-HwVoltageInfo`) с проверкой диапазона правдоподобия:

| Поле `voltages` | Сенсор | Допустимый диапазон, В | stand-01 |
|---|---|---|---|
| `cmos_battery_v` | `Motherboard`/`SuperIO`/`EmbeddedController`: `CMOS` / `VBat` / `RTC` / `Battery` | 1.5–4.0 | 3.16 |
| `cpu_core_v` | `Cpu`: `^CPU Core$` | 0.2–2.0 | 1.2 |
| `dimm_v` | плата: `^DIMM$` / `DRAM` | 0.5–2.5 | 1.288 |
| `rail_12v_v` | плата: `^\+?12V$` | 8–16 | 12.168 |
| `rail_5v_v` | плата: `^\+?5V$` | 3.5–7 | 4.99 |
| `rail_3v3_v` | плата: `AVCC3` / `3V3` / `3\.3V` | 2.5–4.5 | 3.344 |

Если значение вне диапазона или сенсор отсутствует, поле остаётся `null` (в Zabbix — `0`). На stand-02 сенсоры платы отдают только CMOS (3.296 В), Vcore (1.066 В) и 3V3 (3.328 В); `dimm_v`, `rail_12v_v`, `rail_5v_v` и температуры VRM/чипсета/платы/сокета — `null` (`0`). Без драйвера PawnIO LHM 0.9.6 не создаёт hardware-объект `Motherboard`, поэтому все эти поля пустые (`cooling.fans = []`, `voltages` — `null`) — это главный симптом неработающего драйвера.

## 7. LLD-метрики Inventory

| Правило (имя в Zabbix) | Ключ | Прототипы items | Прототипы триггеров |
|---|---|---|---|
| Инвентарь: модули RAM (S/N, P/N, артикулы) | `hwmetrics.inv.discovery.ram` | 10: `manufacturer`, `part_number`, `serial`, `size`, `speed`, `configured_speed`, `type`, `form_factor`, `voltage`, `bank` | 2: «RAM [{#RAM_SLOT}]: изменился артикул (замена модуля)», «…: изменился серийный номер (замена модуля)» |
| Инвентарь: GPU (S/N, P/N, UUID, VBIOS) | `hwmetrics.inv.discovery.gpus` | 17: `name`, `vendor`, `partner`, `pn`, `pn_source`, `serial`, `uuid`, `pnp_device_id`, `vram_total`, `vram_type`, `driver`, `driver_windows`, `driver_date`, `vbios`, `driver_kind`, `driver_provider`, `driver_inf` | 3: «GPU [{#GPU_NAME}]: изменился артикул (замена видеокарты)», «…: изменился серийный номер (замена видеокарты)», «…: изменился UUID» |
| Инвентарь: накопители (S/N, P/N, прошивки) | `hwmetrics.inv.discovery.disks` | 12: `model`, `manufacturer`, `part_number`, `serial`, `firmware`, `capacity`, `media_type`, `bus_type`, `interface`, `health_status`, `smart_status`, `power_on_hours` | 3: «Диск [{#DISK_MODEL}]: изменился артикул (замена накопителя)», «…: изменился серийный номер (замена накопителя)», «…: изменилась прошивка» |

Все прототипы триггеров Inventory используют `change()<>0` по соответствующим ключам `hwmetrics.inv.*[{#ID}]`. История items — 1d, тренды — 0.

## 8. SMART и расчёт остаточного ресурса

Источники данных: `smartctl` (если задан `SmartCtlPath`, файл существует и `EnableSmartCtl = true`), нативный ATA SMART через WMI `MSStorageDriver_ATAPISmartData`, LHM NVMe (`percentage_used`, `available_spare`, температура, часы, запись/чтение), `Get-StorageReliabilityCounter` как резерв. Поле `storage_map.<id>.smart.source` показывает фактический источник: `smartctl`, `ata-wmi`, `lhm-nvme`, `reliability`.

В 1.0.3 `smartctl.exe` входит в поставку (`tools\smartctl\smartctl.exe`, устанавливается в `TargetRoot\tools\smartctl\smartctl.exe`, `SmartCtlPath` выравнивается установщиком на абсолютный путь), но запускается **только при неполном нативном покрытии**: если `SmartCtlOnlyIfNeeded = true` (по умолчанию) и число дисков с нативным SMART (`ataCount + lhmCount`) не меньше общего числа дисков, коллектор не вызывает `smartctl` и пишет в лог `DEBUG`: `smartctl skipped: native SMART coverage (N ATA + M LHM) covers K disk(s).`. На stand-01 (4 диска: 3 `ata-wmi` + 1 `lhm-nvme`) и stand-02 (3 диска: 3 `ata-wmi`) `smartctl` не запускался. При `SmartCtlOnlyIfNeeded = false` smartctl опрашивается всегда (если доступен); при отсутствии файла `smartctl.exe` нативные провайдеры используются без ошибки.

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

Атрибут 188 декодируется как три 16-битных счётчика: `(raw & 0xFFFF) + ((raw >> 16) & 0xFFFF) + ((raw >> 32) & 0xFFFF)`.

### Формула остаточного ресурса

**NVMe:** база `100 - percentage_used`; `available_spare < available_spare_threshold` — ресурс не выше 10; media errors — штраф `min(30, 5 + 5·log10(n+1))`; `critical_warning > 0` — не выше 20; SMART `FAILED` — 0.

**SATA SSD:** минимум из атрибутов `231, 202, 233, 169, 177, 232` (значения 0–100). Если данных нет — ресурс неизвестен.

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

Итог ограничивается диапазоном 0–100 и округляется. Статусы: ≥ 70 — `good`, ≥ 50 — `warning`, ≥ 30 — `caution`, < 30 — `bad`, нет данных — `unknown`.

`storage.smart_summary.smart_failed` считает диски с общим статусом SMART `FAILED`; `summary.disk_health_min_pct` — минимум по дискам с известным ресурсом.

## 9. Единицы, точность и защита от `null`

- Температуры — °C (округление до 0.1/0.01 в зависимости от сенсора).
- Напряжения — В, 3 знака.
- Частоты — MHz, обороты — rpm, объёмы — GB (десятичные, 1024³).
- `null` в JSON: числовые items — preprocessing `STR_REPLACE 'null' → '0'`, строковые — `'null' → ''`; булевы (`cooling.cpu_fan_present`, `cooling.pump_present`, `cooling.liquid_present`, `fan.running`, `gpu.basic_driver`) дополнительно `BOOL_TO_DECIMAL`.
- JSONPath настроен с `error_handler: DISCARD_VALUE`: отсутствующий путь не превращается в ошибку item, а оставляет пустое значение.
- Наличие данных State проверяется по `hwmetrics.collected_at`, Inventory — по `hwmetrics.inv.collected_at` (у master-items `history = 0`, поэтому их `lastclock` может быть `0`).
