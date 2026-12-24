# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s41(d):
    s, top = d.content("04 · Развёртывание", "Централизованное развёртывание: MSI, Intune, SCCM, GPO",
                       "Три равнозначных пакета 1.1.0 — MSI (WiX 5), Intune Win32 (.intunewin) и единый setup exe; "
                       "все вызывают один hwcollector-setup.exe и дают тот же результат.")
    add_code(s, 0.62, 1.78, 12.09, 1.08, [
        ("Install:    msiexec /i \"HwCollector-1.1.0-x64.msi\" /qn", "86EFAC"),
        ("Uninstall:  msiexec /x \"{EA1A75FC-F6E7-315E-AC71-A341352B8C32}\" /qn   ·   bundle: HwCollector-Setup-1.1.0.exe -Quiet -NoPause", "FDE68A"),
        (r"Return:     0 — успех, 1 — ошибка   ·   Detection: HKLM\SOFTWARE\HwCollector\Install   Version = 1.1.0", "7DD3FC"),
    ], size=8.2, title="ТИХАЯ УСТАНОВКА, УДАЛЕНИЕ И КОНТРОЛЬ РЕЗУЛЬТАТА", padding=0.14)
    cards = [
        ("MSI", "WiX 5.0.2 · SCCM / GPO", C["blue"], [
            "**SCCM:** Windows Installer deployment type, `msiexec /i \"HwCollector-1.1.0-x64.msi\" /qn`, запуск от `SYSTEM`, 64-битный процесс.",
            r"**Detection:** `HKLM\SOFTWARE\HwCollector\Install\Version` = `1.1.0`; ProductCode выводится из версии (`tests\msi_common.ps1`).",
            "**GPO:** Software Installation или startup-скрипт; параметры 1.0.3 (`TARGETROOT`, `SERVICENAME`, интервалы) — свойства MSI.",
            r"**Major upgrade:** UpgradeCode постоянный; старый продукт снимается сам, `config\hwcollector.json` и `out\` сохраняются.",
        ]),
        ("Intune", "Win32 app · .intunewin", C["teal"], [
            r"**Пакет:** `dist\HwCollector-1.1.0-x64.intunewin` (102,0 МБ) содержит MSI; сборка — `tests\build_intune.ps1`.",
            "**Install command:** `msiexec /i \"HwCollector-1.1.0-x64.msi\" /qn`; **Uninstall command:** `msiexec /x \"{EA1A75FC-F6E7-315E-AC71-A341352B8C32}\" /qn`.",
            "**Install behavior:** System, device context; требования — Windows 10/11 x64, Zabbix Agent 2.",
            r"**Detection rule:** Registry `HKLM\SOFTWARE\HwCollector\Install`, `Version` (String) = `1.1.0`. Return codes `0`, `3010`, `1641` — success.",
        ]),
        ("Setup exe", "универсальный · без MSI", C["violet"], [
            "`HwCollector-Setup-1.1.0.exe -Quiet -NoPause -StateIntervalMinutes 15 -InventoryIntervalHours 12` — установка.",
            "`HwCollector-Setup-1.1.0.exe -Uninstall -Quiet -NoPause` (с `-RemoveData` удаляется и каталог).",
            "Тот же `hwcollector-setup.exe` вызывают отложенные custom actions MSI — поведение и коды возврата 0/1 совпадают.",
            "**Другие средства:** PDQ Deploy, ManageEngine, Ansible (`win_package`), PowerShell Remoting — везде те же параметры.",
        ]),
    ]
    for i, (title, sub, col, bullets) in enumerate(cards):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 3.02, 3.93, 2.94, accent=col, bar="top")
        add_text(s, x + 0.16, 3.16, 1.8, 0.28, title, size=14.0, color=col, bold=True)
        add_text(s, x + 1.30, 3.20, 2.46, 0.22, sub, size=7.8, color=C["muted"], align=PP_ALIGN.RIGHT)
        add_text(s, x + 0.16, 3.50, 3.60, 0.22, "Как настроить", size=7.6, color=C["faint"], bold=True)
        add_bullets(s, x + 0.16, 3.76, 3.62, 2.08, bullets, size=7.25, space_after=3.6, line_spacing=0.97,
                    bullet_color=col, color=C["slate"])
    add_card(s, 0.62, 6.08, 12.09, 0.78, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 6.16, 5.8, 0.60,
             "**Проверено на изолированных каталогах:** установка, удаление (данные сохраняются), `REMOVEDATA=1`, "
             "повторная установка и major upgrade 1.1.0 → 1.1.1 — остаётся один продукт, конфигурация и `out\\` на месте.",
             size=7.8, color=C["slate"], line_spacing=1.02)
    add_text(s, 6.76, 6.16, 5.78, 0.60,
             "**Подключение к Zabbix:** хосты — массово через API или auto-registration; группы `HW/1m`, `HW/5m`, `HW/15m` — "
             "под профили макросов. После волны сверяйте `hwmetrics.collector.version = 1.1.0` и свежесть обоих `collected_at`.",
             size=7.8, color=C["slate"], line_spacing=1.02)
    d.notes(s, "В 1.1 у HwCollector три равнозначных способа доставки. MSI на WiX 5 — основной для SCCM и GPO: установка "
               "msiexec с ключом qn, удаление по ProductCode, который выводится из версии детерминированно, поэтому major upgrade "
               "работает сам. Для Intune собран готовый Win32-пакет: внутри MSI, установка в system context, правило обнаружения — "
               "значение Version в реестре HKLM SOFTWARE HwCollector Install, возвраты ноль, три тысячи десять и тысяча шестьсот "
               "сорок один. Третий путь — прежний единый setup exe с тихими параметрами: он остаётся для систем без MSI и для "
               "ручной установки. Проверено на изолированных каталогах: установка, удаление с сохранением данных, полное удаление, "
               "повторная установка и настоящий major upgrade с 1.1.0 на 1.1.1 — один продукт, конфигурация и out сохранены, "
               "живая установка 1.0.3 не затронута.")
