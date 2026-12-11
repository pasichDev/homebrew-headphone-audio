# Headphone Audio

Headphone Audio передає музику з Mac на Bluetooth-навушники й показує узгоджений кодек та виміряний бітрейт. Весь інтерфейс відкривається одним натисканням на значок навушників у рядку меню.

<img src="docs/panel.png" width="352" alt="Приклад панелі Headphone Audio українською. Для Liberty 5 показано LDAC, частоту 48 кГц і графік бітрейту." />

## Встановлення через Homebrew

Потрібні macOS 14.2 або новіша, Homebrew та інструменти командного рядка Apple. На Apple silicon перевірено роботу із soundcore Liberty 5. Формула компілює застосунок на вашому Mac.

```sh
brew install pasichdev/headphone-audio/headphone-audio
headphone-audio
```

Щоб одразу зібрати версію з **LDAC, aptX та aptX HD**, додайте опцію під час встановлення. Якщо базову версію вже встановлено, використайте `brew reinstall` з тією ж опцією.

```sh
brew install --with-extended-codecs pasichdev/headphone-audio/headphone-audio
headphone-audio
```

Якщо Homebrew попросить підтвердити довіру до цієї сторонньої формули, виконайте `brew trust --formula pasichdev/headphone-audio/headphone-audio` і повторіть встановлення. Після оновлення завершіть застосунок через меню **…** та відкрийте знову командою `headphone-audio`.

| Збірка | Кодеки | Як працює |
| --- | --- | --- |
| Базова | AAC, SBC | Системний енкодер AAC або SBC, зокрема SBC XQ, якщо навушники його підтримують. |
| З додатковими кодеками | LDAC, aptX HD, aptX, AAC, SBC | Автоматичний вибір за можливостями навушників. Для пари, що оголосила тільки AAC або SBC, звук обслуговує macOS. |

## Прослуховування

1. Підключіть навушники й виберіть їх як аудіовихід Mac.
2. Відкрийте панель і натисніть **Увімкнути автоматичну якість**. Першого разу macOS може попросити дозволи на Bluetooth і системне аудіо. На час узгодження кодека звук може ненадовго перерватися.
3. Під час музики панель показує кодек, частоту й графік обсягу даних, записаних у медіаканал Bluetooth. Це бітрейт потоку з транспортними заголовками. Після успішного підключення застосунок запам’ятає цю пару.

Для **soundcore Liberty 5 (A3957)** розширена збірка може ввімкнути LDAC без телефона. Якщо навушники оголошують лише SBC і AAC, панель запропонує **Увімкнути LDAC на Liberty 5**. Налаштування зберігається в навушниках. Після перепідключення застосунок перевіряє результат.

Під час музичного режиму для розмов доступний вбудований або окремий мікрофон Mac. Кнопка **Повернути звук macOS** передає системі також мікрофон навушників. Якщо цей мікрофон уже використовується під час спроби ввімкнути музичний режим, застосунок чекає завершення запису. Клавіші відтворення на навушниках передаються активному медіаплеєру Mac, коли він підтримує системне керування.

## Збірка з вихідного коду

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DHEADPHONE_EXTENDED_CODECS=OFF
cmake --build build --parallel
open build/HeadphoneAudio.app
```

Для перевірки кодеків у пам’яті запустіть `build/HeadphoneAudio.app/Contents/MacOS/HeadphoneAudio --check-codecs`. Застосунок використовує Core Audio Process Tap і Bluetooth-рушій Blue Bloom. Оновлення macOS можуть впливати на його приватні Bluetooth-інтерфейси.

## Ліцензії та поширення

Код Headphone Audio поширюється за [MIT](LICENSE). Код Blue Bloom має [власну ліцензію MIT](vendor/bluebloom/LICENSE), енкодер SBC з AOSP — [Apache 2.0](vendor/bluebloom/third_party/sbc/NOTICE). Формула завантажує джерела кодеків розширеної збірки з фіксованої ревізії Blue Bloom. Вони мають окремі умови, зокрема Apache 2.0 для libldac та LGPL 2.1 або новішу для libfreeaptx. [Походження залежностей](vendor/bluebloom/ORIGIN.md) · [Повідомлення від авторів кодеків](https://github.com/jonathanlu98/bluebloom/blob/7c4b2fa03b2e785d13d5e650a30f8751dab54c1a/third_party/README.md)

Локальна збірка отримує ad-hoc підпис. Розповсюдження готового застосунку з Developer ID і нотаризацією Apple має окремі умови. MIT стосується власного коду проєкту. Для поширення готових продуктів із додатковими кодеками враховуйте також права на відповідні технології й торговельні марки. [Apple Developer ID](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) · [Sony LDAC](https://www.sony.co.jp/en/Products/LDAC/)
