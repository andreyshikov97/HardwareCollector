# Эксплуатация и диагностика

## Ежедневные проверки

```powershell
# Метаданные и версия установленного exe
(Get-Item C:\ProgramData\HWCollector\hwcollector.exe).VersionInfo |
    Select-Object FileVersion, ProductName, CompanyName, LegalCopyright

# Задача выполняется и завершается успешно
Get-ScheduledTaskInfo -TaskName HWCollector |
    Select-Object LastRunTime, LastTaskResult, NextRunTime

# Снимок свежий
Get-Item C:\ProgramData\HWCollector\out\hw_metrics.json |
    Select-Object Length, LastWriteTime

# Нет ошибок этапов и проблем
$j = Get-Content C:\ProgramData\HWCollector\out\hw_metrics.json -Raw -Encoding UTF8 |
    ConvertFrom-Json
"schema=$($j.schema) version=$($j.collector.version) health=$($j.summary.health_status) errors=$(@($j.collector.errors).Count)"
$j.collector.errors
$j.issues

# Последние строки лога
Get-Content C:\ProgramData\HWCollector\logs\hwcollect.log -Tail 20 -Encoding UTF8
```

`LastTaskResult=0` — успех. Лог автоматически архивируется в `hwcollect.log.1` при
достижении 5 МБ. В установленном каталоге не должно быть каталога `src` и файлов
`*.ps1` — только `hwcollector.exe`, `config\`, `lib\`, `out\`, `logs\` и
`zabbix_template_hwcollector.yaml`.

## Ручной запуск

```powershell
$collector = 'C:\ProgramData\HWCollector\hwcollector.exe'

# Полная сборка в stdout (без записи кэша)
& $collector -Mode Stdout -NoLog

# Полная сборка с записью кэша
& $collector -Mode File -NoLog

# Проверка кэша глазами агента
& $collector -Mode GetCached | Select-Object -First 1

# Замер времени
Measure-Command { & $collector -Mode File -NoLog } | Select-Object TotalSeconds
```

Для отладки конкретного провайдера при разработке используются скрипты из
`tests\` (`debug_lhm_sensors.ps1`, `debug_smart.ps1`, `debug_memory_gpu.ps1`,
`debug_smbios.ps1`, `show_snapshot.ps1`); на целевой ПК они не устанавливаются.

## Проверка через Zabbix API

Скрипт ниже выводит состояние items, LLD-правил и триггеров HwCollector на хосте.
Важно передавать тело запроса как UTF-8 байты и использовать заголовок
`Authorization: Bearer <token>`: в Zabbix 8.0 старый параметр `auth` в теле уже не
принимается, а `Invoke-RestMethod` со строкой может испортить кириллицу.

```powershell
$srv = 'http://192.168.0.166/api_jsonrpc.php'

function CallApi($method, $params, $token) {
    $req = @{ jsonrpc = '2.0'; method = $method; params = $params; id = 1 } |
        ConvertTo-Json -Depth 20 -Compress
    $headers = @{}
    if ($token) { $headers.Authorization = "Bearer $token" }
    $r = Invoke-WebRequest -Uri $srv -Method Post -ContentType 'application/json-rpc' `
        -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($req)) -UseBasicParsing
    $resp = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) |
        ConvertFrom-Json
    if ($resp.error) { throw "$method : $($resp.error.data)" }
    $resp.result
}

$token  = CallApi 'user.login' @{ username = 'Admin'; password = 'zabbix' } $null
$hostId = (CallApi 'host.get' @{
    output = @('hostid'); filter = @{ host = 'RABST02' }
} $token)[0].hostid

$items = @(CallApi 'item.get' @{
    hostids = @($hostId); output = @('key_', 'state', 'error', 'lastclock')
} $token | Where-Object { $_.key_ -like 'hwmetrics.*' })

$nonMaster = @($items | Where-Object { $_.key_ -ne 'hwmetrics.get' })
"hwmetrics items: $($items.Count), non-master with data: $(@($nonMaster | Where-Object { [long]$_.lastclock -gt 0 }).Count)"
"unsupported: $(@($items | Where-Object { $_.state -ne '0' }).Count), item errors: $(@($items | Where-Object { $_.error -and $_.error.Trim() }).Count)"
$items | Where-Object { $_.state -ne '0' -or ($_.error -and $_.error.Trim()) } |
    ForEach-Object { "  $($_.key_) :: $($_.error)" }

$allTriggers = @(CallApi 'trigger.get' @{
    hostids = @($hostId); output = @('description', 'priority', 'value', 'state', 'error')
} $token)
$hwTriggers = @($allTriggers | Where-Object {
    $_.description -match '^(HwCollector:|Диск \[|GPU \[|RAM \[|Вентилятор CPU \[|Помпа \[)'
})
"hw triggers: $($hwTriggers.Count), PROBLEM: $(@($hwTriggers | Where-Object { $_.value -eq '1' }).Count), error/unknown: $(@($hwTriggers | Where-Object { $_.state -ne '0' -or ($_.error -and $_.error.Trim()) }).Count)"
$hwTriggers | Where-Object { $_.state -ne '0' -or ($_.error -and $_.error.Trim()) } |
    ForEach-Object { "  $($_.description) :: $($_.error)" }

$lld = @(CallApi 'discoveryrule.get' @{
    hostids = @($hostId); output = @('name', 'key_', 'state', 'error')
} $token | Where-Object { $_.key_ -like 'hwmetrics.*' })
"hw LLD rules: $($lld.Count), with errors: $(@($lld | Where-Object { $_.state -ne '0' -or ($_.error -and $_.error.Trim()) }).Count)"

CallApi 'user.logout' @{} $token | Out-Null
```

Ожидаемый результат на здоровом стенде: `hwmetrics items: 176`,
`non-master with data: 175`, `unsupported: 0`, `item errors: 0`,
`hw triggers: 69` (19 общих + 50 обнаруженных LLD), `PROBLEM: 0`,
`error/unknown: 0`, `hw LLD rules: 8`, `with errors: 0`.

Проверка подстановки макросов в выражения триггеров:

```powershell
$tplId = (CallApi 'template.get' @{
    output = @('templateid'); filter = @{ host = 'HwCollector Hardware Metrics' }
} $token)[0].templateid
CallApi 'trigger.get' @{
    templateids = @($tplId); output = @('description', 'expression')
    expandExpression = $true
} $token |
    Where-Object { $_.description -match 'нет данных|устарел' } |
    ForEach-Object { "$($_.description): $($_.expression)" }
```

Должно вернуться `nodata(...collected_at,5m)=1` и
`now()-last(...collected_at)>180` (значения по умолчанию; при переопределении
макросов на хосте подставятся значения хоста).

## Типовые проблемы

### Нет данных в Zabbix

1. Проверить задачу и файл снимка (раздел «Ежедневные проверки»).
2. Проверить агент:

   ```powershell
   & 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.exe' `
       -c 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.conf' -t hwmetrics.get
   ```

3. Если агент возвращает JSON, а Zabbix — нет: проверить интерфейс хоста (IP/порт
   10050), привязку шаблона, `Server=` в конфиге агента, firewall.
4. Если агент возвращает ошибку — смотреть `zabbix_agent2.log` и
   `C:\ProgramData\HWCollector\logs\hwcollect.log`.
5. Убедиться, что в `zabbix_agent2.d\hwmetrics.conf` прописан путь к
   `hwcollector.exe`, а не к старому `powershell.exe ... HwCollector.ps1`; при
   необходимости переустановить пакет setup exe.

### Агент не находит UserParameter или exe

Убедиться, что файл `C:\ProgramData\HWCollector\hwcollector.exe` существует и
запускается вручную (`-Mode GetCached`), а `hwmetrics.conf` содержит:

```ini
UserParameter=hwmetrics.get,"C:\ProgramData\HWCollector\hwcollector.exe" -Mode GetCached
```

После правки файла перезапустить службу `Zabbix Agent 2`. Если установка была
нестандартной (`-TargetRoot`), путь в `hwmetrics.conf` должен соответствовать
каталогу установки.

### `0x80131515` при загрузке LibreHardwareMonitorLib

Причина — кириллица или спецсимволы в пути к DLL. Разместите библиотеку на
ASCII-пути (`C:\ProgramData\HWCollector\lib`) и укажите этот путь в
`config\hwcollector.json` → `LhmLibraryPath`. Установщик делает это автоматически
при каждом запуске.

### Master обрабатывается, dependent items пустые

Проверить в **Latest data → Item** ошибку preprocessing. Типичные причины:

- JSONPath не совпадает с фактическим JSON (переименовали поле в провайдере);
- тип значения не подходит (например, `null` для numeric);
- для счётчика нужен `CUSTOM_VALUE=0`;
- для текста остался литерал `null` — добавьте `STR_REPLACE`.

После правки шаблона пересоберите его и привяжите заново. Помните, что master
`hwmetrics.get` имеет `history=0` — его `lastclock` может быть `0`, это нормально;
смотрите `hwmetrics.collected_at`.

### Item unsupported у части дисков

Отсутствующие SMART-атрибуты (`pending`, `reported_uncorrect`, NVMe
`media_errors`) не должны давать `Value "null" is not suitable for Numeric`. Сейчас:

- коллектор отдаёт `0` для отсутствующих счётчиков;
- в прототипах остаётся `CUSTOM_VALUE=0` как страховка.

Если появился новый необязательный счётчик, добавьте `-ErrorValue '0'` в
`New-DepItemProto` или нормализуйте поле в провайдере.

### Нет SMART/NVMe данных

- Проверить `storage_map.<id>.smart.source` и `smart.status`.
- SATA: нужен запуск от администратора; нативный ATA SMART может быть недоступен
  на некоторых RAID-контроллерах.
- NVMe: LHM должен получить доступ к контроллеру; `Get-StorageReliabilityCounter`
  часто отдаёт `Wear=0` и пустые часы — это нормально, используйте LHM.
- `smartctl.exe` в поставку не входит и опционален. Если он установлен, укажите
  путь в `SmartCtlPath`; при отсутствии используются ATA WMI/LHM/reliability.
- Ошибка `Failed to execute smartctl ... file does not exist` в Zabbix может
  относиться к другому шаблону (например, стороннему `smart.disk.discovery`),
  который требует установленный `smartmontools`. HwCollector его не требует.

### Триггер «HwCollector: снимок метрик устарел»

1. `Get-ScheduledTaskInfo` — задача не запускается или падает.
2. Проверить `LastTaskResult` и лог.
3. Запустить вручную `hwcollector.exe -Mode File -NoLog` и посмотреть ошибку.
4. Проверить свободное место и права на `C:\ProgramData\HWCollector\out`.
5. Проверить, что макрос `{$HW.DATA.AGE.MAX}` согласован с интервалом задачи
   (для 5m — не менее 960 с, для 15m — 2760 с).

Триггер срабатывает, если `now()-last(collected_at) > {$HW.DATA.AGE.MAX}` (180 с по
умолчанию — три интервала по 1 минуте).

### Триггер «HwCollector: нет данных об оборудовании»

`nodata()` перенесён с master на `hwmetrics.collected_at`, потому что у master
`history=0`, и использует макрос `{$HW.NODATA.PERIOD}` (5m по умолчанию; для
интервала 5m рекомендуется 15m). Если сработал — агент не отдаёт JSON в течение
этого периода: проверьте агент, UserParameter, сеть и задачу.

### После пересборки шаблона пропали данные

`build_template.ps1` удаляет шаблон по имени и создаёт новый с новым templateid.
Привязка к хосту теряется. Привяжите `HwCollector Hardware Metrics` заново.
Обнаруженные items пересоздадутся при следующем запуске LLD (обычно в течение
одного-двух интервалов опроса).

### Локальный `zabbix_get` отклонён

Агент принимает пассивные подключения только с адресов из `Server=`. Запрос с
`127.0.0.1` отклоняется, даже если агент исправен. Используйте
`zabbix_agent2.exe -c ... -t hwmetrics.get` или временно добавьте localhost в
`Server=` (не рекомендуется на production).

### Сборка дольше таймаута агента

Полная сборка занимает 14–20 с. Если `Timeout` агента меньше, увеличьте его до 30 с.
При штатном кэше (`GetCached`) ответ ~1,2 с. Если сборка стала заметно дольше,
проверьте LHM, WMI и SMART; при необходимости уменьшите объём данных
(`IncludeSmartAttributes=false`, `CollectVolumes=false`). Если кэш удалён,
первый запрос `GetCached` выполнит синхронную сборку — она должна укладываться в
`Timeout`.

### Снимок приближается к 64 КБ

Zabbix ограничивает значение Text 64 КБ. На стенде снимок ~27 КБ. Если растёт:
отключите массив `attributes` (`IncludeSmartAttributes`), затем `CollectVolumes`,
либо вынесите часть данных в отдельные master-items. Проверяйте размер:

```powershell
(Get-Item C:\ProgramData\HWCollector\out\hw_metrics.json).Length
```

### Кириллица в логах/JSON

JSON пишется в UTF-8 без BOM; при ручном чтении используйте
`Get-Content -Encoding UTF8`. На экране консоли кириллица может выглядеть
искажённой из-за кодовой страницы — проверяйте файл/JSON, а не вывод консоли.
Если вы дорабатываете скрипты в `tests\` или `deploy\`, помните: PowerShell 5.1
читает `.ps1` без BOM как ANSI, поэтому скрипты с кириллицей сохраняются с UTF-8
BOM, а `deploy\*.ps1` — ASCII-only.

### Обновление завершилось ошибкой или остались файлы `*.old.*`

Установщик останавливает задачу и процессы коллектора, пропускает одинаковые по
SHA256 файлы, а заблокированные файлы переименовывает в `*.old.<id>` и планирует
удаление при перезагрузке. Если обновление вернуло код 1, запустите setup exe
ещё раз; при сохранении блокировки перезагрузите ПК или проверьте, не удерживает
ли файл антивирус/сторонний процесс. Оставшиеся `*.old.*` удаляются при следующем
успешном запуске установщика.

### После обновления изменился интервал

Повторный запуск setup exe без `-IntervalMinutes` перерегистрирует задачу с
интервалом 1 минута и `CollectorMaxAgeSec=300`. Передайте нужный
`-IntervalMinutes` и согласуйте макросы шаблона.

## Обслуживание

| Действие | Команда/место |
|---|---|
| Перезапустить сбор | `Start-ScheduledTask -TaskName HWCollector` |
| Перезапустить агент | `Restart-Service 'Zabbix Agent 2'` |
| Обновить/переустановить | `HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes N` |
| Сменить интервал | Повторный запуск setup exe с новым `-IntervalMinutes` + макросы шаблона |
| Пересобрать шаблон | `tests\build_template.ps1` + привязка к хосту |
| Пересобрать дистрибутив | `tests\build_exe.ps1` |
| Экспорт шаблона | `deploy\zabbix_template_hwcollector.yaml` |
| Удалить всё | `HwCollector-Setup-1.0.1.exe -Uninstall -RemoveData -Quiet -NoPause` |
| Резервная копия | `config\hwcollector.json`, `deploy\zabbix_template_hwcollector.yaml`, `src\`, `tests\` |

Кэш `out\hw_metrics.json` можно удалить: при следующем запросе `GetCached`
соберёт его синхронно (это займёт 14–20 с).

## Безопасность

- Задача выполняется от `SYSTEM` с максимальными правами — ограничьте ACL на
  `C:\ProgramData\HWCollector` (запись только администраторам).
- UserParameter запускает фиксированный exe; не добавляйте туда пользовательский
  ввод.
- `Server=`/`ServerActive=` должны указывать только на доверенный Zabbix Server.
- Firewall открывает TCP 10050 только для профилей Domain/Private; на публичных
  интерфейсах правило лучше не включать.
- В `tests\build_template.ps1` не храните production-пароль: передавайте
  `-User`/`-Password` или используйте отдельный API-токен.
- Для Zabbix API используйте отдельного пользователя с правами на шаблоны, а не
  `Admin`.
- Для массового развёртывания подпишите `HwCollector-Setup-1.0.1.exe`,
  `hwcollector.exe`, `install.exe`, `uninstall.exe` сертификатом Authenticode и
  проверьте в пилотной группе, что антивирус не блокирует ps2exe-упакованные exe.

## Известные ограничения стенда

- `smartmontools` не установлен: SourceForge/Cloudflare отдаёт HTML вместо
  установщика. Нативные ATA SMART, LHM NVMe и reliability counters работают;
  `smartctl.exe` в поставку HwCollector не входит.
- Проверено на конфигурации из README (MSI Z690, i7-12700KF, RTX 4080 SUPER,
  3×HDD + NVMe). На ноутбуках и AMD-платформах набор сенсоров может отличаться.
- Шаблон собран под Zabbix 8.0. Для 7.4 формат экспорта/импорта отличается.
- `hwmetrics.get` не имеет истории; это осознанно, см. раздел про триггеры.
- Exe не подписаны Authenticode: в пилоте проверьте политики SmartScreen/антивируса.
- На одном хосте с другими шаблонами могут быть свои ошибки (например, сторонний
  `smart.disk.discovery` без `smartctl` или неверные LLD-правила MAC-адресов); они
  не относятся к HwCollector.
