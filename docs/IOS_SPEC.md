# ТЗ: нативное iOS-приложение Capital Tracker

## Контекст

Сейчас Capital Tracker — это Go-сервер с SQLite и PWA на чистом JS. Работает на домашнем Mac-сервере: `https://fin.anasko.net` (prod) и `https://fin-dev.anasko.net` (dev, ветка `dev`), вход по логину и паролю плюс TOTP. Нужно нативное iOS-приложение с теми же функциями и визуально близкое к PWA («печатная бухгалтерская книга»: монохром, линейки вместо карточек, serif-заголовки).

Принятые решения:

- **Тонкий клиент к существующему API.** Единственный источник истины — Go. Своей базы на телефоне нет. Офлайн доступен только кэш для чтения.
- **Установка через AltStore** (бесплатный Apple ID): IPA без подписи из CI, переподписывает сам AltStore.
- **iOS 26+**: SwiftUI, Liquid Glass, Swift Charts.

Работа ведётся отдельными коммитами прямо в `master`, без веток. Код пишется этапами (раздел 11).

**Главное ограничение: PWA и Go-сервер должны работать как сейчас.**

- iOS-код живёт только в `ios/` и не трогает `web/`, `internal/` и `cmd/`.
- Изменения вне `ios/` ограничены тремя вещами: документацией, общим файлом тестовых векторов и новым workflow.
- Существующие проверки (`npm run check`, Playwright, CI) должны оставаться зелёными после каждого коммита.

---

## 1. Технологии

| Что                | Выбор                                                                                                    |
| ------------------ | -------------------------------------------------------------------------------------------------------- |
| Язык               | Swift 6, strict concurrency                                                                              |
| UI                 | SwiftUI, `@Observable`, `NavigationStack`, `TabView`, Swift Charts                                       |
| Сеть               | `URLSession` и async/await, `Codable`                                                                    |
| Секреты            | Keychain: cookie сессии и cookie доверенного устройства                                                  |
| Кэш                | JSON-файлы в Application Support с `NSFileProtectionComplete`                                            |
| Зависимости        | **Никаких сторонних**: ни SPM-пакетов, ни XcodeGen, ни CocoaPods. Правило CLAUDE.md о новых зависимостях |
| Минимальная версия | iOS 26.0, только iPhone, портретная и ландшафтная ориентации                                             |

## 2. Структура в репозитории

```
ios/
  CapitalTracker.xcodeproj         # folder-synchronized groups (Xcode 16+), минимум конфликтов
  CapitalTracker/                  # app target: App, Screens/, Components/, Theme/, Resources/
  CapitalKit/                      # локальный Swift Package (без UI)
    Package.swift
    Sources/CapitalKit/
      API/        APIClient, Endpoints, APIError, DTO (Codable)
      Money/      Minor, Rate, BigUInt (минимальный), ExactTotal, Parsing, Formatting
      Months/     YearMonth (1900-01…2200-12)
      Cache/      ResponseCache
    Tests/CapitalKitTests/
  README.md                        # сборка, установка через AltStore
tests/fixtures/money-vectors.json  # общие векторы для Go, Node и Swift
.github/workflows/ios.yml
```

Логика без UI живёт в `CapitalKit`: её можно тестировать через `swift test` без симулятора.

## 3. Сервер и аутентификация (без изменений в Go)

Как сервер ведёт себя с нативным клиентом (проверено по коду `internal/httpapi/`):

- Адрес сервера вводится на первом экране. Сохраняются `https://host` без завершающего слэша и список недавних адресов: prod и dev. Заголовок `Host` должен точно совпадать с `CAPITAL_TRACKER_PUBLIC_ORIGIN`, иначе 403 `invalid_host`.
- Каждый не-GET-запрос к `/api/*` несёт `X-Capital-Tracker: 1`, включая login и logout.
- `Content-Type: application/json`. Сервер включает `DisallowUnknownFields`, поэтому DTO для отправки должны содержать **только** известные поля. Неизвестное поле даёт 400.
- `Origin` и `Sec-Fetch-Site` URLSession не отправляет, проверки Origin и CSRF такие запросы пропускают. Отправлять их вручную не нужно.
- Авторизация только через cookie `capital_tracker_session` (HttpOnly, SameSite=Strict, Secure). **Сервер обновляет cookie (Set-Cookie) на каждом запросе.** Клиент сохраняет актуальные значения в Keychain и подставляет их сам. Используется собственный `HTTPCookieStorage` с отключённым `httpShouldHandleCookies` либо ручная синхронизация с Keychain.
- Логин: `POST /api/auth/login {username, password, remember:true, trust_device:true, code?}`.
  - Ответ 401 `two_factor_required` открывает шаг 2: поле для 6-значного кода с `textContentType(.oneTimeCode)` и повторная отправка тех же учётных данных вместе с `code`.
  - Переключатели «Keep me signed in» и «Trust this device» по умолчанию включены. Если отправить `trust_device:false`, сервер удалит доверие к устройству. Это нужно учитывать.
  - Ошибки: `invalid_credentials`, `invalid_two_factor_code`, 429 `login_rate_limited` (с учётом `Retry-After`), сетевая ошибка.
- Пароль на устройстве **не хранится**, хранятся только cookie. Пароль можно сохранить в iCloud Keychain через `textContentType(.username/.password)`.
- Ответ 401 `unauthorized` на любом запросе: показать экран входа поверх текущего с сообщением «Your session expired…». Несохранённые черновики при этом не сбрасываются: после входа запрос повторяется.
- `GET /api/meta` возвращает версию и `label`. Если `label` задан (например, DEV), он показывается красной плашкой в шапке, как в PWA.
- Выход: `POST /api/auth/logout`. Cookie сессии удаляется, доверие к устройству остаётся.

Расхождения документации с кодом, найденные при анализе. Их нужно исправить в `docs/API.md` в рамках этапа 1:

1. В `PUT /api/months/{M}` не переданные **курсы сохраняются**, а изменение уже сохранённого курса даёт 409 `rate_locked_by_history`. Полностью заменяются только балансы.
2. Утверждение «API не для удалённых клиентов» устарело.
3. `PATCH /api/settings` требует оба поля, `language` и `theme`.

## 4. Деньги и курсы: инварианты на клиенте

- Суммы — это `Int64` минорных единиц. В JSON они передаются **строками**, диапазон ±9·10^15.
- Курс задаётся как «1 EUR = X валюты», хранится как `Int64` × 10^8, в API передаётся десятичной строкой.
- **`Double` и `Decimal` для денег запрещены.** Итог в EUR на клиенте (живой итог в черновиках доходов и расходов) считается так же, как `income-math.js` и `finance.TotalEURMinor`:
  - точная сумма рациональных чисел `amount·10^8/rate`;
  - одно округление до цента, половина — от нуля.
- Для этого в `CapitalKit` есть минимальный `BigUInt` (сложение, умножение, divmod; около 200 строк) или же суммирование с общим знаменателем через `Int128`, если доказано, что переполнения нет. Решение принимается в этапе 1, тесты обязательны.
- Ввод суммы (`parseMoney`): пустое поле означает «неизвестно», `0` — настоящий ноль. Разделитель — `.` или `,`, не больше 2 знаков после него. Пробелы допустимы только как разделители тысяч, допустим ведущий `-`. Отклоняются `1,000.00`, `1.001`, `1e3`. Доходы и расходы ≥ 0.
- Ввод курса (`parseRateDecimal`): > 0 и ≤ 10^8, не больше 8 знаков после разделителя, разделитель `,` или `.`.
- Форматирование: символ валюты en-US, ровно 2 знака, тысячи разделяются **U+202F**, минус стоит перед символом (`-€0.01`), `+` у положительных изменений, `null` → `—`. Проценты передаются в базисных пунктах (`"-1.23%"`).
- Метки месяцев: «September 2026» и «Sep 2026». Текущий месяц берётся из локальной даты устройства и **всегда передаётся явно** (`?month=`), потому что сервер по умолчанию подставляет свой месяц.
- Общий файл `tests/fixtures/money-vectors.json` содержит пары «ввод → ожидание» для parse, format и total. Его используют Swift-тесты и новый тест на Node (`tests/money-vectors.test.mjs`), так что все три реализации проверяются по одним данным.
- Пропущенный баланс означает «неизвестно», а не ноль. Если месяц неполный, итога и изменения нет. Клиент **никогда** не вычисляет итоги месяцев и групп сам, они приходят с сервера.

## 5. Навигация

- **TabView** со стандартным для iOS 26 таб-баром в стиле Liquid Glass и пятью вкладками, как в мобильной PWA:
  - Home (Dashboard)
  - Balances (Monthly)
  - Income
  - Expenses (Major)
  - More

  Иконки SF Symbols, близкие к PWA: `house`, `calendar`, `arrow.down.circle`, `arrow.up.circle`, `ellipsis`.

- **More** — это список: Accounts, Recurring expenses, FX Rates, Settings.
- **Выбор месяца** — общий для вкладок `MonthSelection`:
  - в навигационной панели стрелки ‹ › и подпись месяца;
  - тап по подписи открывает выбор месяца и года (wheel picker) и кнопку «Current month»;
  - горизонтальный свайп по заголовку переключает месяц;
  - при старте приложения всегда выбран текущий месяц.
- **Защита несохранённого.** У экранов с черновиками (Monthly, Income, Expenses, Recurring) есть флаг `isDirty`. При смене месяца или вкладки, выходе и импорте появляется диалог «Discard unsaved changes?» с кнопками «Discard changes» и «Keep editing». Для этого переход на другую вкладку перехватывается через binding.
- **Кнопка «глаз»** на всех экранах в toolbar. При **каждом запуске** суммы скрыты (`••••`), настройка не сохраняется. Подписи осей графиков тоже скрываются, поля ввода сумм становятся `SecureField`-подобными.
- **Режим просмотра бэкапа** (раздел 6.8): липкая плашка «Archive · read only · {date}» с кнопкой «Return to current data».

## 6. Экраны

Все тексты повторяют `web/js/i18n/en.js`. Интерфейс на английском, как в PWA. Строки лежат в String Catalog (`Localizable.xcstrings`), чтобы позже можно было добавить ru.

### 6.1 Dashboard

Данные: `GET /api/dashboard?month&columns=1`, `/api/groups?month`, `/api/incomes`, `/api/expenses`, `/api/recurring-expenses/{M}`, `/api/capital/history`. Запросы идут параллельно, через `async let`.

- **Пустое состояние** (нет счетов): «Welcome to Capital Tracker» и кнопка «+ Add account», которая ведёт в Accounts.
- **Итог «Total family balance»:**
  - крупная serif-сумма или `—`;
  - статус Complete или Incomplete (по 4 разделам);
  - строка «Previous month / This month».
- **Monthly change:** `+€X (+N.NN%)`, цвет positive, negative или muted. Под ним строка сравнения или «Previous month is incomplete or missing» и пояснение «Balance change is not the same as monthly spending.»
- **Три карточки потоков** (Income, Major expenses, Recurring):
  - итог в EUR и изменение ↑ ↓ → к прошлому календарному месяцу;
  - у доходов рост зелёный, у расходов зелёное снижение;
  - все граничные тексты как в PWA;
  - тап открывает соответствующий экран.
- **Month review:** «{n} of 4 sections complete», 4 строки с квадратным маркером (заполнен — Saved, пустой — Needs saving), тап ведёт к разделу.
- **График «Family balance over time»** (раздел 7).
- **«Money by account group»:** строки «название … сумма» с точечной направляющей, Ungrouped и ссылка «Accounts →».
- **Footer** с кнопкой «{первый несохранённый раздел} →».
- Pull-to-refresh.

### 6.2 Accounts

Данные: `/api/accounts`, `/api/groups?month`, `/api/months/{M}` (балансы выбранного месяца).

- Список секций: пользовательские группы, Ungrouped, Archive.
- **Заголовок группы:**
  - сворачивание; состояние сохраняется в `UserDefaults` и общее с Monthly;
  - «N accounts» и «Subtotal in EUR · {Mon YYYY}» (или «· Incomplete» и `—`);
  - меню: Move up, Move down, Rename, Delete.
- **Строка счёта:**
  - знак валюты (€ $ ₽ ₺ R), имя, тег валюты, «Start month: … · Active» или «Archived {month}», баланс в своей валюте;
  - контекстное меню и swipe actions: History, Rename, Change currency, Move to group, Move up, Move down, Archive или Restore, Delete (красным).
- **Порядок.** Режим Edit со стандартным `onMove` внутри группы и между группами, плюс «Move to group» в меню. Порядок групп меняется в том же режиме. Сохранение сразу: `PUT /api/accounts/assignments`, `PUT /api/groups/reorder`. Перетаскивание в Archive открывает диалог архивации.
- **«+ Add account»** — sheet с формой: Name (до 100), Currency, Group, Start month. Значение Start month по умолчанию вычисляется так же, как в PWA.
- **Sheets:**
  - Rename;
  - Change currency (409 `currency_locked_by_history` показывается как текст причины);
  - Archive (первый исключённый месяц, предупреждение `archiveWarning`);
  - Restore;
  - New group или Rename group (дубликат даёт ошибку).
- **Подтверждения удаления** счёта и группы — `confirmationDialog` с destructive-кнопкой и текстами PWA.
- **History** — экран в навигационном стеке: таблица «месяц — сумма», заметка про архивные счета, пустое состояние.
- **Ошибки 409** переводятся через `reason_*` из en.js.

### 6.3 Monthly balances

Данные: `GET /api/months/{M}`, `GET /api/months/{M-1}` (значения «Last month»), курсы.

- **Статус:**
  - Complete или Incomplete;
  - «Missing balances: N · Missing exchange rates: …»;
  - итог только для полного месяца;
  - «Accounts updated N / M» с прогресс-баром.
- **Группы со счетами**, в каждой строке:
  - имя и валюта;
  - Last month;
  - поле This month (клавиатура `.decimalPad` и кнопка «−» в accessory toolbar);
  - живой Change (+ или −, цветом);
  - кнопка «Use previous».
- **Exchange rates:**
  - по строке «EUR → USD» на каждую нужную валюту;
  - уже сохранённые курсы только для чтения;
  - кнопка «Load latest exchange rates» вызывает `GET /api/exchange-rates?month=` и заполняет только пустые поля, после чего показывает статус как в PWA.
- **Footer:**
  - «Save month» отправляет `PUT /api/months/{M}` с полной заменой балансов. Пустые поля не отправляются, они остаются «неизвестными». Тост «Month saved.» или «Partial month saved…».
  - «Delete month»: подтверждение, `DELETE` с `{"confirm":true}`, затем переход на последний месяц.
- **Ошибки:**
  - невалидное поле подсвечивается красной рамкой, текст из `invalidAmount` или `invalidRate`;
  - при ошибке сервера черновик остаётся на экране и показывается «Unable to save. Your edits are still on this screen…».
- Если месяц ещё не существует, сохранение создаёт его через PUT. Сначала нужно проверить, создаёт ли PUT месяц сам или перед ним нужен `POST /api/months` (поведение PWA в `monthly-actions.js`).

### 6.4 Income · 6.5 Major expenses · 6.6 Recurring expenses

Общий компонент `EntryEditor` (аналог `entry-editor.js` и `entry-groups.js`).

- **Форма «Add …»:** Name, Amount, Currency (по умолчанию EUR), Group (только для расходов). Отправка добавляет строку в черновик и возвращает фокус в Name.
- **Список строк:**
  - имя, тег валюты, сумма, эквивалент в EUR (`—`, если курс не введён);
  - тап по строке открывает sheet редактирования имени и суммы; валюта не меняется;
  - swipe открывает Delete;
  - у расходов в меню есть Move to group, Move up, Move down, а порядок меняется в режиме Edit.
- **Курсы:** по одному полю «1 EUR = … CUR» на каждую использованную не-EUR валюту и кнопка «Load latest exchange rates».
- **«Monthly total in EUR»** считается точно на клиенте (раздел 4).
- **Save:** `PUT /api/{incomes|expenses|recurring-expenses}/{M}` с `{entries, groups?}`. Пустой список — тоже валидное сохранение (раздел отмечается как «reviewed»).
- **Delete** — с подтверждением.
- **Группы расходов** (только Major и Recurring) — черновик на клиенте:
  - New group, Rename, Delete (строки уходят в Ungrouped);
  - имена уникальны без учёта регистра;
  - в заголовке «{n} expenses» и подытог в EUR.
- **Recurring:** если за месяц нет своего снимка, показывается унаследованный с плашкой «Copied from {YYYY-MM}. Save to keep a separate list for this month.» Delete сохраняет пустой список.
- Внизу каждого экрана график истории итогов.

### 6.7 FX Rates

- Данные: `GET /api/exchange-rates/history`. Одинаковые котировки схлопываются, как в `fx-rates.js`.
- Вверху выбор периода: All time, 1 year, 6 months.
- **Карточка на каждую валюту:**
  - «Latest saved · {Month}» и крупный serif-текст `1 EUR = x USD`;
  - линейный график (Swift Charts) со своей шкалой Y;
  - «Saved quotes for {Month}».
- Пустое состояние — текст PWA.

### 6.8 Settings

1. **Server:** адрес, версия сервера (`/api/meta`), метка инстанса, Sign out, переключение на другой сервер.
2. **Preferences:**
   - Appearance: System, Light, Dark. Сохраняется на сервере через `PATCH /api/settings`, при этом `language` отправляется текущим значением. Локально тема применяется сразу через `preferredColorScheme`. По умолчанию Dark, как в PWA.
   - Опционально: «Require Face ID» при открытии приложения (`LocalAuthentication`). Это локальная настройка, на сервер не отправляется.
3. **Backups:**
   - `GET /api/backups`: счётчик «N / 50», «Next automatic backup», ошибка последнего бэкапа;
   - «Back up now»;
   - строки с кнопками View и Restore.
   - **View** включает режим только для чтения: все GET идут с `X-Capital-Tracker-Snapshot: {id}`, редактирование отключено, формы добавления скрыты, сверху плашка.
   - **Restore**: подтверждение и `POST /api/backups/{id}/restore` с `X-Capital-Tracker-Restore: replace`.
4. **Export:**
   - JSON: `GET /api/data/export` сохраняется во временный файл и открывается в Share Sheet (`ShareLink` или `fileExporter`).
   - CSV и Excel: перенос `tabular-export.js` на Swift — этап 5.
5. **Import JSON:**
   - `fileImporter(.json)`;
   - проверка на клиенте: ≤ 8 МиБ, `format`, `schema_version` 1–9;
   - подтверждение «Replace all local data?» с количеством счетов и месяцев;
   - `POST /api/data/import` с `X-Capital-Tracker-Import: replace`.
6. **Danger zone:** «Delete all data». Подтверждение — ввод слова `DELETE`, затем `POST /api/data/clear` с заголовком и телом.
7. **About:** версия приложения и сервера, commit. Панель обновлений сервера (`/api/update/status|check|start`) — этап 5, с теми же этапами и сообщениями, что в `updates.js`.

## 7. Графики (Swift Charts)

- **История** (Dashboard, Income, Expenses, Recurring):
  - сегменты периода: 6 months, 1 year, 3 years, All time, Custom (выбор From и To с проверкой «end ≥ start»). По умолчанию 3 years;
  - `LineMark` толщиной 1.75 цвета текста и `AreaMark` с градиентом от 7 % до 0;
  - на оси X настоящая календарная шкала; линия соединяет полные месяцы через пропуски;
  - точки — полые кружки, месяц ниже предыдущего отмечается **красной заполненной точкой** с легендой «Lower than previous recorded month»;
  - 5 линий сетки, подписи в компактном виде («25K €»);
  - выбор точки через `chartXSelection`, всплывающая подсказка «{Month YYYY} · €X».
- Если включено скрытие сумм, подписи оси Y и подсказки скрываются.
- Значения строятся только для отображения. Перевод минорных единиц в `Double` допустим **только** для координат графика, никогда для расчётов.

## 8. Визуальный стиль: «печатная книга» поверх iOS 26

Токены (`Theme/Palette.swift`, `Color(light:dark:)`), один в один из `web/css/app.css`:

| Токен             | Dark    | Light   |
| ----------------- | ------- | ------- |
| bg/surface        | #101010 | #f5f5f2 |
| raised            | #1a1a19 | #fdfdfb |
| surface2          | #1c1c1b | #eaeae5 |
| text/line/primary | #edece8 | #121212 |
| muted             | #96958f | #66655f |
| border            | #2c2c2a | #d9d8d1 |
| borderStrong      | #4a4a47 | #a9a8a0 |
| positive          | #7fd19b | #0f6b3f |
| negative          | #ff8a75 | #b3261e |
| input             | #161615 | #fdfdfb |
| chartGrid         | #262625 | #e2e1da |

- **Шрифты:**
  - заголовки, итоги, метрики, подытоги групп, заголовки диалогов, крупный курс — `.serif` (New York), жирный;
  - основной текст — системный SF;
  - суммы — `.monospacedDigit()`.
  - Поддержка Dynamic Type обязательна.
- **Форма:**
  - вместо карточек секции разделены линейками: `Divider` 1pt цвета `line`, а у hero и footer 2pt;
  - скругление 2pt у кнопок и полей;
  - основная кнопка с инвертированной заливкой, danger — красный текст, danger-solid — красная заливка;
  - цвет только для прироста, убытка и ошибок.
- **Нативные элементы iOS 26** (Liquid Glass) остаются нативными: таб-бар, навигационная панель, sheets, меню, `confirmationDialog`. Стиль «книги» применяется к содержимому. Это сознательный компромисс между «как PWA» и «как iOS».
- **Иконка приложения:** три возрастающих столбика под линейкой (`web/icons/favicon.svg`). Вариант для тёмной и tinted-иконки.
- **Тосты:** собственный overlay над таб-баром, 3.5 с, у ошибок красный фон. Плюс haptic feedback (`.sensoryFeedback`) на успех и ошибку.

## 9. Офлайн, кэш, жизненный цикл

- Каждый успешный GET сохраняется в `ResponseCache` (ключ — путь и query; при просмотре бэкапа к ключу добавляется snapshot). Файлы защищены `.complete`.
- Без сети экраны показывают кэш с плашкой «Offline · data from {time}». Все изменения запрещены: кнопки неактивны, причина объясняется. Очереди отложенных изменений **нет**.
- При Sign out и смене сервера кэш очищается.
- При уходе в фон, если включён Face ID-lock, экран закрывается заглушкой (privacy screen).
- `scenePhase == .active` после более чем 5 минут в фоне вызывает обновление текущего экрана. Если есть несохранённый черновик, данные не перезагружаются.

## 10. Качество, тесты, CI

- **`CapitalKit` (unit, `swift test`):**
  - parse и format денег и курсов;
  - точный итог (векторы из `tests/fixtures/money-vectors.json`, включая границы ±9e15 и половинное округление);
  - YearMonth;
  - кодирование DTO (отправляются только известные поля);
  - APIClient на `URLProtocol`-моке: заголовки, обновление cookie, 401, 409 reason, 2FA-флоу.
- **UI-тесты (XCUITest)**, точечно: вход с 2FA (на моке), сохранение месяца, добавление дохода, guard несохранённого.
- **Сквозной тест против настоящего сервера:**
  - job в CI собирает Go-бинарник, запускает его с `--demo`, `--data-dir $RUNNER_TEMP` и на 127.0.0.1;
  - интеграционные тесты `CapitalKit` идут на него через `CT_TEST_SERVER`;
  - локальный режим без авторизации; Host `127.0.0.1` пропускается сервером.
- **Новый workflow `.github/workflows/ios.yml`** (раннер `macos-26`, Xcode 26). Срабатывает на изменения в `ios/**`, `internal/httpapi/**`, `tests/fixtures/**`. Шаги:
  1. `swift test` в `ios/CapitalKit`;
  2. `xcodebuild test` на симуляторе iPhone;
  3. сборка без подписи (`CODE_SIGNING_ALLOWED=NO`), упаковка `Payload/CapitalTracker.app` в `CapitalTracker.ipa` и загрузка как артефакт.
- Проверить `tests/ci-workflows.test.mjs`: если он перечисляет workflow, обновить его.
- **Тесты запускаются на GitHub, не на сервере** (правило из памяти). Локально только сборка, если нужна.
- **Установка:** добавить в AltStore источник `apps.json` из pre-release `ios-latest` (его публикует iOS workflow), обновления ставятся оттуда. Ограничения бесплатного Apple ID: продление каждые 7 дней (AltStore делает это сам), нет push-уведомлений и iCloud. Bundle ID: `net.anasko.capitaltracker` (AltStore добавит свой суффикс).
- **Версия приложения:** `major.minor` из `internal/buildinfo/buildinfo.go` плюс номер запуска iOS workflow: AltStore предлагает обновление, только когда растёт трёхчастный номер.

## 11. Этапы

| #   | Содержимое                                                                                                                                    | Готово, когда                        |
| --- | --------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------ |
| 0   | Это ТЗ в `docs/IOS_SPEC.md`                                                                                                                   | Документ закоммичен в `master`       |
| 1   | Каркас: Xcode-проект, `CapitalKit` (API-клиент, деньги, YearMonth, кэш), общие векторы и Node-тест, `ios.yml`, правки `docs/API.md`           | CI зелёный, IPA собирается           |
| 2   | Вход (сервер, логин, 2FA, Keychain), TabView, выбор месяца, тема, «глаз», Dashboard (без графика)                                             | Вход на fin-dev, Dashboard как в PWA |
| 3   | Monthly balances, Accounts (CRUD, группы, архив, порядок, история)                                                                            | Полный месячный цикл с телефона      |
| 4   | Income, Major и Recurring expenses с группами, графики истории, FX Rates                                                                      | Паритет всех экранов чтения и записи |
| 5   | Settings: бэкапы и режим просмотра, экспорт и импорт JSON, Delete all, CSV и Excel, панель обновлений сервера, Face ID                        | Паритет с PWA                        |
| 6   | Полировка: офлайн-кэш, Dynamic Type и VoiceOver, иконки, `docs/USER_GUIDE.md` и `docs/DEVELOPMENT.md` (раздел iOS), версия в release workflow | Релизная сборка                      |

Каждый этап — отдельные коммиты прямо в `master` (Conventional Commits: `feat(ios): …`, `docs: …`, `ci: …`), без веток и PR. После каждого push проверяется, что существующий CI для PWA и Go зелёный.

## 12. Вне объёма (сейчас)

- Своя база на телефоне и синхронизация.
- iPad-раскладка с сайдбаром (iPhone-раскладка на iPad просто работает).
- Виджеты, Live Activities, push-уведомления (бесплатный аккаунт AltStore их почти не поддерживает).
- Русская локализация (каркас String Catalog готов).
- Изменения Go-сервера. Если позже понадобится, например, bearer-токен вместо cookie, это обсуждается отдельно.

## Проверка ТЗ (этап 0)

- В документе описан каждый маршрут из `docs/API.md` и каждый экран из `web/js/router.js` (`dashboard, accounts, monthly, incomes, expenses, recurringExpenses, fxRates, settings`). Для каждого указан экран или пометка «вне объёма».
- Commit прямо в `master`. Тесты для этого этапа не нужны: меняется только документация, PWA не затронуто.
