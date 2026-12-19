# HwCollector 1.0.2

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
  8-символьные SHA-256-хеши конфигурации.
- **Два шаблона Zabbix 8.0**:
  - `HwCollector Hardware State` — 72 item (master + 71), 20 триггеров,
    8 LLD-правил, 41 прототип items, 21 прототип триггеров, 22 макроса;
  - `HwCollector Hardware Inventory` — 48 item (master + 47), 20 триггеров,
    3 LLD-правила, 36 прототипов items, 8 прототипов триггеров, 3 макроса.
- **UserParameter Zabbix Agent 2**:
  `hwmetrics.state.get` → `hwcollector.exe -Mode GetState`,
  `hwmetrics.inventory.get` → `hwcollector.exe -Mode GetInventory`.
  Оба читают только готовый кэш и никогда не запускают сбор.
- **Триггеры замены комплектующих** по изменению хешей и идентификаторов
  (`change()<>0`), общие триггеры замены RAM/GPU/дисков, пороговые триггеры
  состояния и контроль устаревания/отсутствия данных.
- **Поставка 1.0.2** — скомпилированные `.exe`: `hwcollector.exe`,
  `hwcollector-service.exe`, `install.exe`, `uninstall.exe` и единый установочный
  пакет `HwCollector-Setup-1.0.2.exe`.

## Быстрый старт

1. Скопировать на целевой ПК `dist\HwCollector-Setup-1.0.2.exe` и запустить его
   от имени администратора:

   ```powershell
   cd dist
   .\HwCollector-Setup-1.0.2.exe
   ```

   Для автоматического развёртывания без диалогов:

   ```powershell
   .\HwCollector-Setup-1.0.2.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12
   ```

2. Импортировать в Zabbix 8.0 **оба** шаблона (они устанавливаются в
   `C:\ProgramData\HWCollector\` и лежат в `dist\`):
   - `zabbix_template_hwcollector_state.yaml` → `HwCollector Hardware State`;
   - `zabbix_template_hwcollector_inventory.yaml` → `HwCollector Hardware Inventory`.
3. Привязать оба шаблона к хосту (или группе хостов) с интерфейсом Zabbix agent,
   указывающим на этот ПК.
4. Проверить `Latest data` по ключам `hwmetrics.state.get`,
   `hwmetrics.inventory.get` и зависимым items `hwmetrics.*` / `hwmetrics.inv.*`.

Установщик создаёт службу `HwCollector` (автозапуск, `LocalSystem`, перезапуск
при сбое), прописывает оба UserParameter, перезапускает Zabbix Agent 2,
выполняет самопроверку обоих ключей и дожидается первых файлов
`out\hw_state.json` и `out\hw_inventory.json`. При обновлении с 1.0.1 старые
задача `HWCollector`, шаблон `zabbix_template_hwcollector.yaml` и кэш
`out\hw_metrics.json` удаляются; старый шаблон `HwCollector Hardware Metrics`
нужно отвязать/удалить в Zabbix вручную.

## Интервалы и макросы

Расписание задаётся в `config\hwcollector.json` (`Service.StateIntervalMinutes=15`,
`Service.InventoryIntervalHours=12`, `Service.StartupDelaySeconds=3`) и
параметрами установщика `-StateIntervalMinutes` / `-InventoryIntervalHours`.
В Zabbix интервалы опроса master-items и контроль устаревания настраиваются
макросами шаблонов:

| Шаблон | Макрос | По умолчанию | Смысл |
|---|---|---|---|
| State | `{$HW.STATE.INTERVAL}` | `15m` | опрос `hwmetrics.state.get` |
| State | `{$HW.NODATA.PERIOD}` | `45m` | период `nodata()` (3 интервала) |
| State | `{$HW.DATA.AGE.MAX}` | `1800` | допустимый возраст state-снимка, с |
| Inventory | `{$HW.INVENTORY.INTERVAL}` | `12h` | опрос `hwmetrics.inventory.get` |
| Inventory | `{$HW.NODATA.PERIOD}` | `26h` | период `nodata()` (интервал 12h с запасом) |
| Inventory | `{$HW.DATA.AGE.MAX}` | `129600` | допустимый возраст inventory-снимка, с (36 ч) |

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
- [Презентация проекта](presentation/HwCollector-1.0.2.pptx) — слайды о работе
  утилиты, двух контурах сбора, метриках, шаблонах и мониторинге в Zabbix.

## Состав

```
dist\       готовый пакет: HwCollector-Setup-1.0.2.exe, hwcollector.exe,
            hwcollector-service.exe, install.exe, uninstall.exe, config\, lib\,
            zabbix_template_hwcollector_state.yaml,
            zabbix_template_hwcollector_inventory.yaml
src\        исходные PowerShell-модули коллектора и HwCollectorService.cs
deploy\     исходные install/uninstall/setup и канонические YAML обоих шаблонов
tests\      build_exe.ps1, build_template.ps1 и отладочные скрипты
docs\       документация
presentation\ презентация HwCollector-1.0.2.pptx (и PDF) и материалы
tools\      LibreHardwareMonitor runtime, template_source.json и материалы
config\     конфигурация по умолчанию
```

## Требования

Windows 10/11 или Windows Server (x64) с компонентом Windows PowerShell 5.1,
права администратора, Zabbix 8.0, Zabbix Agent 2, TCP 10050. Каталог установки —
без кириллицы (`C:\ProgramData\HWCollector`).

## Совместимость

Шаблоны собраны под Zabbix 8.0. `smartctl` опционален: без него работают
нативный ATA SMART, LHM NVMe и `Get-StorageReliabilityCounter`. Полный запуск
`tests\build_template.ps1` пересоздаёт шаблоны с новыми templateid и отвязывает
хосты; для обновления уже привязанных шаблонов используйте in-place импорт из
`tools\template_source.json` по стабильным UUID. Подробности — в
[docs/04-zabbix-template.md](docs/04-zabbix-template.md) и
[docs/06-roadmap.md](docs/06-roadmap.md).
