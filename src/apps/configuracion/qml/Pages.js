.pragma library
// Descripción de todas las páginas. Cada fila apunta al archivo/grupo/clave
// real de KDE Plasma 6 o a una acción especial definida en Sys.qml.

function sw(l, cfg, def, o) { return Object.assign({ t: "switch", l: l, cfg: cfg, def: def }, o || {}) }
function cb(l, cfg, opts, def, o) { return Object.assign({ t: "combo", l: l, cfg: cfg, opts: opts, def: def }, o || {}) }
function sl(l, cfg, min, max, step, def, unit, o) { return Object.assign({ t: "slider", l: l, cfg: cfg, min: min, max: max, step: step, def: def, unit: unit || "" }, o || {}) }
function sg(l, cfg, opts, def, o) { return Object.assign({ t: "seg", l: l, cfg: cfg, opts: opts, def: def }, o || {}) }
function fx(l, id, def, s) { return { t: "switch", l: l, s: s, cfg: ["kwinrc", "Plugins", id + "Enabled"], def: def, apply: "effect", effect: id } }
function kk(l, cfg) { return { t: "keys", l: l, cfg: cfg } }
function ln(l, kcm, s) { return { t: "link", l: l, kcm: kcm, s: s } }
function sp(t, l, name, o) { return Object.assign({ t: t, l: l, sp: name }, o || {}) }
function app(l, kind, cands, mimes) { return { t: "combo", l: l, sp: "defapp", kind: kind, cands: cands, mimes: mimes, optsFrom: "apps" } }

var K = function (g, k) { return ["kglobalshortcutsrc", g, k] }
var KS = function (svc, k) { return ["kglobalshortcutsrc", "services", svc, k] }
var minutes = [["1 min", 60], ["2 min", 120], ["5 min", 300], ["10 min", 600], ["15 min", 900], ["30 min", 1800], ["1 hora", 3600], ["Nunca", 0]]
var corners = [["Ninguna", "None"], ["Mostrar escritorio", "ShowDesktop"], ["Bloquear pantalla", "LockScreen"], ["KRunner", "KRunner"], ["Lanzador de aplicaciones", "ApplicationLauncher"], ["Actividades", "ActivityManager"]]
var lidActions = [["Suspender", 1], ["Hibernar", 2], ["Bloquear la pantalla", 32], ["Apagar la pantalla", 64], ["No hacer nada", 0]]

function pd(l, mode, grp, key, flag, onv, offv, def) {
    return cb(l, ["powerdevilrc", mode, grp, key], minutes, def, { zero: { key: flag, on: onv, off: offv }, apply: "pd" })
}

var nav = [
    { items: [["islaui", "IslaUI", "c-islaui"], ["islaupdate", "Actualizaciones de IslaUI", "c-islaupdate"]] },
    { items: [["wifi", "Wi‑Fi y red", "c-wifi"], ["bluetooth", "Bluetooth", "c-bluetooth"]] },
    { items: [["temas", "Colores y temas", "c-temas"], ["fondo", "Fondo de pantalla", "c-fondo"], ["efectos", "Efectos de escritorio", "c-efectos"]] },
    { items: [["comportamiento", "Comportamiento general", "c-comportamiento"], ["ventanas", "Gestión de ventanas", "c-ventanas"], ["escritorios", "Escritorios virtuales", "c-escritorios"], ["bordes", "Bordes de pantalla", "c-bordes"], ["actividades", "Actividades", "c-actividades"], ["busqueda", "Búsqueda", "c-busqueda"], ["atajos", "Atajos de teclado", "c-atajos"]] },
    { items: [["notificaciones", "Notificaciones", "c-notificaciones"], ["sonido", "Sonido", "c-sonido"], ["pantalla", "Pantalla y monitor", "c-pantalla"], ["energia", "Energía", "c-energia"], ["entrada", "Teclado, ratón y touchpad", "c-entrada"], ["impresoras", "Impresoras", "c-impresoras"], ["almacenamiento", "Almacenamiento extraíble", "c-almacenamiento"]] },
    { items: [["usuarios", "Usuarios", "c-usuarios"], ["bloqueo", "Pantalla de bloqueo", "c-bloqueo"], ["sesion", "Inicio de sesión", "c-sesion"], ["autoinicio", "Arranque automático", "c-autoinicio"], ["predeterminadas", "Aplicaciones predeterminadas", "c-predeterminadas"], ["accesibilidad", "Accesibilidad", "c-accesibilidad"]] },
    { items: [["acerca", "Acerca de este sistema", "c-acerca"], ["actualizaciones", "Actualizaciones de software", "c-actualizaciones"], ["servicios", "Servicios en segundo plano", "c-servicios"], ["todos", "Todos los ajustes", "c-todos"]] }
]

var pages = {
    islaupdate: { groups: [{ x: "IslaUpdate" }] },
    islaui: { desc: "Apariencia, dock, escritorio, Fotos, concentración e IslaStage de tu escritorio IslaUI.", groups: [{ x: "IslaPage" }] },

    wifi: { desc: "Conexiones Ethernet por cable, redes inalámbricas y VPN con NetworkManager.", groups: [
        { x: "WifiList" },
        { h: "Más opciones", rows: [ln("Conexiones, VPN y punto de acceso", "kcm_networkmanagement")] }] },

    bluetooth: { desc: "Empareja y conecta auriculares, teclados, ratones y teléfonos.", groups: [
        { x: "BluetoothList" },
        { h: "Opciones", rows: [
            cb("Al iniciar sesión", ["bluedevilglobalrc", "Global", "launchState"], [["Recordar el estado anterior", "remember"], ["Activar Bluetooth", "enable"], ["Desactivar Bluetooth", "disable"]], "remember"),
            ln("Ajustes avanzados de Bluetooth", "kcm_bluetooth")] }] },

    temas: { desc: "Tema global, esquema de color, acento, iconos, cursores y fuentes.", groups: [
        { h: "Tema global", x: "GlobalThemes" },
        { h: "Colores", rows: [
            sp("seg", "Apariencia", "colorMode", { opts: [["Claro", "light"], ["Oscuro", "dark"]] }),
            sp("combo", "Esquema de color", "colorScheme", { optsFrom: "schemes" }),
            { t: "accent", l: "Color de acento" },
            sw("Tomar el acento del fondo de pantalla", ["kdeglobals", "General", "accentColorFromWallpaper"], false, { apply: "global:0" })] },
        { h: "Estilo", rows: [
            cb("Estilo de aplicaciones", ["kdeglobals", "KDE", "widgetStyle"], null, "Breeze", { optsFrom: "styles", apply: "global:2" }),
            sp("combo", "Tema de Plasma", "plasmaTheme", { optsFrom: "plasmaThemes" }),
            sp("combo", "Iconos", "iconTheme", { optsFrom: "iconThemes" }),
            sp("combo", "Cursores", "cursorTheme", { optsFrom: "cursorThemes" }),
            cb("Tamaño del cursor", ["kcminputrc", "Mouse", "cursorSize"], [["24", 24], ["30", 30], ["36", 36], ["48", 48], ["72", 72]], 24, { apply: "cursor" }),
            cb("Bordes de las ventanas", ["kwinrc", "org.kde.kdecoration2", "BorderSize"], [["Ninguno", "None"], ["Sin laterales", "NoSides"], ["Diminutos", "Tiny"], ["Normales", "Normal"], ["Grandes", "Large"], ["Muy grandes", "VeryLarge"]], "Normal", { apply: "kwin", also: [["kwinrc", "org.kde.kdecoration2", "BorderSizeAuto", false]] }),
            sp("combo", "Pantalla de bienvenida", "splash", { opts: [["Brisa", "org.kde.breeze.desktop"], ["Ninguna", "None"]] }),
            ln("Decoraciones de ventana y botones", "kcm_kwindecoration")] },
        { h: "Fuentes", f: "Algunas aplicaciones abiertas necesitan reiniciarse para usar la nueva fuente.", rows: [
            sp("combo", "General", "font", { key: "font", optsFrom: "fonts" }),
            sp("slider", "Tamaño general", "fontSize", { key: "font", min: 7, max: 16, step: 0.5, unit: " pt" }),
            sp("combo", "Ancho fijo", "font", { key: "fixed", optsFrom: "monoFonts" }),
            sw("Suavizado", ["kdeglobals", "General", "XftAntialias"], true, { apply: "global:1" }),
            cb("Renderizado de subpíxeles", ["kdeglobals", "General", "XftSubPixel"], [["RGB", "rgb"], ["BGR", "bgr"], ["Vertical RGB", "vrgb"], ["Ninguno", "none"]], "rgb", { apply: "global:1" }),
            cb("Hinting", ["kdeglobals", "General", "XftHintStyle"], [["Ninguno", "hintnone"], ["Ligero", "hintslight"], ["Medio", "hintmedium"], ["Completo", "hintfull"]], "hintslight", { apply: "global:1" })] }] },

    fondo: { desc: "Imagen del escritorio y de la pantalla de bloqueo.", groups: [{ x: "Wallpapers" }] },

    efectos: { desc: "Desenfoque, animaciones y efectos del compositor KWin.", groups: [
        { h: "Desenfoque y transparencia", rows: [
            fx("Desenfoque", "blur", true, "Desenfoca lo que hay detrás de paneles, menús y ventanas translúcidas"),
            sl("Intensidad del desenfoque", ["kwinrc", "Effect-blur", "BlurStrength"], 1, 15, 1, 10, "", { apply: "fx", effect: "blur" }),
            sl("Ruido", ["kwinrc", "Effect-blur", "NoiseStrength"], 0, 14, 1, 5, "", { apply: "fx", effect: "blur" }),
            fx("Contraste de fondo", "contrast", true, "Aumenta la saturación detrás del vidrio"),
            sl("Opacidad de esta ventana", ["cristalsettingsrc", "General", "glass"], 30, 95, 1, 62, " %", { apply: "glass" })],
          f: "Si usas un desenfoque de terceros (como Better Blur DX), actívalo abajo y desactiva el de KWin." },
        { h: "Todos los efectos", x: "EffectsList" },
        { rows: [{ t: "action", l: "Efectos creados por la comunidad", s: "Igual que «Obtener novedades» de Plasma", btn: "Obtener efectos nuevos…", cmd: ["knewstuff-dialog6", ["kwineffect.knsrc"]] }] }] },

    comportamiento: { desc: "Clics, desplazamiento, animaciones y avisos en pantalla.", groups: [
        { rows: [
            cb("Velocidad de las animaciones", ["kdeglobals", "KDE", "AnimationDurationFactor"], [["Muy lenta", 2], ["Lenta", 1.5], ["Normal", 1], ["Rápida", 0.5], ["Muy rápida", 0.25], ["Instantánea", 0]], 1, { apply: "global:3", also: [] }),
            sg("Clic en archivos o carpetas", ["kdeglobals", "KDE", "SingleClick"], [["Seleccionarlos", false], ["Abrirlos", true]], false, { apply: "global:3" }),
            sg("Clic en la barra de desplazamiento", ["kdeglobals", "KDE", "ScrollbarLeftClickNavigatesByPage"], [["Avanza una página", true], ["Salta ahí", false]], true, { apply: "global:3" }),
            sw("Indicadores en pantalla de volumen y brillo", ["plasmarc", "OSD", "Enabled"], true),
            sw("Pegar la selección con el botón central", ["kwinrc", "Wayland", "EnablePrimarySelection"], true, { apply: "kwin" })] }] },

    ventanas: { desc: "Foco, imantado, mosaico, alternador de tareas y barra de título.", groups: [
        { h: "Foco", rows: [
            cb("Política de foco", ["kwinrc", "Windows", "FocusPolicy"], [["Clic para enfocar", "ClickToFocus"], ["El foco sigue al ratón", "FocusFollowsMouse"], ["Foco bajo el ratón", "FocusUnderMouse"], ["Foco estrictamente bajo el ratón", "FocusStrictlyUnderMouse"]], "ClickToFocus", { apply: "kwin" }),
            sw("Elevar la ventana al pasar el ratón", ["kwinrc", "Windows", "AutoRaise"], false, { apply: "kwin" }),
            sl("Retardo de elevación", ["kwinrc", "Windows", "AutoRaiseInterval"], 0, 3000, 50, 750, " ms", { apply: "kwin" })] },
        { h: "Movimiento y mosaico", rows: [
            sl("Imantar a los bordes de la pantalla", ["kwinrc", "Windows", "BorderSnapZone"], 0, 50, 1, 10, " px", { apply: "kwin" }),
            sl("Imantar a otras ventanas", ["kwinrc", "Windows", "WindowSnapZone"], 0, 50, 1, 10, " px", { apply: "kwin" }),
            sw("Maximizar al arrastrar al borde superior", ["kwinrc", "Windows", "ElectricBorderMaximize"], true, { apply: "kwin" }),
            sw("Mosaico al arrastrar a los lados", ["kwinrc", "Windows", "ElectricBorderTiling"], true, { apply: "kwin" })] },
        { h: "Alternador de tareas", rows: [
            cb("Estilo visual", ["kwinrc", "TabBox", "LayoutName"], [["Rejilla de miniaturas", "thumbnail_grid"], ["Iconos grandes", "big_icons"], ["Compacto", "compact"], ["Barra lateral", "org.kde.breeze.desktop"], ["Cobertura", "coverswitch"], ["Hojeado", "flipswitch"]], "thumbnail_grid", { apply: "kwin" }),
            cb("Mostrar ventanas de", ["kwinrc", "TabBox", "DesktopMode"], [["El escritorio actual", 1], ["Todos los escritorios", 0]], 1, { apply: "kwin" }),
            kk("Recorrer ventanas", K("kwin", "Walk Through Windows"))] },
        { h: "Barra de título", rows: [
            cb("Doble clic", ["kwinrc", "Windows", "TitlebarDoubleClickCommand"], [["Maximizar", "Maximize"], ["Minimizar", "Minimize"], ["Recoger", "Shade"], ["Cerrar", "Close"], ["No hacer nada", "Nothing"]], "Maximize", { apply: "kwin" }),
            cb("Rueda del ratón", ["kwinrc", "MouseBindings", "CommandTitlebarWheel"], [["No hacer nada", "Nothing"], ["Recoger o desplegar", "Shade/Unshade"], ["Cambiar la opacidad", "Change Opacity"]], "Nothing", { apply: "kwin" }),
            ln("Reglas de ventanas", "kcm_kwinrules"),
            ln("Scripts de KWin", "kcm_kwin_scripts")] }] },

    escritorios: { desc: "Organiza las ventanas en varios escritorios virtuales.", groups: [
        { x: "VirtualDesktops" },
        { rows: [
            sw("Navegación envolvente", ["kwinrc", "Windows", "RollOverDesktops"], false, { apply: "kwin", s: "Del último escritorio se vuelve al primero" }),
            sp("combo", "Animación al cambiar", "fxChoice", { opts: [["Deslizar", "slide"], ["Desvanecer", "fadedesktop"], ["Ninguna", "none"]], def: "slide" }),
            sw("Mostrar el nombre al cambiar", ["kwinrc", "Plugins", "desktopchangeosdEnabled"], false, { apply: "kwin" }),
            kk("Siguiente escritorio", K("kwin", "Switch One Desktop to the Right")),
            kk("Escritorio anterior", K("kwin", "Switch One Desktop to the Left"))] }] },

    bordes: { desc: "Acciones al llevar el puntero a las esquinas de la pantalla.", groups: [
        { h: "Esquinas activas", rows: [
            cb("Vista general", ["kwinrc", "Effect-overview", "BorderActivate"], [["Superior izquierda", 7], ["Superior derecha", 1], ["Inferior izquierda", 5], ["Inferior derecha", 3], ["Ninguna", 9]], 7, { apply: "fx", effect: "overview" }),
            cb("Superior derecha", ["kwinrc", "ElectricBorders", "TopRight"], corners, "None", { apply: "kwin" }),
            cb("Inferior izquierda", ["kwinrc", "ElectricBorders", "BottomLeft"], corners, "None", { apply: "kwin" }),
            cb("Inferior derecha", ["kwinrc", "ElectricBorders", "BottomRight"], corners, "None", { apply: "kwin" })] },
        { h: "Comportamiento", rows: [
            sl("Retardo de activación", ["kwinrc", "Windows", "ElectricBorderDelay"], 0, 1000, 25, 75, " ms", { apply: "kwin" }),
            sl("Retardo para reactivar", ["kwinrc", "Windows", "ElectricBorderCooldown"], 0, 1000, 25, 350, " ms", { apply: "kwin" }),
            cb("Cambiar de escritorio en el borde", ["kwinrc", "Windows", "ElectricBorders"], [["Desactivado", 0], ["Solo al mover ventanas", 1], ["Siempre", 2]], 0, { apply: "kwin" }),
            ln("Gestos de pantalla táctil", "kcm_kwinscreenedges")] }] },

    actividades: { desc: "Cada actividad tiene sus propias ventanas, documentos y fondo.", groups: [
        { x: "Activities" },
        { rows: [kk("Cambiar de actividad", K("plasmashell", "next activity")), ln("Más opciones de actividades", "kcm_activities")] }] },

    busqueda: { desc: "KRunner, búsqueda de archivos y complementos.", groups: [
        { h: "KRunner", rows: [
            sg("Posición", ["krunnerrc", "General", "FreeFloating"], [["Arriba", false], ["Centro", true]], false, { apply: "krunner" }),
            sw("Activar al escribir en el escritorio", ["krunnerrc", "General", "ActivateWhenTypingOnDesktop"], true, { apply: "krunner" }),
            cb("Historial", ["krunnerrc", "General", "historyBehavior"], [["Sugerir completados", "CompletionSuggestion"], ["Completar al instante", "ImmediateCompletion"], ["Desactivado", "Disabled"]], "CompletionSuggestion", { apply: "krunner" }),
            kk("Abrir KRunner", KS("org.kde.krunner.desktop", "_launch"))] },
        { h: "Complementos de búsqueda", rows: [
            sw("Aplicaciones", ["krunnerrc", "Plugins", "krunner_servicesEnabled"], true, { apply: "krunner" }),
            sw("Archivos", ["krunnerrc", "Plugins", "baloosearchEnabled"], true, { apply: "krunner" }),
            sw("Calculadora", ["krunnerrc", "Plugins", "calculatorEnabled"], true, { apply: "krunner" }),
            sw("Conversor de unidades", ["krunnerrc", "Plugins", "unitconverterEnabled"], true, { apply: "krunner" }),
            sw("Documentos recientes", ["krunnerrc", "Plugins", "krunner_recentdocumentsEnabled"], true, { apply: "krunner" }),
            sw("Configuración del sistema", ["krunnerrc", "Plugins", "krunner_systemsettingsEnabled"], true, { apply: "krunner" }),
            sw("Diccionario", ["krunnerrc", "Plugins", "krunner_dictionaryEnabled"], true, { apply: "krunner" }),
            sw("Atajos web", ["krunnerrc", "Plugins", "krunner_webshortcutsEnabled"], true, { apply: "krunner" }),
            ln("Todos los complementos", "kcm_plasmasearch")] },
        { h: "Búsqueda de archivos", rows: [
            sp("switch", "Indexación de archivos", "baloo"),
            sw("Indexar también el contenido", ["baloofilerc", "General", "only basic indexing"], false, { inv: true }),
            ln("Carpetas excluidas", "kcm_baloofile")] }] },

    atajos: { desc: "Atajos globales actuales. Edítalos en el módulo de atajos de KDE.", groups: [
        { h: "Sistema", rows: [
            kk("Lanzador de aplicaciones", K("plasmashell", "activate application launcher")),
            kk("KRunner", KS("org.kde.krunner.desktop", "_launch")),
            kk("Vista general", K("kwin", "Overview")),
            kk("Mostrar el escritorio", K("kwin", "Show Desktop")),
            kk("Historial del portapapeles", K("plasmashell", "show-on-mouse-pos")),
            kk("Bloquear la sesión", K("ksmserver", "Lock Session")),
            kk("Cerrar la sesión", K("ksmserver", "Log Out"))] },
        { h: "Ventanas", rows: [
            kk("Cerrar ventana", K("kwin", "Window Close")),
            kk("Maximizar", K("kwin", "Window Maximize")),
            kk("Minimizar", K("kwin", "Window Minimize")),
            kk("Mosaico a la izquierda", K("kwin", "Window Quick Tile Left")),
            kk("Mosaico a la derecha", K("kwin", "Window Quick Tile Right")),
            kk("Recorrer ventanas", K("kwin", "Walk Through Windows"))] },
        { h: "Capturas", rows: [
            kk("Abrir Spectacle", KS("org.kde.spectacle.desktop", "_launch")),
            kk("Región rectangular", KS("org.kde.spectacle.desktop", "RectangularRegionScreenShot")),
            kk("Grabar una región", KS("org.kde.spectacle.desktop", "RecordRegion"))] },
        { rows: [ln("Editar atajos", "kcm_keys")] }] },

    notificaciones: { desc: "No molestar, ventanas emergentes y permisos por aplicación.", groups: [
        { rows: [
            sp("switch", "No molestar", "dnd", { s: "Silencia las notificaciones hasta que lo desactives" }),
            sw("Activar No molestar al compartir pantalla", ["plasmanotifyrc", "DoNotDisturb", "WhenScreenSharing"], true),
            sw("Activar No molestar con pantallas en espejo", ["plasmanotifyrc", "DoNotDisturb", "WhenScreensMirrored"], true),
            sw("Mostrar las críticas aunque esté en No molestar", ["plasmanotifyrc", "Notifications", "CriticalInDndMode"], true)] },
        { h: "Ventanas emergentes", rows: [
            cb("Posición", ["plasmanotifyrc", "Notifications", "PopupPosition"], [["Cerca del icono", "CloseToWidget"], ["Arriba a la izquierda", "TopLeft"], ["Arriba en el centro", "TopCenter"], ["Arriba a la derecha", "TopRight"], ["Abajo a la izquierda", "BottomLeft"], ["Abajo en el centro", "BottomCenter"], ["Abajo a la derecha", "BottomRight"]], "CloseToWidget"),
            sl("Ocultar tras", ["plasmanotifyrc", "Notifications", "PopupTimeout"], 2000, 30000, 1000, 5000, " s", { mul: 0.001 }),
            sw("Mostrar las de baja prioridad", ["plasmanotifyrc", "Notifications", "LowPriorityPopups"], true),
            sw("Progreso de tareas en la barra de tareas", ["plasmanotifyrc", "Jobs", "InTaskManager"], true),
            sw("Contadores sobre los iconos", ["plasmanotifyrc", "Badges", "InTaskManager"], true),
            ln("Ajustes por aplicación", "kcm_notifications")] }] },

    sonido: { desc: "Dispositivos de salida y entrada de PipeWire, volumen y sonidos.", groups: [
        { x: "Audio" },
        { h: "Sonidos del sistema", rows: [
            sw("Sonido al cambiar el volumen", ["plasmaparc", "General", "AudioFeedback"], true),
            sw("Permitir volumen por encima del 100 %", ["plasmaparc", "General", "RaiseMaximumVolume"], false),
            sl("Paso del volumen con el teclado", ["plasmaparc", "General", "VolumeStep"], 1, 20, 1, 5, " %"),
            cb("Tema de sonido", ["kdeglobals", "Sounds", "Theme"], [["Océano", "ocean"], ["FreeDesktop", "freedesktop"]], "ocean"),
            ln("Configuración avanzada de audio", "kcm_pulseaudio")] }] },

    pantalla: { desc: "Resolución, escala, frecuencia, HDR y luz nocturna.", groups: [
        { x: "Displays" },
        { h: "Luz nocturna", rows: [
            sw("Luz nocturna", ["kwinrc", "NightColor", "Active"], false, { apply: "kwin", s: "Reduce la luz azul por la noche" }),
            cb("Horario", ["kwinrc", "NightColor", "Mode"], [["Del atardecer al amanecer", "Automatic"], ["Horario personalizado", "Times"], ["Siempre activa", "Constant"]], "Automatic", { apply: "kwin" }),
            sl("Temperatura de noche", ["kwinrc", "NightColor", "NightTemperature"], 1000, 6500, 100, 4500, " K", { apply: "kwin" }),
            ln("Ubicación y horario", "kcm_nightlight")] }] },

    energia: { desc: "Perfil de energía, suspensión, tapa y botón de encendido.", groups: [
        { x: "Battery" },
        { rows: [sp("seg", "Perfil de energía", "powerProfile", { opts: [["Ahorro", "power-saver"], ["Equilibrado", "balanced"], ["Rendimiento", "performance"]] })] },
        { h: "Conectado a la corriente", rows: [
            pd("Atenuar la pantalla tras", "AC", "Display", "DimDisplayIdleTimeoutSec", "DimDisplayWhenIdle", true, false, 300),
            pd("Apagar la pantalla tras", "AC", "Display", "TurnOffDisplayIdleTimeoutSec", "TurnOffDisplayWhenIdle", true, false, 600),
            pd("Suspender tras", "AC", "SuspendAndShutdown", "AutoSuspendIdleTimeoutSec", "AutoSuspendAction", 1, 0, 0)] },
        { h: "Con batería", rows: [
            pd("Atenuar la pantalla tras", "Battery", "Display", "DimDisplayIdleTimeoutSec", "DimDisplayWhenIdle", true, false, 120),
            pd("Apagar la pantalla tras", "Battery", "Display", "TurnOffDisplayIdleTimeoutSec", "TurnOffDisplayWhenIdle", true, false, 300),
            pd("Suspender tras", "Battery", "SuspendAndShutdown", "AutoSuspendIdleTimeoutSec", "AutoSuspendAction", 1, 0, 900)] },
        { h: "Botones y tapa", rows: [
            cb("Al cerrar la tapa", ["powerdevilrc", "AC", "SuspendAndShutdown", "LidAction"], lidActions, 1, { apply: "pd", mirror: ["Battery", "LowBattery"] }),
            cb("Al pulsar el botón de encendido", ["powerdevilrc", "AC", "SuspendAndShutdown", "PowerButtonAction"], [["Mostrar opciones de salida", 16], ["Suspender", 1], ["Hibernar", 2], ["Apagar", 8], ["Apagar la pantalla", 64], ["No hacer nada", 0]], 16, { apply: "pd", mirror: ["Battery", "LowBattery"] }),
            ln("Más opciones y límite de carga", "kcm_powerdevilprofilesconfig")] }] },

    entrada: { desc: "Teclado, ratones y touchpads conectados.", groups: [
        { h: "Teclado", rows: [
            cb("Bloq Num al iniciar Plasma", ["kcminputrc", "Keyboard", "NumLock"], [["Activado", 0], ["Desactivado", 1], ["Sin cambios", 2]], 2, { apply: "kb" }),
            sl("Retardo de repetición", ["kcminputrc", "Keyboard", "RepeatDelay"], 100, 1000, 50, 600, " ms", { apply: "kb" }),
            sl("Velocidad de repetición", ["kcminputrc", "Keyboard", "RepeatRate"], 1, 100, 1, 25, " /s", { apply: "kb" }),
            ln("Distribuciones de teclado", "kcm_keyboard")] },
        { x: "InputDevices" }] },

    impresoras: { desc: "Impresoras instaladas en CUPS.", groups: [{ x: "Printers" }] },

    almacenamiento: { desc: "Montaje automático de memorias USB y discos.", groups: [
        { rows: [
            sw("Montar al iniciar sesión", ["kded_device_automounterrc", "General", "AutomountOnLogin"], false),
            sw("Montar al conectar", ["kded_device_automounterrc", "General", "AutomountOnPlugin"], false),
            sw("Montar también dispositivos nuevos", ["kded_device_automounterrc", "General", "AutomountUnknownDevices"], false),
            ln("Dispositivos conocidos", "kcm_device_automounter")] }] },

    usuarios: { desc: "Tu cuenta y las demás cuentas de este equipo.", groups: [
        { x: "UserCard" },
        { rows: [ln("Contraseña, foto, huella y otras cuentas", "kcm_users")] }] },

    bloqueo: { desc: "Cuándo se bloquea la sesión y qué muestra la pantalla de bloqueo.", groups: [
        { rows: [
            sw("Bloquear automáticamente", ["kscreenlockerrc", "Daemon", "Autolock"], true, { apply: "locker" }),
            cb("Bloquear tras", ["kscreenlockerrc", "Daemon", "Timeout"], [["1 min", 1], ["2 min", 2], ["5 min", 5], ["10 min", 10], ["15 min", 15], ["30 min", 30]], 5, { apply: "locker" }),
            cb("Pedir contraseña tras bloquear", ["kscreenlockerrc", "Daemon", "LockGrace"], [["Inmediatamente", 0], ["5 s", 5], ["30 s", 30], ["1 min", 60]], 5, { apply: "locker" }),
            sw("Bloquear al despertar de la suspensión", ["kscreenlockerrc", "Daemon", "LockOnResume"], true, { apply: "locker" }),
            sw("Controles multimedia", ["kscreenlockerrc", "Greeter", "LnF", "General", "showMediaControls"], true),
            { t: "action", l: "Bloquear ahora", btn: "Bloquear", cmd: ["loginctl", ["lock-session"]] }] }] },

    sesion: { desc: "Restauración de la sesión y pantalla de inicio de sesión (SDDM).", groups: [
        { h: "Sesión", rows: [
            cb("Al iniciar sesión", ["ksmserverrc", "General", "loginMode"], [["Restaurar la sesión anterior", "restorePreviousLogout"], ["Restaurar la sesión guardada", "restoreSavedSession"], ["Empezar con una sesión vacía", "emptySession"]], "restorePreviousLogout"),
            sw("Confirmar al salir", ["ksmserverrc", "General", "confirmLogout"], true),
            cb("Opción de salida predeterminada", ["ksmserverrc", "General", "shutdownType"], [["Cerrar la sesión", 0], ["Reiniciar", 1], ["Apagar", 2]], 0)] },
        { h: "Pantalla de inicio de sesión", rows: [ln("Tema, inicio automático y sincronizar con Plasma", "kcm_sddm")] }] },

    autoinicio: { desc: "Aplicaciones que se abren al iniciar sesión.", groups: [{ x: "Autostart" }] },

    predeterminadas: { desc: "Qué aplicación abre cada tipo de enlace o archivo.", groups: [
        { rows: [
            app("Navegador web", "browser", ["firefox.desktop", "org.mozilla.firefox.desktop", "chromium-browser.desktop", "org.chromium.Chromium.desktop", "google-chrome.desktop", "brave-browser.desktop", "com.brave.Browser.desktop", "org.kde.falkon.desktop", "zen.desktop"]),
            app("Correo", "mime", ["org.mozilla.Thunderbird.desktop", "thunderbird.desktop", "net.thunderbird.Thunderbird.desktop", "org.kde.kmail2.desktop"], ["x-scheme-handler/mailto"]),
            app("Archivos", "mime", ["org.kde.dolphin.desktop", "org.kde.krusader.desktop", "org.gnome.Nautilus.desktop"], ["inode/directory"]),
            app("Terminal", "terminal", ["org.kde.konsole.desktop", "org.kde.yakuake.desktop", "Alacritty.desktop", "kitty.desktop", "com.mitchellh.ghostty.desktop", "org.wezfurlong.wezterm.desktop", "foot.desktop"]),
            app("Música", "mime", ["org.kde.elisa.desktop", "vlc.desktop", "org.videolan.VLC.desktop", "org.kde.amarok.desktop"], ["audio/mpeg", "audio/flac", "audio/ogg"]),
            app("Vídeo", "mime", ["org.kde.haruna.desktop", "vlc.desktop", "org.videolan.VLC.desktop", "mpv.desktop", "org.kde.dragonplayer.desktop"], ["video/mp4", "video/webm", "video/x-matroska"]),
            app("Imágenes", "mime", ["org.kde.gwenview.desktop", "org.kde.koko.desktop", "org.gimp.GIMP.desktop"], ["image/jpeg", "image/png", "image/webp"]),
            app("Documentos PDF", "mime", ["org.kde.okular.desktop", "firefox.desktop", "org.mozilla.firefox.desktop"], ["application/pdf"]),
            app("Texto", "mime", ["org.kde.kate.desktop", "org.kde.kwrite.desktop"], ["text/plain"]),
            ln("Asociaciones de archivos", "kcm_filetypes")] }] },

    accesibilidad: { desc: "Visión, teclado y ratón.", groups: [
        { h: "Visión", rows: [
            sw("Lector de pantalla (Orca)", ["kaccessrc", "ScreenReader", "Enabled"], false, { apply: "kaccess" }),
            sp("combo", "Filtro para daltonismo", "cbfilter", { opts: [["Ninguno", -1], ["Protanopía", 0], ["Deuteranopía", 1], ["Tritanopía", 2]] }),
            fx("Ampliador de pantalla", "zoom", true, "Meta + = para acercar"),
            sw("Timbre visual", ["kaccessrc", "Bell", "VisibleBell"], false, { apply: "kaccess" })] },
        { h: "Teclado", rows: [
            sw("Teclas persistentes", ["kaccessrc", "Keyboard", "StickyKeys"], false, { apply: "kaccess", s: "Pulsa los modificadores uno a uno" }),
            sw("Teclas lentas", ["kaccessrc", "Keyboard", "SlowKeys"], false, { apply: "kaccess" }),
            sw("Teclas de rebote", ["kaccessrc", "Keyboard", "BounceKeys"], false, { apply: "kaccess" })] },
        { h: "Ratón", rows: [
            sw("Mover el puntero con el teclado numérico", ["kaccessrc", "Mouse", "MouseKeys"], false, { apply: "kaccess" }),
            ln("Más opciones de accesibilidad", "kcm_access")] }] },

    acerca: { groups: [{ x: "About" }] },

    actualizaciones: { desc: "Actualizaciones del sistema, de Flatpak y del firmware.", groups: [
        { x: "Updates" },
        { rows: [
            cb("Avisar de actualizaciones", ["PlasmaDiscoverUpdates", "Global", "RequiredNotificationInterval"], [["Diariamente", 86400], ["Semanalmente", 604800], ["Mensualmente", 2592000], ["Nunca", -1]], 604800),
            sw("Instalar automáticamente", ["discoverrc", "Software", "UseUnattendedUpdates"], false),
            sw("Aplicar las actualizaciones al reiniciar", ["discoverrc", "Software", "UseOfflineUpdates"], true, { s: "Más seguro: se instalan sin aplicaciones abiertas" })] }] },

    servicios: { desc: "Módulos de kded6 que se ejecutan en segundo plano.", groups: [{ x: "Services" }] },

    todos: { desc: "Cada módulo de Preferencias del sistema instalado, con las categorías de Plasma. Así no falta ninguno, incluidos los de terceros.", groups: [{ x: "AllModules" }] }
}

function titleOf(id) {
    for (var g = 0; g < nav.length; g++)
        for (var i = 0; i < nav[g].items.length; i++)
            if (nav[g].items[i][0] === id) return nav[g].items[i]
    return null
}

// Texto buscable de cada página.
function searchText(id) {
    var p = pages[id], it = titleOf(id), s = (it ? it[1] : "") + " " + (p.desc || "")
    p.groups.forEach(function (g) {
        s += " " + (g.h || "") + " " + (g.x || "")
        ;(g.rows || []).forEach(function (r) { s += " " + r.l + " " + (r.s || "") })
    })
    return s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
}
