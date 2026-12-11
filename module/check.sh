#!/system/bin/sh
# Одна проверка: если на экране системный диалог «подключить как внешний
# дисплей» — нажать BACK (это и есть Cancel) и записать это в лог.
#
# Отдельным файлом, а не функцией: обработчики logcat запускаются через
# `sh -c`, а функции родительского скрипта туда не видны.

PATTERN='mCurrentFocus=Window\{[a-f0-9]+ u0 com\.android\.systemui\}'
LOG=/data/adb/cast_cancel.log

# --only-if-link: не дёргать dumpsys, когда DisplayPort не подключён.
if [ "$1" = "--only-if-link" ]; then
    link=no
    for f in /sys/class/drm/card*-DP-*/status; do
        [ -f "$f" ] && [ "$(cat "$f" 2>/dev/null)" = "connected" ] && link=yes
    done
    [ "$link" = yes ] || exit 1
fi

if dumpsys window 2>/dev/null | grep -qE "$PATTERN"; then
    input keyevent 4
    echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) диалог закрыт Cancel/BACK" >> "$LOG"
    if [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 131072 ]; then
        tail -c 65536 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
    fi
    exit 0
fi

# Код возврата — часть контракта с castcancel.sh: 0 = нажали, 1 = диалога нет.
# По нему серия проверок после вставки прерывается сразу после нажатия, а не
# молотит dumpsys ещё двадцать раз.
exit 1
