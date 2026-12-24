# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s45(d):
    s, top = d.content("04 · Развитие", "Roadmap: что дальше после 1.1",
                       "1.1 закрыла переписывание на .NET 10 и корпоративную доставку; дальше — подпись и AV/EDR, "
                       "новые сенсоры, а в перспективе — кроссплатформенность и централизованная конфигурация.")
    cols = [
        ("Безопасность", "1.2", C["blue"], "EAF2FF", [
            ("Подписание (Authenticode)", "сертификат OV/EV Code Signing, timestamping RFC 3161; подпись `hwcollector.exe`, `hwcollector-service.exe`, `hwcollector-setup.exe`, MSI и setup bundle."),
            ("AV / EDR и WDAC", "публикация сертификата и allow-list для Intune/AppLocker/WDAC, минимальные исключения для `C:\\\\ProgramData\\\\HWCollector`, пилот 10–50 ПК."),
            ("Логи и наблюдаемость", "ротация и сжатие `logs\\\\hwcollector-service.log`, запись событий службы в журнал Windows."),
        ]),
        ("Данные и доставка", "1.2", C["teal"], "E6FFFA", [
            ("Доставка без опроса", "Zabbix trapper/HTTP item вместо пассивных UserParameter — для хостов за NAT и без прокси."),
            ("Новые сенсоры", "ASPM-находки, частоты PCIe, счётчики Ethernet, дополнительные датчики SuperIO для LGA775."),
            ("Ресурс SATA/NVMe", "единая формула остаточной наработки по универсальным атрибутам (сейчас часть атрибутов только в `smart`)."),
            ("Golden-матрица", "эталоны с LGA775, ноутбуков, тонких клиентов, серверов и мультидисковых машин — до выпуска 1.2."),
        ]),
        ("Долгосрочно", "2.0", C["violet"], "EDE9FE", [
            ("Кроссплатформенный коллектор", "Linux: `hwmon`, `smartctl`, `dmidecode`, `nvml` — с той же схемой `schema=2` и теми же шаблонами."),
            ("Централизованная конфигурация", "файл с сервера/proxy вместо локального `hwcollector.json`."),
            ("Автоподбор порогов", "пороги по модели/классу оборудования (`platform.kind`) и «дневной/ночной» профиль интервалов."),
            ("Расширение Inventory", "сетевые карты (MAC, PCI ID), BIOS/UEFI Secure Boot, TPM, лицензии ОС — с шаблонными триггерами замены."),
        ]),
    ]
    for i, (title, rng, col, bg, items) in enumerate(cols):
        x = 0.62 + i * 4.08
        add_accent_card(s, x, 1.78, 3.93, 3.98, accent=col, bar="top")
        add_text(s, x + 0.16, 1.92, 2.6, 0.26, title, size=11.2, color=C["navy"], bold=True)
        add_chip(s, x + 3.04, 1.94, 0.74, 0.25, rng, fill=bg, color=col, size=7.5)
        add_rect(s, x + 0.16, 2.26, 3.60, 0.012, fill=C["border"])
        add_bullets(s, x + 0.16, 2.38, 3.62, 3.28,
                    [f"**{t}.** {txt}" for t, txt in items],
                    size=7.9, space_after=5.0, line_spacing=0.98, bullet_color=col)

    add_card(s, 0.62, 5.94, 12.09, 0.90, fill="F8FAFC", line=C["border"], radius=0.08)
    add_text(s, 0.80, 6.02, 4.4, 0.2, "СДЕЛАНО В 1.1 И ПЛАН ДАЛЬШЕ", size=7.4, color=C["faint"], bold=True)
    add_text(s, 0.80, 6.24, 11.7, 0.46,
             "**В 1.1 сделано:** .NET 10 · MSI (WiX 5) · Intune Win32 · major upgrade · шаблоны 7.0/7.4/8.0 · in-place без дублей.  "
             "**1.2:** подпись и AV/EDR · trapper/HTTP · новые сенсоры · логи в журнал событий.  "
             "**2.0:** Linux · централизованная конфигурация · автопороги · расширение Inventory.",
             size=8.1, color=C["slate"], line_spacing=1.03)
    d.notes(s, "Версия 1.1 закрыла два больших пункта прежнего плана — переписывание на .NET 10 с golden-гейтом и корпоративную "
               "доставку MSI и Intune. Поэтому roadmap начинается с 1.2. В нём — подписание по Authenticode с timestamping, "
               "совместимость с антивирусами, EDR и WDAC, ротация логов и запись в журнал событий; доставка без опроса через "
               "trapper или HTTP, новые сенсоры включая находки ASPM, единая формула ресурса SATA и NVMe и расширение "
               "golden-матрицы на недоступные пока классы железа. В 2.0 — кроссплатформенный коллектор на Linux, "
               "централизованная конфигурация, автоматический подбор порогов и расширение Inventory. Внизу — итог 1.1 и план "
               "ближайших шагов.")
