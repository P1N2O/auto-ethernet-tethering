SKIPMOUNT=1

ui_print "- Installing Auto Ethernet Tethering..."
set_perm "$MODPATH/service.sh"      0 0 0755
set_perm "$MODPATH/uninstall.sh"    0 0 0755
set_perm "$MODPATH/tether.dex"      0 0 0644
ui_print "- Installed. Reboot to activate."