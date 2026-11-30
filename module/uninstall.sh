#!/system/bin/sh
# Снимаем демона при удалении модуля: иначе он останется жить до перезагрузки.

PIDFILE=/data/adb/cast_cancel.pid
if [ -f "$PIDFILE" ]; then
    OLD=$(cat "$PIDFILE" 2>/dev/null)
    [ -n "$OLD" ] && kill -9 "$OLD" 2>/dev/null
    rm -f "$PIDFILE"
fi
rm -f /data/adb/modules/cast_cancel/disable
