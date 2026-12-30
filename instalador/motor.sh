#!/bin/bash
# Motor del instalador. Uso: motor.sh instalar <partes…> | motor.sh desinstalar
# Partes: isla apps desenfoque tema bloqueo marca chrome barra panel
export CMAKE_BUILD_PARALLEL_LEVEL="$(nproc 2>/dev/null || echo 2)"   # compilar con todos los núcleos
dir=$(cd "$(dirname "$0")/.." && pwd)
data="${XDG_DATA_HOME:-$HOME/.local/share}"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
id=org.local.dynamicisland
plasmoide="$data/plasma/plasmoids/$id"
log="$HOME/islaui-instalador.log"
exec > >(tee -a "$log") 2>&1

# sudo pide la contraseña dentro del instalador: viaja por una tubería privada, no se guarda
tmp=$(mktemp -d); trap 'rm -rf "${tmp:?}"' EXIT
mkfifo -m 600 "$tmp/clave"
cat > "$tmp/pedir" <<EOF
#!/bin/sh
echo "@@CLAVE $tmp/clave" >&2
IFS= read -r r < "$tmp/clave" || exit 1
case "\$r" in s*) printf '%s\\n' "\${r#s}" ;; *) exit 1 ;; esac
EOF
printf '#!/bin/sh\nexec /usr/bin/sudo -A "$@"\n' > "$tmp/sudo"
# actualización sin ventana del instalador: la contraseña la pide el diálogo del sistema
if [ -n "$ISLAUI_SILENCIOSO" ]; then
    printf '#!/bin/sh\nexec kdialog --title IslaUI --password "Para actualizar IslaUI hace falta tu contraseña"\n' > "$tmp/pedir"
fi
chmod +x "$tmp/pedir" "$tmp/sudo"
export SUDO_ASKPASS="$tmp/pedir" PATH="$tmp:$PATH"

n=0; total=1
paso() { n=$((n + 1)); echo "@@PASO $n $total $1"; }
fallo() { echo "@@ERROR $1"; exit 1; }
# al actualizar, un extra que falla no detiene lo demás: se avisa y se queda el anterior
flojo() { [ -n "$ISLAUI_SILENCIOSO" ] || fallo "$1"; ok=; echo "@@AVISO $1: sigue el anterior"; }
esperar_plasma() {
    local i
    for i in $(seq 60); do
        busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "1" >/dev/null 2>&1 && return 0
        sleep 1
    done
    return 1
}
# ¿la isla se ve de verdad? Toca este archivo cada 15 s solo cuando ya está dibujada
isla_viva() {
    local desde f i
    desde=$(date +%s); f="${XDG_CACHE_HOME:-$HOME/.cache}/islaui/latido"
    for i in $(seq "${1:-45}"); do
        [ "$(stat -c %Y "$f" 2>/dev/null || echo 0)" -lt "$desde" ] || return 0
        sleep 1
    done
    return 1
}
# al desinstalar nunca se deja a nadie sin escritorio: se comprueba y, si hace falta, se arregla
paneles() {
    busctl --user --json=short call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s 'print(panels().length)' 2>/dev/null \
        | sed -n 's/.*"data":\["\([0-9]*\).*/\1/p'
}
asegurar_escritorio() {
    local n
    esperar_plasma && n=$(paneles)
    if [ -z "$n" ]; then        # Plasma no levanta con esa configuración: escritorio de fábrica
        systemctl --user stop plasma-plasmashell
        mv "$cfg/plasma-org.kde.plasma.desktop-appletsrc" "$cfg/plasma-org.kde.plasma.desktop-appletsrc.fallida" 2>/dev/null
        systemctl --user reset-failed plasma-plasmashell 2>/dev/null
        systemctl --user start plasma-plasmashell
        esperar_plasma && n=$(paneles)
    fi
    if [ "$n" = 0 ]; then
        plasma 'var p = new Panel; p.location = "bottom"; p.height = 44;
["org.kde.plasma.kickoff", "org.kde.plasma.icontasks", "org.kde.plasma.marginsseparator",
 "org.kde.plasma.systemtray", "org.kde.plasma.digitalclock"].forEach(function (w) { p.addWidget(w) })'
        n=$(paneles)
    fi
    [ -n "$n" ] && [ "$n" != 0 ] || echo "@@AVISO No pude comprobar tu panel. Si ves la pantalla vacía, reinicia el equipo."
}
plasma() { busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "$1" >/dev/null; }

# huella de lo que se compila o copia en cada parte: al actualizar solo se repite lo que cambió
huella() {
    case "$1" in
    desenfoque) set -- src/plasmoide/contents/blur src/plasmoide/contents/scripts/instalar-desenfoque.sh ;;
    tema) set -- src/tema/barra src/tema/colores src/tema/estilo src/tema/gtk src/tema/iconos src/tema/iconos.py \
            src/tema/konsole src/tema/plasma src/tema/qml src/tema/isla.sh ;;
    marca) set -- src/tema/arranque src/tema/marca src/tema/fastfetch src/tema/isla.sh ;;
    bloqueo) set -- src/bloqueo ;;
    chrome) set -- src/tema/isla.sh ;;
    *) return 1 ;;
    esac
    (cd "$dir" && find "$@" -type f ! -name '*.pyc' | LC_ALL=C sort | xargs cat | cksum)
}
igual() { [ -n "$ISLAUI_SILENCIOSO" ] && h=$(huella "$1") && [ "$(cat "$data/islaui/huellas/$1" 2>/dev/null)" = "$h" ]; }
anotar() { h=$(huella "$1") && mkdir -p "$data/islaui/huellas" && printf '%s\n' "$h" > "$data/islaui/huellas/$1"; }

echo "=== IslaUI $(date) : $*"
accion=$1; shift
# «perfil:ligero» no es una parte: es el rendimiento elegido en el instalador
perfil=""
for a in "$@"; do shift; case "$a" in betterblur) ;; perfil:*) perfil=${a#perfil:} ;; *) set -- "$@" "$a" ;; esac; done
ajustes="$dir/src/plasmoide/contents/scripts/ajustes.py"
case "$accion" in
instalar)
    total=$#
    for parte in "$@"; do
        if igual "$parte"; then paso "Sin cambios, se deja como está ($parte)"; continue; fi
        ok=1
        case "$parte" in
        isla)
            paso "Dynamic Island: barra, dock y centro de control"
            [ -d "$plasmoide" ] && mv "$plasmoide" "$tmp/anterior"
            if ! kpackagetool6 -t Plasma/Applet -i "$dir/src/plasmoide"; then
                [ -d "$tmp/anterior" ] && { rm -rf "${plasmoide:?}"; mv "$tmp/anterior" "$plasmoide"; }
                fallo "No se pudo instalar Dynamic Island"
            fi
            # el indicador de volumen y brillo de Plasma saldría a la vez que el de la isla
            mkdir -p "$cfg/dynamic-island"
            [ -e "$cfg/dynamic-island/osd.antes" ] || kreadconfig6 --file plasmarc --group OSD --key Enabled > "$cfg/dynamic-island/osd.antes"
            kwriteconfig6 --notify --file plasmarc --group OSD --key Enabled false
            sh "$dir/src/plasmoide/contents/scripts/cargador.sh" poner || true
            sh "$dir/src/plasmoide/contents/scripts/margen-escritorio.sh" poner || true
            # Better Blur DX ya no se usa: quien lo tenía pasa al desenfoque de KDE
            sh "$plasmoide/contents/scripts/ventanas.sh" poner || echo "@@AVISO No se pudo poner la animación de ventanas: sigue la de Plasma"
            bash "$dir/src/tema/betterblur.sh" apagar || true
            rm -f "$data/islaui/betterblur.sh"
            sh "$dir/src/plasmoide/contents/scripts/rescate.sh" poner || echo "@@AVISO No se pudo activar el modo rescate"
            python3 -B "$plasmoide/contents/scripts/convertir.py" menu poner || echo "@@AVISO No se pudo poner «Convertir» en el clic derecho"
            sh "$plasmoide/contents/scripts/notas.sh" poner || echo "@@AVISO No se pudo añadir Notas"
            sh "$plasmoide/contents/scripts/musica.sh" poner || echo "@@AVISO No se pudo añadir Música"
            sh "$dir/src/plasmoide/contents/scripts/spotlight-atajo.sh" poner || echo "@@AVISO No se pudo poner Faro en lugar de KRunner"
            sh "$dir/src/plasmoide/contents/scripts/voz.sh" motor || echo "@@AVISO No se pudo preparar la voz del asistente"
            ;;
        apps)
            paso "Configuración y Archivos de Isla (se compila)"
            sh "$dir/src/apps/apps.sh" poner || echo "@@AVISO Configuración o Archivos de Isla no se pudieron instalar (detalles en el registro)"
            ;;
        desenfoque)
            paso "Desenfoque de cristal (se compila)"
            sh "$plasmoide/contents/scripts/instalar-desenfoque.sh" || flojo "No se pudo compilar el desenfoque"
            ;;
        tema)
            paso "Tema Isla para las aplicaciones (tarda un par de minutos)"
            if ! bash "$dir/src/tema/isla.sh" activar; then
                [ -n "$ISLAUI_SILENCIOSO" ] || fallo "No se pudo instalar el tema"
                ok=; echo "@@AVISO El tema no se actualizó (¿cancelaste la contraseña?): sigue el anterior"
            fi
            ;;
        marca)
            paso "Marca IslaUI y pantalla de inicio"
            bash "$dir/src/tema/isla.sh" marca || flojo "No se pudo aplicar la marca"
            ;;
        bloqueo)
            paso "Pantalla de bloqueo y menú de apagado"
            bash "$dir/src/bloqueo/bloqueo.sh" poner || { ok=; echo "@@AVISO No se pudo poner el bloqueo: sigue el de Plasma"; }
            ;;
        chrome)
            paso "Google Chrome con semáforo"
            bash "$dir/src/tema/isla.sh" chrome || ok=
            [ -n "$ok" ] || echo "@@AVISO Chrome no se cambió (¿estaba abierto?). Vuelve a ejecutar el instalador con Chrome cerrado."
            ;;
        barra)
            paso "Colocando la barra y el dock"
            mkdir -p "$cfg/dynamic-island"
            f="$cfg/plasma-org.kde.plasma.desktop-appletsrc"
            [ -e "$cfg/dynamic-island/appletsrc.antes" ] || { [ -e "$f" ] && cp "$f" "$cfg/dynamic-island/appletsrc.antes"; }
            systemctl --user reset-failed plasma-plasmashell 2>/dev/null
            systemctl --user restart plasma-plasmashell; esperar_plasma || fallo "Plasma no respondió"
            plasma "var ds=desktopsForActivity(currentActivity()); var hay=ds.concat(panels()).some(function(c){return c.widgets('$id').length>0}); if (!hay) (ds.filter(function(d){return d.screen===0})[0] || ds[0]).addWidget('$id')" || fallo "No se pudo añadir la barra"
            sh "$dir/src/plasmoide/contents/scripts/una-sola.sh" || true
            ;;
        panel)
            paso "Retirando el panel de Plasma (queda una copia)"
            # nunca se quita el panel sin haber visto la isla: nadie debe quedarse solo con el fondo
            if isla_viva; then
                plasma "panels().forEach(function(p){ p.remove() })" || fallo "No se pudo retirar el panel"
            else
                ok=; echo "@@AVISO La isla no llegó a mostrarse: se dejó tu panel de Plasma. Manda un reporte (Configuración de Isla → Sistema)."
            fi
            ;;
        esac
        [ -z "$ok" ] || anotar "$parte" || true
    done
    # lo instalado queda apuntado para las actualizaciones (colocar la barra y quitar el panel son de una sola vez)
    mkdir -p "$data/islaui"
    { cat "$data/islaui/partes" 2>/dev/null; printf '%s\n' "$@"; } | grep -vxE 'barra|panel|betterblur' | awk '!v[$0]++' > "$tmp/partes"
    cp "$tmp/partes" "$data/islaui/partes"
    [ -z "$perfil" ] || python3 -B "$ajustes" perfil "$perfil" >/dev/null || echo "@@AVISO No se pudo aplicar el perfil de rendimiento"
    systemctl --user reset-failed plasma-plasmashell 2>/dev/null
    systemctl --user restart plasma-plasmashell
    systemctl --user restart islaui-rescate.service 2>/dev/null || true
    ;;
desinstalar)
    total=3
    paso "Devolviendo tu tema anterior"
    sh "$dir/src/plasmoide/contents/scripts/rescate.sh" quitar || true     # antes de quitar nada
    python3 -B "$ajustes" perfil completo >/dev/null 2>&1 || true      # desenfoque y animaciones como estaban
    bash "$dir/src/tema/isla.sh" quitar || fallo "No se pudo quitar el tema"
    paso "Quitando Dynamic Island"
    bash "$dir/src/bloqueo/bloqueo.sh" quitar || true
    bash "$dir/src/tema/betterblur.sh" quitar || true
    if [ -e "$cfg/dynamic-island/osd.antes" ]; then
        antes=$(cat "$cfg/dynamic-island/osd.antes")
        if [ -n "$antes" ]; then kwriteconfig6 --notify --file plasmarc --group OSD --key Enabled "$antes"
        else kwriteconfig6 --notify --file plasmarc --group OSD --key Enabled --delete; fi
        rm -f "$cfg/dynamic-island/osd.antes"
    fi
    sh "$dir/src/plasmoide/contents/scripts/cargador.sh" quitar || true
    sh "$dir/src/plasmoide/contents/scripts/ventanas.sh" quitar || true
    sh "$dir/src/plasmoide/contents/scripts/margen-escritorio.sh" quitar || true
    sh "$dir/src/plasmoide/contents/scripts/spotlight-atajo.sh" quitar || true
    sh "$dir/src/plasmoide/contents/scripts/voz.sh" quitar || true
    python3 -B "$dir/src/plasmoide/contents/scripts/convertir.py" menu quitar || true
    sh "$dir/src/plasmoide/contents/scripts/notas.sh" quitar || true
    sh "$dir/src/plasmoide/contents/scripts/musica.sh" quitar || true
    sh "$dir/src/apps/apps.sh" quitar || true
    python3 -B "$dir/src/plasmoide/contents/scripts/regla-ventanas.py" quitar todo || true
    plasma "desktops().forEach(function(d){ d.widgets('$id').forEach(function(w){ w.remove() }) })" || true
    kpackagetool6 -t Plasma/Applet -r $id || true
    rm -rf "$data/dynamic-island/blur"
    rm -f "$data/applications/org.islaui.instalador.desktop"
    paso "Recuperando tu panel"
    rc="$cfg/plasma-org.kde.plasma.desktop-appletsrc"
    copia="$cfg/dynamic-island/appletsrc.antes"
    systemctl --user stop plasma-plasmashell
    if [ -e "$copia" ]; then
        # la copia solo sirve si tiene un panel y no lleva la isla; si no, dejaría el escritorio vacío
        if grep -qE '^plugin=org\.kde\.panel' "$copia" && ! grep -q "$id" "$copia"; then
            cp "$rc" "$cfg/dynamic-island/appletsrc.isla" 2>/dev/null
            cp "$copia" "$rc"
        fi
        mv "$copia" "$copia.usada"
    fi
    systemctl --user reset-failed plasma-plasmashell 2>/dev/null
    systemctl --user start plasma-plasmashell
    asegurar_escritorio
    ;;
*) fallo "Acción desconocida" ;;
esac
echo "@@LISTO"
