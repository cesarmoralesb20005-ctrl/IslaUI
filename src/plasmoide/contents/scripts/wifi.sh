#!/bin/bash
# Gestión de red (Wi-Fi y Ethernet) para el centro de control.
# Uso: wifi.sh list | eth-list | rescan | connect <ssid> [clave] | disconnect | forget <ssid> | eth-up <dev> | eth-down <dev>
export LC_ALL=C.UTF-8 LANGUAGE=C
print_eth() {
    while IFS=: read -r dev type state; do
        [ "$type" = "ethernet" ] && [ "$state" != "unmanaged" ] && [ -n "$dev" ] || continue
        info=$(nmcli -t -f GENERAL.STATE,GENERAL.CONNECTION,GENERAL.HWADDR,WIRED-PROPERTIES.CARRIER,CAPABILITIES.SPEED,IP4.ADDRESS device show "$dev" 2>/dev/null)
        st=""; conn=""; mac=""; carrier="0"; speed=""; ip4=""
        while IFS= read -r l; do
            k="${l%%:*}"; v="${l#*:}"
            case "$k" in
                GENERAL.STATE) [[ "$v" == 100* ]] && st="1" || st="0" ;;
                GENERAL.CONNECTION) conn="${v//\\:/:}"; [ "$conn" = "--" ] && conn="" ;;
                GENERAL.HWADDR) mac="${v//\\:/:}" ;;
                WIRED-PROPERTIES.CARRIER) [ "$v" = "on" ] && carrier="1" ;;
                CAPABILITIES.SPEED) speed="$v" ;;
                IP4.ADDRESS*) [ -z "$ip4" ] && ip4="${v%%/*}" ;;
            esac
        done <<< "$info"
        echo "E|$dev|${st:-0}|$carrier|$speed|$ip4|$mac|$conn"
    done < <(nmcli -t -f DEVICE,TYPE,STATE dev 2>/dev/null)
}
cmd="$1"; shift
case "$cmd" in
eth-list)
    print_eth
    ;;
list)
    # E|dev|conectada|carrier|velocidad|ip4|mac|conexion
    print_eth

    # K|nombre            -> conexiones guardadas
    # N|activa|señal|seguridad|ssid
    nmcli -t -f NAME,TYPE connection show 2>/dev/null | while IFS= read -r l; do
        t="${l##*:}"; n="${l%:*}"
        [ "$t" = "802-11-wireless" ] && echo "K|${n//\\:/:}"
    done
    declare -A best act sec
    while IFS= read -r l; do
        # IN-USE:SIGNAL:SECURITY:SSID (el SSID puede contener ":")
        IFS=: read -r inuse signal security ssid <<< "$l"
        ssid="${ssid//\\:/:}"
        [ -n "$ssid" ] || continue
        [ "$inuse" = "*" ] && act["$ssid"]=1
        if [ -z "${best[$ssid]}" ] || [ "${signal:-0}" -gt "${best[$ssid]}" ] 2>/dev/null; then
            best["$ssid"]="${signal:-0}"; sec["$ssid"]="$security"
        fi
    done < <(nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID dev wifi list 2>/dev/null)
    for s in "${!best[@]}"; do
        echo "N|${act[$s]:-0}|${best[$s]}|${sec[$s]}|$s"
    done
    ;;
rescan)
    nmcli dev wifi rescan 2>/dev/null
    ;;
connect)
    ssid="$1"; pw="$2"
    if [ -n "$pw" ]; then
        timeout 30 nmcli dev wifi connect "$ssid" password "$pw" 2>&1
    else
        timeout 30 nmcli dev wifi connect "$ssid" 2>&1
    fi
    ;;
disconnect)
    dev=$(nmcli -t -f DEVICE,TYPE dev 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}')
    [ -n "$dev" ] && nmcli dev disconnect "$dev" 2>&1
    ;;
eth-up)
    dev="$1"
    [ -n "$dev" ] && timeout 15 nmcli -w 2 dev connect "$dev" 2>&1
    ;;
eth-down)
    dev="$1"
    [ -n "$dev" ] && timeout 15 nmcli -w 2 dev disconnect "$dev" 2>&1
    ;;
forget)
    nmcli connection delete id "$1" 2>&1
    ;;
esac
