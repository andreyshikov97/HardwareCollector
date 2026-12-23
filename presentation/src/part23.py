# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s41(d):
    s, top = d.content("04 · Развёртывание", "Централизованное развёртывание: GPO, SCCM, Intune",
                       "Один setup exe 1.0.3 с тихими параметрами и кодами возврата 0/1: установка, обновление и удаление "
                       "без ручных операций на рабочей станции.")
    add_code(s, 0.62, 1.78, 12.09, 1.08, [
        ("Install:    HwCollector-Setup-1.0.3.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12", "86EFAC"),
        ("Uninstall:  HwCollector-Setup-1.0.3.exe -Uninstall -Quiet -NoPause", "FDE68A"),
        (r"Return:     0 — успех, 1 — ошибка    ·    Detection: C:\ProgramData\HWCollector\hwcollector.exe  FileVersion 1.0.3.0", "7DD3FC"),
    ], size=8.6, title="ТИХАЯ УСТАНОВКА, УДАЛЕНИЕ И КОНТРОЛЬ РЕЗУЛЬТАТА", padding=0.14)
    cards = [
        ("GPO", "Доменный Active Directory", C["blue"], [
            "**Computer Policy → Windows Settings → Scripts → Startup.** Скрипт `.cmd` или `.ps1` копирует setup exe с сетевой шары в локальный кэш.",
            "Запуск с ожиданием: `start /wait` или `Start-Process -Wait` с `-Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12`; код возврата — в лог или Event Log.",
            "Startup-скрипты выполняются от `SYSTEM`, поэтому установка идемпотентна и при каждом запуске обновляет версию.",
            "Готового MSI нет — «Software Installation» через GPO не применяется. Используйте startup-скрипт или SCCM / Intune.",
        ]),
        ("SCCM", "Configuration Manager", C["teal"], [
            "**Application → Script Installer / Manual:** install — `HwCollector-Setup-1.0.3.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12`, запуск от `SYSTEM`, 64-битный процесс.",
            "Uninstall — `HwCollector-Setup-1.0.3.exe -Uninstall -Quiet -NoPause`; setup exe должен быть доступен из кэша SCCM или распространяемого каталога.",
            r"**Detection Method:** файл `C:\ProgramData\HWCollector\hwcollector.exe`, версия `1.0.3.0` (FileVersion), либо наличие + версия; служба `HwCollector` Running.",
            "Return codes: `0` — success, `1` — failure (не помечайте 1 как soft reboot). Требования: Windows x64, установленный Zabbix Agent 2.",
        ]),
        ("Intune", "Win32 app · .intunewin", C["violet"], [
            "Упакуйте каталог с setup exe в `.intunewin` через `IntuneWinAppUtil.exe`.",
            "**Install command:** `HwCollector-Setup-1.0.3.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12`; **Uninstall command:** `HwCollector-Setup-1.0.3.exe -Uninstall -Quiet -NoPause`.",
            "**Install behavior:** System, device context; требования — Windows 10/11 x64.",
            r"**Detection rule:** файл `C:\ProgramData\HWCollector\hwcollector.exe`, версия `1.0.3.0` (или наличие `config\hwcollector.json` + exe + служба). Return codes: `0` success, `1` failure.",
        ]),
    ]
    for i, (title, sub, col, bullets) in enumerate(cards):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 3.02, 3.93, 2.94, accent=col, bar="top")
        add_text(s, x + 0.16, 3.16, 1.8, 0.28, title, size=14.0, color=col, bold=True)
        add_text(s, x + 1.30, 3.20, 2.46, 0.22, sub, size=7.8, color=C["muted"], align=PP_ALIGN.RIGHT)
        add_text(s, x + 0.16, 3.50, 3.60, 0.22, "Как настроить", size=7.6, color=C["faint"], bold=True)
        add_bullets(s, x + 0.16, 3.76, 3.62, 2.08, bullets, size=7.55, space_after=4.0, line_spacing=0.98,
                    bullet_color=col, color=C["slate"])
    add_card(s, 0.62, 6.08, 12.09, 0.78, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 6.16, 5.8, 0.60,
             "**Другие средства:** PDQ Deploy / Inventory, ManageEngine Endpoint Central, Ansible (`win_package`), "
             "PowerShell Remoting (`Copy-Item` + `Invoke-Command`). Везде передавайте `-StateIntervalMinutes` и `-InventoryIntervalHours` и проверяйте код возврата.",
             size=7.8, color=C["slate"], line_spacing=1.02)
    add_text(s, 6.76, 6.16, 5.78, 0.60,
             "**Подключение к Zabbix:** хосты — массово через API или auto-registration; группы `HW/1m`, `HW/5m`, `HW/15m` — "
             "под профили макросов. После волны сверяйте `hwmetrics.collector.version = 1.0.3` и свежесть обоих `collected_at`.",
             size=7.8, color=C["slate"], line_spacing=1.02)
    d.notes(s, "Для парка HwCollector поставляется одним setup exe с тихими параметрами. Команда установки — Quiet, NoPause и "
               "интервалы StateIntervalMinutes и InventoryIntervalHours; удаление — Uninstall, Quiet, NoPause. Коды возврата простые: "
               "ноль — успех, единица — ошибка. Контроль наличия — по файлу hwcollector.exe с версией 1.0.3.0 и службе HwCollector. "
               "Для GPO используется startup-скрипт: он копирует установщик с шары и запускает с ожиданием; MSI нет, поэтому Software "
               "Installation не подходит. Для SCCM — ручной тип приложения с detection method по версии файла. Для Intune — упаковка в "
               "intunewin, установка в system context и та же detection rule. После развёртывания волнами сверяйте версию и свежесть снимков.")
