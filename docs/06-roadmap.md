# Масштабирование, ограничения и план развития (1.0.3 и 1.1.1)

## 0. Состояние 1.1.1

- Коллектор, CLI, служба Windows и установщик переведены на C#/.NET 10 LTS
  (single-file `.exe`, self-contained): `hwcollector.exe` 39 284 927 Б,
  `hwcollector-service.exe` 37 917 384 Б, `hwcollector-setup.exe` 37 753 779 Б.
  Windows PowerShell 5.1 на целевом ПК больше не требуется. Внешний контракт
  1.0.3 сохранён (`schema=2`, ключи `hwmetrics.*` / `hwmetrics.inv.*`, имена
  параметров установки, служба `HwCollector`, `C:\ProgramData\HWCollector`);
  эквивалентность подтверждена golden-гейтом ([08-golden-gate.md](08-golden-gate.md)).
- Доставка: `HwCollector-Setup-1.1.1.exe` (108 817 450 Б), MSI
  `HwCollector-1.1.1-x64.msi` (107 216 896 Б, WiX 5.0.2) и Intune
  `HwCollector-1.1.1-x64.intunewin` (102 002 231 Б). Установщик понимает глаголы
  `install`/`prepare`/`deploy`/`configure`/`uninstall`/`uninstall-finish` и
  параметры 1.0.3; MSI хранит параметры установки в
  `HKLM\SOFTWARE\HwCollector\Install`, чтобы удаление и major upgrade работали
  при нестандартных имени службы и каталоге. Подробности — раздел 9 в
  [02-installation.md](02-installation.md).
- Шаблоны Zabbix 7.0 / 7.4 / 8.0 из одного источника: 6 YAML в `deploy\` и
  `dist\` (`state`/`inventory` × 8.0, `_7.4`, `_7.0`); импорт проверяется на
  стендах 7.4 и 8.0, для 7.0 — только генерация и статическая проверка.
- 1.1.1: исправлено определение драйвера GPU — базовый адаптер Майкрософт
  (`Microsoft Basic Display Adapter`) больше не отбрасывается и не даёт
  `gpus.count = 0`; добавлены `gpus.driver_state`, `driver_kind`, `basic_driver`,
  `basic_driver_count`, `vendor_driver_count`, issue `gpu_basic_driver`,
  предупреждающий триггер и метрики Zabbix State/Inventory.

## 1. Состояние контура сбора (контракт 1.0.3, действует и в 1.1.1)

> Показатели ниже сняты на 1.0.3; в 1.1.x структура и значения воспроизведены
> golden-гейтом (отличается `collector.version`, а в 1.1.1 добавлены аддитивные
> метрики драйвера GPU).

- Фоновая **служба Windows** `HwCollector` (`hwcollector-service.exe`) с двумя независимыми расписаниями: State каждые 15 минут (`out\hw_state.json`, ~10,3–13 КБ, `schema=2`), Inventory каждые 12 часов (`out\hw_inventory.json`, ~9,5–11,4 КБ, `schema=2`). Планировщик задач не используется.
- Два шаблона Zabbix (в 1.1.x — ветки 8.0 / 7.4 / 7.0 из одного источника):
  - `HwCollector Hardware State` — **80 items** (master + 79, включая item платформы, `cooling.cpu_fan_present` и метрики драйвера GPU), 21 триггер, 8 LLD-правил, 43 прототипа item, 21 прототип триггера, 22 макроса;
  - `HwCollector Hardware Inventory` — **51 item** (master + 50, включая метрики драйвера GPU), 20 триггеров, 3 LLD-правила, 39 прототипов item, 8 прототипов триггеров, 3 макроса.
- Матрица платформ 1.0.3: Intel от 1-го поколения Core i (LGA1156) и новее, LGA775 — частично; ноутбуки HP, тонкие клиенты HP t520/t540 (и другие t###/Wyse/IGEL/Futro), неттопы HP ProDesk 6–10 поколений. Платформенный профиль (`platform.kind` = `desktop` / `laptop` / `thin_client` / `mini_pc` / `server` / `unknown`) и чипсет (PnP / PnP-имя / модель платы) определяются автоматически.
- Встроенные компоненты: драйвер **PawnIO** (`tools\pawnio\PawnIO_setup.exe`, устанавливается установщиком, нужен LHM 0.9.6 для сенсоров платы) и **smartmontools 7.5** (`tools\smartctl\smartctl.exe`, запускается только при неполном нативном покрытии SMART — `SmartCtlOnlyIfNeeded=true`).
- Приёмка на стендах 1.0.3:
  - `stand-01` (Intel Z690, i7-12700KF, RTX 4080 SUPER, 4 диска): State 13 000 Б за 18,3 с, Inventory 11 399 Б за 16,1 с; **314 items** `hwmetrics.*` (125 шаблонных + 189 обнаруженных LLD: 107 State + 82 Inventory), 0 unsupported/ошибок, **109 триггеров** HwCollector (40 обычных + 69 LLD: 50 State + 19 Inventory), всего на хосте 118, 0 PROBLEM;
  - `stand-02` (Intel H77, Xeon E3-1270 V2, Radeon RX 580, 3 диска): State 10 308 Б за 11,2 с, Inventory 9 512 Б за 11,3 с; **260 items** (125 + 135 LLD: 65 State + 70 Inventory), 0 ошибок, **79 триггеров** HwCollector (40 + 39 LLD: 23 State + 16 Inventory), 0 PROBLEM.
- Поставка 1.0.3 — скомпилированные exe: `hwcollector.exe` 210 432 Б (SHA256 `0525E95C713A88AB44892E1D3E90E6C23F5149E2150143D3E1A269D11DBC8B28`), `hwcollector-service.exe` 12 800 Б (`7DC383B0C3E29D2B01232058F59EDDE56AB8D752219811E78F7E6FDA2F685DE9`), `install.exe` 54 784 Б (`6A2269F164205A41FA1A6BABD1A78243A2582CCBEFE2E3DC68980AF5A69C008C`), `uninstall.exe` 30 720 Б (`6DF1A6E9232DB77B18BCBE6C274A1EC6716E99A1845D239460724FE2A7DE68B3`), единый `HwCollector-Setup-1.0.3.exe` 6 182 912 Б (SHA256 `6803A7645A6F628E6775C8BCA18BB6A856FA7722D63676B78F8091CDF7EB93DA`, встроенный `payload.zip` 6 152 760 Б, SHA256 `F7BC865A2CC042BCD35A6F27A9D9DDB633978DDC1F43F753AFA037B4E420872C`). На целевом ПК PowerShell-скриптов нет.
- Документация 1.1.1 (docs 01–08 + CHANGELOG), история версий — [CHANGELOG.md](../CHANGELOG.md); презентация — `presentation\HwCollector-1.1.0.pdf` (пересборка под 1.1.1 при следующем выпуске презентации).

## 2. Нагрузка и масштабирование

Оценка на один хост (по факту стендов):

| Контур | Частота | Размер ответа | Длительность сбора | Трафик в среднем |
|---|---|---|---|---|
| State | 15 мин | ~10,3–13 КБ | 11–18 с | ~11–14 байт/с |
| Inventory | 12 ч | ~9,5–11,4 КБ | 11–16 с | ~0,2–0,3 байт/с |

- Один пассивный опрос в 15 минут на хост — основная нагрузка ложится не на сеть, а на **опрос агента** и preprocessing JSONPath (в шаблонах 1.1.1 — 131 шаблонный dependent item на хост: 80 State + 51 Inventory; на стендах 1.0.3 — 125: 77 + 48). Для 1000 хостов это ~1,1 опроса State в секунду и ~14 КБ/с суммарного трафика (~1,2 МБ/мин, ~1,2 ГБ/сутки) — умеренно для Zabbix Server/Proxy.
- Тяжёлая часть — сбор на хосте (LibreHardwareMonitorLib + драйвер PawnIO, WMI, SMART): 11–18 с CPU-времени на цикл (на 4 дисках и дискретной GPU — до ~18 с; на 3 дисках — ~11 с). При интервале 15 минут это ~1–2 % одного ядра; при интервале 5 минут — ~4–6 %.
- **Zabbix proxies**: при парке от сотен хостов ставить proxy в сегменте, чтобы изолировать опросы и не гонять JSON через WAN; макросы интервалов можно переопределять на уровне proxy/хоста.
- **Узел Zabbix**: 131 dependent item на хост (шаблонных, 1.1.1; в 1.0.3 — 125) + обнаруженные LLD-items масштабируются с числом дисков/вентиляторов/GPU/модулей RAM (на stand-01 — 189, на stand-02 — 135). Для сотен хостов заранее оценить объём истории: State-метрики 7d/7d, идентификаторы 1d/0, Inventory 1d/0. При необходимости уменьшить историю для «шумных» метрик (`cpu.clock`, `disk.read_bps`, `disk.write_bps`) на уровне шаблона.
- **Массовое обновление**: менять шаблоны только in-place импортом (стабильные UUID) — полный `build_template.ps1` пересоздаёт шаблоны и снимает привязку; для тысяч хостов это недопустимо в рабочее время. Скрипт `build_template.ps1 -InPlace` после импорта сам удаляет дубли обычных триггеров и прототипов (в 1.0.3 так убирался старый триггер «вентилятор CPU не вращается»); вручную удалять имеет смысл только при импорте без скрипта.
- **Ресурсы хоста приложения**: служба — один процесс, ~10–20 МБ памяти (в 1.1.x — self-contained .NET 10); коллектор запускается как дочерний процесс на 11–18 с и завершается. Накопитель: два JSON (~23 КБ) + логи с ротацией 5 МБ × 2 + встроенные `tools\pawnio\PawnIO_setup.exe` (3,4 МБ) и `tools\smartctl\smartctl.exe` (1,2 МБ). В 1.1.x к этому добавляются размеры single-file бинарников (~39 МБ `hwcollector.exe`, ~38 МБ служба/установщик) в `TargetRoot`.
- **Ограничение по числу сборок**: глобальный мьютекс `Global\HwCollectorCollect` (fallback `Local\`) не даёт двум запускам идти одновременно; при частых ручных запусках и коротком интервале возможны пропуски циклов — это штатное поведение (следующий цикл по расписанию).
- **smartctl не нагружает систему по умолчанию**: при `SmartCtlOnlyIfNeeded=true` он запускается только для дисков, не покрытых нативными источниками (на стендах 0 запусков, в логе — `DEBUG: smartctl skipped: native SMART coverage ...`).

## 3. Развёртывание на парк

- **Тихая установка**: `.\HwCollector-Setup-1.1.1.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12` (для 1.0.3 — `HwCollector-Setup-1.0.3.exe`; в MSI — `msiexec /i HwCollector-1.1.1-x64.msi /qn`) — код возврата 0/1, `-NoPause` обязателен для GPO/SCCM/Intune. Флаги `-SkipPawnIO` и `-SkipSmartCtl` позволяют отказаться от установки драйвера PawnIO или раскладки `smartctl.exe` (например, если драйвер уже распространяется отдельно).
- **Каталог установки только ASCII**: `-TargetRoot C:\ProgramData\HWCollector` (по умолчанию). Кириллица в пути ломает загрузку `LibreHardwareMonitorLib.dll` (`0x80131515`); сам setup exe также запускать из ASCII-каталога (`C:\Dist`).
- **GPO/SCCM/Intune**: запуск от `SYSTEM` (LocalSystem) допустим; установщик создаёт службу `Automatic`, firewall-правило и UserParameter, перезапускает `Zabbix Agent 2`, устанавливает/запускает драйвер PawnIO (`PawnIO_setup.exe -install -silent`) и раскладывает `smartctl.exe`. Для нестандартных имён агента — `-AgentServiceName`, `-AgentConfDir`, для отключения интеграции с агентом — `-SkipAgent`. В 1.1.x для централизованной доставки есть готовый MSI (`msiexec /i ... /qn`) и Intune `.intunewin` — раздел 9 [02-installation.md](02-installation.md).
- **Обновление**: тот же setup exe поверх — пользовательские значения `config\hwcollector.json` сохраняются (кроме выравниваемых `LhmLibraryPath`, `SmartCtlPath`, `Service.*`), legacy-файлы 1.0.1 удаляются; при обновлении с 1.0.2 на stand-01 полная установка заняла ~52 с и не требовала перезагрузки.
- **Удаление**: `-Uninstall` (данные сохранить) или `-Uninstall -RemoveData` (удалить `TargetRoot`). Драйвер PawnIO, установленный в систему, автоматически не удаляется; шаблоны Zabbix и firewall-правило — тоже.
- **Ограничения прав**: установка и удаление требуют локального администратора (или `SYSTEM`); коллектор работает от `LocalSystem`, чтобы иметь доступ к сенсорам и SMART.
- **Контроль массовой раскатки**: проверять оба JSON (`schema=2`, `mode`, `platform.kind`, `collector.version = 1.1.1`, в 1.1.0 — `1.1.0`, в 1.0.3 — `1.0.3`), `Get-Service HwCollector, PawnIO`, наличие обоих шаблонов через `host.get` и число ошибок items (`item.get` с `error != ""`). Удалённые хосты выявляются по `nodata` на `hwmetrics.collected_at`/`hwmetrics.inv.collected_at`.

## 4. Ограничения (1.0.3 и 1.1.x)

- **Windows только** (x64). В 1.0.3 требовался системный Windows PowerShell 5.1 (ps2exe); в 1.1.x PowerShell на целевом ПК не нужен (single-file self-contained .NET 10). Linux/macOS не поддерживаются.
- **LibreHardwareMonitorLib 0.9.6 + драйвер PawnIO** — единственный источник части сенсоров (VRM, чипсет, температуры и напряжения платы, вентиляторы SuperIO/EC, NVMe). Без запущенной службы PawnIO LHM не отдаёт hardware `Motherboard`, и `cooling`/`voltages` остаются пустыми. Новые чипсеты и нестандартные SuperIO могут не отдавать часть сенсоров. Путь к DLL должен быть без кириллицы.
- **Матрица платформ**: Intel LGA1156 (1-е поколение Core i) и новее поддерживаются полностью; LGA775 (Core 2) — частично (список чипсетов 945G…X48, ICH7…ICH10; отдельные платы могут не отдавать сенсоры SuperIO/ACPI). Ноутбуки HP, тонкие клиенты HP t520/t540 и другие t###, неттопы HP ProDesk/EliteDesk Mini — поддерживаются; для этих классов (`laptop`/`thin_client`/`mini_pc`) простые имена `Fan`/`System` классифицируются как CPU-вентилятор. Платформы с нестандартными именами сенсоров могут получить `cpu_fan_present = false`.
- **smartctl.exe и nvidia-smi.exe**: `smartctl.exe` 7.5 входит в поставку, но при `SmartCtlOnlyIfNeeded=true` запускается только при неполном покрытии нативными источниками (ATA WMI, LHM NVMe, `Get-StorageReliabilityCounter`). `nvidia-smi.exe` по-прежнему опционален — без него часть данных NVIDIA GPU (температура памяти/хотспот, обороты) может быть пустой.
- **Определение чипсета и платформы — эвристика**: `chipset_source = pnp` / `pnp_name` / `board_model` / `none`; для неизвестных кодов возможен `Unknown`, для нестандартных корпусов — `unknown`/`low`. Поле `platform.confidence` показывает достоверность.
- **`null` в JSON**: Zabbix не умеет отличать «нет данных» от нуля, поэтому числовые items получают `0`, строковые — `''`, булевы — `0`/`1`. Пороговые триггеры используют `last()`/`avg(...,#3)`, чтобы не ловить одиночные провалы; «нет сенсора» и «ноль» по значению неразличимы — ориентируйтесь на `summary.issues`/`issues[]` и `platform`/`motherboard.chipset_source`. Симптом «нет сенсора» vs «0 об/мин» для CPU-вентилятора различается через `cooling.cpu_fan_present`; для помпы — через `pump_present` (пустой разъём не даёт `true`).
- **Master-items без истории** (`history=0`): их `lastclock` может быть `0`, свежесть проверяется только по dependent `collected_at`.
- **Кириллица в отображаемых именах допустима**, но в путях и ключах — только ASCII/латиница: ключи `hwmetrics.*` и LLD-макросы безопасны, пути установки — нет; setup exe тоже запускать из ASCII-каталога.
- **Драйвер GPU:** при базовом драйвере Майкрософт (`driver_kind = basic`, `driver_state = basic`, триггер «GPU работает на базовом драйвере Майкрософт») карта остаётся в `gpus[]`, но датчики GPU (температура, загрузка, VRAM) недоступны (`null` → `0`); нужен драйвер производителя Intel/AMD/NVIDIA. В Inventory — `driver_provider`/`driver_inf` для диагностики.
- **Антивирусы/EDR** могут не любить неподписанные exe: в 1.0.3 — эвристика упаковки ps2exe, в 1.1.x — неподписанные single-file .NET-бинарники и установка драйвера PawnIO. Подпись Authenticode — обязательное требование релиза 1.1.x; рекомендации по исключениям — в плане ниже.
- **Число GPU/дисков/вентиляторов** ограничено только масштабированием LLD; нестандартные сенсоры (частотные, водяные, внешние контроллеры) могут не попасть в `fan_map`/`storage_map`.
- **Один пользовательский шаблон на хост-парк**: различающиеся пороги задаются макросами на уровне хоста/группы; автоматической генерации порогов по модели пока нет.
- **Zabbix 7.0 / 7.4**: закрыто в 1.1.x — шаблоны собираются из одного источника для 7.0/7.4/8.0 (6 YAML в `deploy\` и `dist\`); импорт проверен на 7.4 и 8.0, для 7.0 живого стенда нет (только генерация и статическая проверка).

## 5. План развития

> Актуальный согласованный план по версиям — в
> [07-development-plan.md](07-development-plan.md). Раздел ниже сохранён как
> исходные предложения и ограничения 1.0.3.

### Предложения 1.0.4+ (исходный список 1.0.3; часть закрыта в 1.1.0)

- **Подписание exe (Authenticode)**: сертификат OV/EV Code Signing, timestamping (RFC 3161), подпись `hwcollector.exe`, `hwcollector-service.exe`, `install.exe`, `uninstall.exe` и `HwCollector-Setup-*.exe`.
- **Совместимость с антивирусами/EDR**: публикация Publisher-сертификата и правил allow-list для GPO/Intune/AppLocker/WDAC, минимальные исключения (после пилота) для `C:\ProgramData\HWCollector`, проверка на пилотной группе, отправка exe в Microsoft и вендорам EDR для анализа; для PawnIO — проверка политик загрузки драйверов (WDAC/HVCI) и подписанного установщика `PawnIO_setup.exe`.
- **Доставка без опроса**: отправка JSON через Zabbix trapper/HTTP item как альтернатива пассивным UserParameter (для хостов за NAT и без прокси).
- **Новые сенсоры**: частоты PCIe/шина, напряжение батареи UPS, температуры NVMe-контроллера, счётчики Ethernet (ошибки/скорость линка), дополнительные сенсоры SuperIO для LGA775 — по мере востребованности.
- **Ресурс SATA/NVMe**: единая формула остаточного ресурса по универсальным атрибутам (сейчас часть атрибутов только в `smart`; для SATA без `smartctl` доступны 9 атрибутов ATA WMI).
- **Логи и наблюдаемость**: ротация и сжатие логов, запись службы в журнал событий Windows.
- **Упаковка**: MSI и Intune Win32-приложение — сделано в 1.1.0 (`HwCollector-1.1.0-x64.msi`, `HwCollector-1.1.0-x64.intunewin`, WiX 5.0.2, `tests\build_msi.ps1` / `tests\build_intune.ps1`); остаётся проверка сценария `-SkipPawnIO`/`SKIPPAWNIO=1` при централизованной доставке драйвера.

### 2.0 (долгосрочно)

- Кроссплатформенный коллектор (Linux: `hwmon`, `smartctl`, `dmidecode`, `nvml`) с той же схемой `schema=2` и теми же шаблонами.
- Централизованная конфигурация коллектора (файл с сервера/proxy) вместо локального `hwcollector.json`.
- Автоматический подбор порогов по модели/классу оборудования (с использованием `platform.kind`) и «дневной/ночной» профиль интервалов.
- Увеличение состава Inventory: сетевые карты (MAC, PCI ID), BIOS/UEFI Secure Boot, TPM, лицензии ОС — с шаблонными триггерами замены.

## 6. История версий

Краткая сводка:

| Версия | Ключевые изменения |
|---|---|
| 1.1.1 | Определение драйвера GPU по `Win32_PnPSignedDriver`: `driver_kind` (`vendor`/`basic`/`remote`/`unknown`), `driver_state`, `basic_driver_count`/`vendor_driver_count`, `basic_driver`/`name_canonical`, issue `gpu_basic_driver`, триггер «GPU работает на базовом драйвере Майкрософт», метрики и LLD-прототипы State/Inventory; базовый адаптер Microsoft больше не отбрасывается (`gpus.count = 1`), хеши по `name_canonical` |
| 1.1.0 | C#/.NET 10 LTS (single-file exe, PowerShell на целевом ПК не нужен), MSI (WiX 5.0.2) и Intune `.intunewin`, major upgrade с ProductCode из версии, шаблоны Zabbix 7.0/7.4/8.0 из одного источника, golden-гейт эквивалентности 1.0.3 → 1.1, контракт 1.0.3 сохранён |
| 1.0.3 | Матрица платформ (`platform.*`, чипсет Intel LGA775+/AMD), встроенные PawnIO и smartctl.exe, `smartctl` только при неполном покрытии (`SmartCtlOnlyIfNeeded`), исправление ложного триггера CPU-вентилятора (`cpu_fan_present`), уточнение СЖО/сенсоров/напряжений, DDR3L и `voltage_v`, State 77 / Inventory 48 items, 314/260 items на стендах |
| 1.0.2 | Служба Windows, два JSON (`hw_state.json`, `hw_inventory.json`), два шаблона Zabbix (State/Inventory), `schema=2`, хеши и триггеры замены |
| 1.0.1 | Один JSON (`hw_metrics.json`, `schema=1`), один шаблон `HwCollector Hardware Metrics`, планировщик задач |
| 1.0.0 | Первый рабочий выпуск (PowerShell-скрипты, планировщик задач) |

Полная история изменений — [CHANGELOG.md](../CHANGELOG.md). Документация — [docs/README.md](README.md).
