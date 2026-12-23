# -*- coding: utf-8 -*-
from deck_lib import *
from pptx.util import Inches, Pt
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR


def s45(d):
    s, top = d.content("04 · Развитие", "Roadmap: от 1.0.3 к следующей версии",
                       "Предложения 1.0.4+ и долгосрочный план 2.0: подпись и AV/EDR, доставка и новые сенсоры, "
                       "кроссплатформенность и централизованная конфигурация.")
    cols = [
        ("Безопасность", "1.0.4+", C["blue"], "EAF2FF", [
            ("Подписание exe (Authenticode)", "сертификат OV/EV Code Signing, timestamping (RFC 3161); подпись `hwcollector.exe`, `hwcollector-service.exe`, `install.exe`, `uninstall.exe` и `HwCollector-Setup-*.exe`."),
            ("Совместимость с AV/EDR", "публикация Publisher-сертификата и allow-list для GPO/Intune/AppLocker/WDAC, минимальные исключения для `C:\\ProgramData\\HWCollector`, пилот и отправка exe вендорам; для PawnIO — проверка WDAC/HVCI."),
            ("Логи и наблюдаемость", "ротация и сжатие логов, запись службы в журнал событий Windows."),
        ]),
        ("Доставка и данные", "1.0.4+", C["teal"], "E6FFFA", [
            ("Доставка без опроса", "отправка JSON через Zabbix trapper/HTTP item как альтернатива пассивным UserParameter — для хостов за NAT и без прокси."),
            ("Новые сенсоры", "частоты PCIe/шина, напряжение батареи UPS, температуры NVMe-контроллера, счётчики Ethernet, дополнительные сенсоры SuperIO для LGA775."),
            ("Ресурс SATA/NVMe", "единая формула остаточного ресурса по универсальным атрибутам (сейчас часть атрибутов только в `smart`)."),
            ("Упаковка MSI / Intune", "MSI или Intune Win32-приложение вместо самодельного setup exe; проверка сценария `-SkipPawnIO`."),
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
    add_text(s, 0.80, 6.02, 3.0, 0.2, "ГРАНИЦЫ 1.0.3 И ПЛАН", size=7.4, color=C["faint"], bold=True)
    add_text(s, 0.80, 6.24, 11.7, 0.46,
             "**1.0.4+:** подпись exe и AV/EDR · trapper/HTTP · новые сенсоры · ресурс SATA/NVMe · логи · MSI/Intune.  "
             "**2.0:** Linux · централизованная конфигурация · автопороги · расширение Inventory.  "
             "**Ограничения 1.0.3:** только Windows x64; `nvidia-smi.exe` опционален; Zabbix 7.4 требует адаптации формата.",
             size=8.1, color=C["slate"], line_spacing=1.03)
    d.notes(s, "Roadmap разбит на два горизонта. В 1.0.4+ предлагаются подписание exe по Authenticode с timestamping, совместимость "
               "с антивирусами и EDR, доставка без опроса через trapper или HTTP, новые сенсоры, единая формула ресурса SATA и NVMe, "
               "ротация и сжатие логов с записью в журнал событий и упаковка MSI или Intune. В 2.0 — кроссплатформенный коллектор на "
               "Linux, централизованная конфигурация, автоматический подбор порогов и расширение Inventory. Внизу — границы текущей "
               "версии: только Windows x64, nvidia-smi опционален, Zabbix 7.4 требует адаптации формата.")
