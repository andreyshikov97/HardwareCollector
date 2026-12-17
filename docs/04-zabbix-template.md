# Шаблон Zabbix

## Что содержит шаблон

| Параметр | Значение |
|---|---|
| Техническое имя | `HwCollector Hardware Metrics` |
| Группа | `Templates/Hardware` |
| Версия формата | Zabbix 8.0 |
| Items | 71 (включая master `hwmetrics.get`) |
| Триггеры | 19 |
| LLD-правила | 8 |
| Прототипы items | 46 |
| Прототипы триггеров | 21 |
| Макросы | 22 (пороги и интервалы `{$HW.*}`) |
| Файл | `deploy\zabbix_template_hwcollector.yaml` (он же в `dist\` и в `C:\ProgramData\HWCollector\`) |

Все отображаемые наименования items, LLD-правил, триггеров, прототипов, описания,
opdata и описания макросов — на русском языке. Технические ключи `hwmetrics.*`,
JSONPath и имена макросов `{$HW.*}` остаются латинскими.

Шаблон построен на схеме «master + dependent items». Master `hwmetrics.get` один раз
забирает JSON, а все остальные items извлекают значения через JSONPath. Это
уменьшает число обращений к агенту, упрощает LLD и позволяет использовать один
таймаут на всю сборку.

## Master-item

| Свойство | Значение |
|---|---|
| Имя | `HwCollector: исходный JSON` |
| Ключ | `hwmetrics.get` |
| Тип | Zabbix agent (passive) |
| Тип значения | Text |
| Интервал | `{$HW.COLLECT.INTERVAL}` (по умолчанию `1m`) |
| History | 0 |
| Trends | 0 |
| UserParameter | `"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetCached` |

Особенность: при `history=0` у master нет истории, поэтому `item.get.lastclock`
может быть `0`, а `nodata(hwmetrics.get,...)` неприменим. Для контроля
работоспособности используется dependent item `hwmetrics.collected_at`
(«HwCollector: время сбора», history 7d) и триггеры по нему.

## Preprocessing

| Шаг | Где применяется | Назначение |
|---|---|---|
| `JSONPATH` | все dependent items | Извлечение значения по пути |
| `error_handler=DISCARD_VALUE` | большинство items | Пропустить отсутствующий путь |
| `error_handler=CUSTOM_VALUE`, `params=0` | счётчики SMART, media errors | Считать отсутствующий счётчик нулём |
| `BOOL_TO_DECIMAL` | `hwmetrics.cooling.liquid_present` | `true/false` → `1/0` |
| `STR_REPLACE` (`null` → пусто) | все CHAR/TEXT items | Убрать литерал `null` из инвентарных полей |
| `DISCARD_UNCHANGED_HEARTBEAT` (1d) | инвентарь и статусы | Редкие изменения не теряются |

Числовые счётчики, которые могут отсутствовать у части дисков, дополнительно
нормализуются в коллекторе до `0`; `CUSTOM_VALUE` остаётся страховкой на случай
отсутствия самого пути.

## Макросы порогов и интервалов

Все макросы вынесены на уровень шаблона и наследуются хостом. Переопределяйте их в
**Host → Macros**, не редактируя шаблон.

| Макрос | По умолчанию | Смысл |
|---|---|---|
| `{$HW.COLLECT.INTERVAL}` | `1m` | Интервал опроса master-item; согласуйте с расписанием задачи и `CollectorMaxAgeSec` |
| `{$HW.NODATA.PERIOD}` | `5m` | Период отсутствия данных для аварийного триггера; для интервала 5m рекомендуется `15m` |
| `{$HW.DATA.AGE.MAX}` | `180` | Максимальный допустимый возраст снимка, с; должен превышать интервал сбора, для 5m рекомендуется `960`, для 15m — `2760` |
| `{$HW.CPU.TEMP.MAX}` | `95` | CPU package, °C |
| `{$HW.CPU.LOAD.MAX}` | `90` | Средняя загрузка CPU, % |
| `{$HW.RAM.USED.MAX}` | `90` | Занято RAM, % |
| `{$HW.RAM.TEMP.MAX}` | `65` | DIMM, °C |
| `{$HW.GPU.TEMP.MAX}` | `85` | GPU core, °C |
| `{$HW.GPU.HOTSPOT.MAX}` | `95` | Горячая точка GPU, °C |
| `{$HW.GPU.VRAM.MAX}` | `95` | VRAM, % |
| `{$HW.VRM.TEMP.MAX}` | `95` | VRM MOS, °C |
| `{$HW.CHIPSET.TEMP.MAX}` | `80` | PCH, °C |
| `{$HW.DISK.TEMP.WARN}` | `55` | Диск, предупреждение, °C |
| `{$HW.DISK.TEMP.CRIT}` | `65` | Диск, критично, °C |
| `{$HW.DISK.HEALTH.WARN}` | `70` | Остаточный ресурс диска, предупреждение, % |
| `{$HW.DISK.HEALTH.CRIT}` | `40` | Остаточный ресурс диска, критично, % |
| `{$HW.DISK.USED.MAX}` | `90` | Занято томом, % |
| `{$HW.NVME.WEAR.MAX}` | `90` | NVMe Percentage Used, % |
| `{$HW.NVME.SPARE.MIN}` | `10` | NVMe Available Spare, % |
| `{$HW.CMOS.MIN}` | `2.8` | CMOS, В |
| `{$HW.FAN.MIN.RPM}` | `200` | Минимальные обороты вентилятора/помпы |
| `{$HW.SMART.FAIL.MAX}` | `0` | Допустимое число дисков с ошибкой SMART |

## Триггеры

Приоритеты: `WARNING` (2), `AVERAGE` (3), `HIGH` (4), `DISASTER` (5).

| Триггер | Severity | Условие |
|---|---|---|
| HwCollector: нет данных об оборудовании | DISASTER | `nodata(...collected_at,{$HW.NODATA.PERIOD})=1` |
| HwCollector: снимок метрик устарел | WARNING | `now()-last(...collected_at)>{$HW.DATA.AGE.MAX}` |
| HwCollector: высокая загрузка CPU | WARNING | `avg(...cpu.load,5m)>{$HW.CPU.LOAD.MAX}` |
| HwCollector: критическая температура CPU | HIGH | `min(...cpu.temperature,5m)>{$HW.CPU.TEMP.MAX}` |
| HwCollector: высокая загрузка RAM | WARNING | `avg(...memory.used_pct,5m)>{$HW.RAM.USED.MAX}` |
| HwCollector: высокая температура GPU | WARNING | `min(...gpu.temperature,5m)>{$HW.GPU.TEMP.MAX}` |
| HwCollector: критическая температура горячей точки GPU | HIGH | `min(...gpu.hotspot,5m)>{$HW.GPU.HOTSPOT.MAX}` |
| HwCollector: низкий ресурс диска | WARNING | `last(...storage.health_min)<{$HW.DISK.HEALTH.WARN}` |
| HwCollector: критический ресурс диска | HIGH | `last(...storage.health_min)<{$HW.DISK.HEALTH.CRIT}` |
| HwCollector: высокая температура диска | WARNING | `min(...storage.temperature_max,5m)>{$HW.DISK.TEMP.WARN}` |
| HwCollector: критическая температура диска | AVERAGE | `min(...storage.temperature_max,5m)>{$HW.DISK.TEMP.CRIT}` |
| HwCollector: зафиксирована ошибка SMART | DISASTER | `last(...storage.smart_failed)>{$HW.SMART.FAIL.MAX}` |
| HwCollector: высокая температура VRM | WARNING | `min(...temperature.vrm,5m)>{$HW.VRM.TEMP.MAX}` |
| HwCollector: высокая температура чипсета | WARNING | `min(...temperature.chipset,5m)>{$HW.CHIPSET.TEMP.MAX}` |
| HwCollector: низкое напряжение батарейки CMOS | WARNING | `last(...voltage.cmos)<{$HW.CMOS.MIN}` |
| HwCollector: вентилятор CPU не вращается | HIGH | `min(...cooling.cpu_fan_rpm,5m)<{$HW.FAN.MIN.RPM}` |
| HwCollector: помпа СЖО не работает | HIGH | `last(...liquid_present)=1 and min(...pump_rpm,3m)<{$HW.FAN.MIN.RPM}` |
| HwCollector: состояние оборудования не в норме | WARNING | `last(...summary.health)<>"ok"` |
| HwCollector: обнаружены критические проблемы оборудования | WARNING | `last(...summary.issues_critical)>0` |

Все условия используют макросы, поэтому значения по умолчанию можно менять на
уровне хоста. В API Zabbix 8.0 выражение по умолчанию возвращается в свёрнутом
виде (`{<functionid>}=1`); чтобы увидеть подставленные макросы, используйте
`trigger.get` с `expandExpression=true`.

## LLD-правила и прототипы триггеров

| Правило | Ключ | Фильтр | Прототипы items | Прототипы триггеров |
|---|---|---|---|---|
| Обнаружение дисков | `hwmetrics.discovery.disks` | — | 10 | 6 |
| Обнаружение SATA-дисков (SMART) | `hwmetrics.discovery.disks.sata` | `{#DISK_BUS} MATCHES_REGEX SATA` | 5 | 5 |
| Обнаружение NVMe-дисков (SMART) | `hwmetrics.discovery.disks.nvme` | `{#DISK_BUS} MATCHES_REGEX NVMe` | 6 | 4 |
| Обнаружение GPU | `hwmetrics.discovery.gpus` | — | 14 | 3 |
| Обнаружение модулей RAM | `hwmetrics.discovery.ram` | — | 7 | 1 |
| Обнаружение вентиляторов | `hwmetrics.discovery.fans` | — | 2 | 0 |
| Обнаружение вентилятора CPU | `hwmetrics.discovery.cpu_fan` | `{#FAN_TYPE} MATCHES_REGEX cpu` | 1 | 1 |
| Обнаружение помпы | `hwmetrics.discovery.pump` | `{#FAN_TYPE} MATCHES_REGEX pump` | 1 | 1 |

Правила используют готовые карты (`storage_map`, `gpu_map`, `modules_map`,
`fan_map`) и безопасные ID. Это защищает ключи items от пробелов и спецсимволов в
моделях. LLD-макросы описаны в [03-metrics.md](03-metrics.md).

Прототипы триггеров (все на русском языке):

| Правило | Прототип триггера | Severity |
|---|---|---|
| Обнаружение дисков | Диск [{#DISK_MODEL}]: низкий ресурс | WARNING |
| Обнаружение дисков | Диск [{#DISK_MODEL}]: критический ресурс | HIGH |
| Обнаружение дисков | Диск [{#DISK_MODEL}]: ошибка SMART | DISASTER |
| Обнаружение дисков | Диск [{#DISK_MODEL}]: высокая температура | WARNING |
| Обнаружение дисков | Диск [{#DISK_MODEL}]: критическая температура | AVERAGE |
| Обнаружение дисков | Диск [{#DISK_MODEL}]: том почти заполнен | WARNING |
| Обнаружение SATA-дисков (SMART) | Диск [{#DISK_MODEL}]: рост переназначенных секторов | HIGH |
| Обнаружение SATA-дисков (SMART) | Диск [{#DISK_MODEL}]: обнаружены нестабильные сектора | HIGH |
| Обнаружение SATA-дисков (SMART) | Диск [{#DISK_MODEL}]: обнаружены некорректируемые сектора | HIGH |
| Обнаружение SATA-дисков (SMART) | Диск [{#DISK_MODEL}]: рост сообщённых некорректируемых ошибок | AVERAGE |
| Обнаружение SATA-дисков (SMART) | Диск [{#DISK_MODEL}]: рост ошибок UDMA CRC | WARNING |
| Обнаружение NVMe-дисков (SMART) | Диск [{#DISK_MODEL}]: высокий износ NVMe | WARNING |
| Обнаружение NVMe-дисков (SMART) | Диск [{#DISK_MODEL}]: низкий доступный резерв NVMe | AVERAGE |
| Обнаружение NVMe-дисков (SMART) | Диск [{#DISK_MODEL}]: обнаружены ошибки носителя NVMe | HIGH |
| Обнаружение NVMe-дисков (SMART) | Диск [{#DISK_MODEL}]: NVMe критическое предупреждение | HIGH |
| Обнаружение GPU | GPU [{#GPU_NAME}]: высокая температура | WARNING |
| Обнаружение GPU | GPU [{#GPU_NAME}]: критическая температура горячей точки | HIGH |
| Обнаружение GPU | GPU [{#GPU_NAME}]: высокое использование VRAM | WARNING |
| Обнаружение модулей RAM | RAM [{#RAM_SLOT}]: высокая температура | WARNING |
| Обнаружение вентилятора CPU | Вентилятор CPU [{#FAN_NAME}]: вентилятор не вращается | HIGH |
| Обнаружение помпы | Помпа [{#FAN_NAME}]: помпа не работает | HIGH |

## Профили интервалов

При изменении интервала сбора согласуйте параметр установщика, макросы шаблона и
срок жизни кэша. Установщик сам выставляет `CollectorMaxAgeSec` и расписание
задачи; макросы задаются на хосте или в копии шаблона для группы хостов.

| Профиль | Установка | `{$HW.COLLECT.INTERVAL}` | `{$HW.NODATA.PERIOD}` | `{$HW.DATA.AGE.MAX}` | `CollectorMaxAgeSec` |
|---|---|---|---|---|---|
| Детальный (по умолчанию) | `-IntervalMinutes 1` | `1m` | `5m` | `180` | 300 с |
| Стандартный для парка | `-IntervalMinutes 5` | `5m` | `15m` | `960` | 600 с |
| Экономный | `-IntervalMinutes 15` | `15m` | `45m` | `2760` | 1800 с |

Важно: если задача собирает снимок раз в 5 минут, а master опрашивается каждую
минуту, Zabbix будет получать один и тот же кэш 5 раз (нагрузка на агент и сеть
сохраняется); поэтому `{$HW.COLLECT.INTERVAL}` должен совпадать с интервалом задачи.
Если макрос `{$HW.DATA.AGE.MAX}` оставить 180 с при интервале 5m, триггер «снимок
метрик устарел» будет срабатывать постоянно.

## Теги

Items и прототипы помечены тегом `component`:

`collector`, `system`, `motherboard`, `cpu`, `memory`, `gpu`, `storage`, `cooling`.

Это позволяет строить дашборды и действия по компонентам, не перечисляя ключи.

## Обновление и пересборка

Шаблон генерируется скриптом `tests\build_template.ps1`:

1. объектная модель → `tools\template_source.json`;
2. удаление старого шаблона по имени;
3. `configuration.import` с `format=json`;
4. `configuration.export` с `format=yaml` → канонический YAML.

После пересборки:

- templateid меняется;
- привязка к хосту теряется — привяжите шаблон заново;
- обнаруженные items пересоздаются при следующем запуске LLD;
- история новых items начинается заново;
- нужно пересобрать дистрибутив (`tests\build_exe.ps1`), чтобы обновить YAML в
  `payload.zip` и setup exe.

Импорт YAML через API на стенде зависает (>45 с), поэтому YAML используется для
ручного импорта и как переносимая копия, а автоматизация — только JSON.

## Как добавить метрику

1. Добавить поле в JSON-документ (обычно в `Providers.ps1`).
2. В `tests\build_template.ps1` добавить item с русским именем:

   ```powershell
   Add-Item (New-DepItem -Name 'HwCollector: моя метрика' `
       -Key 'hwmetrics.my.metric' -Path '$.my.metric' `
       -ValueType 'FLOAT' -Units '%' -Component 'system')
   ```

3. При необходимости добавить триггер через `New-Trigger` (имя и описание — на
   русском) и макрос в `$macros`.
4. Пересобрать exe (`tests\build_exe.ps1`), пересобрать шаблон
   (`tests\build_template.ps1`), импортировать/привязать, проверить Latest data.

## Как изменить порог или интервал

UI: **Data collection → Hosts → <хост> → Macros → Inherited and host macros**,
переопределить `{$HW.*}`. Пересборка шаблона не требуется. Значения по умолчанию
описаны в таблице макросов выше. Для тысяч хостов макросы можно массово обновить
через Zabbix API (`host.update` / `usermacro.update`) или подготовить копии
шаблона под профили интервалов.

## Проверка шаблона через API

```powershell
# Все items хоста
item.get: hostids=10834, output=["key_","state","error","lastclock"]

# Триггеры с ошибками вычисления
trigger.get: hostids=10834, filter={"state":1}, output=["description","error"]

# Проверка подстановки макросов в выражения
trigger.get: templateids=10858, output=["description","expression"], expandExpression=true

# Привязка шаблона
host.get: hostids=10834, selectParentTemplates=["templateid","host"]
```

Подробные команды — в [05-operations.md](05-operations.md).
