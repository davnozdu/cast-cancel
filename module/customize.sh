# Выполняется менеджером (Magisk/KernelSU) при установке и обновлении zip.
set_perm_recursive "$MODPATH" 0 0 0755 0644
for f in "$MODPATH"/*.sh; do set_perm "$f" 0 0 0755; done
set_perm "$MODPATH/xbulk-phone" 0 0 0755
set_perm "$MODPATH/usbevent" 0 0 0755

CONF=/data/adb/cast_cancel.conf
AUTO_TETHER=1
[ -f "$CONF" ] && . "$CONF"

# Ждёт нажатия громкости: 0 — вверх, 1 — вниз, 2 — никто не нажал за 20 с.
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

ui_print " "
ui_print "  Включать раздачу интернета по Ethernet,"
ui_print "  когда туннеля на очках нет?"
ui_print " "
ui_print "  Громкость ВВЕРХ  — да, включать"
ui_print "  Громкость ВНИЗ   — нет"
ui_print "  (20 с без нажатия — оставить как есть:"
ui_print "   сейчас $([ "$AUTO_TETHER" = 1 ] && echo включено || echo выключено))"
ui_print " "
volume_key
case $? in
    0) AUTO_TETHER=1 ;;
    1) AUTO_TETHER=0 ;;
esac
echo "AUTO_TETHER=$AUTO_TETHER" > "$CONF"
ui_print "- Автораздача по Ethernet: $([ "$AUTO_TETHER" = 1 ] && echo ВКЛЮЧЕНА || echo ВЫКЛЮЧЕНА)"
ui_print "  Поменять потом: кнопка «Действие» у модуля."
