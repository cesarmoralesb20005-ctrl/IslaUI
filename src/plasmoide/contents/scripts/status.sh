#!/bin/sh
# respuestas en inglés (con nmcli en español llegaba "sí" / "conectado" y no se reconocía)
export LC_ALL=C.UTF-8 LANGUAGE=C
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
echo "ssid=$(timeout 3 nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes' | head -n1 | cut -d: -f2-)"
echo "ehw=${ehw:-0}"
echo "est=$([ -n "$econn" ] && echo connected || echo disconnected)"
echo "eth=$edev"
echo "ename=$ename"
echo "netprimary=$netprimary"
echo "bt=$(timeout 2 bluetoothctl show 2>/dev/null | grep -c 'Powered: yes')"
echo "btn=$(timeout 2 bluetoothctl devices Connected 2>/dev/null | grep -c '^Device')"
echo "btnames=$(timeout 2 bluetoothctl devices Connected 2>/dev/null | sed -n 's/^Device [^ ]* //p' | paste -sd, - | sed 's/,/, /g')"
echo "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)"
echo "bri=$(brightnessctl -m 2>/dev/null | head -n1 | cut -d, -f4 | tr -d '%')"
echo "bat=$(cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n1)"
echo "bats=$(cat /sys/class/power_supply/BAT*/status 2>/dev/null | head -n1)"
echo "caff=$(pgrep -f 'who=DynamicIsland' >/dev/null 2>&1 && echo 1 || echo 0)"
echo "prof=$(sh "$(dirname "$0")/perfil.sh" get)"
for d in /sys/class/leds/*kbd_backlight*; do
  [ -r "$d/brightness" ] && { echo "kbd=$(cat "$d/brightness")/$(cat "$d/max_brightness")"; break; }
done
