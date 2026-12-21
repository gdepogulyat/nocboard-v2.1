# NocBoard v2.0

[Русский](#русский) | [English](#english)

---

![NocBoard dashboard](screenshot.png?v=9)

# Русский

**NocBoard v2.0** — лёгкая автономная система визуального мониторинга серверов и рабочих станций для NOC-экранов и дежурных мониторов. Проект вырос из nocboard v1 (Zabbix + Grafana) в самостоятельное решение **с нуля**: тот же смысл — цветные плитки-статусы железа на стене, — но без Zabbix, Grafana, Docker и баз данных. Один `.exe` сервера со встроенным веб-интерфейсом + лёгкий кроссплатформенный агент.

## Почему без Zabbix/Grafana

| | Zabbix + Grafana (v1) | NocBoard v2 |
|---|---|---|
| Установка | сервер БД, веб, PHP, Docker, агенты | один `.exe` + один `.exe` агента |
| Память | сотни МБ | ~15–20 МБ на узел |
| Пороги/карточки | настраиваются через UI Zabbix | встроены, цветные плитки |
| Температура/SMART | требуют доп. плагинов | через LibreHardwareMonitor / lm-sensors |
| Доступ | логин в Zabbix | пароль в панели + allowlist IP на агенте |

## Как это работает (пассивная модель)

Сервер **сам опрашивает** каждый агент по HTTP (`GET /metrics`) каждые 10 секунд (таймаут 8 с). Агент ничего не отправляет сам и не знает адреса сервера для исходящих — ему нужно только слушать свой порт и пускать запросы от разрешённого IP сервера. Отсюда два правила:

- **В локальной сети** всё работает сразу: сервер видит агенты по LAN.
- **Через интернет** проброс порта нужен **на стороне клиента** (роутер клиента → внутренний IP машины с агентом), потому что соединение всегда идёт «сервер → агент». На сервере пробрасывать порт для агентов не нужно.

Порты по умолчанию: веб-панель **9100**, агент **9105** (меняются при установке).

## Возможности

- Адаптивная сетка плиток: от 2 колонок на ноутбуке до 6–8 на широком NOC-экране.
- Статусы карточек всегда на английском: **OK** (зелёный), **WARNING** (оранжевый), **CRITICAL** (красный), **OFFLINE** (серый). Пороги: CPU/RAM > 90% или свободно ≤ 5% на системном разделе → WARNING; CPU > 85 °C или износ диска `Life < 10%` → CRITICAL.
- Двуязычный интерфейс (EN/RU) с переключателем в шапке; **язык по умолчанию — Русский**, English выбирается.
- Кнопка **Обновить** в шапке — принудительный опрос агентов сейчас.
- **Интервал автообновления** в шапке: 5/10/30/60 секунд или выкл; значение сохраняется в браузере.
- Баннер **«Сервер недоступен»** — появляется, если служба `NocBoardServer` остановлена и хостов нет; при живом сервере с пустым списком показывается подсказка «Хосты не добавлены».
- Автопоиск агентов в локальной `/24` (кнопка **«Найти в LAN»**) с защитой от дублей: пишет «Найдено X новых» или «Все агенты уже добавлены».
- Ручное добавление хоста (**+ Хост**) и **редактирование** (карандаш на карточке: IP/имя, название, компания, порт).
- Защита: вход по паролю (по умолчанию `admin`, меняется в панели) + белый список IP/имени сервера на агенте.
- SMART-код диска: `101 → SMART: OK`, `102 → SMART: FAIL`, `0..100 → Life: X%`.
- Кроссплатформенно: Windows (x86/x64, служба + значок в трее + ярлык на рабочем столе) и Linux (systemd).

## Требования

- **Для работы:** Windows 7+ / Linux (glibc). Ничего дополнительно ставить не нужно.
- **Для сборки из исходников:** Go 1.22+, Inno Setup 6/7, `github.com/akavel/rsrc`.

## Установка — Windows

### 1. Сервер (`NocBoard-Server-Setup.exe`)
Запусти установщик **от имени администратора**. Выбери язык (по умолчанию **Русский**), укажи:
- **Порт веб-интерфейса** — по умолчанию `9100`.
- **Пароль администратора** — по умолчанию `admin`.

После установки:
- на **рабочем столе** появляется ярлык **NocBoard Server** (с иконкой) — двойной клик запускает значок в трее и поднимает службу;
- в трее значок **NocBoard Server** с меню: *Открыть в браузере*, *Запустить службу*, *Остановить службу*, *Перезапустить службу*, **Выход (остановить сервер)** — последний реально выполняет `sc stop` службы и закрывает значок;
- панель доступна на `http://localhost:9100` (или `http://<IP-сервера>:9100`).

### 2. Агент (`NocBoard-Agent-Setup.exe`)
Запусти на контролируемом ПК **от имени администратора**. Выбери язык (по умолчанию Русский) и укажи:
- **IP-адрес или имя хоста сервера** — адрес, по которому сервер будет стучаться к агенту: в LAN — локальный IP или имя хоста сервера; через интернет — публичный IP/домен.
- **Порт агента** — по умолчанию `9105`.

Инсталлер **сам, до запуска службы**: добавляет папку агента в **исключения Windows Defender** (чтобы антивирус не блокировал агент при установке), открывает входящий порт в брандмауэре, регистрирует и запускает службу `NocBoardAgent`.

### 3. Датчики температуры CPU и SMART
Без этого шага строк `CPU Temp` и `SMART` не будет. На **финальном экране установщика агента** два способа:
- **Автоматически (рекомендуется):** галка **«Выполнить установку датчиков автоматически»** стоит по умолчанию — просто нажми «Готово», скрипт `setup_lhm.ps1` выполнится в фоне (окно не мелькает).
- **Вручную:** нажми **«Скопировать команду»** на финальном экране и выполни её в **PowerShell от имени администратора**:

```
powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\setup_lhm.ps1"
```

Скрипт: скачивает `LibreHardwareMonitorLib 0.9.3` в `...\LHM\`, создаёт `get_hw.ps1`, добавляет исключение Defender, перезапускает службу и тестирует датчики. Проверка вручную (должно вернуть число, не `-1`):

```
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\get_hw.ps1" temp
```

Если `-1`: запускай от администратора; проверь `...\LHM\LibreHardwareMonitorLib.dll`; на части десктопных плат LHM не видит `Package/Tctl` и WMI-фоллбек пуст — температура недоступна аппаратно (особенность платы, не баг).

### 4. Удалённый клиент через NAT
1. На **роутере клиента** пробрось внешний TCP-порт (напр. `9105`) на локальный IP машины с агентом.
2. В панели добавь хост с **внешним IP/доменом роутера клиента** и проброшенным портом.
3. В поле «IP сервера» на агенте укажи адрес, под которым сервер реально к нему приходит.

## Установка — Linux

```
chmod +x nocboard-server-linux && sudo ./nocboard-server-linux install --port 9100 --pass "пароль"
chmod +x nocboard-agent-linux setup_linux_hw.sh && sudo ./nocboard-agent-linux install --server 192.168.1.10 --port 9105
sudo apt install lm-sensors smartmontools && sudo ./setup_linux_hw.sh
```

## Работа с веб-панелью
1. Открой `http://<сервер>:9100`, войди по паролю (`admin`).
2. **EN / RU** — переключение языка (сохраняется в браузере).
3. **Обновить** — опросить агентов сейчас; **Интервал** — период автообновления (5/10/30/60 с или выкл).
4. **+ Хост** — добавить вручную; **Найти в LAN** — сканировать `/24` на `9105` (без дублей).
5. **✎** на карточке — изменить IP/имя, название, компанию, порт; **×** — удалить.
6. **Смена пароля** — мин. 4 символа.
7. Серая карточка = оффлайн; причина в `GET /api/state` → `last_error` (`HTTP 403` = allowlist, `connectex/timeout` = агент не запущен/нет проброса, `bad JSON` = сломан `get_hw.ps1`). Красный баннер сверху = служба `NocBoardServer` остановлена.

## Безопасность
- Веб-панель: пароль (SHA-256 + соль в `server_config.json`), сессия в HttpOnly-cookie на 30 дней.
- Агент: `/metrics` пускается только с IP/имени из поля `server_ip` (IPv4/IPv6 + DNS-резолв); пустое поле = пускает всех.

## Сборка из исходников

```
build_all.bat
```

`go mod tidy` → Windows-бинарники `GOARCH=386` (трей с `-H=windowsgui`) + Linux `amd64` → компиляция `installer\server.iss` и `installer\agent.iss` через `ISCC.exe` (Inno Setup ищется в `Program Files` и `Program Files (x86)`). Артефакты в `dist/`.

**В git:** `cmd/`, `installer/`, `go.mod`, `go.sum`, `build_all.bat`, `icon.ico`, `icon.png`, `setup_lhm.ps1`, `setup_linux_hw.sh`, `README.md`, `LICENSE`, `.gitignore`. **Не в git:** `dist/`, `*.syso`, `*.bak`, `server_config.json`, `agent_config.json`, `LHM/`.

## 💖 Поддержать проект

**NocBoard — бесплатный open-source-проект.** Если он помогает вам в работе и вы хотите отблагодарить автора — сделайте добровольный донат. Это лучший способ сказать «спасибо» и мотивировать на дальнейшие улучшения.

Все донаты — **безвозмездные подарки**. Они не дают доступа к какому-либо закрытому контенту, привилегиям или приоритетной поддержке.

### ☕ Оставить чаевые через CloudTips (Т-Банк)

👉 **[pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255)**

CloudTips — сервис от Т-Банка для приёма чаевых. Работает с любой российской картой и через СБП, **без комиссии для отправителя**.

**Как оставить чаевые (3 шага):**

1. Откройте ссылку [pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255).
2. Введите сумму (можно выбрать готовую или указать свою) и нажмите **«Поддержать»**.
3. Оплатите картой любого банка РФ или через **СБП** (сканирование QR из приложения банка). Готово — деньги уходят автору мгновенно.

> Если ссылка не открывается в браузере — попробуйте открыть её из мобильного приложения банка через «Оплата по ссылке / QR».

Спасибо за поддержку! ❤️

## Лицензия
MIT — см. LICENSE.

---

# English

**NocBoard v2.0** is a lightweight, self-contained visual monitoring dashboard for NOC/wall screens — rebuilt from scratch with no Zabbix, Grafana, Docker or databases: one server `.exe` with an embedded web UI plus a tiny cross-platform agent.

## Why not Zabbix/Grafana
| | Zabbix + Grafana (v1) | NocBoard v2 |
|---|---|---|
| Install | DB + web + PHP + Docker + agents | one server `.exe` + one agent `.exe` |
| RAM | hundreds of MB | ~15–20 MB per node |
| Tiles/thresholds | configured in Zabbix UI | built-in color tiles |
| Temp/SMART | extra plugins | LibreHardwareMonitor / lm-sensors |
| Access | Zabbix login | dashboard password + per-agent IP allowlist |

## How it works (passive / pull model)
The **server polls** each agent over HTTP (`GET /metrics`) every 10 s (8 s timeout). Agents never push data and need no outbound access — they only listen on their port and accept requests from the allowed server IP. Therefore:
- **LAN:** works out of the box.
- **Internet:** port forwarding must be set up **on the client side** (client router → agent's LAN IP), because the connection always goes server → agent.

Default ports: web UI **9100**, agent **9105** (changeable at install).

## Features
- Responsive tile grid (2 columns on a laptop up to 6–8 on a wide NOC screen).
- Tile statuses always in English: **OK / WARNING / CRITICAL / OFFLINE**. Thresholds: CPU/RAM > 90% or free ≤ 5% → WARNING; CPU > 85 °C or disk `Life < 10%` → CRITICAL.
- Bilingual UI (EN/RU); **default language is Russian**, English selectable.
- **Refresh** button — force-poll agents now.
- **Auto-refresh interval** (5/10/30/60 s or off), saved in the browser.
- **"Server unavailable"** banner when the `NocBoardServer` service is down and there are no hosts; otherwise an empty list shows a "no hosts" hint.
- LAN auto-discovery on port `9105` (**Scan LAN**) with dedupe: reports "Found X new" or "All agents already added".
- Manual **Add Host** and **edit** (pencil on the tile: IP/name, display name, company, port).
- Security: password login (default `admin`) + server-IP allowlist on the agent.
- SMART codes: `101 → SMART: OK`, `102 → SMART: FAIL`, `0..100 → Life: X%`.
- Cross-platform: Windows (x86/x64, service + tray + desktop shortcut) and Linux (systemd).

## Requirements
- **To run:** Windows 7+ / Linux (glibc).
- **To build:** Go 1.22+, Inno Setup 6/7, `github.com/akavel/rsrc`.

## Install — Windows
1. **Server:** run `NocBoard-Server-Setup.exe` as admin → pick language (default Russian), port (`9100`), password (`admin`). A **desktop shortcut** appears that launches the tray icon and starts the service; the **tray** menu has *Open in browser*, *Start/Stop/Restart service*, and **Exit (stop server)** which really runs `sc stop`. Panel at `http://localhost:9100`.
2. **Agent:** run `NocBoard-Agent-Setup.exe` as admin → pick language, enter the **server IP/hostname** and agent port (`9105`). Before starting the service the installer adds the agent folder to **Windows Defender exclusions**, opens the firewall port, and registers/starts `NocBoardAgent`.
3. **CPU temp & SMART sensors.** On the installer's final page:
   - **Automatic (recommended):** the checkbox **"Run the sensor setup script automatically"** is ticked by default — click Finish and `setup_lhm.ps1` runs in the background.
   - **Manual:** click **"Copy command"** and run it in an **elevated PowerShell**:

```
powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\setup_lhm.ps1"
```

   Verify manually (should return a number, not `-1`):

```
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Program Files (x86)\NocBoard Agent\get_hw.ps1" temp
```

   If `-1`: run as admin; ensure `LHM\LibreHardwareMonitorLib.dll` exists; on some boards LHM can't read `Package/Tctl` and the WMI thermal-zone fallback is empty — temp unavailable at hardware level.
4. **Remote client via NAT:** forward an external TCP port on the **client router** to the agent's LAN IP; add the host with the client router's public IP/domain; set the agent's `server_ip` to the address the server actually connects from.

## Install — Linux

```
chmod +x nocboard-server-linux && sudo ./nocboard-server-linux install --port 9100 --pass "your_password"
chmod +x nocboard-agent-linux setup_linux_hw.sh && sudo ./nocboard-agent-linux install --server YOUR_SERVER_IP --port 9105
sudo apt install lm-sensors smartmontools && sudo ./setup_linux_hw.sh
```

## Using the dashboard
Login → **EN/RU** → **Refresh** / **interval** selector → **+ Host** / **Scan LAN** / **pencil (edit)** / **Change Password**; ✕ removes a tile. Gray tile = offline; reason in `GET /api/state` → `last_error`. A red "Server unavailable" banner means the `NocBoardServer` service is stopped.

## Build from source

```
build_all.bat
```

`go mod tidy` → Windows binaries `GOARCH=386` (tray with `-H=windowsgui`) + Linux `amd64` → `ISCC.exe installer\server.iss` and `installer\agent.iss`. Output in `dist/`.

## 💖 Support the project

**NocBoard is a free open-source project.** If it helps you at work and you'd like to thank the author, you can send a voluntary donation. It's the best way to say "thank you" and to motivate further development.

All donations are **gratuitous gifts**. They do not grant access to any closed content, privileges, or priority support.

### ☕ Leave a tip via CloudTips (T-Bank)

👉 **[pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255)**

CloudTips is a tipping service by T-Bank. It accepts any Russian bank card and SBP (Fast Payment System) — **no fee for the sender**.

**How to leave a tip (3 steps):**

1. Open [pay.cloudtips.ru/p/97b45255](https://pay.cloudtips.ru/p/97b45255).
2. Enter an amount (pick a preset or enter your own) and click **"Поддержать"** (Support).
3. Pay with any Russian bank card or via **SBP** (scan the QR in your banking app). Done — the money reaches the author instantly.

> If the link doesn't open in a browser, try opening it from your bank's mobile app via "Pay by link / QR".

Thank you for your support! ❤️

## License
MIT — see LICENSE.
