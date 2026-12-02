# Выполняется менеджером (Magisk/KernelSU) при установке zip.
set_perm_recursive "$MODPATH" 0 0 0755 0644
for f in "$MODPATH"/*.sh; do set_perm "$f" 0 0 0755; done
[ -f /data/adb/cast_cancel.conf ] || echo "AUTO_TETHER=1" > /data/adb/cast_cancel.conf
. /data/adb/cast_cancel.conf
ui_print "- Автораздача по Ethernet: $([ "$AUTO_TETHER" = 1 ] && echo включена || echo выключена)"
ui_print "  (кнопка «Действие» модуля переключает её)"
