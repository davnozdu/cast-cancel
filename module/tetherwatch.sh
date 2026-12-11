#!/system/bin/sh
# Ждёт событие «у телефона появилась Ethernet-сеть» и включает раздачу.
#
# Без опроса: logcat сам отбирает нужную строку (-e), оболочка спит, пока
# очки не подключат. Строка ConnectivityService "[N ETHERNET] ... CONNECTING
# to CONNECTED" — момент, когда Android поднял сеть на интерфейсе очков.
#
#   tetherwatch.sh start | stop

MODDIR=${0%/*}
PIDFILE=/data/adb/cast_cancel.tetherwatch.pid

stop() {
    OLD=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$OLD" ] && [ -d "/proc/$OLD" ]; then
        # сначала logcat-потомки, потом сам наблюдатель
        for p in $(ps -A -o PID,PPID | awk -v pp="$OLD" '$2 == pp {print $1}'); do kill -9 "$p" 2>/dev/null; done
        kill -9 "$OLD" 2>/dev/null
    fi
    rm -f "$PIDFILE"
}

case "$1" in
    stop) stop; exit 0 ;;
esac

stop
echo $$ > "$PIDFILE"

# Очки уже были подключены, когда наблюдатель стартовал.
ls /sys/class/net 2>/dev/null | grep -q '^eth' && sh "$MODDIR/tether.sh"

logcat -b main -T "$(date '+%m-%d %H:%M:%S.000')" -s ConnectivityService:D \
       -e 'ETHERNET\] EVENT_NETWORK_INFO_CHANGED, going from CONNECTING to CONNECTED' 2>/dev/null |
while IFS= read -r line; do
    case "$line" in
        *'to CONNECTED'*) sh "$MODDIR/tether.sh" ;;
    esac
done
