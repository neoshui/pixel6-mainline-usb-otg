#!/bin/sh
unset DBUS_SESSION_BUS_ADDRESS
unset SESSION_MANAGER
unset LD_LIBRARY_PATH
unset GBM_BACKENDS_PATH
export XDG_CURRENT_DESKTOP=XFCE
export XDG_SESSION_DESKTOP=xfce
export XDG_SESSION_TYPE=x11
export LANG=C.UTF-8
exec dbus-run-session -- startxfce4
