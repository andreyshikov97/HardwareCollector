# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s10(d):
    s, top = d.content("01 · Поставка", "Поставка 1.1: C#/.NET 10 и корпоративные пакеты",
                       "Single-file exe на .NET 10: MSI (WiX 5), Intune Win32 и единый setup; PowerShell на целевом ПК не нужен.")
    labels = [
        ("Исходники C#/.NET 10\nHwCollector.Core · Cli · Service", "2563EB"),
        ("dotnet publish\nsingle-file · self-contained", "1D4ED8"),
        ("hwcollector.exe · hwcollector-service.exe\nhwcollector-setup.exe", "0D9488"),
        ("MSI (WiX 5) · .intunewin\nsetup bundle", "0EA5E9"),
        ("HwCollector-Setup-1.1.0.exe", "0B1F3A"),
    ]
    w = 2.55
    step = (12.09 - w) / 4.0
    for i, (t, col) in enumerate(labels):
        chevron(s, 0.62 + i * step, 1.78, w, 0.72, t, fill=col, size=8.6)
    rows = [
        ["Файл в dist\\", "Размер", "Назначение"],
        ["HwCollector-Setup-1.1.0.exe", "108,8 МБ", "единый пакет: установка и удаление"],
        ["HwCollector-1.1.0-x64.msi", "107,2 МБ", "MSI для GPO/SCCM/Intune (WiX 5)"],
        ["HwCollector-1.1.0-x64.intunewin", "102,0 МБ", "Intune Win32 app (обёртка MSI)"],
        ["hwcollector.exe", "39,3 МБ", "коллектор: State, Inventory, геттеры"],
        ["hwcollector-service.exe", "37,9 МБ", "служба Windows на .NET 10"],
        ["hwcollector-setup.exe", "37,8 МБ", "установщик: install/deploy/configure"],
        ["zabbix_template_*.yaml", "6 файлов", "шаблоны 8.0 / 7.4 / 7.0"],
    ]
    add_table(s, 0.62, 2.74, 6.55, [2.62, 0.90, 3.03], rows, font_size=8.3, header_size=8.6,
              row_h=0.355, header_h=0.30, colors={(r, 0): "0F172A" for r in range(1, 8)},
              fills={(1, 0): "EAF2FF", (1, 1): "EAF2FF", (1, 2): "EAF2FF"})
    add_card(s, 0.62, 5.86, 6.55, 0.84, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 5.94, 6.1, 0.68,
             "`tests\\build_dotnet.ps1` собирает exe, службу, setup и `payload.zip`; `build_msi.ps1` — MSI, "
             "`build_intune.ps1` — `.intunewin`. Сборка проверяет SHA256 сторонних бинарников.", size=8.2, color=C["slate"], line_spacing=1.02)

    add_card(s, 7.42, 2.74, 5.29, 1.62, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 7.60, 2.84, 4.9, 0.26, "Метаданные всех exe", size=11.5, color=C["navy"], bold=True)
    chips = ["FileVersion 1.1.0.0", "ProductName HwCollector", "CompanyName Andrey Shikov", "LegalCopyright Andrey Shikov"]
    pos = [(7.60, 3.22), (10.02, 3.22), (7.60, 3.66), (10.02, 3.66)]
    for (x, y), t in zip(pos, chips):
        add_chip(s, x, y, 2.28, 0.34, t, fill=C["light"], color=C["navy"], size=8.2)
    add_text(s, 7.60, 4.06, 4.9, 0.22, "C#/.NET 10 LTS (SDK 10.0.405) · self-contained single-file · Windows x64",
             size=7.6, color=C["faint"])
    add_code(s, 7.42, 4.56, 5.29, 2.14, [
        "hwcollector.exe",
        "hwcollector-service.exe",
        "config\\hwcollector.json",
        "lib\\*.dll                 (LibreHardwareMonitorLib)",
        "out\\hw_state.json         (создаёт служба)",
        "out\\hw_inventory.json     (создаёт служба)",
        "logs\\hwcollector-service.log",
        ("0 файлов .ps1 · .NET 10 встроен в exe", "86EFAC"),
    ], size=8.5, title="C:\\ProgramData\\HWCollector после установки", padding=0.13)
    d.notes(s, "В поставке 1.1 — single-file exe на C#/.NET 10 LTS, self-contained. Коллектор, служба и установщик "
               "публикуются как отдельные exe; дополнительно собираются MSI на WiX 5, Intune Win32 пакет и единый setup "
               "bundle. У всех exe одинаковые метаданные с версией 1.1.0.0. На целевом ПК после установки остаются exe, "
               "конфиг, DLL, два документа, логи и шесть YAML-шаблонов — ни одного ps1 и PowerShell 5.1 не требуется. "
               "Сборка проверяет SHA256 сторонних бинарников перед упаковкой.")


def s11(d):
    s, top = d.content("01 · Поставка", "Установка одним exe: что происходит",
                       "HwCollector-Setup-1.1.0.exe — самодостаточный пакет: внутри payload.zip, снаружи один файл "
                       "для распространения; тот же hwcollector-setup.exe вызывают MSI-пакет и Intune.")
    stages = [
        ("Проверка прав и payload", "Требуются права администратора; payload.zip распаковывается в %TEMP%\\HwCollectorSetup\\pkg."),
        ("Миграция с 1.0.1", "Удаляется задача планировщика HWCollector, legacy `hwmetrics.conf`, старый YAML и `out\\hw_metrics.json`."),
        ("Остановка", "Служба HwCollector останавливается, процессы hwcollector.exe завершаются — файлы свободны для обновления."),
        ("Копирование файлов", "hwcollector.exe, hwcollector-service.exe, config, lib, два YAML. Одинаковые по SHA256 пропускаются."),
        ("Выравнивание конфигурации", "`Service.StateIntervalMinutes`, `InventoryIntervalHours`, `StartupDelaySeconds`, `LhmLibraryPath`."),
        ("Регистрация службы", "`New-Service` Automatic, LocalSystem, `sc description`, `sc failure reset=86400 actions=restart/60000 x3`."),
        ("Первый сбор", "Служба запускается и сразу пишет оба документа; установщик ждёт `\"schema\":2` до 120 секунд."),
        ("Агент и самопроверка", "UserParameter `hwmetrics.state.get` / `hwmetrics.inventory.get`; перезапуск агента; `-t` обоих ключей."),
    ]
    for i, (title, desc) in enumerate(stages):
        col = i % 2
        row = i // 2
        x = 0.62 + col * 4.00
        y = 1.76 + row * 1.24
        add_card(s, x, y, 3.82, 1.14, fill=C["white"], line=C["border"], radius=0.09)
        num_circle(s, x + 0.14, y + 0.12, 0.31, i + 1, fill=C["blue"] if i not in (1, 5) else C["teal"], size=8.5)
        add_text(s, x + 0.54, y + 0.09, 3.18, 0.26, title, size=10.3, color=C["navy"], bold=True)
        add_text(s, x + 0.14, y + 0.42, 3.56, 0.68, desc, size=8.3, color=C["muted"], line_spacing=0.98)
    add_card(s, 8.64, 1.76, 4.07, 4.96, fill="F8FAFC", line=C["border"], radius=0.06)
    add_text(s, 8.82, 1.88, 3.7, 0.28, "Параметры setup exe", size=12, color=C["navy"], bold=True)
    params = [
        ("`-TargetRoot`", "C:\\ProgramData\\HWCollector"),
        ("`-ServiceName`", "HwCollector"),
        ("`-StateIntervalMinutes`", "15, диапазон 1..1440"),
        ("`-InventoryIntervalHours`", "12, диапазон 1..168"),
        ("`-StartupDelaySeconds`", "3, диапазон 0..300"),
        ("`-LegacyTaskName`", "HWCollector — удаляется"),
        ("`-SkipAgent` · `-SkipServiceStart`", "не трогать агент / не стартовать"),
        ("`-Quiet` · `-NoPause`", "без диалогов и паузы"),
        ("`-Uninstall` · `-RemoveData`", "удаление и удаление каталога"),
    ]
    add_bullets(s, 8.82, 2.22, 3.72, 3.3, [
        {"text": f"{a} — {b}", "size": 8.8, "space_after": 6, "level": 0} for a, b in params
    ], size=8.8, space_after=6, line_spacing=0.96, bullet_color=C["teal"])
    add_rect(s, 8.82, 5.56, 3.7, 0.012, fill=C["border"])
    add_text(s, 8.82, 5.66, 3.72, 0.85,
             "**Коды возврата:** 0 — успех, 1 — ошибка.\nПри ошибке payload остаётся в `%TEMP%\\HwCollectorSetup` для диагностики.",
             size=8.4, color=C["slate"], line_spacing=1.03)
    d.notes(s, "Установщик автоматизирует всё: проверяет права, убирает legacy-задачу и старый ключ, останавливает службу, "
               "копирует файлы, выравнивает конфигурацию, регистрирует службу с автоматическим стартом и политикой "
               "перезапуска, запускает первый сбор и ждёт оба документа, создаёт два UserParameter и делает самопроверку "
               "обоих ключей. Все параметры передаются из командной строки — это основа тихой установки.")


def s12(d):
    s, top = d.content("01 · Поставка", "Обновление, удаление и надёжность",
                       "Установщик идемпотентен: повторный запуск обновляет версию, сохраняет конфигурацию "
                       "и сам проверяет результат.")
    add_accent_card(s, 0.62, 1.76, 5.93, 2.55, accent=C["blue"], bar="left", fill=C["white"])
    add_text(s, 0.84, 1.88, 5.4, 0.28, "Обновление поверх", size=12.5, color=C["navy"], bold=True)
    add_bullets(s, 0.84, 2.24, 5.5, 2.0, [
        "Останавливает службу и процессы, копирует файлы с пропуском одинаковых по SHA256",
        "Занятые файлы: rename-aside `*.old.<id>` + отложенное удаление до перезагрузки",
        "`config\\hwcollector.json` сохраняется; выравниваются интервалы и `LhmLibraryPath`",
        "Служба перерегистрируется: без параметров интервалы сбрасываются на 15 мин / 12 ч",
        "Устаревшие задача, ключ и `hw_metrics.json` удаляются, выполняется самопроверка",
    ], size=8.9, space_after=3.5, line_spacing=0.96, bullet_color=C["blue"])
    add_accent_card(s, 6.78, 1.76, 5.93, 2.55, accent=C["amber"], bar="left", fill=C["white"])
    add_text(s, 7.00, 1.88, 5.4, 0.28, "Удаление", size=12.5, color=C["navy"], bold=True)
    add_bullets(s, 7.00, 2.24, 5.5, 2.0, [
        "`-Uninstall`: останавливает и удаляет службу, процессы и оба UserParameter",
        "`-RemoveData`: удаляет каталог `C:\\ProgramData\\HWCollector` целиком",
        "**Не удаляются:** шаблоны и привязки к хосту в Zabbix, firewall-правило, setup exe",
        "Код возврата 0/1; временный каталог setup очищается",
        "После удаления служба, коллектор и UserParameter отсутствуют",
    ], size=8.9, space_after=3.5, line_spacing=0.96, bullet_color=C["amber"])
    rows = [
        ["Сценарий", "Параметры", "Результат"],
        ["Major upgrade MSI 1.1.0 → 1.1.1", "msiexec /i … /qn", "один продукт · `config` и `out\\` сохранены · старый `UninstallFinishCA` пропущен"],
        ["Повторная установка", "-Quiet -NoPause", "exit 0 · служба Running · одинаковые файлы пропускаются"],
        ["Установка с интервалами", "-StateIntervalMinutes 5 -InventoryIntervalHours 6", "exit 0 · `Service.*`: 5 мин / 6 ч"],
        ["Удаление, данные сохранены", "-Uninstall", "служба и UserParameter удалены · каталог на месте · агент перезапущен"],
        ["Удаление -RemoveData + возврат", "-Uninstall -RemoveData", "exit 0 · каталог удалён · чистая установка"],
    ]
    add_table(s, 0.62, 4.44, 12.09, [2.55, 3.45, 6.09], rows, font_size=8.9, header_size=9.0,
              row_h=0.38, header_h=0.34, first_col_bold=True, colors={(r, 1): "475569" for r in range(1, 6)})
    d.notes(s, "Обновление идемпотентно: установщик останавливает службу, сравнивает файлы по SHA256, а заблокированные "
               "заменяет через rename-aside. Конфигурация сохраняется. Если не передать интервалы, они вернутся к "
               "пятнадцати минутам и двенадцати часам. Удаление убирает службу и оба ключа, а с RemoveData — и каталог. "
               "Внизу — сценарии установщика; для 1.1 в таблице — настоящий major upgrade MSI с 1.1.0 на 1.1.1, "
               "выполненный на изолированном каталоге.")
