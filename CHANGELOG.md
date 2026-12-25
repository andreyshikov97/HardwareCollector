# История версий HwCollector

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/), нумерация версий — по [Semantic Versioning](https://semver.org/lang/ru/). Файл рассчитан на GitHub: используется для описаний Releases и сравнения тегов.

| Версия | Дата | Кратко |
|---|---|---|
| 1.1.1 | 2026-12-25 | Драйвер GPU: распознавание базового адаптера Microsoft vs драйвера производителя, метрики и триггер в Zabbix |
| 1.1.0 | 2026-12-24 | C#/.NET 10, MSI/Intune, major upgrade, шаблоны 7.0/7.4/8.0, golden-гейт |
| 1.0.3 | 2026-12-20 | Матрица платформ, профиль `platform`, PawnIO и smartmontools 7.5 в поставке, исправления охлаждения и чипсетов |
| 1.0.2 | 2026-12-19 | Служба Windows, два JSON (`hw_state.json`, `hw_inventory.json`), два шаблона Zabbix 8.0 |
| 1.0.1 | 2026-12 | Один JSON (`hw_metrics.json`, `schema=1`), один шаблон, планировщик задач |
| 1.0.0 | 2026-12 | Первый рабочий выпуск (PowerShell-скрипты, планировщик задач) |

Документация: [docs/README.md](docs/README.md) · Планы и ограничения: [docs/06-roadmap.md](docs/06-roadmap.md)

## [Unreleased]

- Документация: уточнено поведение Zabbix при первом обнаружении Inventory LLD (RAM/GPU/диски) — зависимые items из прототипов получают значения только на следующем опросе master `hwmetrics.inventory.get` (до 12 ч), для немедленного заполнения нужен повторный Check now; добавлена диагностика пустых LLD-метрик и `cpu_fan_present = 0` на платах с обезличенными именами вентиляторов (`docs\02-installation.md`, `docs\04-zabbix-template.md`, `docs\05-operations.md`).

## [1.1.1] — 2026-12-25

- **Определение драйвера GPU (исправление на АРМ `7700-W5343`, ASUS H81M-K / Intel HD Graphics 4400 без драйвера Intel):**
  - классификация видеоадаптеров перенесена с локалезависимого regex по имени на `Win32_PnPSignedDriver` (`DeviceClass='DISPLAY'`, привязка по `DeviceID`/`PNPDeviceID`): `driver_kind` = `vendor` (драйвер производителя), `basic` (базовый драйвер Microsoft: INF `display.inf`/`basicdisplay.inf`/`vga.inf`/`vgasave.inf`, имя `Microsoft Basic Display Adapter`/`Standard VGA`/`Базовый видеоадаптер`/…, либо поставщик `Microsoft` с непустым INF), `remote` (RDP/Parsec/Citrix/VMware/VirtualBox/Hyper-V — по-прежнему отфильтровываются), `unknown`;
  - адаптеры на базовом драйвере Майкрософт больше **не отбрасываются**: они присутствуют в `gpus[]`/`gpu_map` (`gpus.count = 1` на АРМ), а не дают `count = 0`; добавлены поля `gpus.gpus[].driver_kind`, `basic_driver`, `name_canonical` (State и Inventory), `driver_provider`, `driver_inf` (Inventory), сводные `gpus.driver_state` (`none`/`basic`/`vendor`/`unknown`), `basic_driver_count`, `vendor_driver_count`;
  - `gpu_hash`/`config_hash` считаются по `name_canonical` (для `basic` — `"Microsoft Basic Display Adapter"`), поэтому локаль ОС и локализованное имя адаптера не меняют хеш; в `issues[]` добавлено предупреждение `gpu_basic_driver` (`"{N} GPU(s) run on the Microsoft Basic Display Adapter; the vendor graphics driver is not installed."`); ошибки WMI-сбора GPU теперь попадают в `collector.errors[]` (этап `gpu`) и `gpus.error`;
  - список заглушек фильтрации GPU дополнен `fill by oem` (C# и `src\lib\Common.ps1`);
  - шаблоны Zabbix State/Inventory (7.0/7.4/8.0): State — items `hwmetrics.gpu.driver_state` (CHAR, 1d/0 heartbeat), `hwmetrics.gpu.basic_count`, `hwmetrics.gpu.vendor_count`, прототипы LLD `driver_kind[{#GPU_ID}]`, `basic_driver[{#GPU_ID}]` (Boolean) и триггер WARNING «GPU работает на базовом драйвере Майкрософт» (`last(...hwmetrics.gpu.basic_count)>0`); Inventory — items `hwmetrics.inv.gpu.driver_state`/`basic_count`/`vendor_count`, прототипы LLD `driver_kind`, `driver_provider`, `driver_inf` (history 1d/0); итого State 80 items (79 + master), 21 триггер, 43 прототипа item; Inventory 51 items (50 + master), 20 триггеров, 39 прототипов item.
  - `tests\golden_expected_differences.json` дополнен тремя аддитивными правилами для новых полей GPU (`gpus.gpus[]`, `gpus.gpu_map`, `gpus.*`); `tests\test_dotnet_projection.ps1` передаёт `--expected`.
- **Версия 1.1.1:** обновлены `HwPowerShell.CollectorVersion`, csproj, `SetupInfo.Version`, `HwCollector.Msi.wixproj` (`ProductVersion`, ProductCode `{15189946-0E72-1A5C-A80A-4E1A31576BB3}`), `tests\build_dotnet.ps1`, `tests\build_msi.ps1`, `tests\build_intune.ps1`, описания шаблонов, документация и артефакты `HwCollector-Setup-1.1.1.exe` / `HwCollector-1.1.1-x64.msi` / `HwCollector-1.1.1-x64.intunewin`.

## [1.1.0] — 2026-12-24

- **Перевод коллектора и CLI на C#/.NET 10 (LTS, SDK 10.0.405):** новый слой `HwCollector.Core` (JSON-хелперы, проекции `schema=2`, `ProfileProjector`) и `HwCollector.Cli` (`hwcollector.exe`) повторяют семантику PowerShell 5.1 (регистронезависимые сравнения и regex, инвариантное округление, фильтрация заглушек). Контракт 1.0.3 сохранён: `schema=2`, ключи `hwmetrics.*` / `hwmetrics.inv.*`, режимы `State`/`Inventory`/`GetState`/`GetInventory` и legacy `Stdout`/`File`/`Send`/`GetCached`, `config\hwcollector.json`, каталог `C:\ProgramData\HWCollector`. Эквивалентность подтверждена golden-компаратором (`tests\compare_golden.py`): `collector.version` `1.0.3` → `1.1.0` принимается как ожидаемое отличие.
- **Служба Windows на .NET 10:** `hwcollector-service.exe` (`src\dotnet\HwCollector.Service`) сохраняет имя службы `HwCollector`, отображаемое имя, описание, расписания 15 мин / 12 ч, политику перезапуска `restart/60000` × 3 (`reset= 86400`) и журнал `logs\hwcollector-service.log`.
- **Установщик `hwcollector-setup.exe` (`src\dotnet\HwCollector.Installer`):** глаголы `install`/`prepare`/`deploy`/`configure`/`uninstall`/`uninstall-finish` и параметры, совместимые с `deploy\install.ps1` (`-TargetRoot`, `-SkipAgent`, `-SkipPawnIO`, `-SkipSmartCtl`, `-SkipServiceStart`, `-RemoveData`, `-Quiet`, `-LogPath`, формы `--long=value` / `--long:value`). Регистрация службы, слияние конфигурации, PawnIO (SHA256 + Authenticode), Zabbix UserParameter, правило брандмауэра и самопроверка ключей агента. При запуске из каталога с кириллицей выполняется саморелокация в `%TEMP%\HwCollectorSetup`; `hwmetrics.conf` при удалении снимается только если ссылается на коллектор именно этого каталога.
- **Единый установочный пакет `HwCollector-Setup-1.1.0.exe`** (108 810 794 Б; внутри `build\payload.zip` — 18 файлов / 71 МБ) собирается `tests\build_dotnet.ps1`; проверен запуск из каталога с кириллицей.
- **MSI-пакет (WiX 5.0.2):** `src\wix\HwCollector.Msi\Package.wxs` и `tests\build_msi.ps1` → `dist\HwCollector-1.1.0-x64.msi` (107 212 800 Б, SHA256 `BD826D776707EF5BC5C336AE5E39BFAB94631032F5D3EB00C750E4DE4E2D87E6`). Коллектор, служба, LHM runtime, `smartctl.exe`, PawnIO и все 6 шаблонов Zabbix упакованы в MSI; пять отложенных custom actions вызывают `hwcollector-setup.exe` (встроен как MSI `Binary`, поэтому доступен и после `RemoveFiles`). Параметры (`TARGETROOT`, `SERVICENAME`, `SKIPAGENT`, `SKIPPAWNIO`, `SKIPSMARTCTL`, `SKIPSERVICESTART`, `REMOVEDATA`, интервалы) совместимы с 1.0.3; значения установки сохраняются в `HKLM\SOFTWARE\HwCollector\Install` и читаются через `AppSearch` при удалении и обновлении. `config\hwcollector.json`, `out\` и `logs\` не принадлежат MSI — данные и конфигурация переживают upgrade и uninstall (кроме `REMOVEDATA=1`). UpgradeCode `{2F1C8C31-9D4E-4B5F-9C2A-6B0E2E7A5D11}` неизменен, ProductCode выводится из версии (`tests\msi_common.ps1`, `Get-HwMsiProductCode`: 1.1.0 → `{EA1A75FC-F6E7-315E-AC71-A341352B8C32}`) — обязательно для `MajorUpgrade Schedule="afterInstallInitialize"`. Проверено на изолированном каталоге: установка/удаление, удаление с `REMOVEDATA=1`, обновление 1.1.0 → 1.1.1 (остаётся один продукт, `config\hwcollector.json` и `out\` сохраняются, `UninstallFinishCA` старого продукта пропускается по `UPGRADINGPRODUCTCODE`, запись `Version` в реестре обновляется); живая установка 1.0.3 не затрагивается, общий `hwmetrics.conf` удаляется только если ссылается на коллектор этого каталога.
- **Централизованная доставка (Intune/SCCM):** `tests\build_intune.ps1` заворачивает MSI (или setup bundle) в `.intunewin` через `IntuneWinAppUtil.exe` 1.8.7 (хеш закреплён в `tools\checksums.sha256`); каталог-источник и копия самой утилиты размещаются в ASCII-пути `%ProgramData%\hwcollector-intune-work`, так как `IntuneWinAppUtil.exe` падает на пути с кириллицей. Проверено: `dist\HwCollector-1.1.0-x64.intunewin` (101 997 287 Б, SHA256 `EC043D35B31F3D4F4101D450E9F70295DD56206524E753F8B67D94B13021C20B`) содержит `Detection.xml` с `MsiProductCode={EA1A75FC-F6E7-315E-AC71-A341352B8C32}`, `MsiProductVersion=1.1.0` и `MsiExecutionContext=System`. Правило обнаружения — `HKLM\SOFTWARE\HwCollector\Install\Version = 1.1.0`.
- **Шаблоны Zabbix 7.0/7.4/8.0 из одного источника:** в `deploy\` и `dist\` входят 6 YAML (`zabbix_template_hwcollector_state|inventory` × 8.0 / `_7.4` / `_7.0`); импорт проверяется на стендах 7.4 и 8.0, для 7.0 — только генерация и статическая проверка.
- **Безопасность репозитория и документации:** из скриптов, `config\hwcollector.json`, документации и исходников презентации удалены внутренние IP-адреса, имена стендов, hostid/itemid, логин/пароль и bearer-токены Zabbix; `tests\build_template.ps1` и отладочные импорт-скрипты берут адрес и учётные данные из параметров/переменных окружения `ZABBIX_URL`, `ZABBIX_USER`, `ZABBIX_PASSWORD`, `ZABBIX_TOKEN`. `config\hwcollector.json`: `Zabbix.Server` заменён на нейтральный `127.0.0.1` (внутренний адрес удалён).
- **Гигиена git:** добавлен `.gitignore`; `dist\`, `build\`, `logs\` и `out\` больше не отслеживаются (локальные файлы сохранены), готовые exe/setup публикуются в GitHub Releases; устаревший `logs\hwcollect.log` удалён из индекса.
- **История Inventory-шаблона:** все items и прототипы переведены с `history: 30d` на `history: 1d` (`trends: 0`) — S/N, UUID, CPUID, P/N, прошивки и хеши не хранятся 30 дней; `change()`-триггеры сохранены. Обновлены `deploy\*_inventory.yaml`, `*_inventory_7.0.yaml` и `tools\template_source.json`.
- **In-place импорт шаблонов:** `tests\build_template.ps1 -InPlace` обновляет существующие шаблоны без удаления и автоматически удаляет дубли обычных триггеров и прототипов, оставляя объект с UUID из модели (включая старый триггер вентилятора CPU после Zabbix 8).
- **Целостность сторонних бинарников:** добавлен `tools\checksums.sha256` (LHM runtime DLL, smartctl, PawnIO и скачанные дистрибутивы) и `tests\verify_checksums.ps1`; `tests\build_exe.ps1` проверяет SHA256 перед упаковкой, `deploy\install.ps1` — SHA256 и Authenticode-подпись PawnIO перед `-install -silent`, отказываясь запускать/раскладывать непроверенные файлы.
- **Внутренний рефакторинг без изменения контракта:** SMART-записи собираются через `New-HwSmartData`; проекции State/Inventory используют общий `Select-HwFieldCollection`; запись сенсоров LHM вынесена в `Get-HwLhmHardwareRecord`/`Update-HwLhmSensorValues`; `ConvertTo-HwJson` восстанавливает обе культуры потока; удалены неиспользуемые helper-функции. Эквивалентность State/Inventory подтверждена побайтовым сравнением JSON до/после, сборка и smoke-тест (`State` + `Inventory` + геттеры) пройдены.
- **Замечания ASPM по компонентам LHM:** удалены неиспользуемые `System.Text.Json.dll` и `System.Text.Encodings.Web.dll` версии `10.0.326.7603` (CVE-2026-120796 / GHSA-cpw3-h88j-9f6x и ECHO-a934-0cf3-abf5) из `tools\lhm-runtime`, `tools\LibreHardwareMonitor`, архива `tools\downloads\LibreHardwareMonitor-0.9.6.zip`, payload и `dist\lib`. Ни одна DLL LHM на них не ссылается; снимок LHM (12 hardware, 248 сенсоров) и smoke-тест сборки без них проходят, `tools\checksums.sha256` обновлён (32 файла).
- **Начало rewrite 1.1 на .NET 10:** выбран .NET 10 LTS (SDK `10.0.405`, runtime `10.0.16`); добавлен первый слой `HwCollector.Core` — JSON-хелперы и проекции `schema=2` State/Inventory (`ProfileProjector`, перенос `src\lib\Profiles.ps1`), проверяемый golden-компаратором через `tests\test_dotnet_projection.ps1` и `tests\dotnet\ProjectionCheck` (9 артефактов, 6 362 значения, 0 расхождений). Зафиксирован урезанный LHM runtime для .NET 10 (`tools\lhm-runtime-net10`, 7 DLL из `LibreHardwareMonitor.NET.10.zip`) и проверен пробным приложением (12 hardware, 248 сенсоров); хеши добавлены в `tools\checksums.sha256` (40 файлов). Обезличивание golden-фикстур пересчитывает `inventory.*_hash`/`config_hash` из маскированных полей, чтобы не хранить реальные отпечатки.
- **Golden JSON — gate эквивалентности 1.0.3 → 1.1:** добавлены `tests\capture_golden.ps1` (снятие State, Inventory, геттеров, legacy-режимов и cache-miss fallback в локальный игнорируемый `golden\`), `tests\compare_golden.py` (нормализация изменчивых полей, проверка структуры/типов/вложенности, `schema=2`, разделения State/Inventory, `summary.issues`/`platform`/LLD-карт, allowlist ожидаемых отличий с защитой инвариантов от маскировки) и `tests\anonymize_golden.py` (детерминированное обезличивание S/N, UUID, P/N, прошивок, лицензий, имён хостов и путей). Добавлены обезличенная фикстура `tests\fixtures\golden\sample\`, пустой `tests\golden_expected_differences.json` и самопроверка `tests\test_golden_tools.py` (9 тестов); сверка 1.0.3 проверена на двух разнесённых по времени выгрузках. Порядок работы — [docs/08-golden-gate.md](docs/08-golden-gate.md).
- Направления и ограничения следующего выпуска описаны в [docs/06-roadmap.md](docs/06-roadmap.md) и [docs/07-development-plan.md](docs/07-development-plan.md).
- **Документация и презентация 1.1.0:** обновлены `README.md`, `docs\01`–`07`, `docs\README.md` (раздел 9 «Корпоративная доставка» в `02-installation.md`, раздел про C#/.NET 10 в `01-architecture.md`, шаблоны 7.0/7.4/8.0 в `04-zabbix-template.md`); презентация пересобрана — `presentation\HwCollector-1.1.0.pdf` (860 442 Б, SHA256 `01EDECE0F32E84EF3CCC2125A19F0FC1696C5EE67B836DA45CC4CD7ABADB7E37`).

## [1.0.3] — 2026-12-20

### Добавлено

- **Матрица платформ и профиль `platform`** в обоих JSON. `Get-HwPlatformProfile` (`src\lib\Providers.ps1`) определяет класс оборудования `kind` (`thin_client`, `laptop`, `mini_pc`, `server`, `desktop`, `unknown`), достоверность `confidence` (`high`, `medium`, `low`), тип корпуса SMBIOS (`chassis_type`, `chassis_code`) и причины `reasons[]`. В Inventory дополнительно выводятся `manufacturer`, `model`, `board`.
- **Поддержка платформ:** Intel Core i с 1-го поколения (LGA1156) и новее — полностью; LGA775 — частично (инвентарь, нативный SMART, чипсет; сенсоры SuperIO зависят от платы); ноутбуки HP; тонкие клиенты HP t520/t540; неттопы HP ProDesk/EliteDesk mini (Intel 6–10 поколений). Правила: тонкие клиенты (HP t###, Wyse, Futro, IGEL, Praim), ноутбуки (коды корпуса 8/9/10/14/30/31/32 или семейства notebook/elitebook/probook/thinkpad/latitude/…), mini-PC (коды 15/35, space-saving/mini pc/pizza box, NUC/optiplex micro|mff/prodesk|elitedesk mini|dm/thinkcentre tiny), серверы (коды 17/22/23/28/29, poweredge/proliant/…), десктопы (коды 3/4/6/7/13/24).
- **Разбор SMBIOS type 3 (System Enclosure):** исправлены смещения — Type `0x05 & 0x7F` (бит 7 — lock), Version `0x06`, Asset Tag `0x08`, SKU `0x09`; добавлена карта `Get-HwSmbiosChassisTypeName` (коды `0x01..0x24`, включая `Space-saving`, `Mini PC`, `Stick PC`).
- **Шаблон State:** 4 зависимых item платформы (`hwmetrics.platform.kind`, `.confidence`, `.chassis_type`, `.chassis_code`) и item `hwmetrics.cooling.cpu_fan_present`; итого **77 items** (master + 76), 20 триггеров, 8 LLD-правил, 41 прототип item, 21 прототип триггера, 22 макроса. Inventory — 48 items, 20 триггеров, 3 LLD-правила, 36 прототипов item, 8 прототипов триггеров, 3 макроса (в JSON добавлено поле `platform`).
- **`Get-HwChipset`:** добавлены Intel 5–300 серий (`H55`…`W880`), legacy Intel (`945G`…`975X`, `G31`…`X48`, `X58`/`X79`/`X99`/`X299`, `ICH7`–`ICH10`), legacy AMD (`690G`…`A88X`) и современные AMD (`A320`…`WRX90`). Источники: `pnp` (код в скобках), `pnp_name` (имя без скобок, с пропуском периферийных контроллеров), `board_model` (код в модели платы), `none`; коды сортируются по длине. Внутренняя классификация `generation` (`legacy`/`modern`/`unknown`).
- **PawnIO в составе поставки:** подписанный установщик драйвера 2.2.0 `tools\pawnio\PawnIO_setup.exe` (3 410 960 Б, SHA256 `1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032`, подпись Valid, `CN=namazso.eu`). `install.ps1` раскладывает его в `TargetRoot\tools\pawnio`, проверяет службу `PawnIO` (Running — пропуск; существует, но остановлена — `Start-Service`; иначе `PawnIO_setup.exe -install -silent -Wait` и ожидание службы до 20 с). Без драйвера LHM 0.9.6 не отдаёт сенсоры `Motherboard`/`SuperIO` (вентиляторы, напряжения, температуры платы). Флаги `-SkipPawnIO` (setup/install).
- **smartmontools 7.5 в составе поставки:** `tools\smartctl\smartctl.exe` (1 165 312 Б, SHA256 `B5DB94E5082C042BE44994B7A4FA8F7B5C8E713B2AB1C9A560D8F7A7995EA27D`, smartctl 7.5 2025-04-30 r5714, без подписи) собирается из `tools\downloads\smartmontools-7.5.win32-setup.exe` (1 508 408 Б, SHA256 `896337FCC253220614CF8CDBD5CF2321C5AA326A37A04160A672A281E6104C70`); `install.ps1` раскладывает его в `TargetRoot\tools\smartctl` и прописывает абсолютный `SmartCtlPath`. Флаг `-SkipSmartCtl`.
- **`SmartCtlOnlyIfNeeded=true`:** smartctl запускается только если нативные источники (ATA WMI SMART и LHM Storage/NVMe) не покрывают все физические диски: `(ataCount + lhmCount) < driveCount`. При полном покрытии запуск пропускается (DEBUG-запись `smartctl skipped: native SMART coverage …`). `SmartCtlPath` по умолчанию — `tools\smartctl\smartctl.exe`.
- **Память:** тип `DDR3` при `ConfiguredVoltage` 1.2–1.45 В определяется как `DDR3L`; расширена карта типов SMBIOS (`DDR2 FB-DIMM`/`FBD2`, `LPDDR2`–`LPDDR5`, `HBM`/`HBM2`/`HBM3`, `Logical non-volatile device`); `ConfiguredVoltage` сохраняется как `voltage_mv` и `voltage_v`.
- **Охлаждение и сенсоры платы:** для платформ `laptop`/`thin_client`/`mini_pc` сенсоры `Fan`/`Fan #N`/`System`/`Cooling Fan`/`Processor Fan` классифицируются как `cpu`; `pump_present=true` только при вращающейся помпе (`rpm > 0`) либо найденном AIO-устройстве при наличии сенсора помпы; сенсоры платы читаются также из `EmbeddedController`; шаблоны напряжений — `CMOS|VBat|RTC|Battery`, `^DIMM$|DRAM`, `^\+?12V$`, `^\+?5V$`, `AVCC3|3V3|3\.3V`; температур — `VRM|MOS`, `PCH|Chipset`, `^System$|^Motherboard$`, `CPU Socket`.

### Изменено

- Версия продукта, шаблонов, службы и документации — `1.0.3` (`1.0.3.0` для ps2exe-exe).
- **State-шаблон:** количество items увеличено с 72 до **77** (добавлены `platform.*` и `cooling.cpu_fan_present`); триггер «HwCollector: вентилятор CPU не вращается» получил выражение `last(...cpu_fan_present)=1 and last(...cpu_fan_rpm)<{$HW.FAN.MIN.RPM}` (из-за смены выражения Zabbix создаёт триггер заново — старый нужно удалить на хостах).
- **Поставка:** `dist\HwCollector-Setup-1.0.3.exe` 6 182 912 Б (SHA256 `6803A7645A6F628E6775C8BCA18BB6A856FA7722D63676B78F8091CDF7EB93DA`), `payload.zip` 6 152 760 Б (SHA256 `F7BC865A2CC042BCD35A6F27A9D9DDB633978DDC1F43F753AFA037B4E420872C`); `hwcollector.exe` 210 432 Б (`0525E95C713A88AB44892E1D3E90E6C23F5149E2150143D3E1A269D11DBC8B28`), `hwcollector-service.exe` 12 800 Б (`7DC383B0C3E29D2B01232058F59EDDE56AB8D752219811E78F7E6FDA2F685DE9`), `install.exe` 54 784 Б (`6A2269F164205A41FA1A6BABD1A78243A2582CCBEFE2E3DC68980AF5A69C008C`), `uninstall.exe` 30 720 Б (`6DF1A6E9232DB77B18BCBE6C274A1EC6716E99A1845D239460724FE2A7DE68B3`). В `dist\` и payload добавлены `tools\pawnio\PawnIO_setup.exe` и `tools\smartctl\smartctl.exe`.
- YAML-шаблоны пересобраны: `zabbix_template_hwcollector_state.yaml` 126 579 Б (SHA256 `1BFEEC1A105B1F3A5B8AE7D35A32DAFCF64E4B55CC6705D63E7C2538107C4F56`), `zabbix_template_hwcollector_inventory.yaml` 92 699 Б (SHA256 `9A86E44504ADA148E223F0B2CFF94F7207B073D40D7618196F6B0BB8DCF47BF3`); `tools\template_source.json` 1 088 204 Б (SHA256 `20F1704E11B22AEB5035ADB359AC9478FB0596FF1A1ECF05CB00D2CC2D63885A`).
- `config\hwcollector.json`: `SmartCtlPath` = `tools\smartctl\smartctl.exe`, добавлен `SmartCtlOnlyIfNeeded=true`; установленный конфиг на стенде (1 284 Б) содержит абсолютный `SmartCtlPath`.
- `install.ps1`/`setup.ps1`: новые флаги `-SkipPawnIO`, `-SkipSmartCtl`; `uninstall.ps1` — версия 1.0.3 (драйвер PawnIO, установленный в системе, не удаляется).

### Исправлено

- **Ложный триггер «вентилятор CPU не вращается»** на платах и устройствах без сенсора CPU-вентилятора: `hwmetrics.cooling.cpu_fan_present` = 1 только при наличии правдоподобного сенсора типа `cpu`; если такого сенсора нет — 0 и триггер не срабатывает (`stand-02`: `cpu_fan_present=0`, 5 вентиляторов, работает один `fan_2` 1029 об/мин, PROBLEM = 0).
- **`pump_present` на пустом разъёме помпы:** раньше любой сенсор `Pump` давал `true`; теперь — только при `rpm > 0` или AIO-устройстве при наличии сенсора помпы (`stand-01`: `pump_present=0`, `liquid_present=0`).
- **Пустые `cooling`/`voltages` без драйвера PawnIO:** на `stand-02` до установки PawnIO сенсоры `Motherboard` отсутствовали; после установки драйвера появились вентиляторы, напряжения (CMOS 3.296 В, Vcore 1.066 В, 3V3 3.328 В) и температура CPU 42 °C.
- **Смещения SMBIOS type 3:** корректно читаются тип корпуса, версия, asset tag и SKU; профиль платформы опирается на исправленный код корпуса.
- **Определение чипсета:** исправлены и расширены эвристики (`stand-01` — `Intel Z690`, источник `pnp`; `stand-02` — `Intel H77`, источник `board_model` по `P8H77-M PRO`).

### Миграция с 1.0.2

1. Запустить `HwCollector-Setup-1.0.3.exe` поверх установленной 1.0.2 из ASCII-пути (например, `C:\Dist`): установщик обновит exe, разложит `tools\pawnio` и `tools\smartctl`, установит/запустит драйвер PawnIO, выровняет `SmartCtlPath`, обновит YAML на диске. Пользовательские значения `config\hwcollector.json` сохраняются.
2. Импортировать `tools\template_source.json` in-place через `configuration.import` (`updateExisting=true`) и экспортировать YAML; шаблон State получит 5 новых items (77 вместо 72), а триггер «вентилятор CPU не вращается» будет создан заново с новым `triggerid`.
3. На хостах, где шаблон уже был привязан, удалить старый триггер «HwCollector: вентилятор CPU не вращается» с прежним выражением (без `cpu_fan_present`), оставив новый; проверить отсутствие дублей LLD-триггеров.
4. Проверить в `Latest data`: `hwmetrics.collector.version = 1.0.3`, `hwmetrics.platform.kind/confidence/chassis_type/chassis_code`, `hwmetrics.cooling.cpu_fan_present`, `hwmetrics.board.chipset`, статус службы `PawnIO`.
5. Контрольные числа приёмки 1.0.3: `stand-01` — 314 items `hwmetrics.*` (125 шаблонных + 189 обнаруженных: 107 State + 82 Inventory), 109 триггеров HwCollector (40 обычных + 69 LLD: 50 State + 19 Inventory), 0 unsupported/ошибок, 0 PROBLEM; `stand-02` — 260 items (125 + 135: 65 State + 70 Inventory), 79 триггеров (40 + 39: 23 State + 16 Inventory), 0 ошибок, 0 PROBLEM.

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
