#!/system/bin/sh
# Кнопка «Действие» модуля в Magisk/KernelSU: переключает автоматическую
# раздачу интернета по Ethernet на очки.

MODDIR=${0%/*}
CONF=/data/adb/cast_cancel.conf

AUTO_TETHER=1
[ -f "$CONF" ] && . "$CONF"

if [ "$AUTO_TETHER" = 1 ]; then
    echo "AUTO_TETHER=0" > "$CONF"
    sh "$MODDIR/tetherwatch.sh" stop
    echo "Автораздача по Ethernet: ВЫКЛЮЧЕНА"
else
    echo "AUTO_TETHER=1" > "$CONF"
    setsid sh "$MODDIR/tetherwatch.sh" start >/dev/null 2>&1 < /dev/null &
    echo "Автораздача по Ethernet: ВКЛЮЧЕНА"
fi
