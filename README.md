# HwCollector 1.1.0

Универсальная Windows-утилита для Zabbix: мониторинг состояния оборудования
(температуры, напряжения, загрузка, вентиляторы, модели узлов, SMART) и
инвентаризация комплектующих (S/N, P/N, артикулы, прошивки, UUID/CPUID) с
контролем замены деталей. Все отображаемые наименования items, LLD-правил и
триггеров в шаблонах — на русском языке.

- **Фоновая служба Windows** `HwCollector` (`hwcollector-service.exe`):
  автоматический запуск, без планировщика задач. Два независимых расписания:
  состояние каждые 15 минут, инвентаризация каждые 12 часов (настраиваются).
- **Два независимых JSON** (`schema=2`): `out\hw_state.json` — переменные метрики
  и модели узлов; `out\hw_inventory.json` — S/N, P/N, артикулы, прошивки и
  8-символьные SHA-256-хеши конфигурации. В обоих документах есть профиль
  платформы `platform` (класс, достоверность, тип корпуса SMBIOS).
- **Два шаблона Zabbix 7.0 / 7.4 / 8.0** (один источник, шесть YAML в поставке):
  - `HwCollector Hardware State` — 77 item (master + 76), 20 триггеров,
    8 LLD-правил, 41 прототип items, 21 прототип триггеров, 22 макроса;
  - `HwCollector Hardware Inventory` — 48 item (master + 47), 20 триггеров,
    3 LLD-правила, 36 прототипов items, 8 прототипов триггеров, 3 макроса.
- **Матрица платформ:** Intel Core i с 1-го поколения (LGA1156) и новее —
  полностью; LGA775 — частично; ноутбуки HP, тонкие клиенты HP t520/t540,
  неттопы HP ProDesk/EliteDesk mini 6–10 поколений. Определяются классы
  `thin_client`, `laptop`, `mini_pc`, `server`, `desktop`, `unknown`.
- **Драйвер PawnIO и smartmontools 7.5 в поставке:** установщик ставит
  подписанный драйвер PawnIO (`tools\pawnio\PawnIO_setup.exe`) — без него
  LibreHardwareMonitor 0.9.6 не отдаёт сенсоры платы (вентиляторы, напряжения,
  температуры); `smartctl.exe` (`tools\smartctl\smartctl.exe`) запускается
  только если нативные источники SMART не покрывают все диски
  (`SmartCtlOnlyIfNeeded=true`).
- **UserParameter Zabbix Agent 2**:
  `hwmetrics.state.get` → `hwcollector.exe -Mode GetState`,
  `hwmetrics.inventory.get` → `hwcollector.exe -Mode GetInventory`.
  Оба читают только готовый кэш и никогда не запускают сбор.
- **Триггеры замены комплектующих** по изменению хешей и идентификаторов
  (`change()<>0`), общие триггеры замены RAM/GPU/дисков, пороговые триггеры
  состояния и контроль устаревания/отсутствия данных.
- **Поставка 1.1.0 (.NET 10):** single-file `.exe` на C#/.NET 10 LTS —
  `hwcollector.exe`, `hwcollector-service.exe`, `hwcollector-setup.exe`;
  единый установочный пакет `HwCollector-Setup-1.1.0.exe` (108 814 378 Б),
  MSI-пакет `HwCollector-1.1.0-x64.msi` (107 212 800 Б, WiX 5.0.2) и
  Intune Win32-пакет `HwCollector-1.1.0-x64.intunewin` (101 997 319 Б).
  Внешний контракт 1.0.3 сохранён: `schema=2`, ключи `hwmetrics.*` /
  `hwmetrics.inv.*`, имена параметров установки, служба `HwCollector`,
  каталог `C:\ProgramData\HWCollector`; эквивалентность подтверждена
  golden-компаратором.

## Быстрый старт

1. Скачать пакет 1.1.0 со страницы **GitHub Releases** (артефакты сборки не
   хранятся в git; локальная сборка создаёт их в `dist\`) и скопировать его в
   ASCII-путь (например, `C:\Dist`):

   | Пакет | Когда использовать |
   |---|---|
   | `HwCollector-1.1.0-x64.msi` | SCCM, Intune, GPO — централизованная доставка |
   | `HwCollector-1.1.0-x64.intunewin` | Intune Win32 app (внутри тот же MSI) |
   | `HwCollector-Setup-1.1.0.exe` | ручная установка и удаление без MSI |

   Ручная установка от имени администратора:

   ```powershell
   cd C:\Dist
   .\HwCollector-Setup-1.1.0.exe
   ```

   Тихая установка и централизованное развёртывание:

   ```powershell
   # setup exe — параметры совместимы с 1.0.3
   .\HwCollector-Setup-1.1.0.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12

   # MSI (WiX 5.0.2): установка и удаление; major upgrade — тем же /i с новым MSI
   msiexec /i "HwCollector-1.1.0-x64.msi" /qn
   msiexec /x "{EA1A75FC-F6E7-315E-AC71-A341352B8C32}" /qn REMOVEDATA=1
   ```

   Правило обнаружения для Intune/SCCM: `HKLM\SOFTWARE\HwCollector\Install`,
   значение `Version` (String) = `1.1.0`; коды возврата `0`, `3010`, `1641` —
   успех. ProductCode 1.1.0 — `{EA1A75FC-F6E7-315E-AC71-A341352B8C32}`
   (выводится из версии; UpgradeCode `{2F1C8C31-9D4E-4B5F-9C2A-6B0E2E7A5D11}`
   постоянный). Подробности — раздел 9
   [docs/02-installation.md](docs/02-installation.md).

2. Импортировать в Zabbix **оба** шаблона (файлы входят в поставку и лежат в
   `C:\ProgramData\HWCollector\`; исходники — в `deploy\`):
   - `zabbix_template_hwcollector_state.yaml` → `HwCollector Hardware State`;
   - `zabbix_template_hwcollector_inventory.yaml` → `HwCollector Hardware Inventory`.

   Для Zabbix 7.4 и 7.0 используйте копии `*_7.4.yaml` и `*_7.0.yaml` — тот же
   экспорт с `version: '7.4'` / `'7.0'` в заголовке (импорт проверен на стендах
   7.4 и 8.0).
3. Привязать оба шаблона к хосту (или группе хостов) с интерфейсом Zabbix agent,
   указывающим на этот ПК.
4. Проверить `Latest data` по ключам `hwmetrics.state.get`,
   `hwmetrics.inventory.get` и зависимым items `hwmetrics.*` / `hwmetrics.inv.*`.

Установщик (его вызывают все три пакета) создаёт службу `HwCollector`
(автозапуск, `LocalSystem`, перезапуск при сбое), раскладывает
`tools\pawnio\PawnIO_setup.exe` и `tools\smartctl\smartctl.exe`, устанавливает и
запускает драйвер PawnIO, если служба `PawnIO` ещё не Running, прописывает оба
UserParameter, перезапускает Zabbix Agent 2, выполняет самопроверку обоих ключей
и дожидается первых файлов `out\hw_state.json` и `out\hw_inventory.json`.

Обновление и миграция:

- **с 1.0.3:** запустить пакет 1.1.0 (MSI — `msiexec /i`, либо setup exe) —
  служба останавливается, файлы обновляются, `config\hwcollector.json`
  сохраняется; `hwmetrics.conf` удаляется только если ссылается на коллектор
  этого каталога;
- **шаблоны:** in-place импортом `tools\template_source.json`
  (`tests\build_template.ps1 -InPlace`), который автоматически удаляет дубли
  триггеров и прототипов;
- **с 1.0.2 и ранее:** старый триггер «вентилятор CPU не вращается» (без
  `cpu_fan_present`) удаляется скриптом `-InPlace`; с 1.0.1 дополнительно
  отвязать/удалить шаблон `HwCollector Hardware Metrics` — legacy-задача,
  старый шаблон на диске, каталог `src` и кэш `out\hw_metrics.json` удаляются
  установщиком автоматически.

## Интервалы и макросы

Расписание задаётся в `config\hwcollector.json` (`Service.StateIntervalMinutes=15`,
`Service.InventoryIntervalHours=12`, `Service.StartupDelaySeconds=3`) и
параметрами установщика `-StateIntervalMinutes` / `-InventoryIntervalHours`.
В Zabbix интервалы опроса master-items и контроль устаревания настраиваются
макросами шаблонов:

| Шаблон | Макрос | По умолчанию | Смысл |
|---|---|---|---|
| State | `{$HW.STATE.INTERVAL}` | `15m` | опрос `hwmetrics.state.get` |
| State | `{$HW.STATE.NODATA.PERIOD}` | `45m` | период `nodata()` (3 интервала) |
| State | `{$HW.STATE.DATA.AGE.MAX}` | `1800` | допустимый возраст state-снимка, с |
| Inventory | `{$HW.INVENTORY.INTERVAL}` | `12h` | опрос `hwmetrics.inventory.get` |
| Inventory | `{$HW.INVENTORY.NODATA.PERIOD}` | `26h` | период `nodata()` (интервал 12h с запасом) |
| Inventory | `{$HW.INVENTORY.DATA.AGE.MAX}` | `129600` | допустимый возраст inventory-снимка, с (36 ч) |

При изменении интервалов согласуйте параметры установки, `config\hwcollector.json`
и макросы обоих шаблонов на хосте. Подробные профили нагрузки, proxies и
централизованное развёртывание — в [docs/06-roadmap.md](docs/06-roadmap.md).

## Документация

Полный комплект — в [docs/README.md](docs/README.md):

- [Архитектура](docs/01-architecture.md)
- [Установка и настройка](docs/02-installation.md)
- [Каталог метрик](docs/03-metrics.md)
- [Шаблоны, макросы и триггеры](docs/04-zabbix-template.md)
- [Эксплуатация и диагностика](docs/05-operations.md)
- [Масштабирование, ограничения и план развития](docs/06-roadmap.md)
- [Согласованный план развития после 1.0.3](docs/07-development-plan.md) — 1.1 закрыта, план 1.2
- [История версий (CHANGELOG)](CHANGELOG.md) — для GitHub Releases и сравнения тегов
- [Презентация проекта](presentation/HwCollector-1.1.0.pdf) — слайды о работе
  утилиты, матрице платформ, двух контурах сбора, метриках, шаблонах и мониторинге в Zabbix.

## Версии

### 1.1.0 (2026-12-24)

- **C#/.NET 10 LTS:** коллектор, CLI, служба Windows и установщик переписаны на
  .NET 10 (single-file, self-contained) — `hwcollector.exe`,
  `hwcollector-service.exe`, `hwcollector-setup.exe`. PowerShell 5.1 на целевом
  ПК не требуется. Внешний контракт 1.0.3 сохранён (`schema=2`, ключи
  `hwmetrics.*` / `hwmetrics.inv.*`, режимы, `config\hwcollector.json`, служба
  `HwCollector`, `C:\ProgramData\HWCollector`); эквивалентность подтверждена
  golden-гейтом (`tests\compare_golden.py`: 9 артефактов, 0 расхождений).
- **Корпоративная доставка:** `HwCollector-Setup-1.1.0.exe`, MSI
  `HwCollector-1.1.0-x64.msi` (WiX 5.0.2) и Intune Win32
  `HwCollector-1.1.0-x64.intunewin`. ProductCode выводится из версии
  (`tests\msi_common.ps1`), UpgradeCode постоянный — major upgrade 1.1.0 → 1.1.1
  проверен на изолированном каталоге: один продукт, `config\hwcollector.json` и
  `out\` сохранены.
- **Шаблоны Zabbix 7.0 / 7.4 / 8.0** из одного источника (6 YAML в `deploy\` и
  `dist\`); импорт проверен на стендах 7.4 и 8.0, для 7.0 — генерация и
  статическая проверка. История Inventory — `1d`/`0`, in-place импорт
  автоматически удаляет дубли триггеров и прототипов.
- **Презентация:** `presentation\HwCollector-1.1.0.pdf`.

### 1.0.3 (20.12.2026)

- **Матрица платформ:** Intel Core i с 1-го поколения (LGA1156) и новее —
  полностью; LGA775 — частично; ноутбуки HP, тонкие клиенты HP t520/t540,
  неттопы HP ProDesk/EliteDesk mini 6–10 поколений. Профиль `platform` в обоих
  JSON: `kind` (`thin_client`/`laptop`/`mini_pc`/`server`/`desktop`/`unknown`),
  `confidence`, `chassis_type`, `chassis_code`, `reasons[]`.
- **PawnIO и smartmontools 7.5 в поставке:** установщик ставит подписанный
  драйвер PawnIO 2.2.0 (`-install -silent`) и раскладывает `smartctl.exe`;
  флаги `-SkipPawnIO`, `-SkipSmartCtl`. `SmartCtlOnlyIfNeeded=true` — smartctl
  запускается только если `(ataCount + lhmCount) < driveCount`.
- **Шаблон State — 77 items** (master + 76; +`platform.*` и
  `cooling.cpu_fan_present`), 20 триггеров, 8 LLD-правил, 41 прототип item,
  21 прототип триггера, 22 макроса. Inventory — 48 items (в JSON добавлен
  `platform`).
- **Исправления:** триггер «вентилятор CPU не вращается» срабатывает только при
  `cpu_fan_present=1`; `pump_present=true` только при вращающейся помпе/AIO;
  сенсоры платы читаются и из `EmbeddedController`; для laptop/thin_client/mini_pc
  вентиляторы `Fan`/`Fan #N`/`System`/`Cooling Fan`/`Processor Fan` относятся к
  `cpu`; DDR3 при 1.2–1.45 В → `DDR3L`; расширенная карта типов памяти; исправлены
  смещения SMBIOS type 3; `Get-HwChipset` покрывает Intel 5–300 серий, legacy
  Intel/AMD и источники `pnp`/`pnp_name`/`board_model`.
- **Поставка:** `HwCollector-Setup-1.0.3.exe` 6 182 912 Б, SHA256
  `6803A7645A6F628E6775C8BCA18BB6A856FA7722D63676B78F8091CDF7EB93DA`;
  `hwcollector.exe` 210 432 Б, `hwcollector-service.exe` 12 800 Б.
- **Приёмка:** `stand-01` — 314 items `hwmetrics.*` (125 шаблонных + 189 LLD),
  109 триггеров HwCollector (40 обычных + 69 LLD), всего на хосте 118
  триггеров, 0 unsupported/ошибок, 0 PROBLEM; `stand-02` — 260 items
  (125 + 135), 79 триггеров (40 + 39), 0 ошибок, 0 PROBLEM.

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

## Состав

```
.gitignore  исключает локальные артефакты: dist\, build\, logs\, out\, golden\
src\        исходные PowerShell-модули коллектора и HwCollectorService.cs
deploy\     исходные install/uninstall/setup и канонические YAML обоих шаблонов
tests\      build_exe.ps1, build_template.ps1, verify_checksums.ps1, инструменты
            golden JSON (capture_golden.ps1, compare_golden.py, anonymize_golden.py,
            test_golden_tools.py), fixtures\golden\sample\ и отладочные скрипты
docs\       документация
presentation\ презентация HwCollector-1.1.0.pdf и материалы
tools\      LibreHardwareMonitor runtime, template_source.json, pawnio\, smartctl\,
            downloads\ (дистрибутивы-источники PawnIO и smartmontools 7.5),
            checksums.sha256 (SHA256-манифест сторонних бинарников)
config\     конфигурация по умолчанию
```

## Требования

Windows 10/11 или Windows Server (x64) с компонентом Windows PowerShell 5.1,
права администратора, Zabbix 8.0, Zabbix Agent 2, TCP 10050. Каталог установки —
без кириллицы (`C:\ProgramData\HWCollector`); setup exe также запускается из
ASCII-пути. Для сенсоров платы (вентиляторы, напряжения, температуры SuperIO)
требуется драйвер PawnIO — установщик ставит его автоматически из поставки.

## Совместимость

Шаблоны собраны под Zabbix 8.0. `smartctl.exe` входит в поставку с 1.0.3, но в
сборе опционален: при полном покрытии дисков нативными источниками (ATA WMI
SMART + LHM NVMe) он не запускается (`SmartCtlOnlyIfNeeded=true`); без него
работают нативный ATA SMART, LHM NVMe и `Get-StorageReliabilityCounter`. Полный
запуск `tests\build_template.ps1` пересоздаёт шаблоны с новыми templateid и
отвязывает хосты; для обновления уже привязанных шаблонов используйте in-place
импорт из `tools\template_source.json` по стабильным UUID (автоматически, с
очисткой дублей триггеров: `tests\build_template.ps1 -InPlace`). Артефакты
сборки (`dist\`, `build\`, `logs\`) в git не отслеживаются и публикуются в
GitHub Releases. Целостность сторонних бинарников проверяется по
`tools\checksums.sha256` (`tests\verify_checksums.ps1`, `tests\build_exe.ps1` и
`deploy\install.ps1`). Подписание exe и совместимость с AV/EDR описаны в
[docs/06-roadmap.md](docs/06-roadmap.md);
подробности по шаблонам — в [docs/04-zabbix-template.md](docs/04-zabbix-template.md).
