#!/bin/sh
# Reserva margen superior e inferior para los iconos del escritorio en el monitor que lleva IslaUI,
# evitando que se encimen con la barra superior o el dock (incluso con auto-ocultamiento).
# Crea un overlay por enlaces del paquete del sistema y parchea solo contents/ui/main.qml.
# Uso: margen-escritorio.sh poner | reparar | quitar
set -u

ID=org.kde.desktopcontainment
data="${XDG_DATA_HOME:-$HOME/.local/share}"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
OV="$data/plasma/plasmoids/$ID"
DROPIN_DIR="$cfg/systemd/user/plasma-plasmashell.service.d"
DROPIN="$DROPIN_DIR/20-islaui-margen.conf"
SELF="$data/plasma/plasmoids/org.local.dynamicisland/contents/scripts/margen-escritorio.sh"

sistema() {
    old_ifs=$IFS
    IFS=:
    for d in ${ISLAUI_SYSTEM_PKG:-/usr/share:/usr/local/share:${XDG_DATA_DIRS:-}}; do
        if [ -f "$d/plasma/plasmoids/$ID/contents/ui/main.qml" ]; then
            IFS=$old_ifs
            printf '%s\n' "$d/plasma/plasmoids/$ID"
            return 0
        fi
    done
    IFS=$old_ifs
    return 1
}

sello() {
    cksum "$1/contents/ui/main.qml" 2>/dev/null | awk '{print $1 ":" $2}'
}

nuestro() {
    [ -f "$OV/.islaui" ]
}

armar() {
    sys="$1"
    if [ -e "$OV" ] && ! nuestro; then
        echo "Ya existe $OV y no es de IslaUI. No lo toco."
        return 0
    fi
    rm -rf "${OV:?}"
    mkdir -p "$OV"
    # KPackage (KF6) rechaza enlaces simbólicos hacia fuera del paquete ("Path traversal")
    cp -rL "$sys/." "$OV/" || { rm -rf "${OV:?}"; return 1; }

    python3 - "$OV/contents/ui/main.qml" << 'PY' || { rm -rf "${OV:?}"; return 1; }
import pathlib, re, sys

p = pathlib.Path(sys.argv[1])
src = p.read_text(encoding="utf-8")

if "_hasIsla" in src:
    sys.exit(0)

helper = """        readonly property bool _hasIsla: {
            if (!root.isContainment || !Plasmoid.applets) return false
            for (var i = 0; i < Plasmoid.applets.length; i++) {
                var a = Plasmoid.applets[i]
                if (a && (a.pluginName === "org.local.dynamicisland"
                    || (a.pluginMetaData && a.pluginMetaData.pluginId === "org.local.dynamicisland")))
                    return true
            }
            return false
        }
        readonly property real _extraTop: (_hasIsla && root.availableScreenRect && root.availableScreenRect.height > 200)
            ? Math.max(0, 48 - root.availableScreenRect.y) : 0
        readonly property real _extraBottom: (_hasIsla && root.availableScreenRect && root.availableScreenRect.height > 200 && parent)
            ? Math.max(0, 84 - Math.max(0, parent.height - root.availableScreenRect.y - root.availableScreenRect.height)) : 0

"""

m_drop = re.search(r'(fullRepresentation:\s*FolderViewDropArea\s*\{\s*\n\s*id:\s*dropArea\s*\n)', src)
if not m_drop:
    sys.exit("No se encontró FolderViewDropArea en main.qml")
src = src[:m_drop.end()] + "\n" + helper + src[m_drop.end():]

src, n_top = re.subn(
    r'(topMargin:\s*)\(\s*root\.isContainment\s*&&\s*root\.availableScreenRect\s*\)\s*\?\s*root\.availableScreenRect\.y\s*:\s*0',
    r'\1((root.isContainment && root.availableScreenRect) ? root.availableScreenRect.y : 0) + _extraTop',
    src,
    count=1,
)
src, n_bot = re.subn(
    r'(bottomMargin:\s*)\(\s*root\.isContainment\s*&&\s*root\.availableScreenRect\s*&&\s*parent\s*\)\s*\n(\s*)\?\s*\(parent\.height\s*-\s*root\.availableScreenRect\.y\s*-\s*root\.availableScreenRect\.height\)\s*:\s*0',
    r'\1((root.isContainment && root.availableScreenRect && parent)\n\2? (parent.height - root.availableScreenRect.y - root.availableScreenRect.height) : 0) + _extraBottom',
    src,
    count=1,
)
src, n_lock = re.subn(
    r'relayoutLock:\s*width\s*!==\s*root\.availableScreenRect\.width\s*\|\|\s*height\s*!==\s*root\.availableScreenRect\.height',
    r'relayoutLock: width !== root.availableScreenRect.width || height !== (root.availableScreenRect.height - dropArea._extraTop - dropArea._extraBottom)',
    src,
    count=1,
)
if n_top != 1 or n_bot != 1 or n_lock != 1:
    sys.exit(f"Patrón inesperado en desktopcontainment (top={n_top}, bot={n_bot}, lock={n_lock})")

p.write_text(src, encoding="utf-8")
PY

    : > "$OV/.islaui"
    sello "$sys" > "$OV/.islaui-sello"
}

quitar() {
    nuestro && rm -rf "${OV:?}"
    rm -f "$DROPIN"
    rmdir "$DROPIN_DIR" 2>/dev/null || true
    systemctl --user daemon-reload 2>/dev/null || true
}

case "${1:-}" in
poner)
    sys=$(sistema) || { echo "No encuentro $ID en el sistema."; exit 0; }
    armar "$sys" || exit 1
    mkdir -p "$DROPIN_DIR"
    printf '[Service]\nExecStartPre=-/bin/sh "%s" reparar\n' "$SELF" > "$DROPIN"
    systemctl --user daemon-reload 2>/dev/null || true
    ;;
reparar)
    sys=$(sistema) || { nuestro && rm -rf "${OV:?}"; exit 0; }
    [ -e "$OV" ] && ! nuestro && exit 0
    if [ ! -f "$OV/.islaui-sello" ] || [ "$(cat "$OV/.islaui-sello" 2>/dev/null)" != "$(sello "$sys")" ]; then
        armar "$sys" || true
    fi
    ;;
quitar)
    quitar
    ;;
*)
    echo "Uso: margen-escritorio.sh poner|reparar|quitar"
    exit 1
    ;;
esac
