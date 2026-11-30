# cast-cancel — KernelSU-модуль

Убирает с телефона системный диалог **«Connect to an external display»**
(«Cast this device's screen to the display.») — тот, что висит поверх всего и
ждёт нажатия при каждом подключении очков.

Диалог принадлежит SystemUI, пакет `com.android.systemui`. Режим внешнего
дисплея нам не нужен (видео идёт своим каналом), поэтому правильный ответ —
**Cancel**, и модуль отвечает им сам, по событию, без участия человека.

## Что делает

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

```sh
adb push module/* /data/local/tmp/
adb shell 'su -c "mkdir -p /data/adb/modules/cast_cancel;
  cp /data/local/tmp/{module.prop,service.sh,castcancel.sh,check.sh,wake.sh,uninstall.sh} /data/adb/modules/cast_cancel/;
  chmod 755 /data/adb/modules/cast_cancel/*.sh"'
```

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
