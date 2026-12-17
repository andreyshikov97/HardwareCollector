# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s10(d):
    s, top = d.content("01 · Поставка", "Поставка 1.0.1: только скомпилированные exe",
                       "На целевом ПК нет PowerShell-скриптов: исходники нужны только для сборки.")
    labels = [
        ("Исходники: src\\ и deploy\\ *.ps1", "2563EB"),
        ("ps2exe 1.0.17\n-x64 · -noConfigFile", "1D4ED8"),
        ("hwcollector.exe · install.exe · uninstall.exe", "0D9488"),
        ("build\\payload.zip", "0EA5E9"),
        ("HwCollector-Setup-1.0.1.exe", "0B1F3A"),
    ]
    w = 2.55
    step = (12.09 - w) / 4.0
    for i, (t, col) in enumerate(labels):
        chevron(s, 0.62 + i * step, 1.78, w, 0.64, t, fill=col, size=9.0)
    rows = [
        ["Файл в dist\\", "Размер", "Назначение"],
        ["HwCollector-Setup-1.0.1.exe", "2,90 МБ", "единый пакет: установка и удаление"],
        ["hwcollector.exe", "178 688 Б", "коллектор, 4 режима работы"],
        ["install.exe", "45 056 Б", "установка и обновление"],
        ["uninstall.exe", "30 208 Б", "удаление"],
        ["zabbix_template_hwcollector.yaml", "114 884 Б", "шаблон Zabbix 8.0"],
    ]
    add_table(s, 0.62, 2.66, 6.55, [2.60, 0.95, 3.00], rows, font_size=8.7, header_size=8.8,
              row_h=0.40, header_h=0.32, colors={(r, 0): "0F172A" for r in range(1, 6)},
              fills={(1, 0): "EAF2FF", (1, 1): "EAF2FF", (1, 2): "EAF2FF"})
    add_card(s, 0.62, 5.20, 6.55, 1.46, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 5.30, 6.1, 0.26, "Сборка и шаблон", size=11, color=C["navy"], bold=True)
    add_bullets(s, 0.80, 5.62, 6.2, 0.95, [
        "`tests\\build_exe.ps1` очищает `dist\\`, собирает exe, `payload.zip` и setup exe, копирует `config\\`, `lib\\` и YAML.",
        "`tests\\build_template.ps1` генерирует шаблон, импортирует JSON через API и экспортирует канонический YAML.",
    ], size=8.5, space_after=3, line_spacing=0.96)

    add_card(s, 7.42, 2.66, 5.29, 1.62, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 7.60, 2.76, 4.9, 0.26, "Метаданные всех exe", size=11.5, color=C["navy"], bold=True)
    chips = ["FileVersion 1.0.1.0", "ProductName HwCollector", "CompanyName Andrey Shikov", "LegalCopyright Andrey Shikov"]
    pos = [(7.60, 3.14), (10.02, 3.14), (7.60, 3.58), (10.02, 3.58)]
    for (x, y), t in zip(pos, chips):
        add_chip(s, x, y, 2.28, 0.34, t, fill=C["light"], color=C["navy"], size=8.2)
    add_text(s, 7.60, 3.98, 4.9, 0.22, "ps2exe 1.0.17 · сборка x64 · внутри setup — встроенный payload.zip",
             size=7.8, color=C["faint"])
    add_code(s, 7.42, 4.48, 5.29, 1.90, [
        "hwcollector.exe",
        "config\\hwcollector.json",
        "lib\\*.dll                 (LibreHardwareMonitorLib)",
        "out\\hw_metrics.json       (создаёт задача)",
        "logs\\hwcollect.log        (создаёт коллектор)",
        "zabbix_template_hwcollector.yaml",
        ("0 файлов .ps1 · каталог src удаляется установщиком", "86EFAC"),
    ], size=8.8, title="C:\\ProgramData\\HWCollector после установки", padding=0.14)
    d.notes(s, "В поставке 1.0.1 только exe. Скрипт build_exe собирает через ps2exe коллектор, установщик и деинсталлятор, "
               "затем упаковывает payload.zip и компилирует setup.ps1 со встроенным payload в единый файл "
               "HwCollector-Setup-1.0.1.exe размером около 2,9 МБ. У всех exe одинаковые метаданные: версия 1.0.1.0, "
               "компания и копирайт Andrey Shikov. На целевом ПК после установки остаются только exe, конфиг, DLL, "
               "лог, снимок и YAML шаблона — ни одного ps1 и никакого каталога src.")


def s11(d):
    s, top = d.content("01 · Поставка", "Установка одним exe: что происходит",
                       "HwCollector-Setup-1.0.1.exe — самодостаточный пакет: внутри payload.zip, снаружи один файл для распространения.")
    stages = [
        ("Проверка прав и payload", "Требуются права администратора; payload.zip распаковывается в %TEMP%\\HwCollectorSetup\\pkg."),
        ("Остановка", "Задача HWCollector останавливается, процессы hwcollector.exe завершаются — файлы свободны для обновления."),
        ("Копирование файлов", "hwcollector.exe, config, lib, YAML. Одинаковые по SHA256 пропускаются; занятые — rename-aside *.old.<id> + удаление при перезагрузке."),
        ("Выравнивание конфигурации", "Существующий hwcollector.json сохраняется; LhmLibraryPath и CollectorMaxAgeSec = max(300, N×120) обновляются."),
        ("Задача планировщика", "HWCollector от SYSTEM: при старте + повтор каждые N минут; IgnoreNew, ExecutionTimeLimit=10m, 2 перезапуска, батарея."),
        ("Первый снимок", "Задача запускается сразу, установщик ждёт появления свежего out\\hw_metrics.json до 120 секунд."),
        ("Агент и firewall", "UserParameter hwmetrics.conf → hwcollector.exe -Mode GetCached; перезапуск Zabbix Agent 2; правило TCP 10050 (Domain/Private)."),
        ("Самопроверка", "zabbix_agent2.exe -t hwmetrics.get → ожидается JSON с \"schema\":1; temp очищается; код возврата 0/1."),
    ]
    for i, (title, desc) in enumerate(stages):
        col = i % 2
        row = i // 2
        x = 0.62 + col * 4.00
        y = 1.76 + row * 1.24
        add_card(s, x, y, 3.82, 1.14, fill=C["white"], line=C["border"], radius=0.09)
        num_circle(s, x + 0.14, y + 0.12, 0.31, i + 1, fill=C["blue"] if i not in (4, 6) else C["teal"], size=8.5)
        add_text(s, x + 0.54, y + 0.09, 3.18, 0.26, title, size=10.3, color=C["navy"], bold=True)
        add_text(s, x + 0.14, y + 0.42, 3.56, 0.68, desc, size=8.3, color=C["muted"], line_spacing=0.98)
    add_card(s, 8.64, 1.76, 4.07, 4.96, fill="F8FAFC", line=C["border"], radius=0.06)
    add_text(s, 8.82, 1.88, 3.7, 0.28, "Параметры setup exe", size=12, color=C["navy"], bold=True)
    params = [
        ("`-TargetRoot`", "C:\\ProgramData\\HWCollector"),
        ("`-TaskName`", "HWCollector"),
        ("`-AgentServiceName`", "Zabbix Agent 2"),
        ("`-AgentConfDir`", "…\\zabbix_agent2.d"),
        ("`-IntervalMinutes`", "1..1440, по умолчанию 1"),
        ("`-SkipAgent` · `-SkipTaskStart`", "не трогать агент / не запускать задачу"),
        ("`-Quiet` · `-NoPause`", "без диалогов и паузы"),
        ("`-Uninstall` · `-RemoveData`", "удаление и удаление каталога"),
    ]
    add_bullets(s, 8.82, 2.22, 3.72, 2.9, [
        {"text": f"{a} — {b}", "size": 9.0, "space_after": 8, "level": 0} for a, b in params
    ], size=9.0, space_after=8, line_spacing=0.96, bullet_color=C["teal"])
    add_rect(s, 8.82, 5.20, 3.7, 0.012, fill=C["border"])
    add_text(s, 8.82, 5.32, 3.72, 0.85,
             "**Коды возврата:** 0 — успех, 1 — ошибка.\nПри ошибке payload остаётся в `%TEMP%\\HwCollectorSetup` для диагностики, при успехе — удаляется.",
             size=8.4, color=C["slate"], line_spacing=1.03)
    d.notes(s, "Установщик полностью автоматизирует то, что обычно делают руками: копирует файлы, регистрирует задачу от SYSTEM "
               "с нужным интервалом, запускает первый сбор и ждёт свежий снимок до 120 секунд, создаёт UserParameter, "
               "перезапускает агент, добавляет правило firewall и делает самопроверку через zabbix_agent2 -t hwmetrics.get. "
               "Все параметры можно передавать из командной строки — это основа для тихой установки через GPO, SCCM или Intune.")


def s12(d):
    s, top = d.content("01 · Поставка", "Обновление, удаление и надёжность",
                       "Установщик идемпотентен: повторный запуск обновляет версию, сохраняет конфигурацию и сам проверяет результат.")
    add_accent_card(s, 0.62, 1.76, 5.93, 2.55, accent=C["blue"], bar="left", fill=C["white"])
    add_text(s, 0.84, 1.88, 5.4, 0.28, "Обновление поверх", size=12.5, color=C["navy"], bold=True)
    add_bullets(s, 0.84, 2.24, 5.5, 2.0, [
        "Останавливает задачу и процессы, копирует файлы с пропуском одинаковых по SHA256",
        "Занятые файлы: rename-aside `*.old.<id>` + отложенное удаление до перезагрузки",
        "`config\\hwcollector.json` сохраняется; выравниваются только `LhmLibraryPath` и `CollectorMaxAgeSec`",
        "Задача перерегистрируется: без `-IntervalMinutes` интервал сбрасывается на 1 минуту",
        "Устаревший каталог `src` удаляется, агент перезапускается, выполняется самопроверка",
    ], size=8.9, space_after=3.5, line_spacing=0.96, bullet_color=C["blue"])
    add_accent_card(s, 6.78, 1.76, 5.93, 2.55, accent=C["amber"], bar="left", fill=C["white"])
    add_text(s, 7.00, 1.88, 5.4, 0.28, "Удаление", size=12.5, color=C["navy"], bold=True)
    add_bullets(s, 7.00, 2.24, 5.5, 2.0, [
        "`-Uninstall`: останавливает задачу и процессы, удаляет `hwmetrics.conf`, перезапускает запущенный агент",
        "`-RemoveData`: удаляет каталог `C:\\ProgramData\\HWCollector` целиком",
        "**Не удаляются:** шаблон и привязка к хосту в Zabbix, firewall-правило TCP 10050, сам setup exe",
        "Код возврата 0/1; временный каталог setup очищается",
        "После удаления коллектор и UserParameter полностью отсутствуют",
    ], size=8.9, space_after=3.5, line_spacing=0.96, bullet_color=C["amber"])
    rows = [
        ["Сценарий на стенде", "Параметры", "Результат", "Время"],
        ["Чистая установка", "-Quiet -NoPause", "exit 0 · снимок 27 153 Б · errors 0 · temp очищен", "27,1 с"],
        ["Установка, интервал 5 минут", "-IntervalMinutes 5", "задача PT5M · CollectorMaxAgeSec=600", "28,5 с"],
        ["Обновление без параметра", "-Quiet -NoPause", "задача PT1M · CollectorMaxAgeSec=300 · снимок обновлён", "27,4 с"],
        ["Удаление, данные сохранены", "-Uninstall", "задача и UserParameter удалены · агент Running", "5,6 с"],
        ["Удаление -RemoveData + возврат", "-Uninstall -RemoveData", "exit 0 · каталог удалён · чистая установка 28,1 с", "—"],
    ]
    add_table(s, 0.62, 4.44, 12.09, [2.55, 2.35, 5.20, 1.99], rows, font_size=8.9, header_size=9.0,
              row_h=0.38, header_h=0.34, first_col_bold=True, colors={(r, 1): "475569" for r in range(1, 6)})
    d.notes(s, "Обновление идемпотентно: установщик сам останавливает задачу и процессы, сравнивает файлы по SHA256, "
               "а заблокированные файлы заменяет через rename-aside и отложенное удаление. Конфигурация сохраняется, "
               "кроме двух выравниваемых полей. Важно помнить: если не передать -IntervalMinutes при обновлении, интервал "
               "станет 1 минута. Удаление убирает задачу, процессы и UserParameter, а с -RemoveData — и каталог. "
               "Внизу — реальные сценарии, прогнанные на стенде: установка ~27–28 с, обновление 27,4 с, удаление 5,6 с.")
