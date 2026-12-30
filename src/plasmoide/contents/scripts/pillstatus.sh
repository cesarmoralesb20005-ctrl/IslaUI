#!/bin/sh
# respuestas en inglés (con nmcli en español llegaba "sí" / "conectado" y no se reconocía)
export LC_ALL=C.UTF-8 LANGUAGE=C
# Estado ligero para los iconos de la píldora (wifi, ethernet, bluetooth, volumen, batería)
devs=$(timeout 2 nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev 2>/dev/null)
whw=$(printf '%s\n' "$devs" | awk -F: '$2=="wifi"{print 1; exit}')
ehw=$(printf '%s\n' "$devs" | awk -F: '$2=="ethernet" && $3!="unmanaged"{print 1; exit}')
econn=$(printf '%s\n' "$devs" | awk -F: '$2=="ethernet" && $3=="connected"{print $1; exit}')
ename=$(printf '%s\n' "$devs" | awk -F: '$2=="ethernet" && $3=="connected"{print $4; exit}' | sed 's/\\:/:/g')
edev=${econn:-$(printf '%s\n' "$devs" | awk -F: '$2=="ethernet" && $3!="unmanaged"{print $1; exit}')}
wst=$(printf '%s\n' "$devs" | awk -F: '$2=="wifi"{print $3; exit}')
defdev=$(ip -4 route show default 2>/dev/null | awk 'NR==1{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
deftype=$(printf '%s\n' "$devs" | awk -F: -v d="$defdev" '$1==d{print $2; exit}')
if [ "$deftype" = "ethernet" ] || [ "$deftype" = "wifi" ]; then
    netprimary=$deftype
elif [ -n "$econn" ] && [ "$wst" != "connected" ]; then
    netprimary=ethernet
elif [ "$wst" = "connected" ]; then
    netprimary=wifi
elif [ "${whw:-0}" = "1" ]; then
    netprimary=wifi
elif [ "${ehw:-0}" = "1" ]; then
    netprimary=ethernet
else
    netprimary=wifi
fi
echo "whw=${whw:-0}"
echo "wifi=$(timeout 2 nmcli -t radio wifi 2>/dev/null)"
echo "wst=$wst"
echo "ehw=${ehw:-0}"
echo "est=$([ -n "$econn" ] && echo connected || echo disconnected)"
echo "eth=$edev"
echo "ename=$ename"
echo "netprimary=$netprimary"
dbm=$(awk 'NR>2{gsub(/\./,"",$4);print $4;exit}' /proc/net/wireless 2>/dev/null)
echo "wdbm=$dbm"
if [ -z "$dbm" ]; then
    echo "wpct=$(timeout 2 nmcli -t -f IN-USE,SIGNAL dev wifi 2>/dev/null | grep '^\*' | head -n1 | cut -d: -f2)"
fi
echo "bt=$(timeout 2 bluetoothctl show 2>/dev/null | grep -c 'Powered: yes')"
echo "btn=$(timeout 2 bluetoothctl devices Connected 2>/dev/null | wc -l)"
[ "$1" = n ] || echo "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)"
echo "bat=$(cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n1)"
echo "bats=$(cat /sys/class/power_supply/BAT*/status 2>/dev/null | head -n1)"
echo "tt=$(upower -i "$(upower -e 2>/dev/null | grep -i bat | head -n1)" 2>/dev/null | grep -E 'time to (empty|full)' | head -n1 | sed 's/^ *//')"
p=$(busctl --system get-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles ActiveProfile 2>/dev/null | cut -d'"' -f2)
[ -n "$p" ] || p=$(busctl --system get-property net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles ActiveProfile 2>/dev/null | cut -d'"' -f2)
[ -n "$p" ] || p=$(timeout 4 powerprofilesctl get 2>/dev/null)
echo "prof=$p"
si=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null)
echo "sink=$(echo "$si" | grep -m1 'node.description' | cut -d'"' -f2)"
echo "sinkbt=$(echo "$si" | grep -c -E 'bluez|device.api = "bluez5"')"
h=$(hostnamectl --pretty 2>/dev/null); [ -n "$h" ] || h=$(hostname 2>/dev/null)
echo "host=$h"
