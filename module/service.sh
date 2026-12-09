#!/system/bin/sh
# late_start service: система уже подгрузилась, dumpsys и input отвечают.

MODDIR=${0%/*}

# USB-туннель очков: USB-хост работает и до полной загрузки, запускаем сразу.
setsid sh "$MODDIR/xbulk.sh" >/dev/null 2>&1 &

# Ждём полной загрузки: без неё dumpsys отдаёт пустоту, а input падает.
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 120 ]; do
    sleep 2
    i=$((i + 1))
done

sleep 3
# setsid — своя сессия: иначе дочерние logcat получают SIGHUP, когда уходит
# оболочка, поднявшая сервис, и демон остаётся без обработчиков.
setsid sh "$MODDIR/castcancel.sh" >/dev/null 2>&1 &
sleep 3
if pgrep -f castcancel.sh >/dev/null 2>&1; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') демон запущен" >> /data/adb/cast_cancel.log
else
    echo "$(date '+%Y-%m-%d %H:%M:%S') ОШИБКА: демон не поднялся" >> /data/adb/cast_cancel.log
fi
