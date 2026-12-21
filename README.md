# NocBoard

**[English](#english)** | **[Русский](#русский)**

---

## English

Lightweight host monitoring system for Windows and Linux. Real-time hardware telemetry (CPU, RAM, disk, temperature, SMART) on a web dashboard with multi-screen support and alert thresholds. Monitor hosts on your local network or via external IP over the internet.

This is a ground-up rewrite of the original [nocboard](https://github.com/gdepogulyat/nocboard), which was built on top of Zabbix and Grafana. NocBoard v2.1 drops those dependencies entirely — the server, agent, web dashboard and alerting are all implemented from scratch in Go, with new features on top.

![NocBoard](screenshot.png)

### Table of Contents

- [Origin](#origin)
- [Features](#features)
- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Build from Source](#build-from-source)
- [Windows Installation](#windows-installation)
- [Linux Installation](#linux-installation)
- [Manual Sensor Installation](#manual-sensor-installation)
- [Configuration](#configuration)
- [Support the project](#support-the-project)

### Origin

The original [nocboard](https://github.com/gdepogulyat/nocboard) was an integration layer on top of **Zabbix** (backend) and **Grafana** (dashboard). It required running the full Zabbix stack plus a Grafana instance, and depended on Zabbix agents for metrics.

NocBoard v2.1 is a **complete rewrite from scratch in Go**, with **no Zabbix and no Grafana**. The server, the agent, the web UI, the polling engine and the alerting system are all native to this project. The rewrite also adds functionality that the Zabbix/Grafana version did not have:

- Built-in web dashboard (no Grafana to configure)
- CPU temperature and disk SMART health sensors (via LibreHardwareMonitorLib on Windows, `lm-sensors` + `smartctl` on Linux) — not exposed by standard Zabbix agents
- Multi-screen layouts with auto-rotation
- Two-level alert thresholds (Warning / Critical) rendered directly on host cards
- LAN auto-discovery of agents
- Native Windows installers (Inno Setup) and Linux binaries with systemd units
- EN / RU localization in both the UI and the installers

### Features

- **Web dashboard** — responsive grid of host cards, auto-refresh (5/10/30/60s or off)
- **Multi-screen** — organize hosts across pages, auto-rotate with configurable interval
- **Alerts** — two-level thresholds (Warning / Critical) for CPU, RAM, disk free, CPU temp, disk SMART life
- **Hardware sensors** — CPU temperature and disk SMART health via LibreHardwareMonitorLib (Windows) / `lm-sensors` + `smartctl` (Linux)
- **Host discovery** — auto-discover agents on local subnets, or add remote hosts by external IP/domain
- **EN / RU localization** — server UI and installers
- **Drag-and-drop** host reordering within a screen
- **Service-based** — server and agent run as Windows services / systemd units on Linux
- **Single binary** — server and agent are standalone executables with embedded web UI
- **No external stack** — no Zabbix, no Grafana, no database server required

### Architecture

    ┌─────────────────────┐         HTTP :9105          ┌─────────────────────┐
    │  NocBoard Server    │ ◄────────────────────────── │  NocBoard Agent     │
    │  (web UI :9100)     │                              │  (metrics endpoint) │
    └─────────────────────┘                              └─────────────────────┘
            │
            ▼
       Browser client

- **Server** polls agents every 10 s, stores telemetry in memory, serves web UI
- **Agent** exposes `/metrics`, collects CPU/RAM/disk via `gopsutil`, temperature/SMART via external script
- Communication is plain HTTP — works on LAN or over the internet (open port 9105 on the agent's firewall)

### Repository Structure

    nocboard-v2.1/
    ├── cmd/
    │   ├── server/        # Web server + polling + REST API
    │   │   └── web/       # Embedded frontend (index.html, favicon.ico)
    │   └── agent/         # Metrics endpoint + sensor runner
    │       └── assets/    # get_hw.ps1 / get_hw.sh (extracted at install)
    ├── installer/         # Inno Setup scripts (Windows only)
    ├── setup_lhm.ps1      # Windows sensor installer (LHM + get_hw.ps1)
    ├── setup_linux_hw.sh  # Linux sensor installer (lm-sensors + smartctl)
    ├── build_all.bat      # One-click build: Windows + Linux binaries + installers
    ├── go.mod / go.sum
    ├── icon.ico / icon.png
    ├── LICENSE
    └── README.md

### Build from Source

Requirements: Go 1.21+, Inno Setup 6 or 7 (Windows installers only).

    build_all.bat

Produces in `dist/`:

| File | Platform | Description |
|------|----------|-------------|
| `nocboard-server.exe` | Windows | Server binary |
| `nocboard-agent.exe` | Windows | Agent binary |
| `nocboard-server-linux` | Linux amd64 | Server binary |
| `nocboard-agent-linux` | Linux amd64 | Agent binary |
| `NocBoard-Server-Setup.exe` | Windows | Server installer |
| `NocBoard-Agent-Setup.exe` | Windows | Agent installer |

### Windows Installation

**Server:**

1. Run `NocBoard-Server-Setup.exe` as Administrator
2. Set web panel port (default `9100`) and admin password (default `admin`)
3. Finish — service `NocBoardServer` starts automatically; the desktop shortcut opens the panel in the default browser
4. Open `http://localhost:9100`, log in with the password

**Agent:**

1. Run `NocBoard-Agent-Setup.exe` as Administrator
2. Enter the server IP/hostname and agent port (default `9105`)
3. Finish — service `NocBoardAgent` starts and sensors install automatically
4. The installer:
   - adds the install folder to Windows Defender exclusions
   - opens the TCP port in Windows Firewall
   - downloads LibreHardwareMonitorLib 0.9.3 from NuGet
   - generates `get_hw.ps1` and restarts the agent service

### Linux Installation

No installer — use the pre-built binaries.

**Server:**

    chmod +x nocboard-server-linux
    sudo ./nocboard-server-linux install --port 9100 --pass admin --lang en
    sudo ./nocboard-server-linux start

**Agent:**

    chmod +x nocboard-agent-linux
    sudo ./nocboard-agent-linux install --port 9105 --server <SERVER_IP>
    sudo ./nocboard-agent-linux start

**Sensors (requires root):**

    sudo ./setup_linux_hw.sh

This installs `lm-sensors` and `smartmontools` and configures passwordless `smartctl` access for the agent.

### Manual Sensor Installation

If temperature / SMART values are missing after install (e.g. the automatic step failed, or you reinstalled the agent without sensors), run PowerShell **as Administrator**:

    powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\setup_lhm.ps1"

The script:

1. Downloads `LibreHardwareMonitorLib.dll` from NuGet (TLS 1.2)
2. Writes `get_hw.ps1` to the agent folder
3. Restarts the `NocBoardAgent` service
4. Prints current CPU temperature and disk health to the console

Verify manually:

    powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\get_hw.ps1" temp
    powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\get_hw.ps1" disk

Expected output: a number (e.g. `36.2`) or `-1` if the sensor is unavailable. Disk health returns `101` (Healthy), `102` (FAIL), or a percentage (0–100).

**Troubleshooting:**

- The script must run as Administrator — LHM needs kernel driver access
- First run downloads ~2 MB from NuGet; later runs reuse the cached DLL in `LHM/`
- If `get_hw.ps1` returns `-1` for temperature, the motherboard may not expose sensors via LHM — update BIOS or check `server_error.log` in the server folder for poll errors
- Defender may block `WinRing0x64.sys` — the exclusion added by the installer usually prevents this

### Configuration

Server config is stored in `server_config.json` next to the binary; agent config in `agent_config.json`. Both are written on first install. Change the admin password from the dashboard (⋮ menu → Change Password). Alert thresholds are set in ⋮ menu → Alert Settings.

### Support the project

NocBoard is a free open-source project. If it helps you at work and you'd like to thank the author, you can send a voluntary donation. It's the best way to say "thank you" and to motivate further development.

All donations are gratuitous gifts. They do not grant access to any closed content, privileges, or priority support.

**Leave a tip via CloudTips (T-Bank)**

👉 [pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255)

CloudTips is a tipping service by T-Bank. It accepts any Russian bank card and SBP (Fast Payment System) — no fee for the sender.

How to leave a tip (3 steps):

1. Open [pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255).
2. Enter an amount (pick a preset or enter your own) and click "Поддержать" (Support).
3. Pay with any Russian bank card or via SBP (scan the QR in your banking app). Done — the money reaches the author instantly.

Thank you for your support! ❤️

---

## Русский

Лёгкая система мониторинга узлов для Windows и Linux. Телеметрия железа в реальном времени (CPU, RAM, диск, температура, SMART) на веб-панели с поддержкой нескольких экранов и порогов алертов. Мониторинг хостов в локальной сети или через внешний IP по интернету.

Это полная переработка оригинального [nocboard](https://github.com/gdepogulyat/nocboard), который был построен поверх Zabbix и Grafana. NocBoard v2.1 полностью убирает эти зависимости — сервер, агент, веб-панель и алерты написаны с нуля на Go, с новым функционалом поверх.

![NocBoard](screenshot.png)

### Содержание

- [Происхождение](#происхождение)
- [Возможности](#возможности)
- [Архитектура](#архитектура)
- [Структура репозитория](#структура-репозитория)
- [Сборка из исходников](#сборка-из-исходников)
- [Установка на Windows](#установка-на-windows)
- [Установка на Linux](#установка-на-linux)
- [Ручная установка датчиков](#ручная-установка-датчиков)
- [Конфигурация](#конфигурация)
- [Поддержать проект](#поддержать-проект)

### Происхождение

Оригинальный [nocboard](https://github.com/gdepogulyat/nocboard) был слоем интеграции поверх **Zabbix** (бэкенд) и **Grafana** (дашборд). Он требовал развёртывания полного стека Zabbix плюс отдельного инстанса Grafana и зависел от агентов Zabbix для сбора метрик.

NocBoard v2.1 — это **полная переработка с нуля на Go**, **без Zabbix и без Grafana**. Сервер, агент, веб-интерфейс, движок опроса и система алертов реализованы внутри самого проекта. Переработка добавляет функционал, которого в Zabbix/Grafana-версии не было:

- Встроенная веб-панель (не нужно настраивать Grafana)
- Датчики температуры CPU и здоровья диска SMART (через LibreHardwareMonitorLib на Windows, `lm-sensors` + `smartctl` на Linux) — стандартные агенты Zabbix их не отдают
- Мультиэкраны с автопереключением
- Двухуровневые пороги алертов (Warning / Critical), отображаемые прямо на карточках хостов
- Автопоиск агентов в LAN
- Нативные инсталляторы Windows (Inno Setup) и Linux-бинарники с systemd-юнитами
- Локализация EN / RU в интерфейсе и в инсталляторах

### Возможности

- **Веб-панель** — адаптивная сетка карточек хостов, автообновление (5/10/30/60 с или выкл)
- **Мультиэкраны** — распределение хостов по страницам, автопереключение с настраиваемым интервалом
- **Алерты** — двухуровневые пороги (Warning / Critical) для CPU, RAM, свободного места, температуры, износа диска SMART
- **Датчики железа** — температура CPU и здоровье диска SMART через LibreHardwareMonitorLib (Windows) / `lm-sensors` + `smartctl` (Linux)
- **Обнаружение хостов** — автопоиск агентов в локальных подсетях, или добавление удалённых хостов по внешнему IP/домену
- **Локализация EN / RU** (веб-панель + инсталляторы)
- **Drag-and-drop** — перетаскивание хостов внутри экрана
- **Служебный режим** — сервер и агент работают как службы Windows / systemd-юниты на Linux
- **Один бинарник** — сервер и агент — автономные исполняемые файлы со встроенным веб-интерфейсом
- **Без внешних зависимостей** — не нужны Zabbix, Grafana и сервер БД

### Архитектура

    ┌─────────────────────┐         HTTP :9105          ┌─────────────────────┐
    │  NocBoard Server    │ ◄────────────────────────── │  NocBoard Agent     │
    │  (web UI :9100)     │                              │  (metrics endpoint) │
    └─────────────────────┘                              └─────────────────────┘
            │
            ▼
       Браузер клиента

- **Сервер** опрашивает агенты каждые 10 с, хранит телеметрию в памяти, раздаёт веб-панель
- **Агент** отдаёт `/metrics`, собирает CPU/RAM/диск через `gopsutil`, температуру/SMART через внешний скрипт
- Общение по чистому HTTP — работает в локальной сети или через интернет (откройте порт 9105 на фаерволе агента)

### Структура репозитория

    nocboard-v2.1/
    ├── cmd/
    │   ├── server/        # Веб-сервер + опрос + REST API
    │   │   └── web/       # Встроенный фронтенд (index.html, favicon.ico)
    │   └── agent/         # Эндпоинт метрик + запуск датчиков
    │       └── assets/    # get_hw.ps1 / get_hw.sh (извлекаются при установке)
    ├── installer/         # Скрипты Inno Setup (только Windows)
    ├── setup_lhm.ps1      # Установщик датчиков Windows (LHM + get_hw.ps1)
    ├── setup_linux_hw.sh  # Установщик датчиков Linux (lm-sensors + smartctl)
    ├── build_all.bat      # Сборка в один клик: бинарники Windows + Linux + инсталляторы
    ├── go.mod / go.sum
    ├── icon.ico / icon.png
    ├── LICENSE
    └── README.md

### Сборка из исходников

Требования: Go 1.21+, Inno Setup 6 или 7 (для инсталляторов Windows).

    build_all.bat

На выходе в `dist/`:

| Файл | Платформа | Описание |
|------|-----------|----------|
| `nocboard-server.exe` | Windows | Бинарник сервера |
| `nocboard-agent.exe` | Windows | Бинарник агента |
| `nocboard-server-linux` | Linux amd64 | Бинарник сервера |
| `nocboard-agent-linux` | Linux amd64 | Бинарник агента |
| `NocBoard-Server-Setup.exe` | Windows | Инсталлятор сервера |
| `NocBoard-Agent-Setup.exe` | Windows | Инсталлятор агента |

### Установка на Windows

**Сервер:**

1. Запустите `NocBoard-Server-Setup.exe` от имени администратора
2. Укажите порт веб-панели (по умолчанию `9100`) и пароль администратора (по умолчанию `admin`)
3. Готово — служба `NocBoardServer` запускается автоматически, ярлык на рабочем столе открывает панель в браузере по умолчанию
4. Откройте `http://localhost:9100`, войдите по паролю

**Агент:**

1. Запустите `NocBoard-Agent-Setup.exe` от имени администратора
2. Укажите IP/имя сервера и порт агента (по умолчанию `9105`)
3. Готово — служба `NocBoardAgent` запускается, датчики устанавливаются автоматически
4. Инсталлятор:
   - добавляет папку установки в исключения Windows Defender
   - открывает TCP-порт в брандмауэре Windows
   - скачивает LibreHardwareMonitorLib 0.9.3 с NuGet
   - генерирует `get_hw.ps1` и перезапускает службу агента

### Установка на Linux

Инсталлятора нет — используйте готовые бинарники.

**Сервер:**

    chmod +x nocboard-server-linux
    sudo ./nocboard-server-linux install --port 9100 --pass admin --lang ru
    sudo ./nocboard-server-linux start

**Агент:**

    chmod +x nocboard-agent-linux
    sudo ./nocboard-agent-linux install --port 9105 --server <IP_СЕРВЕРА>
    sudo ./nocboard-agent-linux start

**Датчики (нужен root):**

    sudo ./setup_linux_hw.sh

Устанавливает `lm-sensors` и `smartmontools`, настраивает доступ к `smartctl` без пароля для агента.

### Ручная установка датчиков

Если после установки значения температуры / SMART отсутствуют (например, автоматический шаг не прошёл или вы переустановили агента без датчиков), выполните PowerShell **от имени администратора**:

    powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\setup_lhm.ps1"

Скрипт:

1. Скачивает `LibreHardwareMonitorLib.dll` с NuGet (TLS 1.2)
2. Записывает `get_hw.ps1` в папку агента
3. Перезапускает службу `NocBoardAgent`
4. Выводит в консоль текущую температуру CPU и здоровье диска

Проверка вручную:

    powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\get_hw.ps1" temp
    powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\get_hw.ps1" disk

Ожидаемый вывод: число (например `36.2`) или `-1`, если датчик недоступен. Здоровье диска возвращает `101` (Healthy), `102` (FAIL) или процент (0–100).

**Устранение неполадок:**

- Скрипт нужно запускать от имени администратора — LHM требует доступа к драйверу ядра
- При первом запуске скачивается ~2 МБ с NuGet; далее используется кэш в `LHM/`
- Если `get_hw.ps1` возвращает `-1` для температуры — материнская плата может не отдавать датчики через LHM; обновите BIOS или проверьте `server_error.log` в папке сервера на ошибки опроса
- Defender может блокировать `WinRing0x64.sys` — исключение, добавленное инсталлятором, обычно помогает

### Конфигурация

Конфиг сервера хранится в `server_config.json` рядом с бинарником, конфиг агента — в `agent_config.json`. Оба пишутся при первой установке. Сменить пароль администратора можно из панели (⋮ → Смена пароля). Пороги алертов — в ⋮ → Настройки алертов.

### Поддержать проект

NocBoard — бесплатный open-source-проект. Если он помогает вам в работе и вы хотите отблагодарить автора — сделайте добровольный донат. Это лучший способ сказать «спасибо» и мотивировать на дальнейшие улучшения.

Все донаты — безвозмездные подарки. Они не дают доступа к какому-либо закрытому контенту, привилегиям или приоритетной поддержке.

**Оставить чаевые через CloudTips (Т-Банк)**

👉 [pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255)

CloudTips — сервис от Т-Банка для приёма чаевых. Работает с любой российской картой и через СБП, без комиссии для отправителя.

Как оставить чаевые (3 шага):

1. Откройте ссылку [pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255).
2. Введите сумму (можно выбрать готовую или указать свою) и нажмите «Поддержать».
3. Оплатите картой любого банка РФ или через СБП (сканирование QR из приложения банка). Готово — деньги уходят автору мгновенно.

Спасибо за поддержку! ❤️