#!/system/bin/sh
# Отвечает Cancel на системный диалог "Connect to an external display".
#
# Зачем: диалог принадлежит SystemUI, висит поверх всего и ждёт нажатия. Пока
# он висит, старт очков не начинается — на маке тот же экземпляр показывает
# картинку через 1.4 с, потому что такой прослойки там нет. Режим внешнего
# дисплея нам не нужен, видео идёт своим каналом, поэтому правильный ответ —
# Cancel, а не OK.
#
# Расход в простое — ноль, и это главное. Пока в порт ничего не вставлено,
# демон не делает ничего: он стоит в блокирующем `read` на канале от usbevent,
# а тот спит в `recv` на netlink-сокете ядра (NETLINK_KOBJECT_UEVENT). Ни
# опроса шины, ни чтения логов, ни таймеров: процесс просыпается только когда
# ядро само присылает uevent о подключении/отключении USB-устройства или о
# хотплуге DP. Те же uevent'ы получает ueventd, поэтому новых пробуждений
# системы мы не создаём — только фильтруем уже разосланное ядром.
#
# Пока очки подключены, включается наблюдение: два потока logcat по буферу
# events (диалог может появиться позже — например, когда включат экран) и
# наблюдатель автораздачи. Вынули очки — всё гасится, и демон снова только
# слушает ядро. Стоимость наблюдения — измеренные ~0.3 % одного ядра, и она
# есть только при подключённых очках.
#
# Как опознаём диалог: у него ровно "Window{<hex> u0 com.android.systemui}"
# без имени активности (у шторки — NotificationShade, у активностей — пакет и
# класс). Ловушка: в дампе окна несколько дисплеев, и внешний (очки) идёт
# первым с mCurrentFocus=null, поэтому шаблон ищется по всему дампу, а не по
# первой строке с mCurrentFocus. Проверка и нажатие живут в check.sh:
# обработчики запускаются через `sh -c`, а функции родителя туда не видны.

MODDIR=${0%/*}
LOG=${CASTCANCEL_LOG:-/data/adb/cast_cancel.log}
PIDFILE=/data/adb/cast_cancel.pid
CONF=/data/adb/cast_cancel.conf
TWPID=/data/adb/cast_cancel.tetherwatch.pid
SYSUSB=${CASTCANCEL_SYSUSB:-/sys/bus/usb/devices}
EVENT="$MODDIR/usbevent"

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
# Хвост прежнего запуска: иначе два демона слушали бы ядро одновременно.
pkill -f "$EVENT" 2>/dev/null

AUTO_TETHER=1
[ -f "$CONF" ] && . "$CONF"
[ -f "$CONF" ] || echo "AUTO_TETHER=1" > "$CONF"

# Очки подключены? Один проход по sysfs на событие, а не в цикле.
glasses() {
    for d in "$SYSUSB"/*/; do
        [ "$(cat "$d/idVendor" 2>/dev/null)" = 3318 ] && return 0
    done
    return 1
}

# Служебный интерфейс очков (класс ff/58/01) существует только пока на очках
# включён «USB Tunnel». При туннеле раздача по Ethernet не нужна — tether.sh сам
# в этом случае выходит, — поэтому не нужен и наблюдатель за её появлением.
# Это не мелочь: он читает основной буфер лога и стоит дороже всего остального
# (замер с подключёнными очками: 0.28 % ядра против 0.05 % у двух потоков events).
tunnel_up() {
    for d in "$SYSUSB"/*:1.*/; do
        [ -e "$d" ] || continue
        [ "$(cat "$d/bInterfaceClass" 2>/dev/null)" = ff ] || continue
        [ "$(cat "$d/bInterfaceSubClass" 2>/dev/null)" = 58 ] || continue
        [ "$(cat "$d/bInterfaceProtocol" 2>/dev/null)" = 01 ] && return 0
    done
    return 1
}

# Серия проверок после вставки: диалог появляется через доли секунды после
# перечисления устройства. Выходим сразу, как только нажали BACK (check.sh
# отдаёт 0): остальные итерации были бы холостыми dumpsys.
hunt() {
    i=0
    while [ "$i" -lt 20 ]; do
        sh "$MODDIR/check.sh" && return 0
        i=$((i + 1))
        sleep 0.5
    done
    return 1
}

# Шаблоны с `.*`: с v1.7 между `-b events` и `-s` стоит `-T '<время>'`. Точная строка
# `logcat -b events -s ...` больше не совпадала, наблюдение считалось выключенным, и каждое
# событие USB запускало ещё одну пару читателей лога: за день их набиралось сотни, и каждое
# событие буфера events logd раздавал им всем.
STREAM_NE='logcat -b events.* -s notification_enqueue'
STREAM_ST='logcat -b events.* -s screen_toggled'

streams_running() {
    pgrep -f "$STREAM_NE" >/dev/null 2>&1
}

start_streams() {
    # -T <время старта>: без него logcat сначала печатает весь буфер, обработчик
    # срабатывает на давнее уведомление — зря будит экран и молотит dumpsys.
    SINCE=$(date '+%m-%d %H:%M:%S.000' 2>/dev/null)
    [ -n "$SINCE" ] && SINCE="-T '$SINCE'"
    # nohup обязателен: при старте из su/init родительская оболочка уходит, и
    # без него дочерние logcat получали SIGHUP и молча умирали.
    nohup sh -c "logcat -b events $SINCE -s notification_enqueue:I 2>/dev/null | while IFS= read -r line; do
        case \"\$line\" in
            *'UsbSelectionNotification'*)
                sh '$MODDIR/wake.sh'
                # второй сигнал для автораздачи: на прошивках, где нет строки
                # ConnectivityService про Ethernet, хватит и этого
                sh '$MODDIR/tether.sh' &
                i=0
                while [ \$i -lt 20 ]; do
                    sh '$MODDIR/check.sh' && break
                    i=\$((i + 1))
                    sleep 0.5
                done
                ;;
        esac
    done" >/dev/null 2>&1 &

    nohup sh -c "logcat -b events $SINCE -s screen_toggled:I 2>/dev/null | while IFS= read -r line; do
        case \"\$line\" in
            *'screen_toggled: 1'*) sleep 1; sh '$MODDIR/check.sh' --only-if-link ;;
        esac
    done" >/dev/null 2>&1 &
}

stop_streams() {
    # сначала оболочки-обработчики (`sh -c "logcat ... | while read"`), потом сами logcat
    for p in $(pgrep -f "sh -c $STREAM_NE") $(pgrep -f "sh -c $STREAM_ST"); do kill -9 "$p" 2>/dev/null; done
    for p in $(pgrep -f "$STREAM_NE") $(pgrep -f "$STREAM_ST"); do kill -9 "$p" 2>/dev/null; done
}

tetherwatch_alive() {
    [ -f "$TWPID" ] && [ -d "/proc/$(cat "$TWPID" 2>/dev/null)" ]
}

# Очки подключены — включаем наблюдение (идемпотентно).
linked_on() {
    if ! streams_running; then
        start_streams
        log "очки подключены — наблюдение за диалогом включено"
    fi
    # Наблюдатель автораздачи — только когда туннель выключен: с туннелем
    # tether.sh всё равно выходит, а чтение основного буфера лога дороже всего.
    # Включат туннель позже — очки перечислят USB заново, придёт событие, и
    # наблюдатель будет снят (или поднят, когда туннель выключат).
    # AUTO_TETHER=2 («всегда») — исключение: там раздача нужна и при туннеле.
    if [ "$AUTO_TETHER" = 0 ] || [ ! -f "$MODDIR/tether.dex" ] ||
       { [ "$AUTO_TETHER" = 1 ] && tunnel_up; }; then
        tetherwatch_alive && sh "$MODDIR/tetherwatch.sh" stop >/dev/null 2>&1
    elif ! tetherwatch_alive; then
        setsid sh "$MODDIR/tetherwatch.sh" start >/dev/null 2>&1 < /dev/null &
        log "автораздача по Ethernet: наблюдатель запущен"
    fi
}

# Очков нет — гасим всё, что ждало событий в логах (идемпотентно).
linked_off() {
    if streams_running; then
        stop_streams
        log "очки отключены — наблюдение выключено, в простое только события ядра"
    fi
    tetherwatch_alive && sh "$MODDIR/tetherwatch.sh" stop >/dev/null 2>&1
}

# Вставили что-то в USB-порт (не обязательно очки): будим экран, если он
# погашен, и охотимся за диалогом. Так же вёл себя прежний сигнал
# UsbSelectionNotification — диалог появляется на любое USB-устройство.
on_plug() {
    sh "$MODDIR/wake.sh"
    [ "$AUTO_TETHER" = 1 ] && sh "$MODDIR/tether.sh" >/dev/null 2>&1 &
    hunt
    glasses && linked_on
}

# Потоки прежнего экземпляра (и накопленные до v1.8) снимаем, linked_on поднимет одну пару.
stop_streams

log "демон: старт (pid $$, события ядра, опроса нет)"

# Очки уже воткнуты (перезагрузка с кабелем): сразу рабочий режим.
if glasses; then
    linked_on
    sleep 1
    sh "$MODDIR/check.sh"
fi

# Аварийный режим. Если netlink недоступен (SELinux, старое ядро, битый образ),
# остаётся редкий опрос; он включается только здесь и пишет об этом в лог.
if ! "$EVENT" --check 2>>"$LOG"; then
    log "usbevent: канал ядра недоступен — аварийный опрос раз в 15 с"
    while :; do
        sleep 15
        if glasses; then
            if ! streams_running; then
                linked_on
                sh "$MODDIR/wake.sh"
                hunt
            fi
        else
            linked_off
        fi
    done
fi

while :; do
    "$EVENT" 2>>"$LOG" | while IFS= read -r ev; do
        case "$ev" in
            'usb ifadd')
                # Появился интерфейс (очки включают «USB Tunnel» — это
                # перечисление заново). Диалога тут не бывает, нужен только
                # рабочий режим.
                glasses && linked_on
                ;;
            'usb remove')
                # sysfs освобождается чуть позже uevent, поэтому не спешим.
                sleep 0.3
                glasses || linked_off
                ;;
            *)
                on_plug
                ;;
        esac
    done
    log "usbevent: канал закрылся — перезапуск через 5 с"
    sleep 5
done
