import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import QtQuick.Dialogs
import QtCore
import QtMultimedia

ApplicationWindow {
    id: win
    width: 1060; height: 700
    minimumWidth: 880; minimumHeight: 560
    visible: true
    flags: Qt.Window | Qt.FramelessWindowHint
    color: "transparent"
    title: "Música"

    readonly property bool maxed: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property int r: maxed ? 0 : 18
    readonly property bool derecha: Puente.botonesDerecha()
    SystemPalette { id: pal }
    readonly property bool oscuro: pal.window.hslLightness < 0.5
    readonly property color texto: pal.windowText
    readonly property color sub: Qt.rgba(texto.r, texto.g, texto.b, 0.6)
    readonly property color suave: Qt.rgba(texto.r, texto.g, texto.b, 0.07)
    readonly property color linea: Qt.rgba(texto.r, texto.g, texto.b, 0.10)
    readonly property color acento: "#0a84ff"

    // con la vista grande tapándolo todo no hay nada que desenfocar detrás: KWin se ahorra ese trabajo
    readonly property bool tapada: grande.abierta && grande.opacity >= 1
    onTapadaChanged: Qt.callLater(cristal)
    // al volver a mostrarse la ventana es nueva para KWin: se le repite un poco después
    Timer { id: repetirCristal; interval: 350; onTriggered: win.cristal() }
    function cristal() { Puente.desenfocar(win, width, height, r, !tapada) }
    onWidthChanged: Qt.callLater(cristal)
    onHeightChanged: Qt.callLater(cristal)
    onVisibilityChanged: { Qt.callLater(cristal); repetirCristal.restart() }

    // ================= biblioteca =================
    property var canciones: []
    property var porRuta: ({})
    property var favs: ({})
    property var listas: ({})
    property var carpetas: []
    property bool leyendo: true
    property string vista: "canciones"      // canciones | albumes | artistas | favoritos | lista | album | artista | carpetas | ecualizador
    property string detalle: ""             // álbum, artista o lista que se está viendo
    property string busca: ""
    property var pendientes: []             // archivos abiertos antes de terminar de leer
    property string ultima: ""
    property bool restaurado: false
    property var eqDatos: ({})

    function claveAlbum(c) { return c.al + "\u001f" + c.aa }
    function agrupar(clave, datos) {
        var m = {}, orden = []
        canciones.forEach(c => { var k = clave(c); if (!m[k]) { m[k] = datos(c); m[k].k = k; m[k].n = 0; orden.push(k) } m[k].n++; if (!m[k].c && c.c) m[k].c = c.c })
        return orden.map(k => m[k]).sort((x, y) => x.nombre.localeCompare(y.nombre))
    }
    readonly property var albumes: agrupar(claveAlbum, c => ({ nombre: c.al, sub: c.aa, c: c.c }))
    readonly property var artistas: agrupar(c => c.aa, c => ({ nombre: c.aa, sub: "", c: c.c }))

    function coincide(c) { var q = busca.toLowerCase(); return !q || (c.t + " " + c.a + " " + c.al).toLowerCase().indexOf(q) >= 0 }
    function cancionesDe(v, d) {
        var l = canciones
        if (v === "favoritos") l = canciones.filter(c => favs[c.p])
        else if (v === "lista") l = (listas[d] || []).map(p => porRuta[p]).filter(c => c)
        else if (v === "album") l = canciones.filter(c => claveAlbum(c) === d).sort((a, b) => a.n - b.n || a.t.localeCompare(b.t))
        else if (v === "artista") l = canciones.filter(c => c.aa === d).sort((a, b) => a.al.localeCompare(b.al) || a.n - b.n)
        return l.filter(coincide)
    }
    readonly property bool esRejilla: vista === "albumes" || vista === "artistas"
    // lo que se ve; se calcula aquí para que marcar un favorito no devuelva la lista al principio
    property var visibles: []
    property var fichas: []
    function refrescar() {
        fichas = vista === "albumes" ? albumes.filter(g => !busca || (g.nombre + " " + g.sub).toLowerCase().indexOf(busca.toLowerCase()) >= 0)
               : vista === "artistas" ? artistas.filter(g => !busca || g.nombre.toLowerCase().indexOf(busca.toLowerCase()) >= 0) : []
        visibles = esRejilla || vista === "carpetas" || vista === "ecualizador" ? [] : cancionesDe(vista, detalle)
        entra.restart()
    }
    onBuscaChanged: refrescar()
    function ir(v, d) { detalle = d || ""; vista = v; if (campoBusca.text) campoBusca.text = ""; else refrescar() }

    readonly property string encabezado: vista === "canciones" ? "Canciones" : vista === "albumes" ? "Álbumes" : vista === "artistas" ? "Artistas"
        : vista === "favoritos" ? "Favoritos" : vista === "carpetas" ? "Carpetas" : vista === "ecualizador" ? "Ecualizador" : vista === "album" ? detalle.split("\u001f")[0] : detalle

    function guardarYa() { Puente.guardar(JSON.stringify({ favoritos: Object.keys(favs), listas: listas, volumen: volumen,
                                        aleatorio: aleatorio, repetir: repetir, ultima: actual ? actual.p : ultima, vista_grande: vistaGrande })) }
    // equipos modestos (o que no mueven bien el 3D): la misma apariencia, sin lo que pesa
    readonly property bool modesto: !!Puente.modesto
    property real avance: 0                  // por dónde va la canción, para pintarlo (no en cada aviso)
    property string vistaGrande: "inmersiva"      // cómo se ve la pantalla de reproducción: inmersiva | portada | estuche
    Timer { id: guardado; interval: 600; onTriggered: win.guardarYa() }
    function favorito(p) { var f = Object.assign({}, favs); if (f[p]) delete f[p]; else f[p] = true; favs = f; guardado.restart(); if (vista === "favoritos") refrescar() }
    function nuevaLista(nombre, ruta) {
        nombre = nombre.trim(); if (!nombre) return
        var l = Object.assign({}, listas); if (!l[nombre]) l[nombre] = []
        if (ruta && l[nombre].indexOf(ruta) < 0) l[nombre] = l[nombre].concat([ruta])
        listas = l; guardado.restart()
        if (!ruta) ir("lista", nombre); else avisar("Añadida a " + nombre)
    }
    function quitarDeLista(nombre, ruta) { var l = Object.assign({}, listas); l[nombre] = (l[nombre] || []).filter(p => p !== ruta); listas = l; guardado.restart(); refrescar() }
    function borrarLista(nombre) { var l = Object.assign({}, listas); delete l[nombre]; listas = l; guardado.restart(); ir("canciones") }

    property string mensaje: ""
    function avisar(t) { mensaje = t; mensajeFin.restart() }
    Timer { id: mensajeFin; interval: 3000; onTriggered: win.mensaje = "" }

    // ================= reproducción =================
    property var cola: []                   // canciones en orden de reproducción
    property var colaBase: []               // el mismo conjunto sin mezclar
    property int pos: -1
    property var actual: null
    property bool aleatorio: false
    property int repetir: 0                 // 0 no · 1 todo · 2 esta
    property real volumen: 0.8
    property int serie: 0
    property int fallos: 0
    readonly property bool usaGst: Puente.motorGst
    property string gstEstado: "Stopped"
    property real gstPos: 0
    property real gstDur: 0
    readonly property bool sonando: usaGst ? gstEstado === "Playing" : medio.playbackState === MediaPlayer.PlayingState
    readonly property real duracion: usaGst ? (gstDur > 0 ? gstDur : (actual ? actual.d : 0)) : (medio.duration > 0 ? medio.duration : actual ? actual.d : 0)
    readonly property real posActual: usaGst ? gstPos : medio.position

    MediaPlayer {
        id: medio
        objectName: "medio"
        audioOutput: AudioOutput { volume: win.volumen }
        onPlaybackStateChanged: if (!win.usaGst) win.publicar()
        onPositionChanged: {
            if (win.usaGst) return
            Puente.avanzar(medio.position)
            if (Math.abs(medio.position - win.avance) >= 500) win.avance = medio.position
        }
        onMediaStatusChanged: {
            if (win.usaGst) return
            if (mediaStatus === MediaPlayer.EndOfMedia) win.siguiente(true)
            else if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia) win.fallos = 0
        }
        onErrorOccurred: {
            if (win.usaGst) return
            win.avisar("No se pudo reproducir " + (win.actual ? win.actual.t : "el archivo"))
            if (++win.fallos < Math.min(5, win.cola.length)) Qt.callLater(win.siguiente, false)
        }
    }
    function publicar() {
        var est = win.sonando ? "Playing" : (usaGst ? win.gstEstado : (medio.playbackState === MediaPlayer.PausedState ? "Paused" : "Stopped"))
        Puente.publicar(JSON.stringify({ estado: est,
            cancion: actual ? Object.assign({}, actual, { d: Math.round(duracion) }) : null, n: serie, volumen: volumen, aleatorio: aleatorio, repetir: repetir }))
    }
    onVolumenChanged: { if (usaGst) Puente.fijarVolumenAudio(win.volumen); publicar(); guardado.restart() }
    onRepetirChanged: { publicar(); guardado.restart() }
    onDuracionChanged: publicar()

    function mezclar(l, primera) {
        var r = l.filter(c => c !== primera)
        for (var i = r.length - 1; i > 0; i--) { var j = Math.floor(Math.random() * (i + 1)), t = r[i]; r[i] = r[j]; r[j] = t }
        return primera ? [primera].concat(r) : r
    }
    function poner(i, tocar) {
        if (i < 0 || i >= cola.length) return
        pos = i; actual = cola[i]; serie++
        if (usaGst) {
            gstPos = 0; gstDur = 0; avance = 0
            Puente.fijarVolumenAudio(win.volumen)
            Puente.reproducirUri(actual.u, tocar !== false)
        } else {
            medio.stop(); medio.source = actual.u
            if (tocar !== false) medio.play()
        }
        publicar(); guardado.restart()
    }
    function tocarLista(l, i, mezclada) {
        if (!l.length) return
        if (mezclada !== undefined) aleatorio = mezclada
        colaBase = l.slice()
        var primera = i >= 0 ? l[i] : null
        cola = aleatorio ? mezclar(l, primera) : l.slice()
        poner(aleatorio ? 0 : Math.max(0, i), true)
    }
    onAleatorioChanged: {
        if (cola.length && actual) {
            cola = aleatorio ? mezclar(cola, actual) : colaBase.slice()
            pos = cola.indexOf(actual)
        }
        publicar(); guardado.restart()
    }
    function siguiente(solo) {
        if (!cola.length) return
        if (solo && repetir === 2) {
            if (usaGst) Puente.reproducirUri(actual.u, true)
            else { medio.stop(); medio.play() }
            return
        }
        if (pos + 1 < cola.length) poner(pos + 1, true)
        else if (repetir === 1 || !solo) poner(0, repetir === 1)
        else poner(0, false)
    }
    function anterior() {
        if (!cola.length) return
        if (posActual > 3000 || (pos === 0 && repetir !== 1)) mover(0)
        else poner(pos > 0 ? pos - 1 : cola.length - 1, true)
    }
    function mover(ms) {
        avance = Math.max(0, Math.min(duracion, ms))
        if (usaGst) {
            gstPos = avance
            Puente.buscarAudio(avance)
        } else {
            medio.position = avance
        }
        Puente.salto(avance)
    }
    function alternar() {
        if (!actual) { tocarLista(visibles.length ? visibles : canciones, aleatorio ? -1 : 0); return }
        if (usaGst) {
            if (sonando) Puente.pausarAudio()
            else if (gstEstado === "Paused") Puente.reanudarAudio()
            else Puente.reproducirUri(actual.u, true)
        } else {
            sonando ? medio.pause() : medio.play()
        }
    }
    function aContinuacion(c) {
        if (!actual) { tocarLista([c], 0); return }
        var l = cola.slice(); l.splice(pos + 1, 0, c); cola = l; colaBase = colaBase.concat([c]); avisar("Sonará después")
    }
    function alFinal(c) { if (!actual) { tocarLista([c], 0); return } cola = cola.concat([c]); colaBase = colaBase.concat([c]); avisar("Añadida a la cola") }
    function tiempo(ms) { var s = Math.floor(ms / 1000), m = Math.floor(s / 60), x = s % 60; return m + ":" + (x < 10 ? "0" : "") + x }

    function abrirRutas(rutas) {
        var l = rutas.map(p => porRuta[p]).filter(c => c)
        if (l.length === rutas.length) { tocarLista(l, 0); pendientes = [] }
        else { pendientes = rutas; leyendo = true; Puente.escanear() }
    }

    Connections {
        target: Puente
        function onBiblioteca(json) {
            var l = JSON.parse(json), m = {}
            l.forEach(c => m[c.p] = c)
            win.porRuta = m; win.canciones = l; win.leyendo = false
            win.refrescar()
            if (win.pendientes.length) {
                var p = win.pendientes.map(r => m[r]).filter(c => c); win.pendientes = []
                win.restaurado = true; win.tocarLista(p, 0)
            } else if (!win.restaurado) {
                win.restaurado = true
                if (m[win.ultima] && !win.actual) { win.colaBase = l.slice(); win.cola = win.aleatorio ? win.mezclar(l, m[win.ultima]) : l.slice(); win.poner(win.cola.indexOf(m[win.ultima]), false) }
            }
        }
        function onAbrir(rutas) { win.abrirRutas(rutas) }
        function onOrden(que, v) {
            if (que === "alternar") win.alternar()
            else if (que === "seguir") { if (!win.sonando) win.alternar() }
            else if (que === "pausa") win.usaGst ? Puente.pausarAudio() : medio.pause()
            else if (que === "parar") win.usaGst ? Puente.detenerAudio() : medio.stop()
            else if (que === "siguiente") win.siguiente(false)
            else if (que === "anterior") win.anterior()
            else if (que === "mover") win.mover(win.posActual + v)
            else if (que === "ir") win.mover(v)
            else if (que === "volumen") win.volumen = Math.max(0, Math.min(1, v))
            else if (que === "aleatorio") win.aleatorio = v > 0
            else if (que === "repetir") win.repetir = v
            else if (que === "mostrar") { win.show(); win.raise(); win.requestActivate(); Qt.callLater(win.cristal) }
            else if (que === "salir") Qt.quit()
        }
        function onReproduccionEstado(est) { win.gstEstado = est; win.publicar() }
        function onReproduccionPosicion(ms) {
            win.gstPos = ms
            Puente.avanzar(ms)
            if (Math.abs(ms - win.avance) >= 500) win.avance = ms
        }
        function onReproduccionDuracion(ms) { win.gstDur = ms; win.fallos = 0; win.publicar() }
        function onReproduccionTerminada() { win.siguiente(true) }
        function onReproduccionError(msg) {
            win.avisar("No se pudo reproducir " + (win.actual ? win.actual.t : "el archivo"))
            if (++win.fallos < Math.min(5, win.cola.length)) Qt.callLater(win.siguiente, false)
        }
        function onEqCambiado(json) { win.eqDatos = JSON.parse(json) }
    }

    onClosing: (e) => { guardarYa(); if (!sonando) Qt.quit() }
    Component.onCompleted: {
        eqDatos = JSON.parse(Puente.eqCargar())
        var d = JSON.parse(Puente.cargar()), f = {}
        d.favoritos.forEach(p => f[p] = true)
        favs = f; listas = d.listas; carpetas = d.carpetas; volumen = d.volumen; aleatorio = d.aleatorio; repetir = d.repetir; ultima = d.ultima; vistaGrande = d.vista_grande
        if (usaGst) Puente.fijarVolumenAudio(volumen)
        var antes = JSON.parse(Puente.previas()), m = {}
        if (antes.length) {
            antes.forEach(c => m[c.p] = c)
            porRuta = m; canciones = antes; leyendo = false
            refrescar()
        }
        Puente.escanear()
    }

    Shortcut { sequence: "Space"; onActivated: win.alternar() }
    Shortcut { sequence: "Left"; enabled: grande.abierta && grande.vista === "estuche"; onActivated: estante.pasar(-1) }
    Shortcut { sequence: "Right"; enabled: grande.abierta && grande.vista === "estuche"; onActivated: estante.pasar(1) }
    Shortcut { sequence: "Ctrl+Right"; onActivated: win.siguiente(false) }
    Shortcut { sequence: "Ctrl+Left"; onActivated: win.anterior() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: { grande.abierta = false; campoBusca.forceActiveFocus() } }
    Shortcut { sequences: [StandardKey.Close]; onActivated: win.close() }
    Shortcut { sequences: [StandardKey.Quit]; onActivated: { win.guardarYa(); Qt.quit() } }
    Shortcut { sequence: "Escape"; onActivated: { if (grande.abierta) grande.abierta = false; else colaPanel.abierta = false } }

    FolderDialog {
        id: dialogoCarpeta
        title: "Añadir una carpeta con música"
        currentFolder: StandardPaths.writableLocation(StandardPaths.MusicLocation)
        onAccepted: {
            var ruta = decodeURIComponent(selectedFolder.toString().replace("file://", ""))
            if (win.carpetas.indexOf(ruta) < 0) win.carpetas = win.carpetas.concat([ruta])
            win.leyendo = true; Puente.anadirCarpeta(selectedFolder)
        }
    }

    // ================= piezas =================
    component Icono: Shape {
        property string d: ""
        property color tinta: win.texto
        property bool relleno: true
        width: 24; height: 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: relleno ? "transparent" : tinta; strokeWidth: relleno ? 0 : 1.8
            fillColor: relleno ? tinta : "transparent"
            joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathSvg { path: d }
        }
    }
    readonly property string iPlay: "M7 4.5 Q7 3.2 8.2 3.9 L19.6 11 Q20.8 12 19.6 13 L8.2 20.1 Q7 20.8 7 19.5 Z"
    readonly property string iPausa: "M6 4 H10 V20 H6 Z M14 4 H18 V20 H14 Z"
    readonly property string iSig: "M3 5 L12 12 L3 19 Z M12 5 L21 12 L12 19 Z"
    readonly property string iAnt: "M21 5 L12 12 L21 19 Z M12 5 L3 12 L12 19 Z"
    readonly property string iAzar: "M3 7 H7 C11 7 13 17 17 17 H21 M3 17 H7 C8.5 17 9.7 15.6 10.8 13.8 M13.4 10 C14.4 8.4 15.6 7 17 7 H21 M18.5 4.5 L21 7 L18.5 9.5 M18.5 14.5 L21 17 L18.5 19.5"
    readonly property string iRepe: "M4 11 V9 Q4 6 7 6 H19 M16 3 L19 6 L16 9 M20 13 V15 Q20 18 17 18 H5 M8 15 L5 18 L8 21"
    readonly property string iCola: "M4 6 H20 M4 12 H20 M4 18 H13"
    readonly property string iCora: "M12 20 C4 15 2.5 11.5 2.5 8.8 C2.5 6 4.6 4 7.2 4 C9.2 4 11 5.2 12 7 C13 5.2 14.8 4 16.8 4 C19.4 4 21.5 6 21.5 8.8 C21.5 11.5 20 15 12 20 Z"
    readonly property string iNota: "M9 17.5 A3 2.6 0 1 1 7.5 15.3 V5 L19 3 V15.5 A3 2.6 0 1 1 17.5 13.3 V7 L9 8.5 Z"
    readonly property string iEq: "M6 4 V20 M12 4 V20 M18 4 V20 M4 14 H8 M10 8 H14 M16 15 H20"

    component Capsulita: AbstractButton {     // botón pequeño de la cápsula del álbum
        id: cp
        property bool fuerte: false
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        implicitHeight: 30; implicitWidth: texto.implicitWidth + 22
        hoverEnabled: true; focusPolicy: Qt.NoFocus
        opacity: enabled ? 1 : 0.35
        scale: down ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        background: Rectangle { radius: 15; color: cp.fuerte ? (cp.hovered ? "#2b93ff" : "#0a84ff") : cp.hovered ? "#30ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 150 } } }
        contentItem: Label { id: texto; text: cp.text; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    }
    component Redondo: AbstractButton {
        id: rb
        property string d: ""
        property bool relleno: true
        property bool activo: false
        property bool principal: false
        property color tinta: win.texto
        property int icono: 18
        implicitWidth: 34; implicitHeight: 34
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        scale: down ? 0.86 : hovered ? 1.08 : 1
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
        opacity: enabled ? 1 : 0.35
        background: Rectangle { radius: height / 2; color: rb.principal ? win.acento : rb.hovered ? Qt.rgba(rb.tinta.r, rb.tinta.g, rb.tinta.b, 0.12) : "transparent" }
        contentItem: Item {
            Icono {
                anchors.centerIn: parent
                d: rb.d; relleno: rb.relleno
                tinta: rb.principal ? "white" : rb.activo ? win.acento : rb.tinta
                scale: rb.icono / 24
            }
        }
    }
    component Boton: AbstractButton {
        id: bt
        property bool principal: false
        implicitHeight: 34; leftPadding: 16; rightPadding: 16
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        scale: down ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        contentItem: Label { text: bt.text; color: bt.principal ? "white" : win.texto; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: height / 2; color: bt.principal ? (bt.hovered ? "#2b93ff" : win.acento) : (bt.hovered ? win.linea : win.suave) }
    }
    // portada con esquinas redondas; sin imagen, un degradado con una nota
    component Portada: Item {
        id: po
        property string fuente: ""
        property real radio: 8
        property int pide: 160
        readonly property bool hay: img.status === Image.Ready
        readonly property bool sinEfectos: GraphicsInfo.api === GraphicsInfo.Software
        Rectangle {
            anchors.fill: parent; radius: po.radio
            visible: !po.hay
            gradient: Gradient { GradientStop { position: 0; color: "#35d6ff" } GradientStop { position: 1; color: "#6a5cff" } }
            Icono { anchors.centerIn: parent; d: win.iNota; tinta: "white"; scale: po.width / 48 }
        }
        Image {
            id: img
            anchors.fill: parent
            source: po.fuente
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(po.pide, po.pide)
            visible: po.sinEfectos && po.hay
            clip: true
        }
        Rectangle { id: mascara; anchors.fill: parent; radius: po.radio; visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: parent
            visible: !po.sinEfectos && po.hay
            source: img
            maskEnabled: true; maskSource: mascara
            maskThresholdMin: 0.5; maskSpreadAtMin: 1.0
        }
    }
    component Barra: Slider {
        id: sl
        property color tinta: win.texto
        implicitHeight: 18; padding: 0
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            x: 0; y: (sl.height - height) / 2; width: sl.width
            height: sl.hovered || sl.pressed ? 8 : 5; radius: height / 2
            color: Qt.rgba(sl.tinta.r, sl.tinta.g, sl.tinta.b, 0.18)
            Behavior on height { NumberAnimation { duration: 160 } }
            Rectangle { height: parent.height; radius: height / 2; width: sl.visualPosition * parent.width; color: Qt.rgba(sl.tinta.r, sl.tinta.g, sl.tinta.b, 0.75) }
        }
        handle: Item {}
        hoverEnabled: true
    }
    component Semaforo: Row {
        id: sem
        spacing: 8
        HoverHandler { id: sobre }
        Repeater {
            model: win.derecha ? [["#febc2e", "–", 1], ["#28c840", "+", 2], ["#ff5f57", "×", 0]] : [["#ff5f57", "×", 0], ["#febc2e", "–", 1], ["#28c840", "+", 2]]
            delegate: Rectangle {
                required property var modelData
                width: 13; height: 13; radius: 6.5
                color: win.active || sobre.hovered ? modelData[0] : win.linea
                Text { anchors.centerIn: parent; anchors.verticalCenterOffset: -0.5; visible: sobre.hovered; text: parent.modelData[1]; color: "#99000000"; font.pixelSize: 11; font.weight: Font.Bold }
                MouseArea {
                    anchors.fill: parent; anchors.margins: -3
                    onClicked: { var k = parent.modelData[2]; if (k === 0) win.close(); else if (k === 1) win.showMinimized(); else win.maxed ? win.showNormal() : win.showMaximized() }
                }
            }
        }
    }
    component Entrada: AbstractButton {       // fila de la barra lateral
        id: en
        property bool sel: false
        property string d: ""
        Layout.fillWidth: true
        implicitHeight: 34
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        scale: down ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        background: Rectangle { radius: 10; color: en.sel ? win.acento : en.hovered ? win.suave : "transparent"; Behavior on color { ColorAnimation { duration: 150 } } }
        contentItem: Row {
            leftPadding: 10; spacing: 10
            Icono { anchors.verticalCenter: parent.verticalCenter; width: 24; height: 24; d: en.d; relleno: false; tinta: en.sel ? "white" : win.acento; scale: 0.72 }
            Label { anchors.verticalCenter: parent.verticalCenter; width: en.width - 56; elide: Text.ElideRight; text: en.text; color: en.sel ? "white" : win.texto; font.weight: en.sel ? Font.DemiBold : Font.Normal; font.pixelSize: 14 }
        }
    }

    // menú de una canción
    Menu {
        id: menu
        property var c: null
        function para(cancion, boton) { c = cancion; popup(boton, 0, boton.height) }
        MenuItem { text: "Sonar a continuación"; onTriggered: win.aContinuacion(menu.c) }
        MenuItem { text: "Añadir a la cola"; onTriggered: win.alFinal(menu.c) }
        MenuItem { text: menu.c && win.favs[menu.c.p] ? "Quitar de favoritos" : "Añadir a favoritos"; onTriggered: win.favorito(menu.c.p) }
        MenuItem { text: "Añadir a una lista…"; onTriggered: elegirLista.para(menu.c) }
        MenuItem { text: "Ver álbum"; onTriggered: { grande.abierta = false; win.ir("album", win.claveAlbum(menu.c)) } }
        MenuItem { text: "Enviar con IslaDrop"; onTriggered: if (!Puente.compartir(menu.c.p)) win.avisar("No se pudo abrir IslaDrop. ¿Está la isla en marcha?") }
        MenuItem { text: "Quitar de esta lista"; height: visible ? implicitHeight : 0; visible: win.vista === "lista"; onTriggered: win.quitarDeLista(win.detalle, menu.c.p) }
    }
    Popup {
        id: elegirLista
        property var c: null
        function para(cancion) { c = cancion; nombreNuevo.text = ""; open(); if (!cancion) nombreNuevo.forceActiveFocus() }
        anchors.centerIn: parent
        width: 320; padding: 16; modal: true; focus: true
        enter: Transition { ParallelAnimation {
            NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: 340; easing.type: Easing.OutBack }
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180 } } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 140 } }
        background: Rectangle { radius: 20; color: pal.window; border.color: win.linea }
        contentItem: ColumnLayout {
            spacing: 8
            Label { text: elegirLista.c ? "Añadir a una lista" : "Lista nueva"; color: win.texto; font.pixelSize: 17; font.weight: Font.Bold }
            Repeater {
                model: elegirLista.c ? Object.keys(win.listas) : []
                delegate: Boton { required property string modelData; Layout.fillWidth: true; text: modelData; onClicked: { win.nuevaLista(modelData, elegirLista.c.p); elegirLista.close() } }
            }
            RowLayout {
                TextField {
                    id: nombreNuevo
                    Layout.fillWidth: true
                    placeholderText: "Nombre de la lista"; placeholderTextColor: win.sub; color: win.texto; leftPadding: 14
                    background: Rectangle { implicitHeight: 34; radius: 17; color: win.suave; border.color: nombreNuevo.activeFocus ? win.acento : win.linea }
                    onAccepted: crear.clicked()
                }
                Boton { id: crear; principal: true; text: "Crear"; onClicked: if (nombreNuevo.text.trim()) { win.nuevaLista(nombreNuevo.text, elegirLista.c ? elegirLista.c.p : ""); elegirLista.close() } }
            }
        }
    }

    // ================= ventana =================
    Rectangle {
        id: marco
        anchors.fill: parent
        radius: win.r
        color: Qt.rgba(pal.window.r, pal.window.g, pal.window.b, Puente.vidrio() / 100)
        border.width: win.maxed ? 0 : 1
        border.color: win.oscuro ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.65)

        TapHandler {
            acceptedButtons: Qt.LeftButton
            onDoubleTapped: win.maxed ? win.showNormal() : win.showMaximized()
        }
        DragHandler {
            id: arrastreVentana
            objectName: "arrastreVentana"
            target: null
            grabPermissions: PointerHandler.TakeOverForbidden
            onActiveChanged: if (active) win.startSystemMove()
        }
        Semaforo { z: 30; x: win.derecha ? marco.width - width - 16 : 18; y: 17 }

        // ---------- barra lateral ----------
        Rectangle {
            visible: !win.tapada          // detrás de la vista grande no se pinta: no se ve
            id: lado
            x: 8; y: 8; width: 224; height: parent.height - 16
            radius: 16; color: win.suave
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; anchors.topMargin: 38
                spacing: 3
                TextField {
                    id: campoBusca
                    Layout.fillWidth: true; Layout.bottomMargin: 8
                    placeholderText: "Buscar"; placeholderTextColor: win.sub; color: win.texto
                    leftPadding: 14
                    background: Rectangle { implicitHeight: 32; radius: 16; color: win.suave; border.color: campoBusca.activeFocus ? win.acento : win.linea }
                    onTextChanged: {
                        if (text && (win.vista === "carpetas" || win.vista === "ecualizador")) win.vista = "canciones"
                        win.busca = text
                    }
                    Keys.onEscapePressed: { text = ""; focus = false }
                }
                Entrada { text: "Canciones"; d: win.iNota; sel: win.vista === "canciones"; onClicked: win.ir("canciones") }
                Entrada { text: "Álbumes"; d: "M4 4 H20 V20 H4 Z M12 9 A3 3 0 1 1 11.9 9 Z"; sel: win.vista === "albumes" || win.vista === "album"; onClicked: win.ir("albumes") }
                Entrada { text: "Artistas"; d: "M12 12 A4 4 0 1 1 12.1 12 Z M4 21 C4 16 8 14 12 14 C16 14 20 16 20 21"; sel: win.vista === "artistas" || win.vista === "artista"; onClicked: win.ir("artistas") }
                Entrada { text: "Favoritos"; d: win.iCora; sel: win.vista === "favoritos"; onClicked: win.ir("favoritos") }
                Label { text: "Listas"; color: win.sub; font.pixelSize: 12; font.weight: Font.Bold; leftPadding: 10; topPadding: 12 }
                ListView {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; spacing: 3
                    interactive: contentHeight > height
                    model: Object.keys(win.listas)
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: Entrada {
                        required property string modelData
                        width: ListView.view.width
                        text: modelData; d: win.iCola
                        sel: win.vista === "lista" && win.detalle === modelData
                        onClicked: win.ir("lista", modelData)
                    }
                }
                Entrada { text: "Lista nueva"; d: "M12 5 V19 M5 12 H19"; onClicked: elegirLista.para(null) }
                Entrada { text: "Ecualizador"; d: win.iEq; sel: win.vista === "ecualizador"; onClicked: win.ir("ecualizador") }
                Entrada { text: "Carpetas de música"; d: "M3 6 H9 L11 8 H21 V19 H3 Z"; sel: win.vista === "carpetas"; onClicked: win.ir("carpetas") }
                // cerrar la ventana deja la música sonando; esto la detiene y cierra del todo
                Entrada { text: "Salir de Música"; d: "M12 3 V12 M7 6 A8 8 0 1 0 17 6"; onClicked: { win.guardarYa(); Qt.quit() } }
            }
        }

        // ---------- contenido ----------
        Item {
            visible: !win.tapada
            id: centro
            x: lado.x + lado.width + 14; y: 8
            width: parent.width - x - 14; height: parent.height - 16

            RowLayout {
                id: cabecera
                width: parent.width; height: 84
                spacing: 12
                anchors.rightMargin: 0
                Redondo {
                    visible: win.vista === "album" || win.vista === "artista"
                    d: "M15 5 L8 12 L15 19"; relleno: false; Accessible.name: "Volver"
                    onClicked: win.ir(win.vista === "album" ? "albumes" : "artistas")
                }
                Portada { visible: win.vista === "album"; Layout.preferredWidth: 72; Layout.preferredHeight: 72; radio: 12; fuente: win.vista === "album" && win.visibles.length ? win.visibles[0].c : "" }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 0
                    Label { Layout.fillWidth: true; text: win.encabezado; color: win.texto; font.pixelSize: 28; font.weight: Font.ExtraBold; elide: Text.ElideRight }
                    Label {
                        Layout.fillWidth: true; color: win.sub; font.pixelSize: 13; elide: Text.ElideRight
                        visible: win.vista !== "carpetas" && win.vista !== "ecualizador"
                        readonly property int n: win.esRejilla ? win.fichas.length : win.visibles.length
                        text: (win.vista === "album" ? win.detalle.split("\u001f")[1] + " · " : "") + n + " "
                            + (win.vista === "albumes" ? (n === 1 ? "álbum" : "álbumes") : win.vista === "artistas" ? (n === 1 ? "artista" : "artistas") : (n === 1 ? "canción" : "canciones"))
                    }
                }
                Boton { visible: !win.esRejilla && win.vista !== "carpetas" && win.vista !== "ecualizador"; enabled: win.visibles.length > 0; principal: true; text: "▶  Reproducir"; onClicked: win.tocarLista(win.visibles, 0, false) }
                Boton { visible: !win.esRejilla && win.vista !== "carpetas" && win.vista !== "ecualizador"; enabled: win.visibles.length > 0; text: "Aleatorio"; onClicked: win.tocarLista(win.visibles, -1, true) }
                Boton { visible: win.vista === "lista"; text: "Borrar lista"; onClicked: win.borrarLista(win.detalle) }
                Item { visible: win.derecha; Layout.preferredWidth: 62 }
            }

            Item {
                id: hoja
                y: cabecera.height; width: parent.width; height: parent.height - y
                ParallelAnimation {
                    id: entra
                    NumberAnimation { target: hoja; property: "opacity"; from: 0; to: 1; duration: 260 }
                    NumberAnimation { target: subir; property: "y"; from: 22; to: 0; duration: 420; easing.type: Easing.OutCubic }
                }
                transform: Translate { id: subir }

                ListView {
                    id: listaCanciones
                    anchors.fill: parent
                    visible: !win.esRejilla && win.vista !== "carpetas" && win.vista !== "ecualizador"
                    clip: true; spacing: 2
                    model: win.visibles
                    reuseItems: true
                    bottomMargin: 100
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    delegate: AbstractButton {
                        id: fila
                        required property var modelData
                        required property int index
                        readonly property bool esta: win.actual !== null && win.actual.p === modelData.p
                        width: ListView.view.width - 10; height: 50
                        hoverEnabled: true
                        focusPolicy: Qt.NoFocus
                        scale: down ? 0.99 : 1
                        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                        onClicked: win.tocarLista(win.visibles, index)
                        background: Rectangle { radius: 12; color: fila.esta ? Qt.rgba(0.04, 0.52, 1, 0.18) : fila.hovered ? win.suave : "transparent" }
                        contentItem: RowLayout {
                            spacing: 12
                            Portada {
                                Layout.leftMargin: 6; Layout.preferredWidth: 40; Layout.preferredHeight: 40; radio: 7; pide: 96
                                fuente: fila.modelData.c
                                Rectangle {
                                    anchors.fill: parent; radius: 7; color: "#88000000"
                                    visible: fila.esta || fila.hovered
                                    Row {   // barras que bailan mientras suena
                                        anchors.centerIn: parent; spacing: 3
                                        visible: fila.esta && win.sonando
                                        Repeater {
                                            model: 3
                                            delegate: Rectangle {
                                                required property int index
                                                width: 4; radius: 2; color: "white"; height: 6; anchors.verticalCenter: parent.verticalCenter
                                                SequentialAnimation on height {
                                                    running: fila.esta && win.sonando && win.visible && !win.tapada && !win.modesto; loops: Animation.Infinite
                                                    NumberAnimation { to: 20 - index * 3; duration: 300 + index * 90; easing.type: Easing.InOutSine }
                                                    NumberAnimation { to: 6 + index * 2; duration: 260 + index * 70; easing.type: Easing.InOutSine }
                                                }
                                                // equipos modestos: bailan a saltos (8 por segundo), no a 60
                                                Timer {
                                                    interval: 125; repeat: true
                                                    running: win.modesto && fila.esta && win.sonando && win.visible && !win.tapada
                                                    onTriggered: parent.height = 6 + Math.random() * (14 - index * 3)
                                                }
                                            }
                                        }
                                    }
                                    Icono { anchors.centerIn: parent; visible: !(fila.esta && win.sonando); d: win.iPlay; tinta: "white"; scale: 0.7 }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.preferredWidth: 3; spacing: 0
                                Label { Layout.fillWidth: true; text: fila.modelData.t; color: fila.esta ? win.acento : win.texto; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                Label { Layout.fillWidth: true; text: fila.modelData.a; color: win.sub; font.pixelSize: 12; elide: Text.ElideRight }
                            }
                            Label { Layout.fillWidth: true; Layout.preferredWidth: 2; visible: listaCanciones.width > 620; text: fila.modelData.al; color: win.sub; font.pixelSize: 13; elide: Text.ElideRight }
                            Redondo { d: win.iCora; relleno: !!win.favs[fila.modelData.p]; activo: relleno; icono: 16; opacity: relleno || fila.hovered || hovered ? 1 : 0; Accessible.name: "Favorito"; onClicked: win.favorito(fila.modelData.p) }
                            Label { Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight; text: fila.modelData.d ? win.tiempo(fila.modelData.d) : ""; color: win.sub; font.pixelSize: 13 }
                            Redondo { id: mas; d: "M5 10.5 A1.5 1.5 0 1 1 4.9 10.5 Z M12 10.5 A1.5 1.5 0 1 1 11.9 10.5 Z M19 10.5 A1.5 1.5 0 1 1 18.9 10.5 Z"; Accessible.name: "Más"; onClicked: menu.para(fila.modelData, mas) }
                        }
                    }
                }

                GridView {
                    id: rejilla
                    anchors.fill: parent
                    visible: win.esRejilla
                    clip: true
                    model: win.fichas
                    readonly property int columnas: Math.max(2, Math.floor(width / 176))
                    cellWidth: Math.floor(width / columnas); cellHeight: cellWidth + 46
                    bottomMargin: 100
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    delegate: AbstractButton {
                        id: ficha
                        required property var modelData
                        width: rejilla.cellWidth; height: rejilla.cellHeight
                        hoverEnabled: true
                        focusPolicy: Qt.NoFocus
                        onClicked: win.ir(win.vista === "albumes" ? "album" : "artista", modelData.k)
                        contentItem: Column {
                            padding: 8; spacing: 4
                            scale: ficha.down ? 0.95 : ficha.hovered ? 1.04 : 1
                            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
                            Portada { width: ficha.width - 16; height: width; radio: win.vista === "artistas" ? width / 2 : 14; pide: 300; fuente: ficha.modelData.c }
                            Label { width: ficha.width - 16; text: ficha.modelData.nombre; color: win.texto; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight; horizontalAlignment: win.vista === "artistas" ? Text.AlignHCenter : Text.AlignLeft }
                            Label { width: ficha.width - 16; visible: text !== ""; text: ficha.modelData.sub; color: win.sub; font.pixelSize: 12; elide: Text.ElideRight }
                        }
                    }
                }

                EcualizadorVista {
                    anchors.fill: parent
                    visible: win.vista === "ecualizador"
                    eq: win.eqDatos
                    texto: win.texto
                    sub: win.sub
                    suave: win.suave
                    linea: win.linea
                    acento: win.acento
                    oscuro: win.oscuro
                    onFijarActivo: (a) => Puente.eqFijarActivo(a)
                    onFijarPreamp: (db) => Puente.eqFijarPreamp(db)
                    onFijarAutoPreamp: (ap) => Puente.eqFijarAutoPreamp(ap)
                    onFijarBanda: (i, db) => Puente.eqFijarBanda(i, db)
                    onAplicarPreset: (n) => Puente.eqAplicarPreset(n)
                    onGuardarPreset: (n) => Puente.eqGuardarPreset(n)
                    onBorrarPreset: (n) => Puente.eqBorrarPreset(n)
                    onReiniciar: () => Puente.eqReiniciar()
                }

                ColumnLayout {   // carpetas
                    width: parent.width; spacing: 8
                    visible: win.vista === "carpetas"
                    Label { text: "IslaUI busca canciones en estas carpetas:"; color: win.sub }
                    Repeater {
                        model: win.carpetas
                        delegate: Rectangle {
                            required property string modelData
                            Layout.fillWidth: true; implicitHeight: 48; radius: 14; color: win.suave
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 8
                                Label { Layout.fillWidth: true; text: parent.parent.modelData; color: win.texto; elide: Text.ElideMiddle }
                                Boton { text: "Quitar"; onClicked: { var r = parent.parent.modelData; win.carpetas = win.carpetas.filter(c => c !== r); win.leyendo = true; Puente.quitarCarpeta(r) } }
                            }
                        }
                    }
                    Row {
                        spacing: 8
                        Boton { principal: true; text: "+  Añadir carpeta"; onClicked: dialogoCarpeta.open() }
                        Boton { text: "Volver a buscar"; onClicked: { win.leyendo = true; Puente.escanear() } }
                    }
                    Label { text: "Quitar una carpeta no borra ningún archivo."; color: win.sub; font.pixelSize: 12 }
                }

                Column {   // vacío
                    anchors.centerIn: parent; spacing: 12
                    visible: win.vista !== "carpetas" && win.vista !== "ecualizador" && (win.esRejilla ? win.fichas.length === 0 : win.visibles.length === 0)
                    BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: win.leyendo; visible: running }
                    Icono { anchors.horizontalCenter: parent.horizontalCenter; visible: !win.leyendo; d: win.iNota; tinta: win.sub; scale: 2; height: 48 }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter; color: win.sub; font.pixelSize: 15
                        text: win.leyendo ? "Buscando tu música…" : win.busca ? "Sin resultados" : win.vista === "favoritos" ? "Toca el corazón de una canción para verla aquí"
                            : win.vista === "lista" ? "Añade canciones desde el botón ⋯" : "Todavía no hay canciones"
                    }
                    Boton { anchors.horizontalCenter: parent.horizontalCenter; principal: true; visible: !win.leyendo && !win.canciones.length; text: "Añadir una carpeta"; onClicked: dialogoCarpeta.open() }
                }
            }

            // ---------- barra de reproducción ----------
            Rectangle {
                id: barra
                width: parent.width; height: 82
                radius: 24
                // se anima cuánto asoma y no la posición: al maximizar no se queda atrás
                property real asoma: win.actual ? 1 : 0
                Behavior on asoma { NumberAnimation { duration: 460; easing.type: Easing.OutBack } }
                y: parent.height + 20 - asoma * (height + 24)
                color: win.oscuro ? Qt.rgba(0.17, 0.17, 0.19, 0.96) : Qt.rgba(1, 1, 1, 0.95)
                border.color: win.oscuro ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.08)
                MouseArea { anchors.fill: parent }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                    spacing: 8
                    AbstractButton {
                        Layout.preferredWidth: 58; Layout.preferredHeight: 58
                        focusPolicy: Qt.NoFocus; hoverEnabled: true
                        Accessible.name: "Pantalla de reproducción"
                        scale: down ? 0.92 : hovered ? 1.06 : 1
                        Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }
                        contentItem: Portada { radio: 10; fuente: win.actual ? win.actual.c : "" }
                        onClicked: grande.abierta = true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.minimumWidth: 120; spacing: 1
                        Label { Layout.fillWidth: true; text: win.actual ? win.actual.t : ""; color: win.texto; font.weight: Font.Bold; elide: Text.ElideRight }
                        Label { Layout.fillWidth: true; text: win.actual ? win.actual.a : ""; color: win.sub; font.pixelSize: 12; elide: Text.ElideRight }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Label { text: win.tiempo(win.avance); color: win.sub; font.pixelSize: 11 }
                            Barra { Layout.fillWidth: true; from: 0; to: Math.max(1, win.duracion); value: win.avance; onMoved: win.mover(value) }
                            Label { text: win.tiempo(win.duracion); color: win.sub; font.pixelSize: 11 }
                        }
                    }
                    Redondo { d: win.iAzar; relleno: false; activo: win.aleatorio; Accessible.name: "Aleatorio"; onClicked: win.aleatorio = !win.aleatorio }
                    Redondo { d: win.iAnt; Accessible.name: "Anterior"; onClicked: win.anterior() }
                    Redondo { d: win.sonando ? win.iPausa : win.iPlay; principal: true; implicitWidth: 44; implicitHeight: 44; Accessible.name: "Reproducir o pausar"; onClicked: win.alternar() }
                    Redondo { d: win.iSig; Accessible.name: "Siguiente"; onClicked: win.siguiente(false) }
                    Redondo {
                        d: win.iRepe; relleno: false; activo: win.repetir > 0; Accessible.name: "Repetir"; onClicked: win.repetir = (win.repetir + 1) % 3
                        Label { visible: win.repetir === 2; anchors.right: parent.right; anchors.top: parent.top; text: "1"; color: win.acento; font.pixelSize: 11; font.weight: Font.Bold }
                    }
                    Redondo { d: win.iCola; relleno: false; activo: colaPanel.abierta; Accessible.name: "Cola"; onClicked: colaPanel.abierta = !colaPanel.abierta }
                    Redondo { d: win.iEq; relleno: false; activo: win.vista === "ecualizador" || !!win.eqDatos.enabled; Accessible.name: "Ecualizador"; onClicked: { grande.abierta = false; win.ir(win.vista === "ecualizador" ? "canciones" : "ecualizador") } }
                    Barra { Layout.preferredWidth: 84; visible: barra.width > 720; from: 0; to: 1; value: win.volumen; onMoved: win.volumen = value }
                }
            }
        }

        // ---------- cola ----------
        Rectangle {
            id: colaPanel
            property bool abierta: false
            z: 10
            width: 320; height: parent.height - 120
            y: 8
            property real asoma: abierta ? 1 : 0
            Behavior on asoma { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
            x: parent.width + 10 - asoma * (width + 18)
            visible: asoma > 0
            radius: 18
            color: win.oscuro ? "#f7232327" : "#f7f7f7fa"
            border.color: win.linea
            MouseArea { anchors.fill: parent; onWheel: (w) => w.accepted = true }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 12; anchors.topMargin: 34
                RowLayout {
                    Label { Layout.fillWidth: true; text: "A continuación"; color: win.texto; font.pixelSize: 18; font.weight: Font.Bold }
                    Boton { text: "Cerrar"; onClicked: colaPanel.abierta = false }
                }
                ListView {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; spacing: 2
                    model: colaPanel.abierta ? win.cola.slice(win.pos + 1, win.pos + 101) : []
                    delegate: AbstractButton {
                        id: fc
                        required property var modelData
                        required property int index
                        width: ListView.view.width; height: 46
                        hoverEnabled: true; focusPolicy: Qt.NoFocus
                        onClicked: win.poner(win.pos + 1 + index, true)
                        background: Rectangle { radius: 10; color: fc.hovered ? win.suave : "transparent" }
                        contentItem: RowLayout {
                            spacing: 10
                            Portada { Layout.leftMargin: 4; Layout.preferredWidth: 36; Layout.preferredHeight: 36; radio: 6; pide: 80; fuente: fc.modelData.c }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 0
                                Label { Layout.fillWidth: true; text: fc.modelData.t; color: win.texto; font.pixelSize: 13; elide: Text.ElideRight }
                                Label { Layout.fillWidth: true; text: fc.modelData.a; color: win.sub; font.pixelSize: 11; elide: Text.ElideRight }
                            }
                        }
                    }
                }
            }
        }

        // ---------- pantalla de reproducción ----------
        Item {
            id: grande
            property bool abierta: false
            z: 20
            anchors.fill: parent
            opacity: abierta ? 1 : 0
            visible: opacity > 0
            scale: abierta ? 1 : 0.94
            readonly property bool mover: win.sonando && win.visibility !== Window.Minimized
            // en la vista CD el fondo late con los graves de la canción
            readonly property bool escuchando: abierta && vista === "estuche" && mover && !win.modesto
            property real pulso: 0
            Behavior on pulso { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
            onEscuchandoChanged: { Puente.escuchar(escuchando); if (!escuchando) pulso = 0 }
            Connections { target: Puente; enabled: grande.escuchando; function onNivel(v) { grande.pulso = v } }
            readonly property string animada: !visible || !win.actual || win.modesto ? ""
                : Puente.animada(win.actual.p) || (win.actual.c.endsWith(".gif") ? win.actual.c : "")
            readonly property bool conPortada: win.actual !== null && win.actual.c !== ""
            readonly property string colorDe: vista === "estuche" && estante.elegido && estante.elegido.c ? estante.elegido.c
                : win.actual ? win.actual.c : ""
            // sin portada no hay nada que enseñar en grande: se queda la vista sencilla
            readonly property string vista: conPortada && GraphicsInfo.api !== GraphicsInfo.Software ? win.vistaGrande : "portada"
            Behavior on opacity { NumberAnimation { duration: 280 } }
            Behavior on scale { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }

            Item {
                id: laEscena
                anchors.fill: parent
                // los colores de la portada: una imagen diminuta estirada queda como un desenfoque
                Rectangle { id: fondoMascara; anchors.fill: parent; radius: win.r; visible: false; layer.enabled: true }
                Item {
                    id: fondo
                    anchors.fill: parent
                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && !win.maxed
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: fondoMascara; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                    Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "#2d3a63" } GradientStop { position: 1; color: "#151722" } } }
                    Image { anchors.fill: parent; visible: !lienzo.visible; source: grande.colorDe; sourceSize: Qt.size(6, 6); smooth: true; asynchronous: true }
                    // fondo en movimiento, como en Cider: la portada girando despacio y muy desenfocada.
                    // Se dibuja en pequeño y se estira: así casi no le cuesta nada a la gráfica
                    Item {
                        id: lienzo
                        visible: !win.modesto && GraphicsInfo.api !== GraphicsInfo.Software && grande.colorDe !== ""
                        width: 200; height: 200; clip: true
                        transform: Scale { xScale: fondo.width / 200; yScale: fondo.height / 200 }
                        layer.enabled: visible
                        layer.smooth: true
                        layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 48; saturation: 0.45; autoPaddingEnabled: false }
                        Repeater {
                            model: [ { lado: 330, x: -65, y: -65, ms: 46000, giro: 360 }, { lado: 190, x: -50, y: -40, ms: 31000, giro: -360 },
                                     { lado: 170, x: 75, y: 70, ms: 38000, giro: 360 } ]
                            delegate: Image {
                                id: capa
                                required property var modelData
                                x: modelData.x; y: modelData.y; width: modelData.lado; height: width
                            required property int index
                            scale: 1 + grande.pulso * [0.1, 0.42, 0.3][index]
                                source: grande.colorDe
                                sourceSize: Qt.size(48, 48); smooth: true; asynchronous: true
                                // al pausar la canción el fondo se queda quieto
                                NumberAnimation on rotation {
                                    from: 0; to: capa.modelData.giro; duration: capa.modelData.ms; loops: Animation.Infinite
                                    running: grande.visible && !win.modesto; paused: running && (!win.sonando || win.visibility === Window.Minimized)
                                }
                            }
                        }
                    }
                    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.45 - 0.24 * grande.pulso }
                }
                MouseArea {
                    anchors.fill: parent
                    onWheel: (w) => w.accepted = true
                    DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
                }
                VistaInmersiva {
                    anchors.fill: parent
                    opacity: grande.vista === "inmersiva" ? 1 : 0
                    visible: grande.visible && opacity > 0
                    scale: 0.93 + 0.07 * opacity
                    Behavior on opacity { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    portada: win.actual ? win.actual.c : ""
                    animada: grande.vista === "inmersiva" ? grande.animada : ""
                    mover: grande.mover && !win.modesto
                }
                VistaEstuche {
                    id: estante
                    tres: grande.visible && !win.modesto
                    quieto: win.modesto
                    onLento: Puente.vaLento()
                    anchors.fill: parent
                    anchors.topMargin: 56; anchors.bottomMargin: 146
                    opacity: grande.vista === "estuche" ? 1 : 0
                    visible: grande.visible && opacity > 0
                    scale: 0.93 + 0.07 * opacity
                    Behavior on opacity { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    albumes: win.albumes
                    canciones: win.canciones
                    claveDe: win.claveAlbum
                    sonandoRuta: win.actual ? win.actual.p : ""
                    claveSonando: win.actual ? win.claveAlbum(win.actual) : ""
                    mover: grande.mover
                    onTocar: (lista, i) => win.tocarLista(lista, i)
                }
            }
            // arriba: volver y elegir cómo se ve
            Row {
                id: arriba
                anchors.horizontalCenter: parent.horizontalCenter; y: 12; spacing: 10
                Redondo {
                    d: "M5 9 L12 15 L19 9"; relleno: false; tinta: "white"; Accessible.name: "Volver a la biblioteca"
                    onClicked: grande.abierta = false
                }
                Cristal {
                    id: selector
                    visible: grande.conPortada && GraphicsInfo.api !== GraphicsInfo.Software
                    width: modos.width + 8; height: 34
                    escena: laEscena
                    plano: win.modesto
                    zona: Qt.rect(arriba.x + x, arriba.y + y, width, height)
                    Rectangle {
                        x: 4 + 80 * Math.max(0, ["inmersiva", "portada", "estuche"].indexOf(win.vistaGrande)); y: 4
                        width: 78; height: 26; radius: 13; color: "#40ffffff"
                        Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                    }
                    Row {
                        id: modos
                        anchors.centerIn: parent; spacing: 2
                        Repeater {
                            model: [ { id: "inmersiva", t: "Completa" }, { id: "portada", t: "Portada" }, { id: "estuche", t: "CD" } ]
                            delegate: AbstractButton {
                                id: modo
                                required property var modelData
                                width: 78; height: 26; focusPolicy: Qt.NoFocus; hoverEnabled: true
                                scale: down ? 0.94 : 1
                                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                                onClicked: { win.vistaGrande = modelData.id; guardado.restart() }
                                background: Rectangle { radius: 13; color: modo.hovered && win.vistaGrande !== modo.modelData.id ? "#1cffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 180 } } }
                                contentItem: Label { text: modo.modelData.t; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            }
                        }
                    }
                }
            }
            // píldora de cristal con los controles, para las vistas grandes
            Cristal {
                id: capsula
                // si el álbum del centro ya es el que suena, sobra: se esconde
                opacity: grande.vista === "estuche" && estante.elegido !== null && !suyo ? 1 : 0
                visible: opacity > 0
                enabled: opacity > 0.9
                Behavior on opacity { NumberAnimation { duration: 260 } }
                readonly property bool suyo: estante.elegido !== null && win.actual !== null && estante.elegido.k === win.claveAlbum(win.actual)
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: pildora.top; anchors.bottomMargin: 12 - 16 * (1 - opacity)
                width: filaCd.implicitWidth + 24; height: 46
                Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
                escena: laEscena
                plano: win.modesto
                zona: Qt.rect(x, y, width, height)
                clip: true
                MouseArea { anchors.fill: parent }
                Row {
                    id: filaCd
                    anchors.centerIn: parent; spacing: 12
                    Capsulita { text: "‹"; Accessible.name: "Álbum anterior"; enabled: estante.sel > 0; onClicked: estante.pasar(-1) }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: (estante.sel + 1) + " / " + win.albumes.length; color: "#80ffffff"; font.pixelSize: 11 }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(230, Math.max(90, nombreAlbum.implicitWidth, nombreArtista.implicitWidth))
                        Label { id: nombreAlbum; width: parent.width; text: estante.elegido ? estante.elegido.nombre : ""; color: "white"; font.pixelSize: 12; font.weight: Font.Bold; elide: Text.ElideRight }
                        Label { id: nombreArtista; width: parent.width; text: estante.elegido ? estante.elegido.sub : ""; color: "#8cffffff"; font.pixelSize: 11; elide: Text.ElideRight }
                    }
                    Capsulita { text: estante.abierto ? "Cerrar" : "Abrir"; onClicked: estante.abierto = !estante.abierto }
                    Capsulita {
                        fuerte: true
                        text: "▶  Reproducir"
                        onClicked: win.tocarLista(estante.cancionesDe(estante.elegido.k), 0)
                    }
                    Capsulita { text: "Ahora suena"; visible: win.actual !== null; onClicked: { estante.abierto = false; estante.irASonando() } }
                    Capsulita { text: "›"; Accessible.name: "Álbum siguiente"; enabled: estante.sel < win.albumes.length - 1; onClicked: estante.pasar(1) }
                }
            }
            Cristal {
                id: pildora
                opacity: grande.vista !== "portada" ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 280 } }
                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 18
                width: Math.min(parent.width - 32, 720); height: 64
                escena: laEscena
                plano: win.modesto
                zona: Qt.rect(x, y, width, height)
                MouseArea { anchors.fill: parent }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 4
                    Redondo { tinta: "white"; d: win.iAzar; relleno: false; activo: win.aleatorio; Accessible.name: "Aleatorio"; onClicked: win.aleatorio = !win.aleatorio }
                    Redondo { tinta: "white"; d: win.iAnt; icono: 24; Accessible.name: "Anterior"; onClicked: win.anterior() }
                    Redondo { tinta: "white"; d: win.sonando ? win.iPausa : win.iPlay; implicitWidth: 44; implicitHeight: 44; icono: 30; Accessible.name: "Reproducir o pausar"; onClicked: win.alternar() }
                    Redondo { tinta: "white"; d: win.iSig; icono: 24; Accessible.name: "Siguiente"; onClicked: win.siguiente(false) }
                    Redondo { tinta: "white"; d: win.iRepe; relleno: false; activo: win.repetir > 0; Accessible.name: "Repetir"; onClicked: win.repetir = (win.repetir + 1) % 3 }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 6; spacing: 0
                        Label { Layout.fillWidth: true; text: win.actual ? win.actual.t : ""; color: "white"; font.pixelSize: 13; font.weight: Font.Bold; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter }
                        Label { Layout.fillWidth: true; text: win.actual ? win.actual.a + " · " + win.actual.al : ""; color: "#99ffffff"; font.pixelSize: 11; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter }
                        Barra { Layout.fillWidth: true; tinta: "white"; from: 0; to: Math.max(1, win.duracion); value: win.avance; onMoved: win.mover(value) }
                    }
                    Label { text: "-" + win.tiempo(Math.max(0, win.duracion - win.avance)); color: "#99ffffff"; font.pixelSize: 11 }
                    Redondo { d: win.iCora; tinta: "white"; relleno: win.actual !== null && !!win.favs[win.actual.p]; Accessible.name: "Favorito"; onClicked: if (win.actual) win.favorito(win.actual.p) }
                }
            }
            Column {
                id: columna
                opacity: grande.vista === "portada" ? 1 : 0
                visible: grande.visible && opacity > 0
                scale: 0.93 + 0.07 * opacity
                Behavior on opacity { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 10
                spacing: 14
                width: Math.min(parent.width - 80, 440)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property real tam: Math.max(180, Math.min(parent.width, grande.height - 310))
                    width: tam; height: tam
                    Item {
                        anchors.fill: parent
                        scale: win.sonando ? 1 : 0.82      // respira al pausar, como en los reproductores de Apple
                        Behavior on scale { NumberAnimation { duration: 560; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                        Portada { anchors.fill: parent; visible: !viva.lista; radio: 22; pide: 700; fuente: win.actual ? win.actual.c : "" }
                        // carátula viva: sin video, la propia portada se acerca, flota inclinada y la cruza un reflejo
                        // el margen transparente alrededor es lo que alisa las orillas al inclinarse
                        Item {
                            id: bastidor
                            anchors.fill: parent; anchors.margins: -4
                            visible: viva.lista
                            layer.enabled: visible
                            layer.smooth: true
                            transform: [
                                Rotation { origin.x: bastidor.width / 2; origin.y: bastidor.height / 2; axis { x: 0; y: 1; z: 0 } angle: 7 * Math.sin(viva.a) },
                                Rotation { origin.x: bastidor.width / 2; origin.y: bastidor.height / 2; axis { x: 1; y: 0; z: 0 } angle: 4.5 * Math.sin(2 * viva.a) }
                            ]
                            Item {
                                id: viva
                                anchors.fill: parent; anchors.margins: 4
                                readonly property bool lista: !win.modesto && GraphicsInfo.api !== GraphicsInfo.Software && !movida.item && foto.status === Image.Ready
                                property real fase: 0           // una vuelta completa; todo lo demás sale de aquí y el bucle no se nota
                                readonly property real a: fase * 2 * Math.PI
                                NumberAnimation on fase {
                                    from: 0; to: 1; duration: 16000; loops: Animation.Infinite
                                    running: grande.visible && viva.lista; paused: running && (!win.sonando || win.visibility === Window.Minimized)
                                }
                                layer.enabled: visible
                                layer.smooth: true
                                layer.effect: MultiEffect { maskEnabled: true; maskSource: mascaraAnimada; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                                Image {
                                    id: foto
                                    width: parent.width; height: parent.height
                                    source: win.actual ? win.actual.c : ""
                                    sourceSize: Qt.size(1000, 1000); asynchronous: true; smooth: true; mipmap: true
                                    fillMode: Image.PreserveAspectCrop
                                    scale: 1.025 - 0.015 * Math.cos(viva.a)
                                    x: parent.width * 0.4 * Math.sin(viva.a) * (scale - 1)
                                    y: parent.height * 0.4 * Math.sin(2 * viva.a) * (scale - 1)
                                }
                                Rectangle {   // el reflejo pasa en la primera tercera parte de cada vuelta
                                    readonly property real paso: Math.min(1, viva.fase * 3)
                                    width: parent.width * 0.55; height: parent.height * 2
                                    y: -parent.height / 2
                                    x: -width * 1.6 + paso * (parent.width + width * 2.6)
                                    rotation: 18
                                    visible: paso < 1
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: "#00ffffff" }
                                        GradientStop { position: 0.5; color: "#38ffffff" }
                                        GradientStop { position: 1; color: "#00ffffff" }
                                    }
                                }
                            }
                        }
                        // carátula animada, si hay una junto a la canción (manda sobre la viva)
                        CaratulaMovida {
                            id: movida
                            anchors.fill: parent
                            fuente: grande.vista === "portada" ? grande.animada : ""
                            mover: grande.mover
                            layer.enabled: item !== null && GraphicsInfo.api !== GraphicsInfo.Software
                            layer.effect: MultiEffect { maskEnabled: true; maskSource: mascaraAnimada; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                        }
                        Rectangle { id: mascaraAnimada; anchors.fill: parent; radius: 22; visible: false; layer.enabled: true }
                    }
                }
                RowLayout {
                    width: parent.width
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 0
                        Label { Layout.fillWidth: true; text: win.actual ? win.actual.t : ""; color: "white"; font.pixelSize: 22; font.weight: Font.Bold; elide: Text.ElideRight }
                        Label { Layout.fillWidth: true; text: win.actual ? win.actual.a : ""; color: "#b3ffffff"; font.pixelSize: 16; elide: Text.ElideRight }
                    }
                    Redondo { d: win.iCora; tinta: "white"; relleno: win.actual !== null && !!win.favs[win.actual.p]; Accessible.name: "Favorito"; onClicked: if (win.actual) win.favorito(win.actual.p) }
                    Redondo { id: masGrande; tinta: "white"; d: "M5 10.5 A1.5 1.5 0 1 1 4.9 10.5 Z M12 10.5 A1.5 1.5 0 1 1 11.9 10.5 Z M19 10.5 A1.5 1.5 0 1 1 18.9 10.5 Z"; Accessible.name: "Más"; onClicked: menu.para(win.actual, masGrande) }
                }
                Column {
                    width: parent.width
                    Barra { width: parent.width; tinta: "white"; from: 0; to: Math.max(1, win.duracion); value: win.avance; onMoved: win.mover(value) }
                    RowLayout {
                        width: parent.width
                        Label { text: win.tiempo(win.avance); color: "#99ffffff"; font.pixelSize: 12 }
                        Item { Layout.fillWidth: true }
                        Label { text: "-" + win.tiempo(Math.max(0, win.duracion - win.avance)); color: "#99ffffff"; font.pixelSize: 12 }
                    }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 22
                    Redondo { anchors.verticalCenter: parent.verticalCenter; tinta: "white"; d: win.iAzar; relleno: false; activo: win.aleatorio; Accessible.name: "Aleatorio"; onClicked: win.aleatorio = !win.aleatorio }
                    Redondo { anchors.verticalCenter: parent.verticalCenter; tinta: "white"; d: win.iAnt; implicitWidth: 48; implicitHeight: 48; icono: 30; Accessible.name: "Anterior"; onClicked: win.anterior() }
                    Redondo { tinta: "white"; d: win.sonando ? win.iPausa : win.iPlay; implicitWidth: 68; implicitHeight: 68; icono: 42; Accessible.name: "Reproducir o pausar"; onClicked: win.alternar() }
                    Redondo { anchors.verticalCenter: parent.verticalCenter; tinta: "white"; d: win.iSig; implicitWidth: 48; implicitHeight: 48; icono: 30; Accessible.name: "Siguiente"; onClicked: win.siguiente(false) }
                    Redondo { anchors.verticalCenter: parent.verticalCenter; tinta: "white"; d: win.iRepe; relleno: false; activo: win.repetir > 0; Accessible.name: "Repetir"; onClicked: win.repetir = (win.repetir + 1) % 3 }
                }
                Barra { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width * 0.7; tinta: "white"; from: 0; to: 1; value: win.volumen; onMoved: win.volumen = value }
            }
        }

        Rectangle {   // avisos
            z: 40
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: win.mensaje ? 106 : -60
            Behavior on anchors.bottomMargin { NumberAnimation { duration: 340; easing.type: Easing.OutBack } }
            visible: anchors.bottomMargin > -55
            width: aviso.implicitWidth + 32; height: 40; radius: 20
            color: win.oscuro ? "#f23a3a3e" : "#f22c2c2e"
            Label { id: aviso; anchors.centerIn: parent; color: "white"; text: win.mensaje }
        }
    }

    // redimensionar desde los bordes
    Repeater {
        model: [Qt.LeftEdge, Qt.RightEdge, Qt.TopEdge, Qt.BottomEdge, Qt.LeftEdge | Qt.TopEdge, Qt.RightEdge | Qt.TopEdge, Qt.LeftEdge | Qt.BottomEdge, Qt.RightEdge | Qt.BottomEdge]
        delegate: MouseArea {
            required property int modelData
            parent: win.contentItem
            z: 100
            visible: !win.maxed
            readonly property bool izq: modelData & Qt.LeftEdge
            readonly property bool der: modelData & Qt.RightEdge
            readonly property bool arr: modelData & Qt.TopEdge
            readonly property bool aba: modelData & Qt.BottomEdge
            readonly property bool esquina: (izq || der) && (arr || aba)
            width: esquina ? 14 : (izq || der ? 6 : parent.width - 28)
            height: esquina ? 14 : (arr || aba ? 6 : parent.height - 28)
            x: izq ? 0 : der ? parent.width - width : 14
            y: arr ? 0 : aba ? parent.height - height : 14
            cursorShape: (izq && arr) || (der && aba) ? Qt.SizeFDiagCursor : (der && arr) || (izq && aba) ? Qt.SizeBDiagCursor : izq || der ? Qt.SizeHorCursor : Qt.SizeVerCursor
            onPressed: win.startSystemResize(modelData)
        }
    }
}
