# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s13(d):
    s, top = d.content("01 · Служба", "Служба Windows вместо планировщика задач",
                       "`hwcollector-service.exe` — тонкая обёртка над коллектором: два таймера, мьютекс, "
                       "журнал и политика перезапуска. Планировщик задач больше не нужен.")
    add_accent_card(s, 0.62, 1.78, 6.05, 2.30, accent=C["blue"], bar="top")
    add_text(s, 0.80, 1.92, 5.6, 0.26, "Как устроена служба", size=11.5, color=C["navy"], bold=True)
    add_bullets(s, 0.80, 2.24, 5.66, 1.72, [
        "`ServiceBase` на C#/.NET 10 LTS, single-file self-contained — PowerShell на целевом ПК не нужен",
        "Два независимых таймера: State каждые `StateIntervalMinutes`, Inventory каждые `InventoryIntervalHours`",
        "`StartupDelaySeconds` перед первым запуском; немедленный сбор, если файла нет или он устарел",
        "Глобальный мьютекс `Global\\HwCollectorCollect` (fallback `Local\\`) — сборы не накладываются",
    ], size=8.9, space_after=4, line_spacing=0.98, bullet_color=C["blue"])

    add_accent_card(s, 6.90, 1.78, 5.81, 2.30, accent=C["teal"], bar="top")
    add_text(s, 7.08, 1.92, 5.4, 0.26, "Надёжность и журнал", size=11.5, color=C["navy"], bold=True)
    add_bullets(s, 7.08, 2.24, 5.42, 1.72, [
        "`sc failure reset=86400 actions=restart/60000 x3` — три перезапуска через минуту",
        "`logs\\hwcollector-service.log`: старт, режим, длительность, код выхода, размер файла",
        "Ротация журнала при 5 МБ; ошибка одного режима не останавливает второй",
        "Учётные данные не нужны: служба работает от `LocalSystem`",
    ], size=8.9, space_after=4, line_spacing=0.98, bullet_color=C["teal"])

    add_text(s, 0.62, 4.22, 6.0, 0.22, "ФРАГМЕНТ ЖУРНАЛА СЛУЖБЫ (СТЕНД)", size=7.8, color=C["faint"], bold=True)
    add_code(s, 0.62, 4.46, 12.09, 1.62, [
        ("2026-12-19 17:38:28  service  start  delay=3s  state=15m  inventory=12h", "94A3B8"),
        ("2026-12-19 17:38:31  state    run    reason=missing  pid=6212", "7DD3FC"),
        ("2026-12-19 17:38:48  state    done   exit=0  duration=16876ms  fresh=True  bytes=12805", "86EFAC"),
        ("2026-12-19 17:38:48  inventory run   reason=missing  pid=6216", "7DD3FC"),
        ("2026-12-19 17:39:05  inventory done  exit=0  duration=17012ms  fresh=True  bytes=11152", "86EFAC"),
        ("2026-12-19 17:39:05  service  next   state=17:53:48  inventory=05:39:05", "94A3B8"),
    ], size=8.0, title="logs\\hwcollector-service.log", padding=0.12)

    cards = [
        ("Почему не планировщик", C["blue"],
         "Служба стартует до входа пользователя, не зависит от сеанса и профиля, не требует XML-задачи и её импорта. Один компонент вместо задачи, триггеров и прав."),
        ("Проверка состояния", C["teal"],
         "`Get-Service HwCollector` → Running/Automatic; `sc.exe qc HwCollector` → LocalSystem; свежесть — по `collected_at` в документах."),
        ("Ограничение прав", C["amber"],
         "Запись в `C:\\ProgramData\\HWCollector` — только администраторы и SYSTEM; чтение — пользователи. Геттеры файл только читают."),
        ("Если служба упала", C["red"],
         "Автоперезапуск трижды, затем ручной `Start-Service`; причина — в журнале службы и в `collector.errors[]` документа."),
    ]
    for i, (title, col, text) in enumerate(cards):
        x = 0.62 + i * 3.053
        add_accent_card(s, x, 6.22, 2.93, 0.80, accent=col, bar="top", fill="F8FAFC", line=C["border"])
        add_text(s, x + 0.14, 6.30, 2.65, 0.20, title, size=8.8, color=C["navy"], bold=True)
        add_text(s, x + 0.14, 6.50, 2.66, 0.46, text, size=7.0, color=C["muted"], line_spacing=0.96)
    d.notes(s, "В версии 1.1 служба переписана на C#/.NET 10 как single-file exe и по-прежнему заменяет планировщик задач. "
               "Она работает от LocalSystem. У неё два независимых таймера — состояние и инвентарь — с задержкой "
               "старта и немедленным первым сбором, если файла нет. Мьютекс не даёт двум сборкам идти одновременно. "
               "Политика отказа перезапускает службу трижды через минуту. Всё пишется в журнал службы с ротацией. "
               "На слайде — реальный фрагмент журнала стенда: оба документа записаны, коды выхода нулевые.")


def s14(d):
    s, top = d.content("01 · Миграция", "Миграция с 1.0.1: что делает установщик",
                       "Обновление с версии с планировщиком выполняется тем же setup exe и не требует ручных шагов "
                       "на рабочей станции.")
    rows = [
        ["Артефакт 1.0.1", "Действие установщика 1.1.0"],
        ["Задача планировщика `HWCollector`", "`Unregister-ScheduledTask` до регистрации службы"],
        ["UserParameter `hwmetrics.get`", "Удаляется из `hwmetrics.conf`, пишутся `hwmetrics.state.get` и `hwmetrics.inventory.get`"],
        ["`out\\hw_metrics.json`", "Удаляется; создаются `hw_state.json` и `hw_inventory.json`"],
        ["`zabbix_template_hwcollector.yaml`", "Удаляется; кладутся два новых YAML — State и Inventory"],
        ["Каталог `src` и `*.ps1`", "Удаляются, если остались от ранних сборок"],
        ["`config\\hwcollector.json`", "Сохраняется; добавляется блок `Service` с интервалами"],
        ["Старый шаблон на хосте", "Вручную: отвязать `HwCollector Hardware Metrics`, привязать оба новых"],
    ]
    colors = {(r, 0): "0F172A" for r in range(1, 8)}
    colors[(7, 1)] = "B45309"
    add_table(s, 0.62, 1.78, 8.30, [3.30, 5.00], rows, font_size=8.8, header_size=8.8,
              row_h=0.42, header_h=0.32, first_col_bold=True, colors=colors,
              fills={(7, 1): "FFFBEB"})

    add_accent_card(s, 9.20, 1.78, 3.51, 2.52, accent=C["amber"], bar="top", fill="FFFBEB", line="FDE68A")
    add_text(s, 9.38, 1.90, 3.1, 0.24, "Порядок обновления", size=10.5, color="92400E", bold=True)
    steps = [
        "1. Импортировать оба новых YAML в Zabbix",
        "2. Прогнать setup exe с `-Quiet -NoPause`",
        "3. Отвязать старый шаблон, привязать State и Inventory",
        "4. Проверить `collected_at` и отсутствие ошибок",
    ]
    for i, t in enumerate(steps):
        add_text(s, 9.38, 2.22 + i * 0.46, 3.15, 0.42, t, size=8.3, color="78350F", line_spacing=0.98)

    add_accent_card(s, 9.20, 4.44, 3.51, 2.34, accent=C["red"], bar="top", fill="FEF2F2", line="FECACA")
    add_text(s, 9.38, 4.56, 3.1, 0.24, "Что проверить после", size=10.5, color="991B1B", bold=True)
    add_bullets(s, 9.38, 4.88, 3.16, 1.80, [
        "`Get-Service HwCollector` → Running",
        "Задачи `HWCollector` больше нет",
        "`hwmetrics.get` отсутствует в `-t`",
        "Оба документа свежие, `schema: 2`",
    ], size=8.2, space_after=3, line_spacing=0.98, bullet_color=C["red"])

    add_card(s, 0.62, 5.44, 8.30, 1.34, fill=C["lightblue"], line="BFDBFE", radius=0.08)
    add_text(s, 0.82, 5.54, 7.9, 0.22, "КОМАНДА ОБНОВЛЕНИЯ", size=7.6, color=C["blue"], bold=True)
    add_text(s, 0.82, 5.78, 7.9, 0.28, "HwCollector-Setup-1.1.0.exe -Quiet -NoPause",
             size=11.5, color=C["blue_dark"], bold=True, font=MONO)
    add_text(s, 0.82, 6.14, 7.9, 0.56,
             "Без `-StateIntervalMinutes` и `-InventoryIntervalHours` интервалы вернутся к 15 мин / 12 ч — "
             "это ожидаемое поведение, а не ошибка.", size=8.4, color=C["slate"], line_spacing=1.02)
    d.notes(s, "Обновление с 1.0.1 делается тем же установщиком. Он сам удаляет задачу планировщика, старый ключ, "
               "старый документ и старый YAML, добавляет блок Service в конфигурацию и регистрирует службу. "
               "Единственный ручной шаг — в Zabbix: отвязать старый шаблон и привязать два новых. После обновления "
               "проверяем, что служба работает, задачи нет, старого ключа нет, оба документа свежие со schema 2.")
