# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s07(d):
    s, top = d.content("01 · Архитектура", "Источники данных и приоритеты",
                       "Каждый блок собирается своим модулем; при недоступности основного источника используется резерв, "
                       "а ошибка этапа не останавливает сбор.")
    rows = [
        ["Данные", "Основной источник", "Резерв", "Модуль"],
        ["Система, плата, BIOS, CPU, слоты RAM", "SMBIOS (raw, таблица RSMB) + WMI/CIM", "—", "Smbios.ps1 · Providers.ps1"],
        ["Температуры, напряжения, обороты, мощности", "LibreHardwareMonitorLib 0.9.6 — один снимок", "ACPI-температура CPU, WMI", "Sensors.Lhm.ps1"],
        ["GPU: модель, загрузка, температуры, VRAM", "NVML / nvidia-smi + LHM + PnP", "WMI Win32_VideoController", "Providers.ps1"],
        ["SMART SATA", "smartctl (если установлен)", "MSStorageDriver_ATAPISmartData", "Smart.ps1"],
        ["SMART NVMe", "LHM NVMe: percentage_used, spare, media errors", "Get-StorageReliabilityCounter", "Smart.ps1"],
        ["Загрузка дисков", "Win32_PerfFormattedData_PerfDisk_PhysicalDisk", "LHM", "Providers.ps1"],
        ["Логические тома", "Win32_LogicalDisk / Get-Volume", "LHM Used Space", "Providers.ps1"],
    ]
    colors = {(r, 3): "475569" for r in range(1, 8)}
    add_table(s, 0.62, 1.80, 12.09, [2.55, 3.55, 2.85, 3.14], rows, font_size=9.4, header_size=9.2,
              row_h=0.45, header_h=0.38, colors=colors)
    notes = [
        ("Приоритет SMART", "smartctl → ATA WMI → LHM NVMe → reliability; фактический источник виден в `smart.source`", C["teal"]),
        ("Ошибки не роняют сбор", "Каждый этап изолирован; ошибка → `collector.errors[]`, сводка → `issues[]` и `summary.health`", C["amber"]),
        ("Один снимок LHM", "Все сенсоры читаются за один проход Computer; инициализация LHM — основное время сборки", C["blue"]),
    ]
    for i, (title, text, col) in enumerate(notes):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 5.52, 3.93, 1.28, accent=col, bar="left", fill=C["white"])
        add_text(s, x + 0.20, 5.64, 3.6, 0.28, title, size=11, color=C["navy"], bold=True)
        add_text(s, x + 0.20, 5.96, 3.6, 0.75, text, size=9.0, color=C["muted"], line_spacing=1.02)
    d.notes(s, "Источники разбиты по надёжности и доступности. SMBIOS даёт точные серийники и артикулы, WMI/CIM — базовую "
               "инвентаризацию, LHM — сенсоры. Для SMART используется цепочка из четырёх источников: smartctl, если он "
               "установлен, затем нативный ATA WMI, LHM для NVMe и reliability counters как резерв. Важно: каждый этап "
               "изолирован, поэтому сбой одного источника не ломает весь снимок.")


def s08(d):
    s, top = d.content("01 · Архитектура", "Поток данных: от задачи до триггера",
                       "Шесть шагов от запуска задачи до готовых метрик в Zabbix — с реальными таймингами стенда.")
    steps = [
        ("Запуск по расписанию", "Задача HWCollector от SYSTEM: при старте системы и каждые N минут; действие — hwcollector.exe -Mode File."),
        ("Изолированный сбор", "SMBIOS, WMI/CIM, LHM, SMART, PerfDisk; ошибка любого этапа фиксируется и не останавливает остальные."),
        ("Формирование снимка", "schema=1: system, cpu, motherboard, memory, gpus, storage, cooling, temperatures, voltages, summary, issues."),
        ("Атомарная публикация", "Запись во временный файл и Move-Item (до 5 попыток): читатель всегда видит целый JSON, а не половину."),
        ("Запрос агента", "UserParameter hwmetrics.get → hwcollector.exe -Mode GetCached; кэш отдаётся, пока его возраст ≤ CollectorMaxAgeSec."),
        ("Разбор в Zabbix", "Master получает JSON; 70 dependent items извлекают значения JSONPath; 8 LLD-правил создают items и триггеры."),
    ]
    for i, (title, desc) in enumerate(steps):
        y = 1.76 + i * 0.855
        add_card(s, 0.62, y, 7.75, 0.78, fill=C["white"], line=C["border"], radius=0.09)
        num_circle(s, 0.76, y + 0.19, 0.40, i + 1, fill=C["blue"] if i < 5 else C["teal"], size=10.5)
        add_text(s, 1.32, y + 0.08, 6.85, 0.27, title, size=11.5, color=C["navy"], bold=True)
        add_text(s, 1.32, y + 0.36, 6.85, 0.37, desc, size=8.8, color=C["muted"], line_spacing=0.95)
    kpis = [
        ("14–20 с", "полная сборка Stdout / File на стенде", C["blue"]),
        ("~1,2 с", "ответ GetCached из кэша (включая запуск exe)", C["teal"]),
        ("~27 КБ", "размер JSON-снимка; лимит Text в Zabbix — 64 КБ", C["violet"]),
    ]
    for i, (v, lab, col) in enumerate(kpis):
        add_kpi(s, 8.55, 1.76 + i * 1.32, 4.16, 1.20, v, lab, color=col, value_size=25, label_size=9.2)
    add_card(s, 8.55, 5.76, 4.16, 1.02, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 8.72, 5.86, 3.82, 0.85,
             "Zabbix не ждёт 20 секунд сбора: он забирает готовый JSON и платит только ~1,2 с на запуск exe.",
             size=9.6, color=C["blue_dark"], line_spacing=1.04)
    d.notes(s, "Пошагово: планировщик запускает коллектор, тот собирает данные изолированными этапами, формирует документ "
               "schema=1 и атомарно заменяет файл. Агент по запросу Zabbix запускает exe в режиме GetCached и получает "
               "готовый JSON за ~1,2 секунды. Zabbix разбирает JSON через dependent items и LLD. Полная сборка занимает "
               "14–20 секунд, поэтому таймаут агента 30 секунд покрывает даже синхронную сборку при отсутствии кэша.")


def s09(d):
    s, top = d.content("01 · Архитектура", "Жизненный цикл снимка и режимы работы",
                       "Кэш развязывает расписание сбора и запросы агента; конкурентная запись безопасна за счёт атомарной замены файла.")
    rows = [
        ["Режим", "Назначение", "Результат"],
        ["Stdout", "Ручная проверка, отладка", "JSON в stdout; сборка каждый раз"],
        ["File", "Штатный режим задачи", "Атомарная запись в out\\hw_metrics.json"],
        ["Send", "Альтернатива пассивным проверкам", "Отправка через zabbix_sender -i <tempfile>"],
        ["GetCached", "UserParameter агента", "Кэш до CollectorMaxAgeSec; stale-снимок; при отсутствии файла — сборка"],
    ]
    add_table(s, 0.62, 1.78, 7.55, [1.05, 2.35, 4.15], rows, font_size=8.9, header_size=9.0,
              row_h=0.49, header_h=0.34, bold_cols=(0,), colors={(r, 0): "1D4ED8" for r in range(1, 5)})
    add_card(s, 0.62, 4.28, 7.55, 2.42, fill=C["white"], line=C["border"], radius=0.08)
    add_text(s, 0.82, 4.40, 6.0, 0.28, "Параметры и надёжность", size=12, color=C["navy"], bold=True)
    add_bullets(s, 0.82, 4.76, 7.15, 1.85, [
        "Параметры: `-ConfigPath`, `-OutputPath`, `-Pretty`, `-MaxAgeSec`, `-CollectOnMiss`, `-NoLog`; код возврата 0/1.",
        "Задача и агент могут работать одновременно: `Move-Item` атомарен, читатель видит старый или новый целый файл.",
        "`MultipleInstances=IgnoreNew` — две сборки одновременно не идут; `ExecutionTimeLimit=10m`, до 2 перезапусков через 1 мин.",
        "`StartWhenAvailable` догоняет пропущенный запуск; задача выполняется и при питании от батареи.",
    ], size=9.4, space_after=5, line_spacing=0.97)

    add_card(s, 8.42, 1.78, 4.29, 4.92, fill="F8FAFC", line=C["border"], radius=0.06)
    add_text(s, 8.62, 1.90, 3.9, 0.28, "Что вернёт GetCached?", size=12, color=C["navy"], bold=True)
    add_chip(s, 8.62, 2.28, 3.89, 0.42, "Есть файл out\\hw_metrics.json?", fill=C["white"], color=C["navy"], size=9.5, line=C["border"])
    scenarios = [
        ("1", "Возраст ≤ CollectorMaxAgeSec", "Отдать кэш · ~1,2 с", C["green"], C["lightgreen"], "BBF7D0", 2.84, 0.72),
        ("2", "Возраст > CollectorMaxAgeSec", "Отдать последний снимок (stale)\nCollectOnCacheMiss=false; свежесть — по collected_at",
         C["amber"], "FFFBEB", "FDE68A", 3.70, 0.94),
        ("3", "Файла нет", "Синхронная сборка 14–20 с\nи запись снимка", C["blue"], C["lightblue"], "BFDBFE", 4.78, 0.88),
    ]
    for num, title, sub, col, fill, line, y, h in scenarios:
        add_card(s, 8.62, y, 3.89, h, fill=fill, line=line, radius=0.09)
        add_rect(s, 8.62, y + 0.02, 0.075, h - 0.04, fill=col, radius=0.5)
        num_circle(s, 8.78, y + 0.13, 0.30, num, fill=col, size=8.5)
        add_text(s, 9.18, y + 0.10, 3.2, 0.26, title, size=9.8, color=C["navy"], bold=True)
        add_text(s, 8.80, y + 0.42, 3.58, h - 0.46, sub, size=8.5, color=C["slate"], line_spacing=1.0)
    add_rect(s, 8.62, 5.82, 3.89, 0.012, fill=C["border"])
    add_text(s, 8.62, 5.92, 3.9, 0.22, "CollectorMaxAgeSec = max(300, IntervalMinutes × 120)", size=8.4,
             color=C["blue_dark"], bold=True, font=MONO)
    add_text(s, 8.62, 6.20, 3.9, 0.4, "1m → 300 с  ·  5m → 600 с  ·  15m → 1800 с\nЗапас в два интервала: агент отдаёт последний снимок",
             size=8.2, color=C["muted"], line_spacing=1.05)
    d.notes(s, "У коллектора четыре режима. Штатный — File, его запускает задача. GetCached вызывает агент. Если файл свежий, "
               "он отдаётся за ~1,2 с. Если файл устарел, отдаётся последний снимок, а свежесть контролирует триггер по "
               "collected_at. Если файла нет совсем, выполняется синхронная сборка 14–20 с — на это и рассчитан Timeout 30 с. "
               "Формула CollectorMaxAgeSec даёт запас в два интервала и вычисляется установщиком автоматически.")
