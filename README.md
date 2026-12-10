# cast-cancel — модуль для KernelSU / Magisk

[![GitHub Sponsors](https://img.shields.io/badge/GitHub%20Sponsors-%D0%BE%D1%82%20%245-EA4AAA?labelColor=24292f&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/davnozdu) [![PayPal](https://img.shields.io/badge/PayPal-%D0%BF%D0%BE%D0%B4%D0%B4%D0%B5%D1%80%D0%B6%D0%B0%D1%82%D1%8C%20%D0%BF%D1%80%D0%BE%D0%B5%D0%BA%D1%82-00457C?labelColor=0070ba&logo=paypal&logoColor=white)](https://paypal.me/davnozdu) [![ЮMoney](https://davnozdu.github.io/support/badges/yoomoney.svg)](https://yoomoney.ru/to/41001241988579)

Убирает с телефона системный диалог **«Connect to an external display»**
(«Cast this device's screen to the display.») — тот, что висит поверх всего и
ждёт нажатия при каждом подключении очков.

Диалог принадлежит SystemUI, пакет `com.android.systemui`. Режим внешнего
дисплея нам не нужен (видео идёт своим каналом), поэтому правильный ответ —
**Cancel**, и модуль отвечает им сам, по событию, без участия человека.

Второе (по умолчанию): **сам включает раздачу интернета по Ethernet** на очки при
подключении — то же, что кнопка «Раздать» в настройках. Если у очков работает USB-туннель,
раздача не включается: интернет идёт по нему.

## Автораздача по Ethernet

- Настройка: `/data/adb/cast_cancel.conf`, `AUTO_TETHER`: `1` — включать, только когда у очков
  **выключен** туннель (по умолчанию), `0` — не включать никогда, `2` — всегда.
  Спрашивается при установке и по кнопке **«Действие»** у модуля в Magisk/KernelSU:
  громкость вверх — включать (режим `1`), вниз — нет.
- При включённом на очках «USB Tunnel» раздача пропускается: интернет идёт по туннелю, а
  раздача в этом режиме только греет очки — на NCM+TCP их процессор занят на 38/55 %,
  на туннеле 8/6 % (замеры xreal-xbulk). Признак — служебный интерфейс `ff/58/01` в sysfs,
  он появляется вместе с подключением очков; смотрим трижды с шагом в секунду, потому что
  интерфейс поднимается на секунду-две позже сети.
- Срабатывает по событию, без опроса: `logcat` с фильтром `-e` ждёт строку
  ConnectivityService `[N ETHERNET] … CONNECTING to CONNECTED` (Android поднял
  сеть на интерфейсе очков), и только тогда запускается `tether.sh`.
  Наблюдатель работает и при погашенном экране. Замер на Redmi 12: ~0.1 % ядра
  при очках, которые переподключаются каждые 20 с; без событий — ноль.
- Shell-команды для Ethernet-раздачи в Android нет, поэтому `tether.dex`
  (исходник в `tether/`, сборка `tether/build.sh`) через `app_process` от root
  зовёт системный сервис `tethering` напрямую:
  `ITetheringConnector.startTethering(TETHERING_ETHERNET)`. В логе:
  `раздача по Ethernet включена (start pkg=root result=0)`.
- У очков два сетевых интерфейса (NCM и ECM): раздача встаёт на один, второй
  остаётся обычным подключением 169.254.1.x, так что связь телефон↔очки не
  рвётся.

## USB-туннель для очков (v1.4, простой в v1.5)

Если на очках стоит пакет [xreal-xbulk](https://github.com/davnozdu/xreal-xbulk) и в настройках
очков включён «USB Tunnel», модуль сам берёт служебный USB-интерфейс очков (root, без диалогов)
и держит канал. По нему идут видео и управление XREAL Stream, а при «Internet via Tunnel» —
весь интернет очков: TCP, DNS (резолвер телефона), UDP, NTP. Раздача при этом не нужна.

- ssh очков через туннель: `adb forward tcp:2222 tcp:8022`, затем `ssh -p 2222 root@127.0.0.1`.
- Лог: `/data/adb/xbulk-phone.log` (только подключения и ошибки, не больше 256 КБ).
- Нужен Android 10+. Пока туннель на очках выключен, демон ничего не делает.
- В простое демон не сканирует шину: он ждёт события ядра (`uevent`) и просыпается на
  подключение очков или на включение у них «USB Tunnel» (оно перечисляет USB заново), плюс
  одна проверка раз в 30 с на случай пропущенного события. Раньше был скан sysfs раз в секунду.
- Приложение XREAL Stream с v0.5.1 туннель не трогает: кнопка «USB-туннель» → «Только
  root-модуль» (или «Авто»), свой USB-attach-обработчик оно тогда выключает и разрешение
  не спрашивает.

## Что делает диалог-часть

Ничего не включает и не гасит. Только отвечает Cancel (BACK) на этот конкретный
диалог:

1. Ждёт событие `notification_enqueue` с `groupKey=UsbSelectionNotification` —
   это системный момент «в порт вставили устройство».
2. По нему запускает серию проверок на 10 секунд (шаг 0.5 с): диалог появляется
   на доли секунды позже уведомления.
3. Второй поток — `screen_toggled`: после включения экрана одна проверка, диалог
   иногда возвращается после разблокировки.
4. Если экран погашен — отправляет `KEYCODE_WAKEUP` (`wake.sh`). При
   `screen_off_timeout=30 с` и `Dozing` телефон не отдаёт ни одного кадра, так
   что вставка «в тёмный» телефон = отсутствие старта, а не медленный старт.

## Стоимость

Измерено на OnePlus 15 (`/proc/<pid>/stat`, 1 тик = 10 мс):

```
опрашивать dumpsys каждые 0.3 с (первая версия) : 18 тиков/60 с = 0.3 % ядра
гейт по экрану (текущая версия)                :  5 тиков/60 с = 0.08 %
```

Потоки logcat живут только пока экран включён: `/sys/class/backlight/panel0-backlight/brightness`
равен 0 при погашенном экране. Ночью и в кармане работает один процесс, который
раз в 3 секунды читает sysfs.

## Установка

Скачать `cast_cancel-<версия>.zip` со страницы
[Releases](https://github.com/davnozdu/cast-cancel/releases) и установить в Magisk или
KernelSU («Установить из хранилища»). Дальше менеджер сам предлагает обновления
(`updateJson` в `module.prop`).

Собрать zip самому: `./pack.sh` → `dist/`.

Демон стартует сам при загрузке (`service.sh`, через `setsid` — иначе дочерние
`logcat` получают SIGHUP и умирают, а демон остаётся жить без обработчиков).

Запустить без перезагрузки:

```sh
adb shell 'su -c "setsid sh /data/adb/modules/cast_cancel/castcancel.sh >/dev/null 2>&1 &"'
```

## Проверка

```sh
adb shell 'su -c "tail -5 /data/adb/cast_cancel.log"'
```

Ожидаемые строки: `демон: старт`, `экран включён — потоки подняты`,
`диалог закрыт Cancel/BACK`, `экран погашен — потоки остановлены`.

## Грабли (каждое стоило отладки)

- **Несколько дисплеев в дампе.** `dumpsys window` перечисляет дисплеи, и
  внешний (очки) идёт первым с `mCurrentFocus=null`. Выборка «первая строка с
  `mCurrentFocus`» всегда возвращала его, и диалог не опознавался никогда.
  Шаблон надо искать по всему дампу: `mCurrentFocus=Window\{[a-f0-9]+ u0 com\.android\.systemui\}`.
- **`-m1` — та же ошибка.** `grep -m1 mCurrentFocus` ловит первую строку, а не
  нужную; нужен `grep -q` по всему выводу.
- **Функции не видны в `sh -c`.** Обработчики logcat запускаются отдельной
  оболочкой, поэтому проверка и нажатие вынесены в `check.sh`.
- **SIGHUP.** Без `nohup`/`setsid` дочерние `logcat` умирают вместе с
  родительской оболочкой; демон при этом выглядит живым.
- **`pgrep` в `su -c`.** Вложенные кавычки разваливают шаблон, и `pgrep -f
  'logcat -b ...'` получает `-b` как опцию. Проще убивать по конкретным PID.
- **Текст диалога в `dumpsys window` не виден** (`grep 'Connect to an external
  display'` даёт 0). Опознавать надо по имени окна, а не по заголовку.

## Удаление

```sh
adb shell 'su -c "sh /data/adb/modules/cast_cancel/uninstall.sh; rm -rf /data/adb/modules/cast_cancel"'
```

`uninstall.sh` гасит демон по pidfile, иначе он останется жить до перезагрузки.

## Проверено на

OnePlus 15 (CPH2745, `OP611FL1`, Android с O+ Connect), очки XREAL One Pro.
На других прошивках имя окна и имя тега события могут отличаться — в этом случае
`cast_dialog_up()` и строка `UsbSelectionNotification` в `castcancel.sh` это
единственные места, которые надо править.

Автораздача проверена на Redmi 12 (`fire`, LineageOS 23.2, Magisk 31.1).

## Поддержать проект

Проект делается в свободное время и бесплатно. Если он сэкономил вам время — можно отблагодарить:

[![GitHub Sponsors](https://img.shields.io/badge/GitHub%20Sponsors-%D0%BE%D1%82%20%245-EA4AAA?labelColor=24292f&logo=githubsponsors&logoColor=white)](https://github.com/sponsors/davnozdu) [![PayPal](https://img.shields.io/badge/PayPal-%D0%BF%D0%BE%D0%B4%D0%B4%D0%B5%D1%80%D0%B6%D0%B0%D1%82%D1%8C%20%D0%BF%D1%80%D0%BE%D0%B5%D0%BA%D1%82-00457C?labelColor=0070ba&logo=paypal&logoColor=white)](https://paypal.me/davnozdu) [![ЮMoney](https://davnozdu.github.io/support/badges/yoomoney.svg)](https://yoomoney.ru/to/41001241988579)

Спонсорство по желанию: код и релизы остаются открытыми для всех.
