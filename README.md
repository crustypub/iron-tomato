# Iron Tomato

<p align="center">
  <img src="Resources/IconSource/icon.png" width="128" alt="Iron Tomato">
</p>

A macOS Pomodoro timer that lives in the menu bar and blocks distracting sites through `/etc/hosts` while you work.  
Помидорный таймер для macOS, который живёт в строке меню и блокирует сайты из твоего списка через `/etc/hosts`, пока идёт работа.

**Language / Язык:** [English](#en) · [Русский](#ru)

---

<a id="en" name="en"></a>
## English

A personal Pomodoro timer for macOS. It has no window and no Dock icon — it lives in the menu bar and, during work intervals, blocks the sites from your list system-wide through `/etc/hosts`, in every browser, like SelfControl.

- Menu bar: a tomato and minutes left during work, a cup and minutes left during a break.
- Work → break starts automatically; the next work interval starts only when you press **Start**.
- Cancelling work requires confirmation. A break can be reset immediately instead of waiting for it to end.
- Timer and blocking live in a background root helper, so quitting the app or rebooting the Mac does not reset them.
- Settings: intervals, domain list, sound, launch at login, interface language.
- **English is the default language; Russian is available under General → Language.**

### Ready-made release

Universal builds (Apple Silicon + Intel) are attached to the **Releases** tab on GitHub. They are ad-hoc signed but not notarized, so macOS blocks the first launch. Unzip the archive, move `IronTomato.app` to `/Applications`, then clear the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/IronTomato.app
open /Applications/IronTomato.app
```

Alternatively, open **System Settings → Privacy & Security** and click **Open Anyway** for Iron Tomato. After that, install the helper as described in [Build it yourself](#build-it-yourself). The command is needed only for a downloaded release; `./scripts/install.sh` builds locally and does not trigger Gatekeeper.

### Build it yourself

Requirements:

- macOS 14 Sonoma or newer;
- Command Line Tools with Swift 6 or newer (`xcode-select --install`; tested with Swift 6.1.2 on macOS 15.7); full Xcode is not needed;
- an administrator account on the Mac — to install the app into `/Applications` and install the background helper once.

```sh
git clone <repository-url> iron-tomato
cd iron-tomato
swift test                  # 38 tests, no external dependencies
./scripts/install.sh        # universal build → /Applications/IronTomato.app → launch
```

`install.sh` calls `scripts/build-app.sh`, which builds both slices (`arm64` and `x86_64`, cross-compiling the other one on any Mac), merges them into a universal `.app` with `lipo`, signs it ad-hoc, copies it to `/Applications` and creates `build/IronTomato-<version>-universal.zip` for GitHub Releases. No keys, tokens or config files are required. The app is not notarized — fine for personal use.

After the first launch, install the helper:

1. Click the tomato in the menu bar.
2. Open the **General** tab → **Install helper**.
3. Enter your administrator password once.

Without the helper you can edit settings, but **Start** is disabled: the timer and blocking deliberately do not live in the UI process.

**Updating.** Run `git pull`, then `./scripts/install.sh` again. If code in `Sources/IronTomatoCore` or `Sources/IronTomatoHelper` changed, reinstall the helper as well: **General** → **Reinstall helper**. An active session and the current block are preserved.

Other commands:

```sh
./scripts/build-app.sh      # universal .app in build/ + build/IronTomato-<version>-universal.zip for Releases
swift build                 # debug build
./scripts/make-icon.sh      # rebuild Resources/AppIcon.icns and the README PNG from Resources/IconSource/icon.jpeg
```

After `swift build` a debug CLI is available:

```sh
.build/debug/irontomato-ctl status
.build/debug/irontomato-ctl start 10 4 7 2 youtube.com reddit.com
.build/debug/irontomato-ctl cancel   # cancels work or ends a break early
grep -A20 'IronTomato' /etc/hosts
```

`irontomato-ctl` takes durations in seconds, which is handy for checking automatic transitions without waiting for minutes in the UI.

### Usage

- **Intervals** — type a number or pick a quick value from the bound dropdown (5, 10, 15, 25 min, etc.) for the work interval, short and long break; the number of work intervals per set is edited with a field or stepper. The dropdown and the field share the same value: picking from the dropdown updates the number, and a manually typed value is reflected in the dropdown. Locked while a session is active; changes apply from the next Start.
- **Sites** — one domain per line. Full URLs are accepted: `https://www.youtube.com/watch?v=...` becomes `youtube.com`.
- **Sounds** — system sound when work or a break ends. Plays only while the app is running.
- **General** — install/remove the helper, launch at login, and interface language (English / Русский).

During work:

- **Cancel session** → confirmation → timer stops, sites are unblocked, no break starts.
- During a break, **Reset break** immediately returns to the idle state. Resetting a short break keeps set progress; resetting a long break closes the set and resets the counter.
- **Quit** or closing the app does not remove the block: the helper finishes the work interval, starts the break by itself and then unblocks the sites.
- After a break the app does not start the next work interval automatically — press Start.
- An empty blocklist gives you a plain Pomodoro timer.

A long break starts automatically when the N-th work interval of a set ends. With a set of 2: first work → short break → second work → long break → counter resets. Cancelling a work interval does not count toward the set; resetting a short break keeps the set progress.

### How it works

```
IronTomato.app (UI, user session)
        │ XPC (mach service com.irontomato.helper)
        ▼
launchd daemon com.irontomato.helper (root)
        ├─ /Library/Application Support/IronTomato/state.json   phase, deadlines, blocklist snapshot
        ├─ /Library/Application Support/IronTomato/hosts.backup first copy of /etc/hosts
        └─ /etc/hosts                                            IronTomato managed section
```

- **The UI decides nothing.** It renders a snapshot and sends `start` / `cancel` commands. The helper is the source of truth, so quitting the UI, a UI crash or a reboot cannot break a session.
- **Timer and blocking live in one process.** The helper stores deadlines, catches up on sleep/reboot at startup, applies and removes the block, re-checks the `hosts` section every 3 seconds and restores it if another process rewrote the file.
- **`/etc/hosts` is changed only inside the section** between `# >>> IronTomato managed block >>>` and `# <<< IronTomato managed block <<<`. All other content is preserved; writes are atomic and file permissions are kept. A backup is made before the first write.
- **Domains:** each entered domain blocks the bare domain and its `www.` form over IPv4 and IPv6 (`0.0.0.0` and `::`). Input is normalized: scheme, path, port, case and leading `www.` are stripped; IDNs are converted to punycode.
- **After applying or removing the block** the DNS cache is flushed (`dscacheutil -flushcache`, `HUP mDNSResponder`).
- **A corrupted `state.json`** cannot leave a permanent block: the helper moves it aside as `state.corrupt-*.json`, starts idle and removes its `hosts` section.
- **Helper installation:** because this is a local build without a Developer ID, it uses a plain launchd daemon at `/Library/LaunchDaemons/com.irontomato.helper.plist` and a binary at `/Library/PrivilegedHelperTools/com.irontomato.helper`, not `SMAppService`. The administrator password is requested once when the helper is installed or updated.
- **Status item and popover** are built explicitly with `NSStatusItem` + `NSPopover`, with SwiftUI for the content. `MenuBarExtra` did not resize the menu bar item when countdown text appeared next to the icon. There are no external dependencies.
- **Localization** is a tiny in-app helper (`Localization.swift`) with English strings first and Russian next to them; no localization libraries or resource bundles. The language choice is stored in `UserDefaults`, so it survives updates.

### Limitations

- **No wildcard subdomains.** `hosts` has no `*.youtube.com`: entering `youtube.com` blocks `youtube.com` and `www.youtube.com`, but not `music.youtube.com` — add it as a separate line.
- **It is a commitment device, not an admin-proof blocker.** VPNs, proxies, IP addresses, custom DNS settings and already-open tabs can bypass the block. Reopen your browser after pressing Start if the site was already open. Anyone with the administrator password can remove the helper.
- **Do not run SelfControl and Iron Tomato at the same time.** Both edit `/etc/hosts` and may overwrite each other's section.
- **macOS only.** No auto-updates, custom sounds or settings sync. Rare errors coming from the root helper are always in Russian.

### Uninstall

In the app: **General** → **Remove helper**, available when no session is active. The script removes the block, the daemon, its plist and the state directory.

Manually:

```sh
sudo /bin/launchctl bootout system/com.irontomato.helper 2>/dev/null || true
sudo /Library/PrivilegedHelperTools/com.irontomato.helper --cleanup
sudo rm -f /Library/LaunchDaemons/com.irontomato.helper.plist \
           /Library/PrivilegedHelperTools/com.irontomato.helper
rm -rf "/Applications/IronTomato.app"
```

`--cleanup` removes only the IronTomato section from `/etc/hosts` and deletes `/Library/Application Support/IronTomato`.

### Project layout

```
Sources/IronTomatoCore/      models, state machine, domain normalization, hosts, XPC client, helper engine
Sources/IronTomatoHelper/    launchd daemon: XPC server and timer
Sources/IronTomato/          status item, popover, settings, localization
Sources/IronTomatoCTL/       debug CLI
Tests/IronTomatoCoreTests/   Swift Testing
Resources/                   Info.plist, AppIcon.icns, IconSource/icon.jpeg, IconSource/icon.png
scripts/                     .app build, helper install/uninstall, icon generation
```

App icon: the source lives at `Resources/IconSource/icon.jpeg` (1024×1024). `./scripts/make-icon.sh` converts the JPEG to PNG, applies a transparent rounded-square mask, produces `Resources/AppIcon.icns` and refreshes `Resources/IconSource/icon.png` used by this README.

---

<a id="ru" name="ru"></a>
## Русский

Личный помидорный таймер для macOS: без окна и иконки в Dock, только строка меню. Во время рабочего интервала сайты из твоего списка блокируются системно, во всех браузерах, как в SelfControl.

- В строке меню: помидор и оставшиеся минуты во время работы, чашка и минуты во время перерыва.
- Работа → перерыв стартует сам, следующий рабочий интервал — только по кнопке «Старт».
- Отмена работы — только через подтверждение. Перерыв можно сбросить сразу, не дожидаясь конца.
- Таймер и блокировка живут в фоновом root-помощнике: закрытие приложения и перезагрузка Mac их не сбрасывают.
- Настройки: интервалы, список доменов, звук, автозапуск, язык интерфейса.
- **Язык по умолчанию — английский; русский переключается в «Общие» → «Язык».**

### Готовый релиз

Универсальные сборки (Apple Silicon + Intel) лежат во вкладке **Releases** на GitHub. Они подписаны ad-hoc и не нотаризованы, поэтому macOS блокирует первый запуск. Распакуй архив, положи `IronTomato.app` в `/Applications` и один раз сними quarantine:

```sh
xattr -dr com.apple.quarantine /Applications/IronTomato.app
open /Applications/IronTomato.app
```

Либо открой **System Settings → Privacy & Security → Open Anyway** для Iron Tomato. После этого установи помощника, как описано в разделе «Сборка под себя». Команда нужна только для скачанного релиза; `./scripts/install.sh` собирает приложение локально, и Gatekeeper не вмешивается.

### Сборка под себя

Что понадобится:

- macOS 14 Sonoma или новее;
- Command Line Tools со Swift 6 или новее (`xcode-select --install`; проверено на Swift 6.1.2 и macOS 15.7), полный Xcode не нужен;
- учётная запись администратора Mac — чтобы установить приложение в `/Applications` и один раз поставить фонового помощника.

```sh
git clone <URL репозитория> iron-tomato
cd iron-tomato
swift test                  # 38 тестов, внешних зависимостей нет
./scripts/install.sh        # универсальная сборка → /Applications/IronTomato.app → запуск
```

`install.sh` вызывает `scripts/build-app.sh`: тот собирает оба слайса (`arm64` и `x86_64`, второй кросс-компиляцией на любом Mac), склеивает их в универсальный `.app` через `lipo`, подписывает ad-hoc, копирует в `/Applications` и создаёт `build/IronTomato-<версия>-universal.zip` для GitHub Releases. Никаких ключей, токенов или конфигов для сборки не нужно. Приложение не нотаризуется — для личного использования этого достаточно.

После первого запуска установи помощника:

1. Кликни по помидору в строке меню.
2. Вкладка **General** → **Install helper**.
3. Введи пароль администратора один раз.

Если интерфейс нужен на русском, переключи его в **General** → **Language** → **Русский** — подписи ниже соответствуют русскому языку.

Без помощника можно менять настройки, но кнопка **Start** отключена: таймер и блокировка специально не живут в UI-процессе.

**Обновление.** Сделай `git pull` и снова запусти `./scripts/install.sh`. Если менялся код в `Sources/IronTomatoCore` или `Sources/IronTomatoHelper`, помощника нужно переустановить: **General** → **Reinstall helper**. Активная сессия и блокировка при этом сохраняются.

Другие команды:

```sh
./scripts/build-app.sh      # универсальный .app в build/ + build/IronTomato-<версия>-universal.zip для Releases
swift build                 # debug-сборка
./scripts/make-icon.sh      # пересобрать Resources/AppIcon.icns и PNG для README из Resources/IconSource/icon.jpeg
```

После `swift build` доступен отладочный CLI:

```sh
.build/debug/irontomato-ctl status
.build/debug/irontomato-ctl start 10 4 7 2 youtube.com reddit.com
.build/debug/irontomato-ctl cancel   # отменяет work или досрочно завершает перерыв
grep -A20 'IronTomato' /etc/hosts
```

`irontomato-ctl` принимает длительности в секундах — удобно проверять переходы, не выставляя минуты в UI.

### Как пользоваться

- **Интервалы** — ручной ввод чисел или быстрый выбор из селекта (5, 10, 15, 25 мин и т.д.) для рабочего интервала, короткого и длинного перерыва; число рабочих интервалов в сете задаётся полем или стрелками. Селект и поле связаны: выбор в селекте меняет число, а введённое вручную значение подставляется в селект. Во время активной сессии поля заблокированы и применятся со следующего «Старта».
- **Сайты** — по одному домену в строке. Можно вставлять целые ссылки: `https://www.youtube.com/watch?v=...` превратится в `youtube.com`.
- **Звуки** — системный звук при завершении рабочего интервала и перерыва. Играет, только пока приложение запущено.
- **Общие** — установка/удаление помощника, автозапуск при входе и язык интерфейса (English / Русский).

Во время работы:

- **Отменить сессию** → подтверждение → таймер остановлен, сайты разблокированы, перерыв не начинается.
- Во время перерыва есть кнопка **Сбросить перерыв**: она сразу возвращает в ожидание «Старта». Короткий перерыв сохраняет прогресс сета, сброшенный длинный — закрывает сет и обнуляет счётчик.
- **Выйти** или закрытие приложения не снимают блокировку: помощник доведёт работу до конца, сам включит перерыв, затем снимет блокировку.
- После перерыва приложение не стартует следующий рабочий интервал само — нужно нажать «Старт».
- Пустой список сайтов = обычный помидорный таймер.

Длинный перерыв включается автоматически, когда заканчивается N-й рабочий интервал сета. При сете из 2: первая работа → короткий перерыв → вторая работа → длинный перерыв → счётчик сбрасывается. Отмена работы не засчитывается; сброс короткого перерыва сохраняет прогресс сета.

### Как устроено

```
IronTomato.app (UI, пользователь)
        │ XPC (mach service com.irontomato.helper)
        ▼
launchd-демон com.irontomato.helper (root)
        ├─ /Library/Application Support/IronTomato/state.json   фаза, дедлайн, снимок списка
        ├─ /Library/Application Support/IronTomato/hosts.backup первая копия /etc/hosts
        └─ /etc/hosts                                            управляемая секция IronTomato
```

- **UI ничего не решает.** Он показывает снимок состояния и отправляет команды `start` / `cancel`. Источник правды — помощник; поэтому Quit, падение UI и перезагрузка не ломают сессию.
- **Таймер и блокировка в одном процессе.** Помощник хранит дедлайны, при старте сверяет их с текущим временем (догоняет сон/перезагрузку), применяет и снимает блокировку, раз в 3 секунды перепроверяет секцию в `hosts` и восстанавливает её, если другой процесс переписал файл.
- **`/etc/hosts` меняется только в секции** между маркерами `# >>> IronTomato managed block >>>` и `# <<< IronTomato managed block <<<`. Всё остальное содержимое сохраняется, запись атомарная, права файла сохраняются. При первой записи делается резервная копия.
- **Домены:** для каждого введённого домена блокируются сам домен и `www.` в IPv4 и IPv6 (`0.0.0.0` и `::`). Ввод нормализуется: схема, путь, порт, регистр и `www.` отбрасываются; IDN переводятся в punycode.
- **После записи и снятия блока** сбрасывается DNS-кэш (`dscacheutil -flushcache`, `HUP mDNSResponder`).
- **Повреждённый `state.json`** не оставляет «вечную» блокировку: помощник откладывает файл в `state.corrupt-*.json`, начинает с idle и вычищает свою секцию из `hosts`.
- **Установка помощника** — из-за локальной сборки без Developer ID используется обычный launchd-демон в `/Library/LaunchDaemons/com.irontomato.helper.plist` и бинарник в `/Library/PrivilegedHelperTools/com.irontomato.helper`, а не `SMAppService`. Пароль администратора нужен один раз при установке/обновлении помощника.
- **Статус-итем и поповер** сделаны явно через `NSStatusItem` + `NSPopover`, содержимое — на SwiftUI. `MenuBarExtra` не обновлял ширину пункта меню, когда рядом с иконкой появлялся обратный отсчёт. Внешних зависимостей нет.
- **Локализация** — крошечный помощник в приложении (`Localization.swift`): английская строка идёт первой, русская лежит рядом с ней. Без библиотек и resource-бандлов. Выбор языка хранится в `UserDefaults` и переживает обновления.

### Ограничения

- **Нет wildcard-поддоменов.** `hosts` не умеет `*.youtube.com`: ввод `youtube.com` закрывает `youtube.com` и `www.youtube.com`, но не `music.youtube.com` — его нужно добавить отдельной строкой.
- **Защита «от себя», а не от админа.** VPN, прокси, IP-адреса, сторонние DNS-настройки и уже открытые вкладки могут обойти блокировку. После «Старта» переоткрой браузер, если сайт уже был открыт. Человек с паролем администратора может удалить помощника.
- **Не запускай одновременно SelfControl и Iron Tomato.** Оба меняют `/etc/hosts` и могут перезаписать секцию друг друга.
- **Только macOS.** Автообновлений, кастомных звуков и синхронизации настроек нет. Редкие ошибки, приходящие из root-помощника, всегда на русском.

### Удаление

В приложении: **General** → **Remove helper** (доступно, когда сессия не идёт). Скрипт снимет блокировку, удалит демон, плисту и state-каталог.

Вручную:

```sh
sudo /bin/launchctl bootout system/com.irontomato.helper 2>/dev/null || true
sudo /Library/PrivilegedHelperTools/com.irontomato.helper --cleanup
sudo rm -f /Library/LaunchDaemons/com.irontomato.helper.plist \
           /Library/PrivilegedHelperTools/com.irontomato.helper
rm -rf "/Applications/IronTomato.app"
```

`--cleanup` убирает только секцию IronTomato из `/etc/hosts` и удаляет `/Library/Application Support/IronTomato`.

### Структура

```
Sources/IronTomatoCore/      модели, state machine, нормализация доменов, hosts, XPC-клиент, движок помощника
Sources/IronTomatoHelper/    launchd-демон: XPC-сервер и таймер
Sources/IronTomato/          статус-итем, поповер, настройки, локализация
Sources/IronTomatoCTL/       отладочный CLI
Tests/IronTomatoCoreTests/   Swift Testing
Resources/                   Info.plist, AppIcon.icns, IconSource/icon.jpeg, IconSource/icon.png
scripts/                     сборка .app, установка/удаление помощника, иконка
```

Иконка приложения: исходник лежит в `Resources/IconSource/icon.jpeg` (1024×1024). `./scripts/make-icon.sh` конвертирует JPEG в PNG, вырезает прозрачный скруглённый квадрат, собирает `Resources/AppIcon.icns` и обновляет `Resources/IconSource/icon.png` для картинки в этом README.
