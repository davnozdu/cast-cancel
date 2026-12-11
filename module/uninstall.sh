#!/system/bin/sh
# Снимаем демона при удалении модуля: иначе он останется жить до перезагрузки.

PIDFILE=/data/adb/cast_cancel.pid
if [ -f "$PIDFILE" ]; then
    OLD=$(cat "$PIDFILE" 2>/dev/null)
    [ -n "$OLD" ] && kill -9 "$OLD" 2>/dev/null
    rm -f "$PIDFILE"
fi
# Слушатель ядра убиваем до всего остального: без него цикл чтения событий
# получает EOF и обработчики не остаются сиротами.
pkill -f "/data/adb/modules/cast_cancel/usbevent" 2>/dev/null
sh /data/adb/modules/cast_cancel/tetherwatch.sh stop 2>/dev/null
sh /data/adb/modules/cast_cancel/xbulk.sh stop 2>/dev/null
pm enable org.xrealstream/org.xrealstream.UsbAttachActivity >/dev/null 2>&1
rm -f /data/adb/xbulk-phone.log /data/adb/xbulk-phone.log.tmp
rm -f /data/adb/cast_cancel.conf /data/adb/cast_cancel.tetherwatch.pid
rm -rf /data/adb/cast_cancel.tether.lock
rm -f /data/adb/modules/cast_cancel/disable
