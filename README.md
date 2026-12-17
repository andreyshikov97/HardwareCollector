# HwCollector 1.0.1

**Автор:** Andrey Shikov

Универсальная Windows-утилита для Zabbix: инвентаризация оборудования, сенсоры
(LibreHardwareMonitor), SMART и остаточный ресурс дисков, загрузка CPU/GPU/RAM/дисков,
температуры, напряжения, вентиляторы и СЖО. Все наименования items, LLD-правил и
триггеров в шаблоне — на русском языке.

- Один JSON-снимок → master-item `hwmetrics.get` → dependent items и LLD в Zabbix.
- Поставка 1.0.1 — скомпилированные `.exe`: `hwcollector.exe`, `install.exe`,
  `uninstall.exe` и единый установочный пакет `HwCollector-Setup-1.0.1.exe`.
- Установка: задача планировщика от `SYSTEM` + UserParameter Zabbix Agent 2.
- Шаблон Zabbix 8.0: 71 item, 19 общих триггеров, 8 LLD-правил, 46 прототипов
  items, 21 прототип триггеров, 22 макроса. На стенде: 176 items, 0 unsupported,
  69 триггеров HwCollector (19 общих + 50 LLD), 0 проблем.
- Масштабируется на тысячи устройств: настраиваемый интервал сбора, макросы
  `{$HW.COLLECT.INTERVAL}` / `{$HW.NODATA.PERIOD}` / `{$HW.DATA.AGE.MAX}`, тихая
  установка для GPO/SCCM/Intune, работа через Zabbix proxies.

## Быстрый старт

1. Скопировать на целевой ПК `dist\HwCollector-Setup-1.0.1.exe` и запустить его
   от имени администратора:

   ```powershell
   cd dist
   .\HwCollector-Setup-1.0.1.exe
   ```

   Для автоматического развёртывания без диалогов:

   ```powershell
   .\HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5
   ```

2. Импортировать в Zabbix 8.0 файл `zabbix_template_hwcollector.yaml`
   (устанавливается в `C:\ProgramData\HWCollector\` и лежит в `dist\`).
3. Привязать шаблон `HwCollector Hardware Metrics` к хосту (или группе хостов) с
   интерфейсом Zabbix agent, указывающим на этот ПК.
4. Проверить `Latest data` по ключам `hwmetrics.*`.

Для парка из тысяч ПК интервал сбора задаётся одинаково на хосте и в шаблоне:
`-IntervalMinutes 5` при установке и макросы `{$HW.COLLECT.INTERVAL}=5m`,
`{$HW.NODATA.PERIOD}=15m`, `{$HW.DATA.AGE.MAX}=960` в Zabbix. Подробные профили
нагрузки, proxies и централизованное развёртывание — в
[docs/06-roadmap.md](docs/06-roadmap.md).

## Документация

Полный комплект — в [docs/README.md](docs/README.md):

- [Архитектура](docs/01-architecture.md)
- [Установка и настройка](docs/02-installation.md)
- [Каталог метрик](docs/03-metrics.md)
- [Шаблон, макросы и триггеры](docs/04-zabbix-template.md)
- [Эксплуатация и диагностика](docs/05-operations.md)
- [Масштабирование, ограничения и план развития](docs/06-roadmap.md)
- [Презентация проекта](presentation/HwCollector-1.0.1.pptx) — 41 слайд о работе
  утилиты, метриках и мониторинге в Zabbix (с заметками докладчика).

## Состав

```
dist\       готовый пакет: HwCollector-Setup-1.0.1.exe, hwcollector.exe, install.exe,
            uninstall.exe, config\, lib\, zabbix_template_hwcollector.yaml
src\        исходные PowerShell-модули коллектора (компилируются в hwcollector.exe)
deploy\     исходные install/uninstall/setup и канонический YAML шаблона
tests\      build_exe.ps1, build_template.ps1 и отладочные скрипты
docs\       документация
presentation\  презентация HwCollector-1.0.1.pptx и скрипты её сборки
tools\      LibreHardwareMonitor runtime и служебные материалы
config\     конфигурация по умолчанию
```

## Требования

Windows 10/11 или Windows Server (x64) с компонентом Windows PowerShell 5.1,
права администратора, Zabbix 8.0, Zabbix Agent 2, TCP 10050. Каталог установки —
без кириллицы (`C:\ProgramData\HWCollector`).

## Совместимость

Шаблон собран под Zabbix 8.0. `smartctl` опционален: без него работают нативный ATA
SMART, LHM NVMe и `Get-StorageReliabilityCounter`. Пересборка шаблона через
`tests\build_template.ps1` создаёт шаблон с новым templateid, поэтому привязку к
хосту нужно восстановить. Подробности — в [docs/06-roadmap.md](docs/06-roadmap.md).
