#!/system/bin/sh
# Кнопка «Действие» модуля в Magisk/KernelSU: спрашивает кнопками громкости,
# включать ли автоматическую раздачу интернета по Ethernet на очки.

MODDIR=${0%/*}
CONF=/data/adb/cast_cancel.conf

AUTO_TETHER=1
[ -f "$CONF" ] && . "$CONF"

# 0 — громкость вверх, 1 — вниз, 2 — никто не нажал за 20 с.
volume_key() {
    end=$(( $(date +%s) + 20 ))
    while [ "$(date +%s)" -lt "$end" ]; do
        ev=$(timeout 1 getevent -lqc 1 2>/dev/null)
        case "$ev" in
            *KEY_VOLUMEUP*DOWN*) return 0 ;;
            *KEY_VOLUMEDOWN*DOWN*) return 1 ;;
        esac
    done
    return 2
}

echo "Раздача интернета по Ethernet, когда туннеля нет"
echo "Сейчас: $([ "$AUTO_TETHER" = 1 ] && echo ВКЛЮЧЕНА || echo ВЫКЛЮЧЕНА)"
echo ""
echo "Громкость ВВЕРХ  — включать (при включённом туннеле раздача пропускается)"
echo "Громкость ВНИЗ   — не включать совсем"
echo "(20 с без нажатия — оставить как есть)"
echo ""

volume_key
case $? in
    0) AUTO_TETHER=1 ;;
    1) AUTO_TETHER=0 ;;
    *) echo "Нажатия не было — без изменений." ;;
esac
echo "AUTO_TETHER=$AUTO_TETHER" > "$CONF"

if [ "$AUTO_TETHER" = 1 ]; then
    # Наблюдатель за Ethernet живёт только при подключённых очках: в простое
    # демон не читает логи, он ждёт событие ядра. Нет очков — наблюдатель
    # поднимется сам при вставке.
    glasses=
    for d in /sys/bus/usb/devices/*/; do
        [ "$(cat "$d/idVendor" 2>/dev/null)" = 3318 ] && glasses=1 && break
    done
    if [ -n "$glasses" ]; then
        setsid sh "$MODDIR/tetherwatch.sh" start >/dev/null 2>&1 < /dev/null &
        sh "$MODDIR/tether.sh" >/dev/null 2>&1 &
    fi
    echo "Автораздача: ВКЛЮЧЕНА"
else
    sh "$MODDIR/tetherwatch.sh" stop
    echo "Автораздача: ВЫКЛЮЧЕНА"
fi
