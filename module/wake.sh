#!/system/bin/sh
# Будит экран, если очки воткнули при погашенном телефоне.
#
# Зачем: при погашенном экране телефон не отдаёт ни одного кадра (fps=0), а
# screen_off_timeout здесь 30 с. То есть вставка «в тёмный» телефон — это не
# медленный старт, а отсутствие старта: пока экран не зажжётся, DP-стек ничего
# не выводит.
#
# Будим только по факту вставки (событие UsbSelectionNotification), а не
# постоянно: иначе демон воевал бы с кнопкой питания.

BL=/sys/class/backlight/panel0-backlight/brightness
LOG=/data/adb/cast_cancel.log

b=$(cat "$BL" 2>/dev/null)
case "$b" in ''|*[!0-9]*) exit 0 ;; esac    # нет узла — не гадаем
[ "$b" -gt 0 ] && exit 0                    # экран уже горит

input keyevent 224 2>/dev/null              # KEYCODE_WAKEUP
echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) экран был погашен — разбудил" >> "$LOG"
