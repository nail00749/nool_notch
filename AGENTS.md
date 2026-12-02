# AGENTS.md

Этот файл — оперативный контекст для разработчиков и coding agents. Читай его
перед изменениями в NooL App. Пользовательская документация находится в
`README.md`, история изменений — в `CHANGELOG.md`, а публикация релиза — в
`DEPLOY.md`.

## Быстрый старт

Проект — Swift Package для macOS 14+, основной executable называется
`NotchApp`. На рабочей машине обычно доступен Xcode beta:

```sh
export DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer
xcrun swift build
./scripts/run-app.sh
```

`run-app.sh` собирает `Build/NooL App.app`, подписывает его, завершает старый
процесс и запускает новый bundle. Если стабильного сертификата нет, ad-hoc
подпись разрешается только явно:

```sh
NOTCHAPP_ALLOW_ADHOC=1 ./scripts/run-app.sh
```

Ad-hoc переподпись может сбросить Accessibility trust. Не меняй signing mode
без необходимости во время визуальной проверки Now Playing.

## Карта проекта

Текущая структура — `App / Features / Shared`; подробные границы и правила
выделения общего кода описаны в `docs/ARCHITECTURE.md`. Это папки одного SwiftPM
target, не отдельные Swift-модули. Shared не зависит от функциональных типов.

- `Sources/NotchApp/Shared` — палитра, UI/AppKit-компоненты и файловый доступ.
- `Sources/NotchApp/Features/FileShelf/Actions` — обработка файлов вне main actor;
  отдельный coordinator владеет окном и ждёт завершения отмены при выходе.
- `Sources/NotchApp/Features/WindowLayouts` — геометрия, сохранение и AX-управление
  окнами; Accessibility запрашивается только явным действием пользователя.
- `Sources/NotchApp/Features/Dock` — новый Dock: `DockPreferences` хранит профили,
  элементы и миграцию; `DockIntegrationRegistry` подключает виджеты;
  `DockWindowCoordinator` владеет окнами и автоскрытием. Превью захватываются
  по требованию с явными разрешениями. `SystemDockController` сериализует
  замену/возврат системного Dock; обычный выход ждёт восстановления.
- `Sources/NotchCore/SystemDockRecovery.swift` и `Sources/NoolDockRecovery` —
  журнал исходных настроек системного Dock и независимый помощник возврата.
  Не менять настройки Dock из UI напрямую; тесты используют fake backend.
- `Sources/NotchApp/Features/LiveWallpaper` — видео-обои: click-through окна на
  уровне desktop под иконками, свой видеоролик для каждого дисплея (ключ — UUID
  экрана) с общим по умолчанию; экраны с одним роликом делят AVPlayer; локальная
  библиотека в Application Support и пауза по сну, питанию и перекрытию окнами.
  Системные обои меняются только по явному переключателю пользователя.
  Сцены и картинки рисует SpriteKit (`LiveWallpaperParticleScene`) в тех же
  click-through окнах; курсор читается через `NSEvent.mouseLocation`, без
  глобальных мониторов и Accessibility. Пауза останавливает `SKView`.
- `Sources/NotchApp/Features/TextRecognition` — локальный OCR изображений и
  PDF через Vision, ограниченное чтение вне main actor, отмена запроса при
  закрытии окна; AI получает только явно подготовленный черновик.

- `Package.swift` — SwiftPM targets `NotchCore`, `NotchApp`, `NotchAppTests`.
- `Sources/NotchCore` — общие модели квот без UI.
- `Sources/NotchApp/App/NotchApp.swift` — вход в приложение.
- `Sources/NotchApp/Features/Launcher` — отдельная панель поиска: coordinator окна,
  глобальная горячая клавиша, источники приложений/Spotlight, калькулятор и
  включаемая локальная история буфера. Обычный выход из приложения должен
  дождаться фоновой записи или удаления истории через `waitForPersistence()`.
- `Sources/NotchApp/App/Notch/NotchWindowCoordinator.swift` — создание, позиционирование
  и внешняя геометрия `NSPanel`.
- `Sources/NotchApp/App/Notch/NotchRootView.swift` — compact/expanded transition,
  hover-policy и запуск сворачивания.
- `Sources/NotchApp/App/NotchViewModel.swift` — UI orchestration и состояние
  панелей; делегирует состояние квот, календаря и PR/CI отдельным владельцам.
- `Sources/NotchApp/Features/Quotas/QuotaFeatureModel.swift` — снимки квот,
  настройки отображения и lifecycle запросов провайдеров.
- `Sources/NotchApp/Features/Calendar/CalendarFeatureModel.swift` — календарь,
  кэш месяцев, напоминания и подписки на изменения.
- `Sources/NotchApp/Features/CodeReview/CodeReviewStore.swift` — запросы PR/CI,
  polling, дедупликация и счётчики новой активности.
- `Sources/NotchApp/Features/Quotas/Presentation` — отдельные владельцы окон
  боковой панели и углового стека квот, их hover и анимаций.
- `Sources/NotchApp/App/Settings/SettingsWindowCoordinator.swift` — окно настроек.
- `Sources/NotchApp/Features/AgentInbox/AISessionStore.swift` — общий inbox и маршрутизация действий
  к источникам Codex Desktop и локальных CLI agents.
- `Sources/NotchApp/Features/AIChat` — отдельный текстовый чат Launcher: общий store,
  FoundationModels и subprocess-адаптеры Codex/Claude. Облачные подключения
  opt-in; история локально в Application Support, инструменты CLI отключены.
  Ollama подключается только к loopback и установленным локальным моделям.
  Вложения загружаются через `AIChatAttachmentLoader` вне main actor;
  сохраняются в истории как извлечённый текст или нормализованные изображения.
  Поддержка изображений определяется моделью; отсутствие capability запрещает
  отправку. Не включай CLI tools для чтения вложений и не передавай пути файлов.
  Выделенный текст читается через Accessibility, отправляется только после
  проверки черновика; вставка повторно проверяет выделение и фокус приложения.
- `Sources/NotchApp/Features/CodeReview/CodeReviewProvider.swift` — Git remote discovery и
  read-only GitHub/GitLab PR/MR через `gh`/`glab`.
- `Sources/NotchApp/Features/AgentInbox/AISessionsPanel.swift` — Agent Inbox, связанные Jira-задачи
  и inline PR/CI-действия для каждой AI-сессии.
- `Sources/NotchApp/Features/AgentInbox/Bridge/CodexCLIHookServer.swift` и
  `CodexCLIHookInstaller.swift` — локальный Unix socket и безопасное подключение
  Codex CLI/Claude Code hooks.
- `Sources/NoolAgentBridge` — минимальный blocking hook executable, который
  возвращает решение ожидающему CLI-процессу.
- `Sources/NotchApp/Features/Jira/JiraClient.swift` — HTTP-контракт Jira REST/Agile API.
- `Sources/NotchApp/Features/Jira/JiraProvider.swift` — lifecycle, загрузка, кэш и mutations.
- `Sources/NotchApp/Features/Jira/JiraPanel.swift` — режим `Мои` и основной список задач.
- `Sources/NotchApp/Features/Jira/JiraPinnedPanel.swift` — закреплённые Jira-источники.
- `Sources/NotchApp/Features/Jira/JiraPinnedSettingsView.swift` — управление закреплениями.
- `Sources/NotchApp/App/Settings/AppPreferences.swift` — несекретные настройки UserDefaults.
- `Sources/NotchApp/Features/Jira/JiraCredentialStore.swift` — Jira-токен в Keychain.
- `Sources/NotchApp/Features/Music/NowPlayingProvider.swift` и
  `AccessibilityNowPlayingSource.swift` — метаданные и fallback плеера.
- `Sources/NotchApp/Features/LiveActivities/LiveActivityCenter.swift` и `LiveActivityModels.swift` —
  source-neutral агрегация Live Activities и приоритет compact-индикатора.
- `Sources/NotchApp/Features/LiveActivities/Sources/SystemBatteryActivitySource.swift` — публичный системный
  источник состояния батареи Mac.
- `BluetoothAudioActivitySource.swift`, `SystemCallActivitySource.swift` и
  `SystemDownloadActivitySource.swift` — системные источники Bluetooth-аудио,
  активного microphone input и незавершённых файлов Downloads.
- `ExternalLiveActivitySource.swift` — read-only JSON bridge для источников без
  публичного macOS API, например доставок и внешних таймеров.
- `Tests/NotchAppTests` — provider, client, model и interaction tests.
- `Tests/Signing` — shell-проверки signing script.
- `CHANGELOG.md` — пользовательские изменения в `Unreleased` и по версиям.
- `scripts/run-app.sh` — локальная сборка и перезапуск.
- `scripts/package-release.sh` — arm64 release ZIP и SHA-256.
- `.github/workflows/release.yml` — публикация по тегу `v*`.

## Критичные архитектурные инварианты

### Геометрия окна

`NotchWindowCoordinator` — единственный владелец внешнего `NSPanel.frame`.
SwiftUI-контент не должен автоматически менять размер hosting window до
явного coordinator `setFrame`. Иначе при переходе `500×380 → 340×40`
компактный view на один кадр рисуется в старом нижнем левом углу, что выглядит
как скачок вниз и в сторону.

Окно всегда остаётся прибитым к верхнему центру выбранного экрана. Любые
изменения размеров проверяй в реальном AppKit-сценарии, а не только snapshot
или unit test.

### Popover и сворачивание

Jira status/worklog popover и другие transient surfaces должны закрываться до
сворачивания челки. `NotchViewModel.isTransientSurfaceVisible` участвует в
hover/collapse policy. Не запускай collapse параллельно с живым popover и не
обходи этот tracker прямой заменой SwiftUI-контента.

Обязательный ручной сценарий после изменений:

1. Раскрыть челку и открыть Jira.
2. Открыть status или worklog popover.
3. Кликнуть по пустой области рабочего стола.
4. Убедиться, что popover закрывается первым, а compact view не прыгает.

### Jira

- Режим `Мои` использует текущего пользователя и выбранные проекты.
- Закреплённые проекты и доски независимы от фильтров режима `Мои`.
- Доска показывает все задачи, возвращённые Jira Agile API; не добавляй
  фильтр по assignee или status.
- Каждый закреплённый проект или доска — отдельный source chip.
- Отдельно закреплённые issue keys отображаются одной строкой в `Задачи`.
- Порядок закреплений сохраняется в UserDefaults.
- Jira token хранится только в Keychain и никогда не логируется.
- Пагинация Jira обязательна: не считай первый response полным каталогом.
- Ошибка одного pinned source не должна ломать режим `Мои` или другие sources.

### Провайдеры и состояние

UI не выполняет сетевые запросы напрямую. Client отвечает за transport и
decode, provider — за lifecycle/state/cache, `NotchViewModel` — за UI-facing
команды. При обновлении сохраняй последнее успешное значение для loading/error
state там, где это уже предусмотрено моделью.

PR/CI не хранит и не логирует forge credentials. Для GitHub используй
авторизацию `gh`, для GitLab и custom/self-hosted GitLab — host-specific
авторизацию `glab`; хост определяется из remote репозитория.

### Agent Inbox

- `AISessionSource` — граница интеграции; новая IDE или CLI не должна добавлять
  provider-specific протокол в SwiftUI view.
- Ответ можно показывать в UI только при наличии живого
  `AISessionAttentionRequest`; read-only статус не является разрешением на
  выполнение действия.
- CLI bridge не логирует payload и слушает Unix socket только текущего
  пользователя. Не добавляй TCP listener или хранение prompt/response bodies.
- При изменении `~/.codex/hooks.json`, `~/.codex/config.toml` и
  `~/.claude/settings.json` сохраняй чужие записи и не перезаписывай
  неразбираемый конфиг. Managed entry определяется только по
  `nool-agent-bridge`.
- После изменений проверяй отдельно read-only discovery, blocking approval и
  fallback при закрытом NooL App: сбой bridge не должен блокировать CLI навсегда.

### Live Activities

- Системные источники реализуют `LiveActivitySource`; SwiftUI не опрашивает ОС
  и файловую систему напрямую.
- Новый системный старт или финиш показывает маскота не дольше 12 секунд.
  Активный звонок, загрузка или таймер может оставаться в compact-индикаторе,
  но не должен бесконечно поддерживать анимацию маскота.
- Не читай Notification Center других приложений и не добавляй private API.
  Для доставки и внешних таймеров используй только локальный JSON bridge.
- Bluetooth discovery выполняй через public connect/disconnect notifications;
  редкую reconciliation-проверку запускай вне main actor и с timeout.
  Синхронный `IOBluetoothDevice.pairedDevices()` может заблокировать UI и
  тестовый runner.

### Декомпозиция компонентов и размер файлов

- Держи SwiftUI-экраны и компоненты компактными: целевой размер файла — **до
  250–300 строк**; превышение **400 строк** — сигнал к декомпозиции, а не к
  дописыванию новых секций в тот же файл.
- Выноси в отдельные файлы внутри папки своей фичи самостоятельные подкомпоненты:
  секции экрана (header/footer), карточки и строки списков, поповеры и модальные
  поверхности, `NSViewRepresentable`-обёртки, стили кнопок и drag-and-drop
  делегаты.
- Не складывай несколько независимых экранов, виджетов или поповеров в один
  монолитный файл вроде `*Surfaces.swift` или `*MiniWidgets.swift`.
- При правке существующего крупного файла не увеличивай его монолитность —
  выноси затрагиваемую подсекцию в отдельный компонент.

## Рабочий процесс

Перед правками:

```sh
git fetch origin --prune
git status -sb
git log --oneline --decorate -8
```

Сохраняй чужие незакоммиченные изменения. Не используй `git reset --hard`,
force-push или массовое удаление. Для публичной работы ветка должна происходить
от свежего `origin/main`. Историческая `local/pre-public-history` имеет другую
цепочку commit и не должна пушиться напрямую в public `main`.

Ищи файлы и символы через `rg`/`rg --files`. Точечные изменения в файлах делай
через patch. Не добавляй реальный Jira URL, PAT, cookies, данные Keychain или
локальные account artifacts в source, tests, docs и logs.

Commit messages следуют Conventional Commits, например:

```text
feat(jira): add pinned sources
fix(window): anchor compact transition
docs: document release workflow
```

### Changelog и commit

Перед commit проверь `CHANGELOG.md`. Каждое изменение, заметное пользователю,
оператору установки или владельцу данных, должно быть описано в секции
`Unreleased` в том же commit, что и реализация. Это относится к новым функциям,
исправлениям поведения, изменениям UI, совместимости, разрешений, формата
хранения, установки и обновления.

Используй категории Keep a Changelog: `Added`, `Changed`, `Deprecated`,
`Removed`, `Fixed`, `Security`. Пиши коротко с точки зрения пользователя и не
перечисляй файлы или внутренние детали реализации. Не редактируй уже
опубликованные секции задним числом.

Отдельная запись не требуется для внутренних docs-only правок, тестов,
рефакторинга или CI housekeeping без изменения пользовательского и
операционного поведения. Если такая правка меняет установку, релизный процесс
или требования к окружению, она считается заметной и должна попасть в
`Unreleased`.

Перед релизом перенеси содержимое `Unreleased` в секцию
`[X.Y.Z] - YYYY-MM-DD`, создай новую пустую `Unreleased` и обнови comparison
links внизу файла. Release tag должен указывать на commit с этой версией
changelog.

## Проверка изменений

Минимум для любого изменения:

```sh
git diff --check
xcrun swift build
```

Полный Swift-набор:

```sh
xcrun swift test
```

Signing script:

```sh
Tests/Signing/sign-app.test.sh
```

Выбирай проверку пропорционально риску:

- docs-only: `git diff --check`, проверка ссылок и команд;
- models/client/provider: focused tests плюс `swift build`;
- окно, hover, popover, Now Playing: build, перезапуск и ручной AppKit-сценарий;
- release/signing: полный checklist из `DEPLOY.md`.

Не утверждай, что тесты прошли, если запускалась только сборка. Если владелец
проекта сознательно берёт живую проверку на себя, явно разделяй build evidence,
manual acceptance и непрогнанные tests.

## Release и Homebrew

Полный порядок находится в `DEPLOY.md`. Коротко:

1. Проверить clean `main` и собрать локальный production artifact.
2. Завершить release-секцию в `CHANGELOG.md` и commit её до тега.
3. Проверить version, checksum, ZIP, arm64 и codesign.
4. Push commit, затем push аннотированного `vX.Y.Z` tag.
5. Дождаться GitHub Actions или диагностировать его падение.
6. Проверить опубликованные assets повторным скачиванием.
7. Обновить `nail00749/homebrew-tap/Casks/nool-notch.rb`.
8. Выполнить `brew update`, `brew info` и `brew style`.

Известная проблема: Apple Swift 6.3.3 на runner `macos-26`/Xcode 26.6 может
падать в optimized build с `SmallVector unable to grow`. Ручной GitHub Release
допустим только из полностью проверенного локального артефакта. Не подменяй
assets существующего релиза и не передвигай опубликованный tag; выпускай новую
patch-версию.

Публичные releases пока ad-hoc signed и не notarized. Homebrew установка
требует `--no-quarantine`.

## Что не считать доказательством

- Успешный `swift build` не доказывает прохождение tests.
- Успешный upload не доказывает целостность удалённого ZIP.
- Зелёный unit test не доказывает отсутствие визуального скачка `NSPanel`.
- Наличие Jira issue в одном page не доказывает корректную пагинацию каталога.
