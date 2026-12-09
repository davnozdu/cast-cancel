#!/system/bin/sh
# Держит xbulk-phone: сторону телефона у USB-туннеля очков (xreal-xbulk).
# Демон ничего не делает, пока очки не включат туннель («USB Tunnel» в их настройках):
# тогда он берёт их служебный USB-интерфейс (root, без диалогов), пускает интернет
# приложений очков через телефон и обслуживает XREAL Stream. Без туннеля всё идёт
# по старой раздаче. Перезапускается, если упадёт.
MODDIR=${0%/*}
LOG=/data/adb/xbulk-phone.log
PIDFILE=/data/adb/xbulk-phone.pid
case "$1" in
    stop)
        [ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE")" 2>/dev/null
        pkill -f "$MODDIR/xbulk-phone" 2>/dev/null
        rm -f "$PIDFILE"
        exit 0 ;;
esac
echo $$ > "$PIDFILE"
# Демон сам держит USB очков, поэтому XREAL Stream не нужно спрашивать о USB при каждом
# подключении (системный диалог «Открыть XREAL Stream?»): отключаем у него этот обработчик.
# uninstall.sh включает его обратно.
pm disable org.xrealstream/org.xrealstream.UsbAttachActivity >/dev/null 2>&1
while [ -f "$PIDFILE" ] && [ "$(cat "$PIDFILE" 2>/dev/null)" = "$$" ]; do
    [ -f "$LOG" ] && [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 262144 ] && tail -n 500 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
    "$MODDIR/xbulk-phone" >> "$LOG" 2>&1
    sleep 2
done
