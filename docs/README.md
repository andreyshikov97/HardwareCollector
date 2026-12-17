# HwCollector 1.0.1 — аппаратные метрики Windows для Zabbix

**Автор:** Andrey Shikov

`HwCollector` — утилита для Windows, которая собирает инвентаризацию оборудования,
показания сенсоров и SMART-данные дисков и публикует их в Zabbix одним JSON-снимком.
Шаблон Zabbix превращает снимок в набор обычных и LLD-метрик, триггеров и пороговых
макросов. Все отображаемые наименования items, LLD-правил и триггеров — на русском
языке; технические ключи `hwmetrics.*` и JSONPath остаются латинскими для
совместимости.

Версия 1.0.1 поставляется скомпилированными `.exe`-файлами и единым установочным
пакетом `HwCollector-Setup-1.0.1.exe`, который не требует исходных скриптов на
целевом ПК.

## Что собирается

- **Инвентаризация:** система, материнская плата, BIOS, чипсет, CPU, GPU (включая
  плату, артикул/серийный номер, VBIOS, драйвер), модули RAM (тип, частота,
  производитель, артикул/серийный номер, слоты), диски (модель, артикул/серийный
  номер, прошивка, тип HDD/SSD, интерфейс SATA/NVMe, объём).
- **Загрузка и объёмы:** CPU, GPU, VRAM, RAM, диски (load/read/write), занятое место
  по физическим дискам.
- **Температуры:** CPU package и максимум по ядрам, GPU core / горячая точка / VRAM,
  HDD/SSD, VRM MOS, PCH, материнская плата, сокет, DIMM.
- **Охлаждение:** обороты CPU-вентилятора, корпусных вентиляторов, помпы; определение
  наличия СЖО и её состояния.
- **Питание:** напряжение CMOS-батарейки, Vcore, DIMM, линии +12 В / +5 В / +3,3 В.
- **SMART:** статус, температура, часы/циклы, переназначенные и ожидающие сектора,
  некорректируемые ошибки/CRC, NVMe wear/spare/media errors; расчёт остаточного
  ресурса в процентах.

## Стенд

Проверено на:

| Параметр | Значение |
|---|---|
| Хост | `RABST02`, Windows 11 Pro 26300 |
| CPU | Intel Core i7-12700KF |
| Материнская плата | MSI MEG Z690 ACE (MS-7D27) |
| GPU | NVIDIA GeForce RTX 4080 SUPER |
| RAM | 2 × 16 ГБ DDR5-6000, 4 слота |
| Накопители | 3 × HDD SATA + 1 × NVMe SSD |
| Zabbix | 8.0, `192.168.0.166` |
| Агент | Zabbix Agent 2, пассивные проверки, TCP 10050 |

Результат приёмочного прогона версии 1.0.1: **176 items на хосте, 0 unsupported,
0 ошибок items, 0 литералов `null`, 19 общих триггеров без ошибок вычисления,
69 триггеров HwCollector (19 общих + 50 LLD), 0 проблем**. Снимок JSON — около
27 КБ, полная сборка 14–20 с, отдача из кэша ~1,2 с.

## Быстрый старт

Скопировать на целевой хост `dist\HwCollector-Setup-1.0.1.exe` и запустить от
имени администратора:

```powershell
cd dist
.\HwCollector-Setup-1.0.1.exe
```

Для автоматической установки на парк без диалогов:

```powershell
.\HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5
```

Установщик распаковывает встроенный payload, раскладывает файлы в
`C:\ProgramData\HWCollector`, создаёт задачу `HWCollector` от `SYSTEM` с выбранным
интервалом, прописывает UserParameter `hwmetrics.get` на `hwcollector.exe`,
перезапускает Zabbix Agent 2 и выполняет самопроверку. Код возврата: `0` — успех,
`1` — ошибка.

В Zabbix:

1. Импортировать `zabbix_template_hwcollector.yaml` (Zabbix 8.0). Файл входит в
   установочный пакет и устанавливается в `C:\ProgramData\HWCollector\`.
2. Привязать шаблон `HwCollector Hardware Metrics` к хосту или группе хостов, у
   которых интерфейс Zabbix agent указывает на этот компьютер.
3. Для интервала, отличного от 1 минуты, согласовать макросы шаблона
   `{$HW.COLLECT.INTERVAL}`, `{$HW.NODATA.PERIOD}` и `{$HW.DATA.AGE.MAX}`.
4. Проверить `Latest data` по ключам `hwmetrics.*`.

## Документация

| Документ | Содержание |
|---|---|
| [01-architecture.md](01-architecture.md) | Архитектура exe-поставки, модули, поток данных, режимы, кэш, масштабирование |
| [02-installation.md](02-installation.md) | Установка через setup exe, тихие параметры, настройка Zabbix, обновление, удаление |
| [03-metrics.md](03-metrics.md) | Каталог метрик, JSON-схема, SMART и расчёт ресурса |
| [04-zabbix-template.md](04-zabbix-template.md) | Шаблон, master/dependent items, русские наименования, макросы, триггеры, LLD |
| [05-operations.md](05-operations.md) | Эксплуатация, диагностика, типовые проблемы, API-проверки |
| [06-roadmap.md](06-roadmap.md) | Масштабирование на тысячи устройств, развёртывание, ограничения и развитие |

## Состав проекта

```
HardwareCollector\
  dist\                      готовый дистрибутив
    HwCollector-Setup-1.0.1.exe  единый установочный/удаляющий пакет
    hwcollector.exe          скомпилированный коллектор
    install.exe              установщик без setup-обёртки
    uninstall.exe            деинсталлятор
    config\hwcollector.json  конфигурация по умолчанию
    lib\*.dll                LibreHardwareMonitor и зависимости
    zabbix_template_hwcollector.yaml  канонический шаблон Zabbix 8.0
  src\HwCollector.ps1        исходный главный сценарий (компилируется в exe)
  src\lib\Common.ps1         конфигурация, логи, JSON, процессы
  src\lib\Smbios.ps1         разбор сырых таблиц SMBIOS
  src\lib\Sensors.Lhm.ps1    загрузка LibreHardwareMonitorLib и сенсоры
  src\lib\Smart.ps1          SMART-провайдеры и расчёт ресурса
  src\lib\Providers.ps1      инвентаризация, GPU/RAM/диски/вентиляторы
  deploy\setup.ps1           bootstrap единого установочного exe
  deploy\install.ps1         установка (exe-payload, задача, UserParameter)
  deploy\uninstall.ps1       удаление
  deploy\zabbix_template_hwcollector.yaml  канонический шаблон Zabbix
  tests\build_exe.ps1        сборка exe, payload.zip и setup exe
  tests\build_template.ps1   генерация, импорт и экспорт шаблона
  tools\                     LHM runtime и служебные материалы
  config\hwcollector.json    рабочая конфигурация
  docs\                      документация
```

## Требования и масштабирование

- Windows 10/11 или Windows Server (x64) с Windows PowerShell 5.1.
- Права администратора для установки (или запуск от `SYSTEM` через GPO/SCCM/Intune).
- Zabbix 8.0 и Zabbix Agent 2 на целевом хосте.
- Свободный TCP 10050 для пассивных проверок либо Zabbix proxy в сегменте.
- Для NVMe и сенсоров используется LibreHardwareMonitorLib 0.9.6 (входит в
  комплект и встраивается в setup payload).
- `smartctl.exe` и `nvidia-smi.exe` опциональны: без них работают нативные источники
  и LHM, часть полей может быть недоступна.

Жёстких ограничений по числу хостов в коде, шаблоне или установщике нет. Нагрузка
на Zabbix определяется числом метрик, интервалом и удержанием истории; поэтому
интервал вынесен в параметр установщика `-IntervalMinutes` и макрос шаблона
`{$HW.COLLECT.INTERVAL}`, а для тысяч устройств предусмотрены Zabbix proxies и
централизованное развёртывание. Расчёты нагрузки и рекомендации — в
[06-roadmap.md](06-roadmap.md).

## Совместимость

- Шаблон рассчитан на Zabbix 8.0; для 7.4 потребуется адаптация формата.
- `LibreHardwareMonitorLib.dll` должен лежать на пути **без кириллицы**
  (`C:\ProgramData\HWCollector\lib`), иначе загрузка сборки падает с `0x80131515`;
  установщик использует именно этот ASCII-путь по умолчанию.
- Пересборка шаблона через `tests\build_template.ps1` удаляет и создаёт шаблон
  заново: templateid меняется, привязку к хосту нужно восстановить.
- `hwmetrics.get` — master-элемент с `history=0`; у него нет собственной истории,
  поэтому `nodata()` и расчёт возраста снимка выполняются по
  `hwmetrics.collected_at`.
- `smartmontools` не входит в поставку; используются нативный ATA SMART, LHM для
  NVMe и `Get-StorageReliabilityCounter` как резерв.
