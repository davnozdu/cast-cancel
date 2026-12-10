#!/system/bin/sh
# Включает раздачу интернета по Ethernet на сеть очков — то же, что кнопка
# «Раздать» в настройках, только без нажатия.
#
# Настройка: /data/adb/cast_cancel.conf, строка AUTO_TETHER:
#   1 — включать, только когда у очков ВЫКЛЮЧЕН туннель (по умолчанию);
#   0 — не включать никогда;
#   2 — включать всегда (как было до v1.5).
# Переключается кнопкой «Действие» модуля (action.sh) в Magisk/KernelSU.
#
# Почему не всегда: при включённом «USB Tunnel» интернет очков идёт по служебному
# bulk-интерфейсу, раздача по Ethernet не нужна и греет именно очки — на NCM+TCP
# их процессор занят на 38/55 %, на туннеле 8/6 % (замеры xreal-xbulk).
#
# Как включаем: у Android нет shell-команды для Ethernet-раздачи, поэтому
# tether.dex через app_process зовёт системный сервис tethering напрямую
# (ITetheringConnector.startTethering, TETHERING_ETHERNET). Запуск от root —
# сервис пропускает uid 0 как привилегированный.

MODDIR=${0%/*}
CONF=/data/adb/cast_cancel.conf
LOG=/data/adb/cast_cancel.log
LOCK=/data/adb/cast_cancel.tether.lock

log() { echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) $*" >> "$LOG"; }

AUTO_TETHER=1
[ -f "$CONF" ] && . "$CONF"
[ "$AUTO_TETHER" = 1 ] || exit 0

# Событие приходит по разу на каждый интерфейс очков (их два: NCM и ECM),
# поэтому одновременно работает только одна попытка.
if ! mkdir "$LOCK" 2>/dev/null; then
    OLD=$(cat "$LOCK/pid" 2>/dev/null)
    [ -n "$OLD" ] && [ -d "/proc/$OLD" ] && exit 0
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

tethered() { dumpsys tethering 2>/dev/null | grep -qE 'eth[0-9]+ - TetheredState'; }

# Вызов по подключению USB приходит раньше, чем у очков поднимется сеть:
# ждём Ethernet-интерфейс до 15 с, нет — значит, подключили не очки.
w=0
until ls /sys/class/net 2>/dev/null | grep -q '^eth'; do
    [ $w -ge 15 ] && exit 0
    sleep 1
    w=$((w + 1))
done

# Туннель очков: их служебный интерфейс (класс ff/58/01) существует только пока в
# настройках очков включён «USB Tunnel». Появляется он вместе с подключением, но на
# секунду-две позже сети, поэтому смотрим трижды с шагом в секунду.
tunnel_up() {
    for d in /sys/bus/usb/devices/*:1.*/; do
        [ -e "$d" ] || continue
        [ "$(cat "$d/bInterfaceClass" 2>/dev/null)" = ff ] || continue
        [ "$(cat "$d/bInterfaceSubClass" 2>/dev/null)" = 58 ] || continue
        [ "$(cat "$d/bInterfaceProtocol" 2>/dev/null)" = 01 ] && return 0
    done
    return 1
}

if [ "$AUTO_TETHER" != 2 ]; then
    for w in 0 1 2; do
        if tunnel_up; then
            log "у очков включён туннель — раздача по Ethernet не нужна"
            exit 0
        fi
        [ "$w" = 2 ] || sleep 1
    done
fi

i=0
while [ $i -lt 5 ]; do
    tethered && exit 0
    out=$(CLASSPATH="$MODDIR/tether.dex" app_process / org.xreal.tether.Tether start 2>&1 | tail -1)
    sleep 1
    if tethered; then
        log "раздача по Ethernet включена ($out)"
        exit 0
    fi
    i=$((i + 1))
    sleep 1
done
log "ОШИБКА: раздача по Ethernet не включилась ($out)"
