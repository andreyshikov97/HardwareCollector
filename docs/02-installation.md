# Установка и настройка

## Предварительные требования

- Windows 10/11 (проверено на Windows 11 Pro 26300) или Windows Server (x64).
- Windows PowerShell 5.1 — системный компонент Windows, необходимый для работы
  скомпилированных через ps2exe exe. Отдельные модули и `.ps1`-скрипты на целевом
  ПК не требуются и не устанавливаются.
- Права локального администратора (или запуск от `SYSTEM` через GPO/SCCM/Intune).
- Zabbix Server 8.0 (шаблон рассчитан на этот формат).
- Zabbix Agent 2 на целевом хосте; установщик запускает службу, если она остановлена,
  и перезапускает её после изменения UserParameter.
- Свободный входящий TCP 10050 от Zabbix Server/Proxy к агенту (пассивные проверки).
- Каталог установки — только ASCII-путь. По умолчанию `C:\ProgramData\HWCollector`;
  кириллица в пути к `LibreHardwareMonitorLib.dll` приводит к ошибке загрузки
  `0x80131515`.

## 1. Установка через единый setup exe

Скопируйте на целевой ПК один файл — `dist\HwCollector-Setup-1.0.1.exe` — и
запустите его от имени администратора (двойным щелчком с повышением прав или из
консоли PowerShell, запущенной от администратора):

```powershell
cd C:\Dist
.\HwCollector-Setup-1.0.1.exe
```

Для автоматической установки на парк без диалогов и паузы:

```powershell
.\HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5
```

Параметры setup exe:

| Параметр | По умолчанию | Назначение |
|---|---|---|
| `-TargetRoot` | `C:\ProgramData\HWCollector` | Каталог установки, кэша и логов (только ASCII) |
| `-TaskName` | `HWCollector` | Имя задачи планировщика |
| `-AgentServiceName` | `Zabbix Agent 2` | Имя службы агента |
| `-AgentConfDir` | `C:\Program Files\Zabbix Agent 2\zabbix_agent2.d` | Каталог UserParameter-файлов |
| `-IntervalMinutes` | `1` | Интервал сбора и опроса, 1..1440 минут |
| `-SkipAgent` | — | Не создавать UserParameter и не трогать агент |
| `-SkipTaskStart` | — | Не запускать задачу сразу после установки |
| `-Uninstall` | — | Запустить удаление (`uninstall.exe` из payload) |
| `-RemoveData` | — | При удалении удалить также каталог `TargetRoot` |
| `-Quiet` | — | Без интерактивных сообщений (для массового развёртывания) |
| `-NoPause` | — | Не ждать нажатия Enter в конце |

Код возврата: `0` — успех, `1` — ошибка. В тихом режиме (`-Quiet`) сообщения
подавляются; при ошибке setup выводит код и оставляет распакованный payload в
`%TEMP%\HwCollectorSetup` для диагностики. При успехе временный каталог удаляется.

### Как устроен setup exe

`HwCollector-Setup-1.0.1.exe` — скомпилированный `deploy\setup.ps1` со встроенным
`payload.zip`. При запуске он:

1. Проверяет наличие прав администратора.
2. Распаковывает payload в `%TEMP%\HwCollectorSetup\pkg`.
3. Запускает `install.exe` (или `uninstall.exe` при `-Uninstall`) с переданными
   параметрами.
4. Возвращает его код возврата и при успехе удаляет `%TEMP%\HwCollectorSetup`.

`payload.zip` содержит: `hwcollector.exe`, `install.exe`, `uninstall.exe`,
`config\hwcollector.json`, `lib\*.dll`, `zabbix_template_hwcollector.yaml`.

### Что делает установщик (`install.exe`)

1. Проверяет права администратора.
2. Создаёт каталоги `config`, `lib`, `out`, `logs` в `TargetRoot`.
3. Останавливает задачу `HWCollector` и все процессы `hwcollector.exe` (а также
   устаревшие процессы PowerShell со скриптом из `TargetRoot`), чтобы освободить
   файлы при обновлении.
4. Копирует `hwcollector.exe`, `config\hwcollector.json` (если конфигурации ещё нет),
   `lib\*.dll` и `zabbix_template_hwcollector.yaml`. Файлы с совпадающим SHA256
   пропускаются; при блокировке файл переименовывается в `*.old.<id>` на том же
   томе, копируется новый, а старый удаляется или помечается на удаление при
   перезагрузке (`MoveFileEx`).
5. Сохраняет существующую конфигурацию, но выравнивает в ней
   `LhmLibraryPath = <TargetRoot>\lib\LibreHardwareMonitorLib.dll` и
   `CollectorMaxAgeSec = max(300, IntervalMinutes × 120)`.
6. Удаляет устаревший каталог `src` (legacy-установка скриптов).
7. Регистрирует задачу `HWCollector`: запуск от `SYSTEM` с максимальными правами,
   триггеры «при старте системы» и «однократно через 1 минуту с повтором каждые
   `IntervalMinutes` минут», `MultipleInstances=IgnoreNew`,
   `ExecutionTimeLimit=10m`, до 2 перезапусков при сбое, запуск от батареи,
   `StartWhenAvailable`. Действие:

   ```
   C:\ProgramData\HWCollector\hwcollector.exe -Mode File
   ```

8. Если не указан `-SkipTaskStart`: запускает задачу и ждёт появления свежего
   `out\hw_metrics.json` (до 120 с).
9. Если не указан `-SkipAgent`: создаёт
   `zabbix_agent2.d\hwmetrics.conf`:

   ```ini
   # Managed by HardwareCollector deploy\install.ps1
   UserParameter=hwmetrics.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetCached
   ```

10. Запускает службу `Zabbix Agent 2`, если она остановлена, или перезапускает её.
11. Создаёт правило firewall `Zabbix Agent 2 (TCP 10050)` (входящее, TCP 10050,
    профили Domain/Private), если правила ещё нет.
12. Выполняет самопроверку:
    `zabbix_agent2.exe -c <zabbix_agent2.conf> -t hwmetrics.get` — ожидается JSON с
    `"schema":1`.
13. Удаляет оставшиеся `*.old.*` от предыдущих обновлений, если они уже не заняты.

Ожидаемый финал интерактивной установки:

```
[hh:mm:ss] Installing HwCollector from ... to C:\ProgramData\HWCollector
[hh:mm:ss] Payload deployed (hwcollector.exe, config, LHM runtime, template).
[hh:mm:ss] Configuration aligned: LHM path C:\ProgramData\HWCollector\lib\LibreHardwareMonitorLib.dll, cache age 300 s.
[hh:mm:ss] Scheduled task 'HWCollector' registered (SYSTEM, every 1 minute(s)).
[hh:mm:ss] First snapshot written: 27153 bytes, task state Running, last result 0x0
[hh:mm:ss] Zabbix user parameter written: C:\Program Files\Zabbix Agent 2\zabbix_agent2.d\hwmetrics.conf
[hh:mm:ss] Service 'Zabbix Agent 2' is Running.
[hh:mm:ss] Agent check OK: 27282 chars returned by hwmetrics.get
[hh:mm:ss] Installation complete.
```

### Прямой запуск `install.exe`

Если setup-обёртка не нужна, `dist\install.exe` можно запустить напрямую
(параметры те же, кроме `-Uninstall`, `-RemoveData`, `-NoPause`):

```powershell
.\install.exe -Quiet -IntervalMinutes 5
```

`install.exe` ищет payload в своём каталоге (`dist\`), в `dist\` относительно
`deploy\` или в `deploy\bin\`; для работы нужны `hwcollector.exe`, `config\`,
`lib\` и `zabbix_template_hwcollector.yaml` рядом.

## 2. Проверка на хосте

```powershell
# Метаданные exe
(Get-Item C:\ProgramData\HWCollector\hwcollector.exe).VersionInfo |
    Select-Object FileVersion, ProductName, CompanyName, LegalCopyright

# Состояние задачи и последний результат
Get-ScheduledTask -TaskName HWCollector | Select-Object TaskName, State
Get-ScheduledTaskInfo -TaskName HWCollector |
    Select-Object LastRunTime, LastTaskResult, NextRunTime
(Get-ScheduledTask -TaskName HWCollector).Triggers |
    ForEach-Object { if ($_.Repetition) { $_.Repetition.Interval } }

# Снимок и его размер
Get-Item C:\ProgramData\HWCollector\out\hw_metrics.json |
    Select-Object Length, LastWriteTime

# Валидность JSON и ключевые поля
$j = Get-Content C:\ProgramData\HWCollector\out\hw_metrics.json -Raw -Encoding UTF8 |
    ConvertFrom-Json
"schema=$($j.schema) version=$($j.collector.version) health=$($j.summary.health_status) errors=$(@($j.collector.errors).Count)"

# Лог
Get-Content C:\ProgramData\HWCollector\logs\hwcollect.log -Tail 20 -Encoding UTF8

# Проверка именно через агент (локальный zabbix_get будет отклонён allow-list)
& 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.exe' `
    -c 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.conf' `
    -t hwmetrics.get
```

Ожидается: `FileVersion = 1.0.1.0`, `CompanyName = Andrey Shikov`,
`ProductName = HwCollector`, `LastTaskResult = 0`, `schema=1`,
`version=1.0.1`, `health=ok`, `errors=0`, а `zabbix_agent2.exe -t hwmetrics.get`
возвращает строку с `"schema":1`.

Локальный `zabbix_get -s 127.0.0.1` не подходит: агент принимает пассивные
подключения только с адресов из `Server=`, поэтому такой запрос отклоняется.

## 3. Настройка Zabbix

### 3.1. Импорт шаблона

UI: **Data collection → Templates → Import**, выбрать
`C:\ProgramData\HWCollector\zabbix_template_hwcollector.yaml` (он же лежит в
`dist\` и `deploy\`), включить создание новых элементов.

Файл — канонический экспорт из Zabbix 8.0. Он содержит 71 item, 19 триггеров,
8 LLD-правил, 46 прототипов items, 21 прототип триггеров и 22 макроса. Все
отображаемые наименования items, LLD-правил, триггеров, описания и opdata — на
русском языке; технические ключи `hwmetrics.*` и JSONPath остаются латинскими.

### 3.2. Привязка к хосту

1. Убедиться, что у хоста есть интерфейс **Zabbix agent** с IP целевой машины и
   портом 10050.
2. **Data collection → Hosts → <хост> → Templates**, добавить
   `HwCollector Hardware Metrics`.
3. Проверить, что макросы `{$HW.*}` видны на хосте (наследуются из шаблона) и при
   необходимости переопределить пороги и интервальные макросы на уровне хоста.

### 3.3. Согласование интервала

Интервал задачи установщика (`-IntervalMinutes`), период master-item
(`{$HW.COLLECT.INTERVAL}`), период `nodata()` (`{$HW.NODATA.PERIOD}`) и допустимый
возраст снимка (`{$HW.DATA.AGE.MAX}`) должны быть согласованы. По умолчанию
установщик ставит 1 минуту, а шаблон — `1m` / `5m` / `180` с.

| Интервал сбора | `-IntervalMinutes` | `{$HW.COLLECT.INTERVAL}` | `{$HW.NODATA.PERIOD}` | `{$HW.DATA.AGE.MAX}` | `CollectorMaxAgeSec` (авто) |
|---|---|---|---|---|---|
| 1 минута (по умолчанию) | `1` | `1m` | `5m` | `180` | 300 с |
| 5 минут | `5` | `5m` | `15m` | `960` | 600 с |
| 15 минут | `15` | `15m` | `45m` | `2760` | 1800 с |

При установке с `-IntervalMinutes 5` установщик сам выставит
`CollectorMaxAgeSec=600` и расписание задачи на 5 минут; в Zabbix нужно
переопределить три макроса (на хосте или в копии шаблона для парка). Подробные
профили и расчёт нагрузки — в [06-roadmap.md](06-roadmap.md).

### 3.4. Первые данные

Через 1–2 минуты (для интервала 5m — после первого опроса master и следующего
запуска LLD) в **Latest data** по фильтру `hwmetrics.` должны появиться значения:

- `hwmetrics.collector.version` = `1.0.1`;
- `hwmetrics.summary.health` = `ok`;
- `hwmetrics.cpu.load` (HwCollector: загрузка CPU), `hwmetrics.cpu.temperature`
  (HwCollector: температура CPU);
- `hwmetrics.storage.disks_total` = 4 (на стенде);
- обнаруженные LLD-items: `hwmetrics.disk.health[disk0]`,
  `hwmetrics.gpu.item.temperature[gpu0]`, `hwmetrics.ram.size[...]`,
  `hwmetrics.fan.rpm[...]`.

На стенде после привязки шаблона: 176 items (71 шаблонный + 105 обнаруженных LLD),
175 не-master items с данными, 0 unsupported, 0 ошибок items и триггеров.

Особенность: master `hwmetrics.get` имеет `history=0`, поэтому его `lastclock`
может быть `0`; наличие данных проверяйте по dependent items, в первую очередь по
`hwmetrics.collected_at`.

## 4. Автоматическая пересборка шаблона

Если нужно изменить состав items/триггеров, правится `tests\build_template.ps1` и
запускается:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_template.ps1
```

Скрипт:

1. Генерирует `tools\template_source.json`.
2. Удаляет существующий шаблон с именем `HwCollector Hardware Metrics`.
3. Импортирует новый шаблон через `configuration.import` (`format=json`).
4. Экспортирует канонический YAML в `deploy\zabbix_template_hwcollector.yaml`.

Параметры подключения: `-Server`, `-User`, `-Password`, `-TemplateName`.
По умолчанию используются `http://192.168.0.166/api_jsonrpc.php`, `Admin`/`zabbix`.
**Для production смените пароль и не храните его в скрипте.**

Важно: после пересборки templateid меняется, а привязка к хосту теряется. Нужно
снова привязать шаблон к хосту. Импорт YAML через API на этом сервере зависает
(>45 с), поэтому автоматизация использует JSON-импорт, а YAML — для ручного
импорта и резервной копии. После пересборки шаблона пересоберите дистрибутив
(`tests\build_exe.ps1`), чтобы обновить YAML внутри `payload.zip` и setup exe.

## 5. Обновление

Единый setup exe идемпотентен: повторный запуск обновляет файлы, задачу и
UserParameter, сохраняя существующую конфигурацию (кроме выравниваемых
`LhmLibraryPath` и `CollectorMaxAgeSec`).

```powershell
# Обновление с сохранением интервала 5 минут
.\HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5

# Обновление только логики сбора без немедленного запуска задачи
.\HwCollector-Setup-1.0.1.exe -Quiet -NoPause -SkipTaskStart
```

Что происходит при обновлении:

- задача и процессы коллектора останавливаются, файлы копируются с пропуском
  одинаковых по SHA256; заблокированные файлы заменяются через rename-aside и
  отложенное удаление до перезагрузки;
- `config\hwcollector.json` сохраняется, но в нём обновляются `LhmLibraryPath` и
  `CollectorMaxAgeSec` (файл перезаписывается в отформатированном виде);
- задача регистрируется заново с интервалом из `-IntervalMinutes`; **если параметр
  не передан, интервал сбрасывается на 1 минуту**;
- устаревший каталог `src` удаляется, оставшиеся `*.old.*` вычищаются;
- агент перезапускается, выполняется самопроверка.

Обновление шаблона:

1. Пересобрать шаблон (раздел 4) или импортировать новый YAML в Zabbix.
2. Привязать шаблон к хосту (после пересборки templateid новый).
3. Проверить unsupported items и триггеры.

## 6. Удаление

Через setup exe:

```powershell
# Удалить задачу, UserParameter и перезапустить агент; данные сохранить
.\HwCollector-Setup-1.0.1.exe -Uninstall

# Полное удаление без диалогов, включая C:\ProgramData\HWCollector
.\HwCollector-Setup-1.0.1.exe -Uninstall -RemoveData -Quiet -NoPause
```

Или напрямую `dist\uninstall.exe`:

```powershell
.\uninstall.exe -Quiet -RemoveData
```

Что удаляется:

- задача `HWCollector` (предварительно останавливается);
- процессы коллектора, запущенные из `TargetRoot`;
- файл `zabbix_agent2.d\hwmetrics.conf`;
- запущенный агент перезапускается, чтобы сбросить UserParameter;
- при `-RemoveData` — каталог `TargetRoot` целиком (с повторами и остановкой
  процессов, которые могли быть запущены агентом);
- временный каталог setup.

Что **не** удаляется автоматически:

- шаблон и привязка к хосту в Zabbix (удалите вручную или через API);
- правило firewall `Zabbix Agent 2 (TCP 10050)`, созданное установщиком (удалите
  вручную, если оно больше не нужно);
- сам setup exe в каталоге распространения.

## 7. Настройка агента

Рекомендуемые параметры `zabbix_agent2.conf`:

```ini
Server=192.168.0.166
ServerActive=192.168.0.166
Hostname=RABST02
Timeout=30
```

`Timeout=30` нужен на случай синхронной сборки при отсутствии кэша: она занимает
14–20 с. Для штатного режима `GetCached` ответ ~1,2 с, но 30 с даёт запас. В
Zabbix Server/Proxy параметр `Timeout` для пассивных проверок также должен
позволять ожидание до 30 с. UserParameter-файлы из `zabbix_agent2.d` подключаются
автоматически; после изменения файла службу нужно перезапустить.

## 8. Частые ошибки установки

| Симптом | Причина | Решение |
|---|---|---|
| `Administrator privileges are required` | Запуск без повышения прав | Запустить setup exe от имени администратора |
| `Setup payload not found` | Повреждён или переименован setup exe / запущен `install.exe` без payload рядом | Использовать `HwCollector-Setup-1.0.1.exe` из `dist\`; для `install.exe` держать рядом `hwcollector.exe`, `config\`, `lib\` |
| `0x80131515` при загрузке LHM | Кириллица в пути к DLL | Разместить в `C:\ProgramData\HWCollector\lib`; установщик выравнивает `LhmLibraryPath` |
| Служба `Zabbix Agent 2` не найдена | Нестандартное имя службы/каталог | Передать `-AgentServiceName` и `-AgentConfDir` или установить агент стандартно |
| `zabbix_get` с localhost отклонён | `Server=` не содержит 127.0.0.1 | Проверять через `zabbix_agent2.exe -t hwmetrics.get` |
| Нет данных в Zabbix, агент работает | Шаблон не привязан или не тот интерфейс | Привязать шаблон, проверить IP/порт интерфейса и `Server=` |
| `Timeout while executing a shell script` | Синхронная сборка дольше таймаута агента | Увеличить `Timeout` до 30 с, проверить кэш и задачу |
| После пересборки шаблона нет данных | Потеряна привязка к хосту (новый templateid) | Привязать шаблон заново |
| Сразу после установки сработал «снимок метрик устарел» | Интервал задачи больше `{$HW.DATA.AGE.MAX}` | Согласовать макросы по таблице раздела 3.3 |
| После обновления интервал стал 1 минута | setup без `-IntervalMinutes` перерегистрировал задачу | Запустить setup с нужным `-IntervalMinutes` |
| `ERROR: ... used by another process` при обновлении | Файл занят процессом вне `TargetRoot` или антивирусом | Установщик делает rename-aside и отложенное удаление; перезапустить setup или перезагрузить ПК, проверить антивирус |
| Антивирус блокирует exe | Эвристика к ps2exe-упакованным exe | Подписать exe (Authenticode) и добавить в исключения после пилотного теста |

Массовое развёртывание (GPO, SCCM, Intune), Zabbix proxies и профили интервалов
описаны в [06-roadmap.md](06-roadmap.md).
