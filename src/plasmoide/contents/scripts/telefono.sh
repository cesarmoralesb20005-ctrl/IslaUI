#!/bin/sh
# Enviar al teléfono con KDE Connect:
#   telefono.sh lista | enviar <id> <nombre> <archivo>... | enviar-texto <id> <nombre> <archivo-texto> | pegar | limpiar <archivo>...

clip_dir() {
    base="${XDG_RUNTIME_DIR:-}"
    if [ -n "$base" ] && [ -d "$base" ] && [ -O "$base" ] && [ ! -L "$base" ]; then
        d="$base/islaui-drop"
    else
        d="${XDG_CACHE_HOME:-$HOME/.cache}/islaui/drop-clip"
    fi
    [ ! -L "$d" ] || return 1
    (umask 077 && mkdir -p "$d" && chmod 700 "$d") || return 1
    [ -d "$d" ] && [ -O "$d" ] && [ ! -L "$d" ] || return 1
    printf '%s\n' "$d"
}

clip_clean() {
    cache=$(clip_dir) || return 0
    c_real=$(realpath -e "$cache" 2>/dev/null) || return 0
    for r in "$@"; do
        [ -n "$r" ] || continue
        case "$r" in file://*) r=${r#file://} ;; esac
        r_real=$(realpath -e "$r" 2>/dev/null) || continue
        case "$r_real" in
            "$c_real"/*) [ -f "$r_real" ] && [ ! -L "$r_real" ] && rm -f -- "$r_real" ;;
        esac
    done
}

case "${1:-}" in
limpiar)
    shift
    clip_clean "$@"
    exit 0
    ;;
pegar)
    umask 077
    cache=$(clip_dir) || { echo "@vacio"; exit 0; }
    find "$cache" -maxdepth 1 -type f -mmin +60 -delete 2>/dev/null || true

    mode=""
    if [ -n "${WAYLAND_DISPLAY:-}" ]; then
        if command -v wl-paste >/dev/null 2>&1; then
            mode="wayland"
        elif [ -n "${DISPLAY:-}" ] && [ "${XDG_SESSION_TYPE:-}" != "wayland" ] && command -v xclip >/dev/null 2>&1; then
            mode="xclip"
        elif [ -n "${DISPLAY:-}" ] && [ "${XDG_SESSION_TYPE:-}" != "wayland" ] && command -v xsel >/dev/null 2>&1; then
            mode="xsel"
        else
            echo "@sinclip|wayland"
            exit 0
        fi
    elif [ -n "${DISPLAY:-}" ]; then
        if command -v xclip >/dev/null 2>&1; then
            mode="xclip"
        elif command -v xsel >/dev/null 2>&1; then
            mode="xsel"
        else
            echo "@sinclip|x11"
            exit 0
        fi
    else
        echo "@sinclip|wayland"
        exit 0
    fi

    clip_list_types() {
        case "$mode" in
            wayland) wl-paste --list-types 2>/dev/null || true ;;
            xclip) xclip -selection clipboard -t TARGETS -o 2>/dev/null || true ;;
        esac
    }
    clip_read_raw() {
        mime=$1
        case "$mode" in
            wayland) wl-paste --type "$mime" ;;
            xclip) xclip -selection clipboard -t "$mime" -o ;;
        esac
    }
    clip_read_text() {
        mime=$1
        case "$mode" in
            wayland) wl-paste --no-newline --type "$mime" ;;
            xclip) xclip -selection clipboard -t "$mime" -o ;;
        esac
    }

    if [ "$mode" = "xsel" ]; then
        out=$(mktemp "$cache/clip-XXXXXX.txt") || { echo "@vacio"; exit 0; }
        chmod 600 "$out" 2>/dev/null || true
        if xsel -ob > "$out" 2>/dev/null && [ -s "$out" ]; then
            preview=$(tr '\r\n\t' '   ' < "$out" | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-46)
            printf 'T|%s|%s\n' "$out" "$preview"
            exit 0
        fi
        rm -f -- "$out"
        echo "@vacio"
        exit 0
    fi

    types=$(clip_list_types)
    if [ -z "$types" ]; then
        echo "@vacio"
        exit 0
    fi

    # Ignorar entradas marcadas por gestores de contraseñas (p. ej. x-kde-passwordManagerHint=secret)
    hint_mime=$(printf '%s\n' "$types" | grep -iEx '(application/)?x-kde-passwordmanagerhint' | head -n1 || true)
    if [ -n "$hint_mime" ]; then
        hint_val=$(clip_read_text "$hint_mime" 2>/dev/null | tr -d '\0\r\n ' | tr '[:upper:]' '[:lower:]' || true)
        if [ "$hint_val" != "public" ]; then
            echo "@secreto"
            exit 0
        fi
    fi

    # 1) Archivos copiados desde un gestor de archivos (text/uri-list)
    if printf '%s\n' "$types" | grep -qx "text/uri-list"; then
        uris=$(clip_read_text "text/uri-list" 2>/dev/null | tr -d '\r' | grep -v '^#' | grep -v '^$' || true)
        if [ -n "$uris" ]; then
            ufile=$(mktemp "$cache/uris-XXXXXX") || { echo "@vacio"; exit 0; }
            chmod 600 "$ufile" 2>/dev/null || true
            printf '%s\n' "$uris" | while IFS= read -r u; do
                case "$u" in file://*) printf 'F|%s\n' "$u" ;; esac
            done > "$ufile"
            if [ -s "$ufile" ]; then
                cat "$ufile"
                rm -f -- "$ufile"
                exit 0
            fi
            rm -f -- "$ufile"
        fi
    fi

    # 2) Imagen o captura en el portapapeles
    img_mime=""
    img_ext=""
    if printf '%s\n' "$types" | grep -qx "image/png"; then img_mime="image/png"; img_ext="png"
    elif printf '%s\n' "$types" | grep -qx "image/jpeg"; then img_mime="image/jpeg"; img_ext="jpg"
    elif printf '%s\n' "$types" | grep -qx "image/webp"; then img_mime="image/webp"; img_ext="webp"
    fi
    if [ -n "$img_mime" ]; then
        out=$(mktemp "$cache/clip-XXXXXX.$img_ext") || { echo "@vacio"; exit 0; }
        chmod 600 "$out" 2>/dev/null || true
        if clip_read_raw "$img_mime" > "$out" 2>/dev/null && [ -s "$out" ]; then
            printf 'I|file://%s|%s\n' "$out" "$out"
            exit 0
        fi
        rm -f -- "$out"
    fi

    # 3) Texto plano o enlace
    txt_mime=""
    for cand in "text/plain;charset=utf-8" "UTF8_STRING" "text/plain" "STRING"; do
        if printf '%s\n' "$types" | grep -qx "$cand"; then
            txt_mime="$cand"
            break
        fi
    done
    if [ -n "$txt_mime" ]; then
        out=$(mktemp "$cache/clip-XXXXXX.txt") || { echo "@vacio"; exit 0; }
        chmod 600 "$out" 2>/dev/null || true
        if clip_read_text "$txt_mime" > "$out" 2>/dev/null && [ -s "$out" ]; then
            preview=$(tr '\r\n\t' '   ' < "$out" | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-46)
            printf 'T|%s|%s\n' "$out" "$preview"
            exit 0
        fi
        rm -f -- "$out"
    fi

    echo "@vacio"
    exit 0
    ;;
esac

if ! command -v kdeconnect-cli >/dev/null 2>&1; then echo "@falta"; exit 0; fi
case "${1:-}" in
lista) kdeconnect-cli -a --id-name-only 2>/dev/null ;;
enviar)
    id=$2; nombre=$3; shift 3; n=0
    # si el equipo se desconectó mientras tanto, no se da por enviado
    if kdeconnect-cli -a --id-only 2>/dev/null | grep -qxF -- "$id"; then
        for f in "$@"; do kdeconnect-cli -d "$id" --share "$f" >/dev/null 2>&1 && n=$((n + 1)); done
    fi
    if [ "$n" -eq "$#" ] && [ "$n" -gt 0 ]; then echo "@ok $n"
    else echo "@fallo $n $#"; notify-send -a IslaUI -i smartphone "No se pudo enviar a $nombre" "$n de $# archivo(s)"; fi ;;
enviar-texto)
    id=$2; nombre=$3; ruta=$4; ok=0
    if [ -r "$ruta" ] && kdeconnect-cli -a --id-only 2>/dev/null | grep -qxF -- "$id"; then
        txt=$(cat "$ruta")
        if [ -n "$txt" ] && kdeconnect-cli -d "$id" --share-text "$txt" >/dev/null 2>&1; then
            ok=1
        fi
    fi
    clip_clean "$ruta"
    if [ "$ok" -eq 1 ]; then echo "@ok 1"
    else echo "@fallo 0 1"; notify-send -a IslaUI -i smartphone "No se pudo enviar a $nombre" "No se pudo enviar el texto"; fi ;;
esac
