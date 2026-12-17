# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s36(d):
    s, top = d.content("04 · Развёртывание", "Централизованное развёртывание: GPO, SCCM, Intune",
                       "Один setup exe с тихими параметрами и кодами возврата 0/1: установка, обновление и удаление "
                       "без ручных операций на рабочей станции.")
    add_code(s, 0.62, 1.78, 12.09, 1.02, [
        ("Install:    HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5", "86EFAC"),
        ("Uninstall:  HwCollector-Setup-1.0.1.exe -Uninstall -Quiet -NoPause", "FDE68A"),
        ("Return:     0 — успех, 1 — ошибка    ·    Detection: C:\\ProgramData\\HWCollector\\hwcollector.exe  FileVersion 1.0.1.0", "7DD3FC"),
    ], size=8.8, title="ТИХАЯ УСТАНОВКА, УДАЛЕНИЕ И КОНТРОЛЬ РЕЗУЛЬТАТА", padding=0.14)

    cards = [
        ("GPO", "Доменный Active Directory", C["blue"], "EAF2FF", [
            "**Computer Policy → Windows Settings → Scripts → Startup.** Скрипт `.cmd` или `.ps1` с BOM копирует setup exe с `\\\\domain\\share\\HwCollector\\` в локальный кэш.",
            "Запуск с ожиданием: `start /wait` или `Start-Process -Wait` с `-Quiet -NoPause -IntervalMinutes 5`; код возврата — в лог или Event Log.",
            "Startup-скрипты выполняются от `SYSTEM`, поэтому проверка прав администратора проходит; установка идемпотентна и при каждом запуске обновляет версию.",
            "Готового MSI нет — «Software Installation» через GPO не применяется. Используйте startup-скрипт или SCCM / Intune.",
        ]),
        ("SCCM", "Configuration Manager", C["teal"], "E6FFFA", [
            "**Application → Script Installer / Manual:** install — `HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5`, запуск от `SYSTEM`, 64-битный процесс.",
            "Uninstall — `HwCollector-Setup-1.0.1.exe -Uninstall -Quiet -NoPause`; setup exe должен быть доступен из кэша SCCM или распространяемого каталога.",
            "**Detection Method:** файл `C:\\ProgramData\\HWCollector\\hwcollector.exe`, версия `1.0.1.0` (FileVersion), либо наличие + версия.",
            "Return codes: `0` — success, `1` — failure (не помечайте 1 как soft reboot). Требования: Windows x64, установленный Zabbix Agent 2.",
        ]),
        ("Intune", "Win32 app · .intunewin", C["violet"], "EDE9FE", [
            "Упакуйте каталог с setup exe в `.intunewin` через `IntuneWinAppUtil.exe`.",
            "**Install command:** `HwCollector-Setup-1.0.1.exe -Quiet -NoPause -IntervalMinutes 5`; **Uninstall command:** `HwCollector-Setup-1.0.1.exe -Uninstall -Quiet -NoPause`.",
            "**Install behavior:** System, device context; требования — Windows 10/11 x64.",
            "**Detection rule:** файл `C:\\ProgramData\\HWCollector\\hwcollector.exe`, версия `1.0.1.0` (или наличие `config\\hwcollector.json` + exe). Return codes: `0` success, `1` failure.",
        ]),
    ]
    for i, (title, sub, col, bg, bullets) in enumerate(cards):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 2.94, 3.93, 2.98, accent=col, bar="top")
        add_text(s, x + 0.16, 3.08, 1.8, 0.28, title, size=14.0, color=col, bold=True)
        add_text(s, x + 1.30, 3.12, 2.46, 0.22, sub, size=7.8, color=C["muted"], align=PP_ALIGN.RIGHT)
        add_text(s, x + 0.16, 3.42, 3.60, 0.22, "Как настроить", size=7.6, color=C["faint"], bold=True)
        add_bullets(s, x + 0.16, 3.68, 3.62, 2.12, bullets, size=7.75, space_after=4.5, line_spacing=0.99,
                    bullet_color=col, color=C["slate"])

    add_card(s, 0.62, 6.04, 12.09, 0.80, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 6.12, 5.8, 0.62,
             "**Другие средства:** PDQ Deploy / Inventory, ManageEngine Endpoint Central, Ansible (`win_package`), "
             "PowerShell Remoting (`Copy-Item` + `Invoke-Command`). Везде передавайте `-IntervalMinutes` и проверяйте код возврата.",
             size=7.9, color=C["slate"], line_spacing=1.02)
    add_text(s, 6.76, 6.12, 5.78, 0.62,
             "**Подключение к Zabbix:** хосты — массово через API или auto-registration; группы `HW/1m`, `HW/5m`, `HW/15m` — "
             "под профили макросов. После волны сверяйте `hwmetrics.collector.version = 1.0.1` и свежесть `collected_at`.",
             size=7.9, color=C["slate"], line_spacing=1.02)
    d.notes(s, "Для парка HwCollector поставляется одним setup exe с тихими параметрами. Команда установки — Quiet, NoPause и "
               "нужный IntervalMinutes; удаление — Uninstall, Quiet, NoPause. Коды возврата простые: ноль — успех, единица — ошибка. "
               "Контроль наличия — по файлу hwcollector.exe с версией 1.0.1.0. Для GPO используется startup-скрипт: он копирует "
               "установщик с шары и запускает с ожиданием; MSI нет, поэтому Software Installation не подходит. Для SCCM — ручной "
               "тип приложения с detection method по версии файла. Для Intune — упаковка в intunewin, установка в system context и "
               "та же detection rule. После развёртывания волнами сверяйте версию и свежесть снимков в Zabbix.")
