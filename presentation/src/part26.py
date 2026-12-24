# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s44(d):
    s, top = d.content("04 · Ограничения", "Ограничения 1.1.0 и меры безопасности",
                       "Что важно знать до пилота: ограничения платформы и стенда, и что сделать перед массовым развёртыванием.")
    rows = [
        ["Ограничение", "Причина и обход"],
        ["smartctl не запускался на стендах", "нативное покрытие: ata-wmi для SATA, lhm-nvme для NVMe; smartctl 7.5 в поставке (SmartCtlOnlyIfNeeded)"],
        ["Шаблоны 7.0 / 7.4 / 8.0", "один источник; импорт проверен на стендах 7.4 и 8.0, для 7.0 — только генерация и статическая проверка (живого стенда нет)"],
        ["Нет истории у master-item", "`hwmetrics.state.get` и `hwmetrics.inventory.get` — Text с history=0; контроль по `collected_at` и `hwmetrics.inv.collected_at`"],
        ["LHM требует ASCII-путь", "ограничение загрузки сборки; `C:\\\\ProgramData\\\\HWCollector\\\\lib`"],
        ["Часть сенсоров зависит от платы", "нет универсальных WMI-имён; LHM + эвристики"],
        ["Get-StorageReliabilityCounter неполон", "особенность Windows; используем LHM"],
        ["Снимок ≤ 64 КБ", "лимит типа Text; отключать `attributes` и тома"],
        ["Проверено на двух стендах", "stand-01 (Z690 / DDR5 / RTX 4080 SUPER) и stand-02 (H77 / DDR3 / RX 580); эталоны golden сняты там же, парка тестовых машин нет"],
        ["Exe, MSI и setup не подписаны", "нет сертификата; подпись Authenticode — обязательное требование релиза, до пилота"],
        ["MSI / Intune не проходили парк", "полный цикл проверен на изолированных каталогах; волна 10–50 ПК — впереди"],
        ["Пассивные проверки: TCP 10050", "master — Zabbix agent (passive); proxies в сегментах, firewall Domain/Private"],
    ]
    add_table(s, 0.62, 1.78, 7.05, [2.65, 4.40], rows, font_size=7.7, header_size=8.0,
              row_h=0.365, header_h=0.30, first_col_bold=True,
              colors={**{(r, 0): "0F172A" for r in range(1, 12)}, **{(r, 1): "475569" for r in range(1, 12)}})

    add_accent_card(s, 7.86, 1.78, 4.85, 3.02, accent=C["red"], bar="top")
    add_text(s, 8.04, 1.90, 4.4, 0.24, "Безопасность", size=11.0, color=C["navy"], bold=True)
    add_bullets(s, 8.04, 2.20, 4.48, 2.48, [
        "Служба работает от `SYSTEM`: ограничьте ACL на `C:\\\\ProgramData\\\\HWCollector` — запись только администраторам и SYSTEM.",
        "UserParameter запускает фиксированный exe — не добавляйте туда пользовательский ввод.",
        "`Server=` / `ServerActive=` — только доверенный Zabbix Server; firewall TCP 10050 только Domain/Private и с адресов Zabbix.",
        "API — отдельный пользователь с минимальными правами; не хранить production-пароль в скриптах, передавать `-User`/`-Password` или токен.",
        "Подпишите setup, MSI и все exe сертификатом Authenticode (`signtool`) и проверьте в пилоте SmartScreen/AV/EDR: single-file .NET exe и `PawnIO_setup.exe` могут вызывать эвристику.",
        "Контролируйте целостность setup exe и MSI на файловом ресурсе (SHA256 / подпись).",
    ], size=7.6, space_after=3.2, line_spacing=0.98, bullet_color=C["red"])

    add_accent_card(s, 7.86, 4.94, 4.85, 1.92, accent=C["blue"], bar="top", fill="F8FAFC", line=C["border"])
    add_text(s, 8.04, 5.06, 4.4, 0.24, "Что сделать до пилота", size=10.6, color=C["navy"], bold=True)
    steps = [
        "Получить сертификат Authenticode и подписать exe, MSI, setup",
        "Пилот 10–50 ПК: AV/EDR, WDAC, проверка Intune/SCCM",
        "Ограничить ACL и завести отдельного API-пользователя",
        "Выбрать профиль 5m / 15m и согласовать макросы",
    ]
    for i, t in enumerate(steps):
        y = 5.36 + i * 0.34
        num_circle(s, 8.04, y, 0.25, i + 1, fill=C["blue"], size=7.4)
        add_text(s, 8.40, y + 0.02, 4.12, 0.24, t, size=8.0, color=C["slate"])

    add_text(s, 0.62, 6.48, 7.05, 0.32,
             "Стенд: MSI MEG Z690 ACE, i7-12700KF, RTX 4080 SUPER, 3×HDD + NVMe. На AMD, ноутбуках, LGA775, RAID-контроллерах "
             "и Windows Server набор сенсоров может отличаться — это главный аргумент расширения golden-матрицы и тестового парка.",
             size=7.7, color=C["muted"], line_spacing=1.0)
    d.notes(s, "Ограничения важно озвучить до пилота. На стендах smartctl не запускался — его подменяют ata-wmi и lhm-nvme, "
               "а smartctl 7.5 входит в поставку и запускается при неполном нативном покрытии. Шаблоны теперь из одного источника "
               "для 7.0, 7.4 и 8.0, но импорт проверен только на стендах 7.4 и 8.0 — для семёрки есть только генерация и "
               "статическая проверка. У двух master-item нет истории, LHM требует ASCII-путь, часть сенсоров зависит от платы, "
               "снимок ограничен шестьюдесятью четырьмя килобайтами. Поставка проверена на двух стендах и на изолированных "
               "каталогах для MSI и Intune, но полного парка ещё нет. Exe, MSI и setup пока не подписаны — сертификат нужно "
               "получить до релиза. По безопасности: служба работает от системы, поэтому ограничьте ACL на каталог; не добавляйте "
               "пользовательский ввод в UserParameter; используйте доверенный Zabbix Server и отдельного API-пользователя; "
               "подпишите все файлы и проверьте антивирусом и WDAC. Справа внизу — четыре шага перед пилотом.")
