# Архитектура HwCollector 1.0.1

**Автор:** Andrey Shikov

## Общая схема

```
┌──────────────────────────── Windows-хост ─────────────────────────────────┐
│ Планировщик задач: задача «HWCollector»                                   │
│   SYSTEM, при старте + каждые N минут (по умолчанию 1)                   │
│   └─ C:\ProgramData\HWCollector\hwcollector.exe -Mode File                │
│        ├─ SMBIOS (GetSystemFirmwareTable, таблица RSMB)                   │
│        ├─ WMI/CIM (CPU, плата, BIOS, RAM, диски, тома)                    │
│        ├─ LibreHardwareMonitorLib 0.9.6 (один снимок сенсоров)            │
│        ├─ SMART: smartctl → ATA WMI → LHM NVMe → reliability counters     │
│        ├─ nvidia-smi (опционально)                                        │
│        └─ PerfDisk (загрузка дисков)                                      │
│   → out\hw_metrics.json  (атомарная запись, ~27 КБ)                       │
│                                                                           │
│ Zabbix Agent 2                                                            │
│   UserParameter=hwmetrics.get → hwcollector.exe -Mode GetCached           │
└──────────────────────────────────┬────────────────────────────────────────┘
                                   │ TCP 10050, пассивная проверка
                                   │ раз в {$HW.COLLECT.INTERVAL} (по умолчанию 1m)
                        ┌──────────▼──────────┐
                        │ Zabbix 8.0 / proxy  │
                        │ HwCollector:        │  master hwmetrics.get
                        │ исходный JSON       │  TEXT, history=0
                        │  ├─ dependent items │  JSONPath по снимку
                        │  ├─ LLD-правила     │  диски, GPU, RAM, вентиляторы
                        │  └─ триггеры        │  19 общих + 21 прототип
                        └─────────────────────┘
```

Ключевая идея: тяжёлая сборка выполняется фоновой задачей по расписанию, а Zabbix
забирает уже готовый кэшированный JSON. Это развязывает время сбора (14–20 с) и
таймауты агента, а также позволяет использовать один master-item вместо десятков
отдельных UserParameter-вызовов.

## Поставка 1.0.1: только скомпилированные exe

На целевом ПК не требуется наличие PowerShell-скриптов: все исполняемые компоненты
поставляются в виде `.exe`, собранных через **ps2exe 1.0.17** (`-x64`,
`-noConfigFile`).

| Файл | Назначение |
|---|---|
| `HwCollector-Setup-1.0.1.exe` | Единый установочный/удаляющий пакет. Внутри — `payload.zip` (коллектор, `install.exe`, `uninstall.exe`, конфигурация, DLL, YAML шаблона) |
| `hwcollector.exe` | Коллектор: объединённый `src\HwCollector.ps1` + `src\lib\*.ps1` → `build\hwcollector.merged.ps1`; режимы `Stdout`, `File`, `Send`, `GetCached` |
| `install.exe` | Установка/обновление: файлы, задача, UserParameter, агент, самопроверка |
| `uninstall.exe` | Удаление задачи и UserParameter, опционально каталога данных |

Метаданные exe: версия файла `1.0.1.0`, Company/Copyright `Andrey Shikov`, Product
`HwCollector`. В скомпилированном exe `$PSScriptRoot`, `$PSCommandPath` и
`$MyInvocation.MyCommand.Path` пустые, поэтому корень поставки определяется через
`[Diagnostics.Process]::GetCurrentProcess().MainModule.FileName`.

После установки в `C:\ProgramData\HWCollector` находятся только:

```
hwcollector.exe
config\hwcollector.json
lib\*.dll                 (LibreHardwareMonitorLib и зависимости)
out\hw_metrics.json       (создаётся задачей)
logs\hwcollect.log        (создаётся коллектором)
zabbix_template_hwcollector.yaml
```

Устаревший каталог `src` при обновлении с ранних версий удаляется установщиком.
Исходные `.ps1` в `src\`, `deploy\` и `tests\` нужны только для сборки и разработки.

Сборка выполняется скриптом `tests\build_exe.ps1`:

1. Очищает `dist\`.
2. Собирает объединённый скрипт коллектора и компилирует `dist\hwcollector.exe`,
   `dist\install.exe`, `dist\uninstall.exe`.
3. Копирует `config\`, `lib\` (LHM runtime) и `zabbix_template_hwcollector.yaml`.
4. Упаковывает payload в `build\payload.zip` и компилирует `deploy\setup.ps1` с
   встроенным payload в `dist\HwCollector-Setup-1.0.1.exe`.

## Поток данных

1. **Сбор.** Задача `HWCollector` запускает `hwcollector.exe -Mode File` от `SYSTEM`
   при старте системы и затем каждые `N` минут (`N` задаётся параметром
   `-IntervalMinutes`, по умолчанию 1).
2. **Источники.** Модули опрашивают SMBIOS, WMI/CIM, LHM, SMART и счётчики
   производительности; каждый этап изолирован, ошибка этапа попадает в
   `collector.errors[]` и не останавливает остальные.
3. **Снимок.** Формируется единый документ (`schema=1`) с блоками `system`, `cpu`,
   `motherboard`, `memory`, `gpus`, `storage`, `cooling`, `temperatures`, `voltages`,
   `summary`, `issues`; `collector.version` = `1.0.1`.
4. **Публикация.** Документ сериализуется в компактный JSON (UTF-8 без BOM) и
   атомарно заменяет `out\hw_metrics.json` (временный файл + `Move-Item`, 5 попыток).
5. **Чтение агентом.** `GetCached` отдаёт файл, если его возраст не превышает
   `CollectorMaxAgeSec`. Установщик выставляет
   `CollectorMaxAgeSec = max(300, IntervalMinutes × 120)`: для 1 минуты — 300 с,
   для 5 минут — 600 с, для 15 минут — 1800 с. Если файл устарел, отдаётся последний
   снимок (stale), чтобы не терять данные; при полном отсутствии файла выполняется
   синхронная сборка (14–20 с, поэтому `Timeout` агента — 30 с).
6. **Разбор в Zabbix.** Master-item `hwmetrics.get` с именем
   «HwCollector: исходный JSON» (Text, history=0, `delay={$HW.COLLECT.INTERVAL}`)
   получает JSON. Зависимые items извлекают значения JSONPath-шагами; 8 LLD-правил
   строят items и триггеры для каждого диска, GPU, модуля RAM, вентилятора и помпы.

## Модули и скрипты сборки

| Файл | Ответственность |
|---|---|
| `src\HwCollector.ps1` | Оркестрация сбора, режимы `Stdout/File/Send/GetCached`, кэш, сводка (`summary`), issues, логирование, обработка ошибок; компилируется в `hwcollector.exe` |
| `src\lib\Common.ps1` | Конфигурация и значения по умолчанию, версия `1.0.1`, разрешение путей, логи, атомарная запись JSON, запуск процессов, CIM-хелперы |
| `src\lib\Smbios.ps1` | Чтение сырой таблицы SMBIOS через `GetSystemFirmwareTable('RSMB')`, разбор структур Type 0/1/2/4/16/17, типы памяти и форм-факторы |
| `src\lib\Sensors.Lhm.ps1` | Загрузка `LibreHardwareMonitorLib.dll` в процесс, один снимок `Computer` с CPU/GPU/платой/памятью/дисками, выбор сенсоров, проверка правдоподобия температур/напряжений |
| `src\lib\Smart.ps1` | Источники SMART (smartctl JSON, `MSStorageDriver_ATAPISmartData`, LHM NVMe, `Get-StorageReliabilityCounter`), декодирование атрибутов, расчёт остаточного ресурса |
| `src\lib\Providers.ps1` | Инвентаризация системы/платы/CPU/RAM/GPU/дисков, карты `*_map` для LLD, вентиляторы и СЖО, температуры и напряжения, сводные значения |
| `deploy\setup.ps1` | Bootstrap единого setup exe: проверка прав, распаковка встроенного payload, вызов `install.exe` или `uninstall.exe`, очистка `%TEMP%\HwCollectorSetup` |
| `deploy\install.ps1` | Установка/обновление payload, задачи, UserParameter, перезапуск агента, firewall, самопроверка; компилируется в `install.exe` |
| `deploy\uninstall.ps1` | Удаление задачи, процессов коллектора и UserParameter, перезапуск запущенного агента, опциональное удаление каталога; компилируется в `uninstall.exe` |
| `tests\build_exe.ps1` | Сборка `hwcollector.exe`, `install.exe`, `uninstall.exe`, `payload.zip` и `HwCollector-Setup-1.0.1.exe`; раскладка `dist\` |
| `tests\build_template.ps1` | Генерация русскоязычной объектной модели шаблона, импорт JSON через `configuration.import`, экспорт канонического YAML |

## Режимы `hwcollector.exe`

| Режим | Назначение | Результат |
|---|---|---|
| `Stdout` | Ручная проверка/отладка | JSON в stdout, сборка каждый раз |
| `File` | Штатный режим задачи | Атомарная запись в `OutputPath` |
| `Send` | Альтернатива пассивным проверкам | Отправка через `zabbix_sender -i <tempfile>` |
| `GetCached` | UserParameter агента | Кэш до `CollectorMaxAgeSec`, stale-снимок или синхронная сборка |

Параметры: `-ConfigPath`, `-OutputPath`, `-Pretty`, `-MaxAgeSec`, `-CollectOnMiss`,
`-NoLog`. Код возврата `0` — успех, `1` — ошибка (в stdout/файл пишется JSON с
`collector.errors[]`).

## Кэш и конкурентность

- Задача и агент могут работать одновременно; запись атомарная, читатель видит либо
  старый, либо новый полный файл.
- `CollectorMaxAgeSec` = `max(300, IntervalMinutes × 120)` даёт запас в два интервала:
  даже если задача пропустит запуск, агент продолжит отдавать последний снимок.
  Возраст снимка контролируется триггером «HwCollector: снимок метрик устарел» по
  `hwmetrics.collected_at`.
- `CollectOnCacheMiss=false`: при протухшем кэше отдаётся последний снимок. Это
  осознанный выбор в пользу доступности данных; при полном отсутствии файла сборка
  выполняется синхронно.
- `MultipleInstances IgnoreNew` у задачи не даёт двум сборкам выполняться
  параллельно; `ExecutionTimeLimit=10m`, до 2 перезапусков при сбое с интервалом
  1 минута; задача выполняется при питании от батареи и догоняет пропущенный запуск
  (`StartWhenAvailable`).

## Источники данных и приоритеты

| Данные | Основной источник | Резерв |
|---|---|---|
| Система, плата, BIOS, CPU, слоты RAM | SMBIOS (raw) + WMI/CIM | — |
| Температуры, напряжения, вентиляторы, мощности | LibreHardwareMonitor | ACPI-температура CPU, WMI |
| GPU | NVML/`nvidia-smi` + LHM + PnP | WMI `Win32_VideoController` |
| SMART SATA | `smartctl` (если установлен) | `MSStorageDriver_ATAPISmartData` |
| SMART NVMe | LHM | `Get-StorageReliabilityCounter` |
| Загрузка дисков | `Win32_PerfFormattedData_PerfDisk_PhysicalDisk` | LHM |
| Объёмы | WMI/CIM `Win32_LogicalDisk` / `Get-Volume` | LHM `Used Space` |

Приоритет SMART в коде: `smartctl` → нативный ATA WMI → LHM NVMe → reliability
counter. Для SATA-диска с недоступными отдельными атрибутами счётчики публикуются
как `0`, чтобы dependent items не становились unsupported; поле `source` показывает,
откуда получены данные. `smartctl.exe` в поставку не входит и опционален.

## Решения по шаблону

- **Русские наименования.** Все отображаемые имена 71 item, 8 LLD-правил, 19 общих
  триггеров, 46 прототипов items и 21 прототипа триггеров — на русском языке;
  описания и opdata также переведены. Технические ключи `hwmetrics.*` и JSONPath
  остаются латинскими для совместимости.
- **Один master-item.** Снимок забирается один раз; все метрики — dependent items.
  Это снижает число проверок и позволяет LLD работать по тем же данным.
- **JSONPath.** Каждый dependent item привязан к пути в снимке; при отсутствии пути
  срабатывает `DISCARD_VALUE` (или `CUSTOM_VALUE=0` для счётчиков).
- **LLD-карты.** Провайдеры дополнительно формируют `storage_map`, `gpu_map`,
  `modules_map`, `fan_map` с безопасными ID (`disk0`, `gpu0`, `controller0_dimma2`,
  `cpu_fan`). LLD получает макросы `{#DISK_ID}`, `{#GPU_ID}`, `{#RAM_ID}`,
  `{#FAN_ID}` и подставляет их в JSONPath и ключи items.
- **История.** Числовые метрики — history 7d/trends 7d (или trends 0 для
  инвентарных/редких), текстовые — history 1d, trends 0. Master — history 0.
- **Макросы порогов и интервала.** Пороги вынесены в `{$HW.*}` и настраиваются на
  уровне хоста без правки шаблона. Интервал опроса master-item задаёт
  `{$HW.COLLECT.INTERVAL}` (1m), период аварийного `nodata()` —
  `{$HW.NODATA.PERIOD}` (5m), допустимый возраст снимка — `{$HW.DATA.AGE.MAX}` (180 с).
  Для парка эти макросы согласуются с `-IntervalMinutes` установщика (см.
  [06-roadmap.md](06-roadmap.md)).

## Производительность

| Операция | Время/размер |
|---|---|
| Полная сборка (`Stdout`/`File`) | 14–20 с на стенде |
| Снимок JSON | ~27 КБ (лимит значения Zabbix — 64 КБ для Text) |
| `GetCached` из кэша | ~1,2 с (включая запуск exe) |
| Период задачи | 1 мин по умолчанию (1..1440 мин) |
| Период master-item | `{$HW.COLLECT.INTERVAL}` = 1m по умолчанию |
| Размер setup exe | ~2,9 МБ (payload встроен) |

Основное время уходит на LHM (инициализация и опрос сенсоров) и WMI/CIM. Если
снимок приблизится к 64 КБ, в первую очередь отключают `IncludeSmartAttributes`
(массив атрибутов) или `CollectVolumes`.

## Масштабирование

В коде, шаблоне и установщике нет ограничений на число хостов: установщик
идемпотентен и поддерживает тихий режим, задача работает от `SYSTEM`, шаблон
применим к любому числу хостов через группы и Zabbix proxies. Нагрузка на
Zabbix/БД зависит от числа хостов, интервала и удержания истории; расчёт нагрузки,
профили интервалов и централизованное развёртывание описаны в
[06-roadmap.md](06-roadmap.md).
