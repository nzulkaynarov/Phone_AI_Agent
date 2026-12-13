# Samsung Galaxy S10 (SM-G9730) — Bare-Metal Debian 12 ARM64

Полностью нативный (Bare-Metal, без Android) **Debian GNU/Linux 12 (Bookworm) `aarch64`** на смартфоне **Samsung Galaxy S10 (Snapdragon 855)** с рабочим AMOLED DRM-экраном, 5 Гбит/с USB 3.0 сетью, OpenSSH и Wi-Fi 6.

> **Статус на 13.12.2026:** принято решение вернуть телефон на родной Android (S10 — обычный телефон и SMS-шлюз, ИИ-ассистент переезжает на домашний сервер). Сделано: `system`, `product`, `boot`, `recovery` восстановлены из стоковой прошивки по SSH и проверены `scripts/avbcheck.py`, стоковый `vbmeta` прошит через Download Mode (Heimdall), данные сброшены стоковым recovery — Debian на телефоне больше нет. Всё ниже описывает вариант с Bare-Metal Debian и остаётся инструкцией, как к нему вернуться.

---

## 1. Паспорт устройства и текущее состояние

| Параметр | Значение |
|---|---|
| **Модель / регион** | `SM-G9730` (`beyond1qltezh` / `beyond1q`, CSC `TGY` — Гонконг) |
| **Процессор** | Qualcomm Snapdragon 855 (`msmnile` / `SM8150`), 8 ядер (4× Kryo Silver 1.78 ГГц + 4× Kryo Gold 2.84 ГГц) |
| **ОЗУ** | 8 ГБ (7.3 GiB доступно, ~7.0 GiB свободно в простое) |
| **Хранилище** | 128 ГБ UFS (`/dev/sda31` — 109 GiB `ext4`, смонтирован как `/`) |
| **Загрузчик** | `G9730ZHU8HZE1` (бинарник **U8**), **разблокирован** (`OEM LOCK: OFF (U)`, `KG STATUS: CHECKING`, Knox `0x1`) |
| **Текущее ядро** | `4.14.190-23725627-abG9730ZHU8HZE1` (родное ядро U8 с патчем `skip_initramfs → want_initramfs`) |
| **Установленная ОС** | **Debian GNU/Linux 12 (Bookworm) `arm64`** |

### Карта разделов на телефоне (что прошито)

| Раздел | Блочное устройство | Что записано сейчас |
|---|---|---|
| `VBMETA` | `/dev/sdd22` | `images/vbmeta_disabled.img` (AVB0, `flags=2`, проверка отключена) |
| `BOOT` | `/dev/sda21` (64 МБ) | `out/s10-debian-boot.img` (ядро U8 `noskip` + наш initramfs → `switch_root` на `/dev/sda31`) |
| `RECOVERY` | `/dev/sda22` (79 МБ) | `out/s10-twrp-u8.img` (рабочий TWRP 3.7.0 на родном ядре U8 + родной `rec_dtbo`, root ADB) |
| `USERDATA` | `/dev/sda31` (109 ГБ) | Чистый `ext4` (`LABEL=debian-root`) — корень `/` системы **Debian 12 ARM64** |
| `VENDOR` | `/dev/sda26` (1.3 ГБ) | Нетронутый сток (монтируется read-only в `/vendor` для firmware-блобов) |
| `DTBO`, `EFS`, `MODEM`, `XBL`, `ABL` | — | Полностью нетронутый сток (бэкап `efs.img` в `backups/`) |

---

## 2. Статус оборудования в Bare-Metal Debian 12

- **USB 3.0 5 Гбит/с Ethernet (`ncm0`)**: работает из коробки на macOS (`AppleUSBNCM`, без драйверов). Телефон имеет IP `172.16.42.1/24` и раздаёт IP хосту через `dnsmasq` с флагами `--dhcp-option=3 --dhcp-option=6` (не перехватывает шлюз и DNS, поэтому интернет на Mac работает одновременно с USB SSH!).
- **OpenSSH (`sshd`)**: автозапуск в PID 1 (`/usr/local/sbin/s10-debian-init`), слушает `172.16.42.1:22` и Wi-Fi интерфейс.
- **AMOLED Дисплей (`/dev/dri/card0`, `DSI-1`)**: работает через DRM/KMS в режимах `1440×3040@60Hz`, `1080×2280@60Hz`, `720×1520@60Hz`. Запущен live-дашборд `/usr/local/bin/s10-display` (автозагрузка, яркость `15000` из `25500`, в реальном времени показывает Wi-Fi IP, RAM, диск и заряд).
- **USB-C DisplayPort (`card0-DP-1`)**: зарегистрирован в DRM (готов к тесту с внешним HDMI-монитором).
- **Wi-Fi 6 (`wlan0`, Broadcom BCM4375)**: полностью работает (на 13.12.2026 подключён на 2.4 ГГц, канал 2427 МГц) с автоподключением при загрузке (`/usr/local/sbin/s10-wifi-up.sh`), DHCP (`isc-dhcp-client`), mDNS (**`s10-debian.local`** через `avahi-daemon`) и автосинхронизацией времени. Беспроводной SSH и `apt` полностью проверены (`s10-debian.local`)!
- **Тачскрин и кнопки**: активны как `/dev/input/event0..9`.
- **Питание и режим 24/7**: зарядка, мониторинг температуры (`batt_temp`) и аппаратная защита батареи (`store_mode` / `batt_slate_mode` в `/sys/class/power_supply/battery/`) доступны — можно ограничить заряд для безопасной круглосуточной работы от розетки с функцией встроенного ИБП.

---

## 3. Быстрый старт и управление

### Подключение по SSH (по USB **или** полностью по Wi-Fi без кабеля!)
```bash
make ssh
# или напрямую (автоматически выбирает USB 172.16.42.1 -> s10-debian.local -> Tailscale):
./s10-ssh.sh
# либо напрямую по воздуху:
ssh -i keys/s10_ed25519 root@s10-debian.local
```
- **Пользователи:** `root` и `debian` (в группе `sudo`)
- **Вход только по SSH-ключу:** `keys/s10_ed25519` (установлен для `root` и `debian`). Вход по паролю отключён в `/etc/ssh/sshd_config.d/10-s10-hardening.conf`; локальный пароль нужен только для `sudo` — задай свой командой `passwd`.

### Быстрые команды (`Makefile`)
```bash
make status                  # Проверить CPU, RAM, диск, сеть и батарею на S10
make build-initramfs         # Пересобрать initramfs
make build-boot              # Пересобрать out/s10-debian-boot.img
make deploy-display          # Перекомпилировать и перезапустить дашборд на экране S10
make deploy-init             # Выложить PID 1 init, Wi-Fi скрипт, конфиги supervisor и s10-vault на S10 (init — с .bak, применяется при следующей загрузке)
make update                  # git push, затем телефон сам забирает код с GitHub и устанавливает (USB, Wi-Fi или Tailscale)
make vault-create            # Создать шифрованный том /srv/assistant (LUKS2, спросит пароль-фразу)
make vault-open              # Открыть шифрованный том после перезагрузки (также vault-close, vault-status)
make flash-boot-ssh          # Прошить BOOT удалённо по SSH (без Download Mode!)
make flash-boot-download     # Прошить BOOT через Heimdall в Download Mode
make flash-recovery-download # Прошить TWRP RECOVERY через Heimdall
```

### Аппаратные комбинации кнопок (USB-кабель подключён к Mac)
- **Принудительная перезагрузка:** зажать **Power + Громкость Вниз** (~7 сек).
- **Вход в Download Mode:** как экран погаснет — зажать **Громкость Вниз + Bixby** → на бирюзовом экране коротко **Громкость Вверх**.
- **Вход в TWRP Recovery:** как экран погаснет — зажать **Громкость Вверх + Bixby + Power** → на логотипе отпустить **Power**, держать **Громкость Вверх + Bixby** до TWRP.

---

## 4. Структура проекта

```text
s10/
├── README.md                    # Эта документация
├── docs/
│   └── AI_EMPLOYEE_RESEARCH.md  # Исследование и архитектура 24/7 ИИ-сотрудника на S10
├── Makefile                     # Автоматизация сборки, деплоя и прошивки
├── Dockerfile.builder           # ARM64 Ubuntu 22.04 контейнер сборки (gcc, clang, debootstrap)
├── s10-ssh.sh                   # Быстрый вход по SSH в S10 (автовыбор USB / mDNS / Wi-Fi)
├── scripts/
│   ├── build_initramfs.sh       # Сборка initramfs + PID 1 скрипт s10-debian-init
│   ├── build_debian_rootfs.sh   # Сборка базового Debian 12 Bookworm ARM64 rootfs
│   ├── s10-wifi-up.sh           # Wi-Fi + DHCP + mDNS + синхронизация часов (ставится на S10 через make deploy-init)
│   ├── s10-install.sh           # Установка скриптов и конфигов на S10 (с проверкой синтаксиса init и .bak)
│   ├── s10-update.sh            # На S10: git pull из GitHub + s10-install.sh (/usr/local/sbin/s10-update)
│   ├── s10-vault.sh             # Шифрованный том данных: create / open / close / status (на S10: /usr/local/sbin/s10-vault)
│   ├── fix-usb-gateway.sh       # Отключение передачи шлюза/DNS по USB (чтобы не пропадал интернет на Mac)
│   ├── avbcheck.py              # Проверка разделов против vbmeta так же, как это делает Android Verified Boot (запускается на телефоне или на Mac)
│   ├── mkbootimg.py             # Точный упаковщик Android bootimg v1 (+ --recovery_dtbo)
│   ├── s10_display.c            # Исходник нативного DRM/KMS дашборда для AMOLED-экрана
│   └── build_kernel.sh          # Справочный скрипт для будущей сборки кастомного ядра 4.14
├── device/etc/supervisor/conf.d/ # Конфиги сервисов supervisord на S10 (tailscaled)
├── out/                         # Активные проверенные образы и бинарники
│   ├── s10-debian-boot.img      # Боевой образ BOOT (прошит на телефоне)
│   ├── s10-twrp-u8.img          # Боевой образ RECOVERY TWRP U8 (прошит на телефоне)
│   ├── stock_kernel_noskip      # Ядро U8 с патчем skip_initramfs -> want_initramfs
│   ├── initramfs.cpio.gz        # Активный initramfs (BusyBox + NCM/ECM + switch_root)
│   ├── s10-display              # Собранный ARM64 бинарник DRM-дашборда
│   └── debian-bookworm-arm64-s10.tar.gz  # Чистый снимок Debian 12 ARM64 rootfs
├── backups/                     # Критичные бэкапы с этого конкретного телефона
│   ├── efs.img                  # Бэкап EFS (IMEI / модем — ХРАНИТЬ!)
│   ├── beyond1qlte.pit          # Таблица разделов UFS
│   ├── stock_config.gz          # Конфиг родного ядра (/proc/config.gz)
│   ├── vendor_firmware/         # Все 47 файлов firmware (Wi-Fi BCM4375, Adreno 640 и др.)
│   └── vendor_wifi/             # Конфиги Wi-Fi из /vendor/etc/wifi
├── images/
│   ├── vbmeta_disabled.img      # Отключённый AVB vbmeta
│   └── stock/
│       ├── SM-G9730_1_20260518102121_py4lg8yvox_fac.zip  # Полная стоковая прошивка G9730ZHU8HZE1
│       └── extracted/           # Распакованные стоковые boot.img, recovery.img, dtbo.img, vbmeta.img
├── keys/                        # SSH-ключи для доступа к S10 (не публиковать!)
└── tools/
    ├── Heimdall/build/bin/heimdall  # Нативный Heimdall v2.2.2 под macOS ARM64
    └── samloader/samloader          # Нативный samloader-rs v2.2.0 под macOS ARM64
```

---

## 5. Важные технические нюансы (чтобы не наступить повторно)

1. **Формат `boot.img` загрузчика U8 (`G9730ZHU8HZE1`)**:
   - Загрузчик Samsung SM8150 ABL принимает **только несжатый `Image-dtb`** с 20-байтным заголовком `UNCOMPRESSED_IMG` + `<u32 image_size>`. Сжатый `Image.gz-dtb` вешает загрузку на заставке.
   - Обязательные параметры заголовка: `header_version=1`, `kaddr=0x8000`, `raddr=0x2000000`, `taddr=0x1e00000`, `saddr=0x0`, `os_version=0x18000172` (`402653554`), `board=RILRI20B008`. Для `RECOVERY` обязателен родной `rec_dtbo` (`images/stock/extracted/stock_rec_dtbo.img`).
2. **`skip_initramfs`**: на SAR-разделе `BOOT` загрузчик Samsung автоматически дописывает `skip_initramfs` в cmdline. В `out/stock_kernel_noskip` строка `skip_initramfs` (смещение `0x2479914`) заменена на `want_initramfs`.
3. **USB-сеть**: на родном ядре U8 включён `ncm.0` (CDC NCM), а не `ecm.usb0`; `ncm0` нативно подхватывается macOS на скорости **5 Гбит/с** без драйверов. `dnsmasq` запускается с `--dhcp-option=3 --dhcp-option=6`, чтобы не перехватывать шлюз/DNS и не ломать Wi-Fi интернет на Mac.
4. **Возможности и ограничения родного ядра `4.14.190`**:
   - **Отключены:** `CONFIG_DEVTMPFS`, `CONFIG_FHANDLE`, `CONFIG_SYSVIPC`, `CONFIG_PID_NS`, `CONFIG_USER_NS`, `CONFIG_OVERLAY_FS` (поэтому нет Docker и `systemd` PID 1; узлы `/dev/*` создаются явно через `mknod`, а `sshd` запускается с флагом **`-D`**).
   - **Включены:** `CONFIG_TUN=y` (Tailscale/WireGuard через `/dev/net/tun`), `CONFIG_NETFILTER=y` + `CONFIG_IP_NF_IPTABLES=y` (фаервол `iptables`), `CONFIG_SECCOMP=y`, `CONFIG_CGROUPS=y`, `CONFIG_INOTIFY_USER=y`, `CONFIG_EPOLL=y`, `CONFIG_WATCHDOG=y`.
5. **Яркость AMOLED**: шкала `/sys/class/backlight/panel0-backlight/brightness` на S10 — **`0..25500`** (а не `0..255`). Значение `15000` даёт комфортную яркость.
6. **Сборка собственного ядра 4.14.190 в будущем**: родное ядро собрано связкой **`Android NDK Clang 10.0.7 + GNU ld 2.27`** с `CONFIG_UH`/`CONFIG_UH_RKP`. Для будущей сборки кастомного ядра (если понадобятся `systemd`, `Docker`, `SYSVIPC`, `DEVTMPFS`, `PID_NS`, `OVERLAY_FS`) нужно использовать официальный исходник Samsung OSRC под `G9730ZHU8` и связку `Clang 10 + GNU ld 2.27`.

7. **`store_mode` — односторонний**: запись `1` в `/sys/class/power_supply/battery/store_mode` сразу останавливает заряд (телефон при подключённом кабеле питается от батареи), но запись `0` ядром игнорируется — сбрасывается только перезагрузкой. Окно разряда/заряда держит само ядро (`sec_bat_monitor_work`).
8. **Фаервол только через `iptables-legacy`**: в ядре нет `CONFIG_NF_TABLES`, штатный nft-бэкенд Debian 12 падает (`Could not fetch rule set generation id`). Переключено через `update-alternatives`. Модуль `owner` (правила по UID) работает.
9. **RTC не используется**: при загрузке часы стартуют с 2018 года. Время восстанавливает `fake-hwclock load` в init (сохранение раз в час и перед перезагрузкой), затем `s10-wifi-up.sh` уточняет его по HTTP-заголовку `Date`.
10. **Сервисы пакетов не стартуют сами**: `/usr/sbin/policy-rc.d` (exit 101) запрещает `apt` запускать демоны. Долгоживущие сервисы держит `supervisord` (стартует из init, конфиги в `device/etc/supervisor/conf.d/`), сейчас это `tailscaled` (TUN + `TS_DEBUG_FIREWALL_MODE=iptables`). Локальные пароли `root`/`debian` заблокированы (`passwd -l`), вход только по ключу.
11. **Репозиторий публичный**: секреты (ключи, токены, пароли приложений, `keys/rescue_password`) в git не попадают — они живут только в `keys/` на Mac и в шифрованном томе `/srv/assistant` на телефоне. Обновление телефона запускается только вручную (`make update` / `s10-update`): код из репозитория исполняется на телефоне от root.
12. **Модем и звук под Debian не запущены**: все подсистемы (`modem`, `adsp`, …) в состоянии `OFFLINING`, звуковых карт нет. Звонки/SMS через встроенный модем требуют отдельного исследования.
13. **Возврат на сток без Odin (проверено 13.12.2026)**: пока работает Debian, стоковые `system`/`product`/`boot`/`recovery` пишутся прямо по SSH через `dd`. Образы `*.img.ext4.lz4` из прошивки нужно распаковать (`lz4 -d`) и развернуть из sparse-формата (`simg2img`). **В первых 256 байтах ext4-образов Samsung лежит подпись для прошивальщика — её нужно обнулить**, иначе dm-verity падает на блоке 0 (штатный Odin её срезает сам). Проверка до перезагрузки: `python3 avbcheck.py vbmeta.img system=/dev/sda25 vendor=/dev/sda26 product=/dev/sda27 boot=/dev/sda21 recovery=/dev/sda22 dtbo=/dev/sda20`.
14. **`vbmeta` (`/dev/sdd22`) из Linux не пишется**: LUN `sdd` защищён от записи аппаратно (`blockdev --setrw` не помогает). Только через Download Mode: `heimdall flash --VBMETA ...`.
15. **Перезагрузка из Debian в Download Mode и автосброс (проверено 13.12.2026)**: системный вызов `reboot(RESTART2, "download")` переводит телефон в Download Mode без кнопок. Если перед этим записать в `misc` (`/dev/sda10`) блок `boot-recovery` / `recovery\n--wipe_data\n`, то после прошивки стоковое recovery само стирает данные и загружает Android.

---

## 6. Как откатить обратно на стоковый Android (если когда-нибудь понадобится)

Полная оригинальная прошивка `G9730ZHU8HZE1` лежит в `images/stock/SM-G9730_1_20260518102121_py4lg8yvox_fac.zip`. Для восстановления достаточно распаковать `BL`, `AP`, `CP`, `CSC` и прошить через `tools/samloader/samloader flash` или `Heimdall` в Download Mode.

---

## 7. План следующих шагов (откуда продолжать)

Основная цель проекта после поднятия Bare-Metal Debian 12 + Wi-Fi — развёртывание **независимого автономного ИИ-сотрудника 24/7** прямо на S10. Полное исследование и архитектурное предложение зафиксированы в [`docs/AI_EMPLOYEE_RESEARCH.md`](docs/AI_EMPLOYEE_RESEARCH.md).

1. **Фундамент 24/7 на S10**: `supervisord` + `cron`, демон защиты батареи (`store_mode`/`batt_slate_mode` в окне 45–70% с работой как встроенный ИБП), `wifi-watchdog`, `Tailscale` через нативный `/dev/net/tun` (`CONFIG_TUN=y`), отдельный пользователь `assistant` и egress-фаервол `iptables`.
2. **Корпоративная почта и пульт управления**: подключение корпоративного почтовика в режиме `Read-Only + Drafts` (`Himalaya` / `n8n` / API) + Telegram-бот для дайджестов, чата и подтверждения действий (HITL).
3. **Фабрика документов и корпоративная память**: `MarkItDown`, `PyMuPDF`, `Tesseract OCR`, `docxtpl`, `openpyxl`, `python-pptx`, `Typst` + локальная база знаний (`SQLite FTS5` + `sqlite-vec`).
4. **Интеграция корпоративных инструментов и AMOLED-дашборд**: MCP-коннекторы к рабочим сервисам (CRM, календарь, таск-трекер, диск) и обновление `/usr/local/bin/s10-display` под статус ассистента.
