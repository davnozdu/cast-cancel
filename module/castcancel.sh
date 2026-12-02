#!/system/bin/sh
# Отвечает Cancel на системный диалог "Connect to an external display".
#
# Зачем: диалог принадлежит SystemUI, висит поверх всего и ждёт нажатия. Пока
# он висит, старт очков не начинается — на маке тот же экземпляр показывает
# картинку через 1.4 с, потому что такой прослойки там нет. Режим внешнего
# дисплея нам не нужен, видео идёт своим каналом, поэтому правильный ответ —
# Cancel, а не OK.
#
# Стоимость — измеренная, а не на глаз. Два потока logcat, которые читают
# буфер событий и отбрасывают всё лишнее, стоят ~0.3 % одного ядра (18 тиков
# за 60 с, замер на OnePlus 15). Это шум, но он идёт круглосуточно, поэтому
# потоки включены только пока экран включён: ночью, в кармане и на столе
# демон делает одно чтение sysfs раз в 3 секунды, а это микросекунды.
#
#   0) гейт по экрану: /sys/class/backlight/panel0-backlight/brightness
#      (0 = экран погашен). Пока экран погашен, потоки logcat убиты; при
#      включении — поднимаются и сразу делается одна проверка, потому что
#      диалог мог прийти, пока мы не слушали.
#   1) events/notification_enqueue с groupKey=UsbSelectionNotification — это
#      системный момент «в порт вставили устройство», который просили
#      перехватывать вместо опроса шины. По нему — короткая серия проверок на
#      10 секунд (шаг 0.5 с), потому что диалог появляется чуть позже.
#   2) events/screen_toggled — включили экран, одна проверка через секунду.
#
# Проверка и нажатие живут в check.sh: обработчики logcat запускаются через
# `sh -c`, а функции родительского скрипта туда не видны.
#
# Как опознаём диалог: у него ровно "Window{<hex> u0 com.android.systemui}"
# без имени активности (у шторки — NotificationShade, у активностей — пакет и
# класс). Ловушка: в дампе окна несколько дисплеев, и внешний (очки) идёт
# первым с mCurrentFocus=null, поэтому шаблон ищется по всему дампу, а не по
# первой строке с mCurrentFocus.

MODDIR=${0%/*}
LOG=/data/adb/cast_cancel.log
PIDFILE=/data/adb/cast_cancel.pid
BL=/sys/class/backlight/panel0-backlight/brightness

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) $*" >> "$LOG"
    if [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 131072 ]; then
        tail -c 65536 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
    fi
}

# Один демон на систему: после ручных перезапусков экземпляры копились бы.
if [ -f "$PIDFILE" ]; then
    OLD=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$OLD" ] && [ "$OLD" != "$$" ] && [ -d "/proc/$OLD" ]; then
        kill -9 "$OLD" 2>/dev/null
    fi
fi
echo $$ > "$PIDFILE"

streams_running() {
    pgrep -f 'logcat -b events -s notification_enqueue' >/dev/null 2>&1
}

start_streams() {
    # nohup обязателен: при старте из su/init родительская оболочка уходит, и
    # без него дочерние logcat получали SIGHUP и молча умирали.
    nohup sh -c "logcat -b events -s notification_enqueue:I 2>/dev/null | while IFS= read -r line; do
        case \"\$line\" in
            *'UsbSelectionNotification'*)
                sh '$MODDIR/wake.sh'
                # второй сигнал для автораздачи: на прошивках, где нет строки
                # ConnectivityService про Ethernet, хватит и этого
                sh '$MODDIR/tether.sh' &
                i=0
                while [ \$i -lt 20 ]; do
                    sh '$MODDIR/check.sh'
                    i=\$((i + 1))
                    sleep 0.5
                done
                ;;
        esac
    done" >/dev/null 2>&1 &

    nohup sh -c "logcat -b events -s screen_toggled:I 2>/dev/null | while IFS= read -r line; do
        case \"\$line\" in
            *'screen_toggled: 1'*) sleep 1; sh '$MODDIR/check.sh' --only-if-link ;;
        esac
    done" >/dev/null 2>&1 &
}

stop_streams() {
    for p in $(pgrep -f 'logcat -b events -s notification_enqueue'); do kill -9 "$p" 2>/dev/null; done
    for p in $(pgrep -f 'logcat -b events -s screen_toggled'); do kill -9 "$p" 2>/dev/null; done
}

log "демон: старт (pid $$, гейт по экрану + события logcat)"

# Автораздача по Ethernet: свой наблюдатель, не зависит от экрана — очки
# могут воткнуть и в погашенный телефон.
AUTO_TETHER=1
[ -f /data/adb/cast_cancel.conf ] && . /data/adb/cast_cancel.conf
[ -f /data/adb/cast_cancel.conf ] || echo "AUTO_TETHER=1" > /data/adb/cast_cancel.conf
if [ "$AUTO_TETHER" = 1 ] && [ -f "$MODDIR/tether.dex" ]; then
    setsid sh "$MODDIR/tetherwatch.sh" start >/dev/null 2>&1 < /dev/null &
    log "автораздача по Ethernet: наблюдатель запущен"
fi

screen_on=unknown
while true; do
    b=$(cat "$BL" 2>/dev/null)
    case "$b" in ''|*[!0-9]*) b=1 ;; esac    # нет узла — считаем, что экран включён

    if [ "$b" -gt 0 ]; then
        if [ "$screen_on" != yes ]; then
            screen_on=yes
            start_streams
            log "экран включён — потоки подняты"
            # диалог мог появиться, пока мы не слушали
            sleep 1
            sh "$MODDIR/check.sh"
        fi
    else
        if [ "$screen_on" != no ]; then
            screen_on=no
            stop_streams
            log "экран погашен — потоки остановлены"
        fi
    fi
    sleep 3
done
