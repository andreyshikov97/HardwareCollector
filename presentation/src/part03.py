# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s07(d):
    s, top = d.content("01 · Архитектура", "Источники данных и приоритеты",
                       "Каждый блок собирается своим модулем; при недоступности основного источника используется резерв, "
                       "а ошибка этапа не останавливает сбор. Проекция решает, попадёт поле в State или в Inventory.")
    rows = [
        ["Данные", "Основной источник", "Резерв", "Модуль", "Проекция"],
        ["Система, плата, BIOS, CPU, слоты RAM", "SMBIOS (RSMB) + WMI/CIM", "—", "Smbios.ps1 · Providers.ps1", "State + Inv"],
        ["Температуры, напряжения, обороты, мощности", "LibreHardwareMonitorLib 0.9.6 + PawnIO — один снимок", "ACPI, WMI", "Sensors.Lhm.ps1", "State"],
        ["GPU: загрузка, температуры, VRAM", "NVML / nvidia-smi + LHM + PnP", "WMI Win32_VideoController", "Providers.ps1", "State"],
        ["GPU: P/N, S/N, UUID, VBIOS, драйвер", "NVML + PnP + реестр", "LHM", "Providers.ps1", "Inventory"],
        ["SMART SATA", "smartctl 7.5 (в поставке, по необходимости)", "MSStorageDriver_ATAPISmartData", "Smart.ps1", "State + Inv"],
        ["SMART NVMe", "LHM NVMe: износ, резерв, media errors", "Get-StorageReliabilityCounter", "Smart.ps1", "State + Inv"],
        ["Загрузка дисков, логические тома", "PerfDisk / Get-Volume", "LHM Used Space", "Providers.ps1", "State"],
        ["Серийники, артикулы, прошивки", "SMBIOS + ATA / NVMe Identify", "реестр", "Providers.ps1", "Inventory"],
    ]
    colors = {(r, 3): "475569" for r in range(1, 9)}
    for r in range(1, 9):
        colors[(r, 4)] = "1D4ED8" if "Inv" in rows[r][4] and "State" not in rows[r][4] else "0F766E"
    add_table(s, 0.62, 1.80, 12.09, [2.86, 3.30, 2.24, 2.24, 1.45], rows, font_size=8.6, header_size=8.6,
              row_h=0.40, header_h=0.34, colors=colors, first_col_bold=True,
              aligns=[PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.LEFT, PP_ALIGN.CENTER])
    notes = [
        ("Приоритет SMART", "smartctl → ATA WMI → LHM NVMe → reliability; фактический источник виден в `smart.source`", C["teal"]),
        ("Ошибки не роняют сбор", "Каждый этап изолирован; ошибка → `collector.errors[]`, сводка → `issues[]` и `summary.health`", C["amber"]),
        ("Проекция решает состав", "`Profiles.ps1` собирает State без S/N и P/N, Inventory — без сенсоров; общее ядро одно", C["blue"]),
    ]
    for i, (title, text, col) in enumerate(notes):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 5.52, 3.93, 1.28, accent=col, bar="left", fill=C["white"])
        add_text(s, x + 0.20, 5.64, 3.6, 0.28, title, size=11, color=C["navy"], bold=True)
        add_text(s, x + 0.20, 5.96, 3.6, 0.75, text, size=9.0, color=C["muted"], line_spacing=1.02)
    d.notes(s, "Источники разбиты по надёжности и доступности. SMBIOS даёт точные серийники и артикулы, WMI/CIM — базовую "
               "инвентаризацию, LHM — сенсоры. Для SMART используется цепочка из четырёх источников. Важное отличие версии 1.1: "
               "один и тот же сбор раскладывается проекцией на два документа, поэтому в State нет серийников и артикулов, "
               "а в Inventory нет сенсоров. В поставку 1.1.0 входят драйвер PawnIO и smartctl 7.5: без PawnIO LHM не отдаёт "
               "сенсоры платы, а smartctl запускается только при неполном нативном покрытии SMART. Каждый этап изолирован, "
               "сбой источника не ломает снимок.")


def s08(d):
    s, top = d.content("01 · Архитектура", "Поток данных: от таймера службы до триггера",
                       "Шесть шагов от срабатывания таймера до готовых метрик в Zabbix — с реальными таймингами стенда.")
    steps = [
        ("Старт службы", "StartupDelaySeconds=3, затем первый сбор сразу, если файла нет или он устарел; далее — по таймеру."),
        ("Выбор режима", "State каждые 15 минут, Inventory каждые 12 часов; интервалы из `config\\hwcollector.json`."),
        ("Мьютекс", "`Global\\HwCollectorCollect` (fallback `Local\\`): две сборки одновременно не идут, ожидание ограничено."),
        ("Изолированный сбор", "SMBIOS, WMI/CIM, LHM, SMART, PerfDisk; ошибка этапа фиксируется и не останавливает остальные."),
        ("Проекция schema 2", "State — метрики и модели без идентификаторов; Inventory — S/N, P/N, прошивки и 8-символьные хеши."),
        ("Публикация", "Атомарная запись во временный файл и `Move-Item` (до 5 попыток) плюс строка в лог службы."),
    ]
    for i, (title, desc) in enumerate(steps):
        y = 1.76 + i * 0.855
        add_card(s, 0.62, y, 7.75, 0.78, fill=C["white"], line=C["border"], radius=0.09)
        num_circle(s, 0.76, y + 0.19, 0.40, i + 1, fill=C["blue"] if i < 5 else C["teal"], size=10.5)
        add_text(s, 1.32, y + 0.08, 6.85, 0.27, title, size=11.5, color=C["navy"], bold=True)
        add_text(s, 1.32, y + 0.36, 6.85, 0.37, desc, size=8.8, color=C["muted"], line_spacing=0.95)
    kpis = [
        ("18,3 с", "полная сборка State на стенде", C["blue"]),
        ("16,1 с", "полная сборка Inventory на стенде", C["teal"]),
        ("13,0 / 11,4 КБ", "размер документов; лимит Text в Zabbix — 64 КБ", C["violet"]),
    ]
    for i, (v, lab, col) in enumerate(kpis):
        add_kpi(s, 8.55, 1.76 + i * 1.32, 4.16, 1.20, v, lab, color=col, value_size=23, label_size=9.2)
    add_card(s, 8.55, 5.76, 4.16, 1.02, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 8.72, 5.86, 3.82, 0.85,
             "Zabbix не ждёт сбор: геттер отдаёт готовый файл, а таймер службы живёт отдельно от опроса.",
             size=9.6, color=C["blue_dark"], line_spacing=1.04)
    d.notes(s, "Пошагово: служба стартует с задержкой три секунды, сразу делает первый сбор, если файла нет или он устарел, "
               "и дальше идёт по таймерам. Режим выбирается по интервалу из конфигурации. Мьютекс не даёт двум сборкам "
               "идти одновременно. Коллектор собирает данные изолированными этапами, строит проекцию нужного документа и "
               "атомарно публикует файл. State на стенде занимает около восемнадцати секунд, Inventory — около шестнадцати. "
               "Геттер отдаёт готовый файл, поэтому агент не ждёт сбор.")


def s09(d):
    s, top = d.content("01 · Архитектура", "Режимы коллектора и жизненный цикл документов",
                       "Сбор запускают только служба и ручная диагностика; геттеры файл лишь читают, поэтому опрос Zabbix "
                       "не конкурирует со сбором.")
    rows = [
        ["Режим", "Кто вызывает", "Результат"],
        ["State", "Служба по таймеру 15 мин", "Сбор и атомарная запись `out\\hw_state.json`"],
        ["Inventory", "Служба по таймеру 12 ч", "Сбор и атомарная запись `out\\hw_inventory.json`"],
        ["GetState", "UserParameter `hwmetrics.state.get`", "Только чтение файла; при отсутствии — минимальный JSON с ошибкой"],
        ["GetInventory", "UserParameter `hwmetrics.inventory.get`", "Только чтение файла; сбор не запускается"],
        ["Stdout / File / Send / GetCached", "Ручная диагностика, legacy", "JSON в stdout, запись, `zabbix_sender`, кэш"],
    ]
    add_table(s, 0.62, 1.78, 7.55, [1.85, 2.35, 3.35], rows, font_size=8.5, header_size=8.8,
              row_h=0.52, header_h=0.34, bold_cols=(0,), colors={(r, 0): "1D4ED8" for r in range(1, 6)})
    add_card(s, 0.62, 4.62, 7.55, 2.08, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 0.82, 4.74, 6.0, 0.28, "Надёжность и параметры", size=12, color=C["navy"], bold=True)
    add_bullets(s, 0.82, 5.10, 7.15, 1.50, [
        "Параметры: `-ConfigPath`, `-OutputPath`, `-Mode`, `-Pretty`, `-NoLog`; код возврата 0/1.",
        "Первый сбор — сразу после старта службы, если файла нет или его возраст больше интервала.",
        "`Move-Item` атомарен: читатель видит либо старый, либо новый целый документ.",
        "Служба перезапускается через 60 с, до 3 попыток, счётчик сбрасывается раз в сутки.",
    ], size=9.2, space_after=5, line_spacing=0.97)

    add_card(s, 8.42, 1.78, 4.29, 4.92, fill="F8FAFC", line=C["border"], radius=0.06)
    add_text(s, 8.62, 1.90, 3.9, 0.28, "Что делает GetState при отсутствии файла?", size=11.4, color=C["navy"], bold=True)
    add_chip(s, 8.62, 2.28, 3.89, 0.42, "Есть out\\hw_state.json?", fill=C["white"], color=C["navy"], size=9.5, line=C["border"])
    scenarios = [
        ("1", "Файл есть", "Отдать содержимое как есть\nсвежесть — по `collected_at`", C["green"], C["lightgreen"], "BBF7D0", 2.84, 0.72),
        ("2", "Файл устарел", "Всё равно отдать последний\nсбор не запускать", C["amber"], "FFFBEB", "FDE68A", 3.70, 0.72),
        ("3", "Файла нет", "Минимальный JSON\nс `collector.errors[]`", C["blue"], C["lightblue"], "BFDBFE", 4.56, 0.72),
    ]
    for num, title, sub, col, fill, line, y, h in scenarios:
        add_card(s, 8.62, y, 3.89, h, fill=fill, line=line, radius=0.09)
        add_rect(s, 8.62, y + 0.02, 0.075, h - 0.04, fill=col, radius=0.5)
        num_circle(s, 8.78, y + 0.13, 0.30, num, fill=col, size=8.5)
        add_text(s, 9.18, y + 0.10, 3.2, 0.26, title, size=9.8, color=C["navy"], bold=True)
        add_text(s, 8.80, y + 0.42, 3.58, h - 0.46, sub, size=8.5, color=C["slate"], line_spacing=1.0)
    add_rect(s, 8.62, 5.42, 3.89, 0.012, fill=C["border"])
    add_text(s, 8.62, 5.52, 3.9, 0.22, "Свежесть контролируют триггеры", size=8.4, color=C["blue_dark"], bold=True)
    add_text(s, 8.62, 5.76, 3.9, 0.72,
             "`nodata(collected_at,45m)` · `now()−last(collected_at)>1800` · `last(collected_at)<1` — "
             "все на dependent item, а не на master.",
             size=8.2, color=C["muted"], line_spacing=1.05)
    d.notes(s, "У коллектора пять групп режимов. Сбор запускают только служба и ручная диагностика. GetState и GetInventory "
               "вызываются агентом и файл только читают: если файл есть — отдают как есть, если устарел — всё равно отдают, "
               "если файла нет — минимальный JSON с ошибкой. Сбор при этом не запускается, поэтому опрос Zabbix не конкурирует "
               "со сбором. Свежесть контролируют три триггера на dependent item collected_at. Служба перезапускается через "
               "минуту, до трёх попыток, счётчик сбрасывается раз в сутки.")
