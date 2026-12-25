# Golden JSON: gate эквивалентности 1.0.3 → 1.1.x

Документ описывает обязательный этап перед переписыванием HwCollector на
C#/.NET и порядок автоматической сверки внешнего контракта (в 1.1.1 добавлены
аддитивные поля драйвера GPU, см. раздел 4). Сырые эталонные
выгрузки содержат реальные S/N, UUID, P/N, версии прошивок, имена хостов и
пути, поэтому хранятся только локально/офлайн и не коммитятся в git.

## 1. Состав эталона

`tests\capture_golden.ps1` запускает указанный `hwcollector.exe` из
ASCII-пути (репозиторий может лежать в каталоге с кириллицей) и сохраняет в
`golden\<label>\`:

| Файл | Режим | Ожидаемый контракт |
|---|---|---|
| `state.json` | `-Mode State` | `schema=2`, проекция State |
| `inventory.json` | `-Mode Inventory` | `schema=2`, проекция Inventory |
| `get_state.json` | `-Mode GetState` | stdout кэша State, `schema=2` |
| `get_inventory.json` | `-Mode GetInventory` | stdout кэша Inventory, `schema=2` |
| `stdout.json` | legacy `-Mode Stdout` | stdout внутреннего документа, `schema=1` |
| `file.json` | legacy `-Mode File` | `OutputPath`, `schema=1` |
| `get_cached.json` | legacy `-Mode GetCached` | stdout последнего `OutputPath`, `schema=1` |
| `get_state_missing.json` | `GetState` без кэша | `schema=2`, `collected_at_unix=0`, `error` |
| `get_inventory_missing.json` | `GetInventory` без кэша | `schema=2`, `collected_at_unix=0`, `error` |
| `capture.json` | метаданные | SHA256 коллектора, размеры/хеши артефактов |

Каталог `golden\` исключён в `.gitignore`. В git допускаются только
обезличенные фикстуры `tests\fixtures\golden\...` (см. раздел 5).

## 2. Снятие эталона

Из корня `HardwareCollector\` (нужен Python 3.12 для сверки; для снятия —
только Windows PowerShell 5.1):

```powershell
# Эталон 1.0.3 на конкретной машине/стенде
powershell.exe -NoProfile -ExecutionPolicy Bypass `
    -File .\tests\capture_golden.ps1 -Label old-1.0.3

# После сборки 1.1 (или промежуточного этапа rewrite)
powershell.exe -NoProfile -ExecutionPolicy Bypass `
    -File .\tests\capture_golden.ps1 -Label new-1.1 `
    -CollectorPath .\dist\hwcollector.exe `
    -LibraryDir .\dist\lib -ToolsDir .\dist\tools `
    -ConfigTemplate .\dist\config\hwcollector.json
```

Параметры по умолчанию: `CollectorPath=dist\hwcollector.exe`,
`LibraryDir=dist\lib`, `ToolsDir=dist\tools`,
`ConfigTemplate=dist\config\hwcollector.json`, `OutputRoot=golden\<Label>`,
`StageDir=%TEMP%\hwcollector-golden-stage`. `StageDir` обязан быть
ASCII-путём; `-Force` перезаписывает существующий `golden\<Label>`. Для
парного снятия используйте одинаковые `Label`-префиксы и одинаковый способ
запуска на одной и той же машине.

`capture_golden.ps1` запускает каждый режим с `-NoLog`, временной
конфигурацией и копирует только результат. Версия коллектора и хеши
фиксируются в `capture.json`.

## 3. Автоматическая сверка

```powershell
python -X utf8 .\tests\compare_golden.py `
    .\golden\old-1.0.3 .\golden\new-1.1 `
    --expected .\tests\golden_expected_differences.json `
    --report .\build\golden-report.json
```

Код возврата `0` — эквивалентно (с учётом разрешённых ожидаемых отличий),
`1` — есть расхождения, `2` — ошибка входа/аргументов. Отчёт JSON пишется
локально в `build\golden-report.json` (игнорируется git).

Что проверяет `compare_golden.py`:

- **Контракт документа:** `schema=2` для State/Inventory/геттеров/fallback,
  `schema=1` для legacy; `collector.name=HwCollector`, непустая версия и
  ожидаемый `collector.mode`; `collected_at_unix > 0` у кэша; cache-miss
  fallback с `collected_at_unix=0`, непустыми `error` и `collector.errors`;
  `inventory.*_hash` — 16 hex-символов; согласованность `summary` с массивом
  `issues` (`issues_total/critical/warning`, `health_status`).
- **Разделение State/Inventory:** в State запрещены ключи `serial_number`,
  `uuid`, `part_number`, `pn`, `processor_id`, `firmware`, `driver_version*`,
  `vbios_version`, `pnp_device_id`, `*_hash`, `inventory`, `license_key`,
  `product_key` и полные SMART-атрибуты (`smart.attributes`).
- **Структура и типы:** присутствие/отсутствие полей, вложенность, типы,
  длина массивов. Сравнение идёт по путям JSON; для массивов объектов с
  уникальным `id` элементы сопоставляются по `id`, а не по позиции (изменение
  порядка даёт предупреждение). `platform`, идентификаторы, раскладка датчиков
  и LLD-массивы/карты (`modules/modules_map`, `gpus/gpu_map`,
  `disks/storage_map`, `fans/fan_map`) проверяются строго по ключам и
  значениям.
- **Изменчивые поля:** время сбора, uptime, длительность, загрузки CPU/GPU/RAM,
  температуры, напряжения, обороты/управление вентиляторами, SMART-счётчики,
  `health.percent`, `summary.*` телеметрия — проверяются только по типу
  (число/`null`/bool), значение не сравнивается. Для изменчивых числовых
  полей допускается `null` ↔ число (датчик мог не ответить). Список правил —
  `VOLATILE_PATTERNS` в `tests\compare_golden.py`.
- **Специальные коллекции:** `issues` сравнивается по `code`, `severity` и
  нормализованному тексту сообщения (пути → `<path>`, числа → `<n>`);
  `platform.reasons`, `cpu.source`, `volumes`, `fans_implausible` — как
  мультимножества; `health.reasons` — как мультимножество после нормализации
  чисел/путей.
- **Запрет маскировки инвариантов:** `state_leak`, `schema`, `doc_shape`,
  `mode`, `invariant`, `type_mismatch`, `file_missing`, `unsupported`,
  `issue_shape` нельзя скрыть списком ожидаемых отличий.

## 4. Ожидаемые отличия

Осознанное изменение контракта (например, новое аддитивное поле) вносится в
`tests\golden_expected_differences.json`:

```json
[
  {
    "pattern": "storage\\.disks\\[[^\\]]*\\]\\.new_field",
    "reason": "Добавлено поле в 1.1 по согласованному изменению"
  }
]
```

`pattern` — регулярное выражение, которое должно совпасть с **полным** путём
JSON (например, `cpu\\.new_metric` или
`storage\\.disks\\[[^\\]]*\\]\\.new_field`). Записи без причины и «мёртвые»
правила, которые не сработали ни на одном артефакте, выводятся
предупреждением (`WARN unused expected-differences rule`) и попадают в
`summary.unused_expected` отчёта. Если новое поле дублируется в массиве и
LLD-карте (`gpus/gpu_map`, `disks/storage_map`, `modules/modules_map`,
`fans/fan_map`) или присутствует и в State, и в legacy-документе, правило
потребуется для каждого представления. Любое необъяснённое расхождение
блокирует приёмку этапа rewrite.

Для 1.1.1 в `tests\golden_expected_differences.json` добавлены три правила
(все — аддитивные поля GPU):

- `gpus.gpus[]` / `gpus.gpu_map.<id>` → `driver_kind`, `basic_driver`,
  `name_canonical`;
- `gpus.gpus[]` / `gpus.gpu_map.<id>` → `driver_provider`, `driver_inf`
  (Inventory и legacy `schema=1`);
- сводные `gpus.driver_state`, `gpus.vendor_driver_count`,
  `gpus.basic_driver_count`.

Прогон `golden\baseline-1.0.3` → `golden\new-1.1.1` даёт 9 артефактов,
6 362 значения, 0 ошибок и 0 предупреждений, 83 ожидаемых аддитивных отличия
(`unused_expected` пуст). На стенде с драйвером производителя
(`gpus.gpus[].driver_kind = vendor`) `gpu_hash`/`config_hash` не меняются:
хеш считается по `name_canonical`, для `vendor` совпадающей с `name`.

## 5. Обезличивание и публичная фикстура

Сырые `golden\`-выгрузки нельзя прикладывать к issue/PR/релизу. Для
публикации или тестов используйте:

```powershell
python -X utf8 .\tests\anonymize_golden.py `
    .\golden\old-1.0.3 .\build\anonymized --force
```

Инструмент сохраняет структуру, типы и `nullability`, но детерминированно
заменяет S/N, UUID, P/N, `processor_id`, `pnp_device_id`, имена хостов, хеши,
версии прошивок/драйверов/BIOS, даты, лицензионные ключи и пути/IP/числа в
сообщениях об ошибках на синтетические значения. Одинаковые исходные
значения дают одинаковые синтетические значения, поэтому два обезличенных
снимка можно сравнивать тем же `compare_golden.py`. Производные хеши
конфигурации (`inventory.*_hash`, `config_hash`) пересчитываются из уже
обезличенных полей, чтобы фикстура не содержала реальных отпечатков и
оставалась самосогласованной. Подавайте на вход сырой снимок: повторное
обезличивание обезличенной фикстуры изменит синтетические значения.

В `tests\fixtures\golden\sample\` лежит обезличенный пример с текущей машины
(9 артефактов), используемый для самопроверки инструментов. После генерации
фикстуры проверьте diff перед коммитом: реальных имён хостов, путей
пользователя, S/N, UUID, P/N, ключей и версий прошивок в ней быть не должно.

## 6. Самопроверка инструментов

```powershell
python -X utf8 .\tests\test_golden_tools.py
```

Тесты проверяют: равенство фикстуры самой себе, прохождение изменившихся
телеметрических полей, падение на удалённом/добавленном поле, смене типа и
`platform.kind`, обязательный отказ при утечке Inventory-поля в State даже с
разрешающим правилом, allowlist аддитивного поля и предупреждение о
неиспользованном правиле, ошибку при отсутствующем артефакте, аудит
cache-miss fallback, маскирование и детерминированность обезличивания.

Для проверки стабильности компаратора на реальных данных снимите эталон
1.0.3 дважды с интервалом (разные `Label`) и сравните их: должны пройти все
9 артефактов без ошибок (`baseline-1.0.3` vs `baseline-1.0.3-second`).

## 7. Проверка .NET-проекции

Первый этап rewrite — модели и проекции State/Inventory (`HwCollector.Core`,
`ProfileProjector`). Он проверяется отдельно от провайдеров: внутренний
документ `stdout.json` из обезличенной фикстуры заново проецируется .NET-кодом,
после чего `state.json` и `inventory.json` сверяются компаратором со снимком
1.0.3 (включая пересчёт `inventory.*_hash`):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test_dotnet_projection.ps1
```

Скрипт ищет .NET 10 SDK (`%USERPROFILE%\.dotnet\dotnet.exe` или `dotnet.exe` в
`PATH`), собирает `tests\dotnet\ProjectionCheck`, проецирует фикстуру во
временный каталог и запускает `compare_golden.py` с
`--expected tests\golden_expected_differences.json` (для 1.1.1 учитываются
аддитивные поля GPU). Сырой локальный эталон проверяется той же командой с
`-FixtureDir golden\baseline-1.0.3` (без `stdout.json`, изменённого
обезличиванием).

## 8. Матрица покрытия перед приёмкой 1.1

Сверка old-vs-new должна быть пройдена на репрезентативных машинах:

- Intel LGA775 (частичная поддержка), LGA1156 и новее;
- ноутбуки HP; тонкие клиенты HP t520/t540; ProDesk/EliteDesk Mini;
- серверы;
- машины с несколькими GPU, дисками и вентиляторами;
- машины без PawnIO и/или без `smartctl.exe` (проверка fallback SMART и
  пустых секций сенсоров);
- АРМ без драйвера производителя GPU (базовый `Microsoft Basic Display
  Adapter`: `driver_kind = basic`, `driver_state = basic`, `gpus.count = 1`,
  issue `gpu_basic_driver`) и с несколькими GPU (mix `vendor`/`basic`).

На каждом классе снимаются `old-1.0.3` и `new-1.1.1` на одном и том же
железе/ОС; для каждого прогона сохраняются `capture.json` и
`golden-report.json` в локальном архиве (не в git). Переписывание 1.1
принимается только после прохождения gate на всех доступных классах и
разбора каждого ожидаемого отличия.
