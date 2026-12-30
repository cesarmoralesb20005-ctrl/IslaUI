import QtQml.Models
import QtQuick
import "turno.js" as Turno
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQml
import QtCore
import QtQuick.Controls as QQC
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import "modo.js" as Modo

PlasmoidItem {
    id: root

    // Sin globo informativo al dejar el cursor sobre el widget en el panel
    toolTipMainText: ""
    toolTipSubText: ""

    // ---------------- Estado multimedia ----------------
    property string mStatus: ""
    property string mArtist: ""
    property string mTitle: ""
    property string mArt: ""
    property string artSource: ""
    property bool ccOpen: false

    readonly property string scriptDir: Qt.resolvedUrl("../scripts").toString().replace("file://", "")
    readonly property int txtRender: Screen.devicePixelRatio <= 1.05 ? Text.NativeRendering : Text.QtRendering
    function isRealScreen(s) { return !!s && s.name !== "" && s.width >= 64 && s.height >= 64 }
    readonly property var targetScreen: {
        var screens = Qt.application.screens
        if (!screens || screens.length === 0) return null
        var real = []
        for (var r = 0; r < screens.length; r++)
            if (isRealScreen(screens[r])) real.push(screens[r])
        if (real.length === 0) return null
        var sg = Plasmoid.containment ? Plasmoid.containment.screenGeometry : null
        if (sg && sg.width > 0) {
            for (var i = 0; i < real.length; i++) {
                var s = real[i]
                if (Math.abs(s.virtualX - sg.x) < 2 && Math.abs(s.virtualY - sg.y) < 2
                        && Math.abs(s.width - sg.width) < 2 && Math.abs(s.height - sg.height) < 2)
                    return s
            }
            for (var j = 0; j < real.length; j++) {
                if (Math.abs(real[j].width - sg.width) < 2 && Math.abs(real[j].height - sg.height) < 2)
                    return real[j]
            }
        }
        return real[0]
    }
    Loader {
        id: screenBlur
        source: StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/dynamic-island/blur/BlurImpl.qml"
    }
    function pinScreen(win, customScreen) {
        if (!win) return false
        var s = isRealScreen(customScreen) ? customScreen : root.targetScreen
        if (!isRealScreen(s)) return false
        if (screenBlur.status === Loader.Ready && screenBlur.item && typeof screenBlur.item.pinScreen === "function")
            return screenBlur.item.pinScreen(win, s.name)
        win.screen = s
        return true
    }
    function needsRemap(win, customScreen) {
        if (!win) return false
        var s = isRealScreen(customScreen) ? customScreen : root.targetScreen
        if (!isRealScreen(s)) return false
        if (screenBlur.status === Loader.Ready && screenBlur.item && typeof screenBlur.item.needsRemap === "function")
            return screenBlur.item.needsRemap(win, s.name)
        return !isRealScreen(win.screen) || win.screen.name !== s.name
    }

    // Limpieza única: si una versión anterior dejó el panel con la ocultación desactivada, se restaura
    Component.onCompleted: {
        mediaWatch()
        ctl.run("bash \"" + scriptDir + "/panel.sh\" close")
        dndRead.connectSource("kreadconfig6 --file dynamicislandrc --group General --key dnd --default false")
        readPrefs("horario")
        startWait()
    }

    // si la isla quedó puesta dos veces, se deja una (ver una-sola.sh)
    Timer { interval: 8000; running: true; onTriggered: ctl.run("sh \"" + root.scriptDir + "/una-sola.sh\" # " + Turno.s("main:42")) }

    // versión nueva: avisos.py decide si toca mirar (cada 30 min) y si ya se avisó; va aparte para esperar el clic
    Timer {
        interval: 90000; running: true; repeat: true
        onTriggered: {
            interval = 600000
            ctl.run("systemd-run --user --collect --quiet --unit=islaui-aviso python3 \"" + root.scriptDir + "/avisos.py\" 2>/dev/null # " + Turno.s("main:49"))
        }
    }


    // ---------------- Ajustes de IslaUI ----------------
    property var prefs: ({})
    onPrefsChanged: { Modo.ligero = prefs.ahorro === true; Modo.sinBlur = prefs.sinBlur === true }
    // «Animaciones rápidas»: las gotas duran menos de la mitad y sin cuello líquido
    readonly property bool rapido: prefs.animRapidas === true
    Loader {
        id: ajustes
        active: false
        source: "Ajustes.qml"
        onLoaded: { item.scriptDir = root.scriptDir; item.host = root; item.open() }
    }
    // Los ajustes viven en Configuración de Isla; la ventana propia queda para cuando no está instalada
    function openSettings() {
        settingsOpen.connectSource("b=\"$HOME/.local/bin/cristal-settings\"; if [ -x \"$b\" ] && [ -e \"${XDG_DATA_HOME:-$HOME/.local/share}/islaui/configuracion.islaui\" ]; then setsid -f \"$b\" islaui >/dev/null 2>&1; echo app; else echo ventana; fi # " + Turno.s("main:67"))
    }
    P5Support.DataSource {
        id: settingsOpen
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (String(data["stdout"]).trim() !== "ventana") return
            if (ajustes.item) ajustes.item.open(); else ajustes.active = true
        }
    }
    P5Support.DataSource {
        id: prefsRead
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            try { root.prefs = JSON.parse(data["stdout"]) } catch (e) { }
        }
    }
    function readPrefs(what) { prefsRead.connectSource("python3 \"" + scriptDir + "/ajustes.py\" " + what + " # " + Turno.s("main:86")) }
    // Mission Control: se carga la primera vez que se pide
    Loader {
        id: mission
        active: false
        source: "Mission.qml"
        onLoaded: { item.targetScreen = root.targetScreen; item.pinFn = root.pinScreen; item.show_() }
        onStatusChanged: if (status === Loader.Error) console.warn("IslaUI: no se pudo cargar Mission Control")
    }
    function toggleMission() { if (mission.item) mission.item.toggle(); else mission.active = true }
    // IslaStage: la columna solo existe mientras está encendido
    Loader {
        id: stage
        readonly property bool wanted: root.prefs.stage === true
        onWantedChanged: {
            if (wanted) setSource("Stage.qml", { "scriptDir": root.scriptDir, "targetScreen": root.targetScreen, "pinFn": root.pinScreen, "remapFn": root.needsRemap })
            else if (item) { item.stop(); stageOff.restart() }
        }
    }
    Binding { target: stage.item; when: stage.item !== null; property: "targetScreen"; value: root.targetScreen }
    Timer { id: stageOff; interval: 600; onTriggered: if (!stage.wanted) stage.source = "" }
    function toggleStage() { readPrefs("set stage " + (prefs.stage === true ? "0" : "1")) }
    // ---------------- Extras: todo vive en la píldora ----------------
    property bool islandCovering: false
    Loader {
        id: island
        active: false
        source: "IslandCard.qml"
        onLoaded: { item.host = root; item.scriptDir = root.scriptDir }
    }
    function islandCard() { island.active = true; return island.item }
    function sendToPhone(urls) { var c = islandCard(); if (c) c.send(urls) }
    function openDrop() { sendToPhone([]) }
    // sonidos propios de IslaUI: abrir | enviado | fallo | cargar
    property int soundN: 0
    function sound(name) {
        if (prefs.sonidos === false) return
        var f = "\"" + scriptDir + "/../sounds/" + name + ".wav\""
        ctl.run("pw-play " + f + " 2>/dev/null || paplay " + f + " # " + Turno.s("main:123"))
    }
    // IslaDrop: el envío lo lleva KDE Connect como tarea de Plasma. Se espera a que aparezca para
    // sonar cuando de verdad termina, falla o se cancela; si fue tan rápido que ni apareció, salió bien
    property string dropState: ""          // "" | sending | ok | fail
    property bool dropJob: false
    function dropStart() { dropState = "sending"; dropJob = false; dropWait.stop() }
    function dropQueued(ok) {
        if (!ok) dropEnd(false)
        else if (!dropJob && dropState === "sending") dropWait.restart()
    }
    function dropJobSeen() {
        if (dropState !== "sending") return false
        dropJob = true; dropWait.stop()
        return true
    }
    function dropEnd(ok) {
        dropWait.stop()
        dropState = ok ? "ok" : "fail"
        sound(ok ? "enviado" : "fallo")
    }
    Timer { id: dropWait; interval: 3500; onTriggered: root.dropEnd(true) }
    property real islandLift: island.item && islandCovering ? island.item.cardH + 10 : 0   // las notificaciones bajan

    // temporizadores
    ListModel { id: timerList }
    property alias timers: timerList
    property double timerNow: Date.now()
    property string timerText: ""           // lo que muestra la píldora (vacío = no hay)
    property bool timerDone: false
    property real timerFrac: 0
    property string timerShort: ""
    function fmtTimer(ms) {
        var s = Math.ceil(ms / 1000), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60
        var two = function (v) { return v < 10 ? "0" + v : v }
        return (h ? h + ":" + two(m) : m) + ":" + two(x)
    }
    function timerTick() {
        timerNow = Date.now()
        var text = "", best = -1, done = false, frac = 0
        for (var i = 0; i < timerList.count; i++) {
            var t = timerList.get(i)
            if (!t.done && t.rest === 0 && timerNow >= t.until) {
                timerList.setProperty(i, "done", true)
                ctl.run("pw-play /usr/share/sounds/freedesktop/stereo/complete.oga # " + Turno.s("main:167"))
                var c = islandCard(); if (c) c.show_("timer")
            }
            t = timerList.get(i)
            var ms = t.done ? 0 : (t.rest > 0 ? t.rest : t.until - timerNow)
            if (t.done) done = true
            if (best < 0 || ms < best) { best = ms; frac = ms / (t.total * 1000); text = t.done ? "¡Tiempo!" : fmtTimer(ms) }
        }
        timerText = text
        timerFrac = Math.max(0, Math.min(1, frac))
        timerShort = best < 0 ? "" : (done ? "\u2713" : (best >= 3600000 ? Math.ceil(best / 3600000) + "h" : (best > 60000 ? Math.ceil(best / 60000) + "m" : Math.ceil(best / 1000) + "s")))
        timerDone = done
    }
    function addTimer(seconds) {
        if (!(seconds > 0)) return
        timerNow = Date.now()
        timerList.append({ total: seconds, until: timerNow + seconds * 1000, rest: 0, done: false })
        timerTick()                          // la píldora ya anima su propia aparición
    }
    function pauseTimer(i) {
        var t = timerList.get(i)
        if (t.rest > 0) { timerList.setProperty(i, "until", Date.now() + t.rest); timerList.setProperty(i, "rest", 0) }
        else timerList.setProperty(i, "rest", Math.max(1, t.until - Date.now()))
        timerTick()
    }
    function removeTimer(i) {
        timerList.remove(i)
        timerTick()
        if (timerList.count === 0 && island.item && island.item.kind === "timer") island.item.close()
    }
    Timer { interval: 250; repeat: true; running: timerList.count > 0; onTriggered: root.timerTick() }

    // capturas: Spectacle avisa, y la imagen vuela a la píldora en vez de salir la notificación
    property string lastShot: ""
    function shotFrom(body, info) {
        var u = info && info.urls && info.urls.length ? String(info.urls[0]) : ""
        if (!u) {
            var parts = String(body || "").match(/«[^»]+»/g)        // «archivo» en «carpeta»
            if (parts && parts.length >= 2) {
                var name = parts[0].slice(1, -1), dir = parts[1].slice(1, -1)
                if (dir.charAt(0) === "/") u = "file://" + (dir.replace(/\/$/, "") + "/" + name).split("/").map(encodeURIComponent).join("/")
            }
        }
        return /\.(png|jpe?g|webp)$/i.test(u) ? u : ""
    }
    Loader {
        id: thumbs
        active: false
        source: "ShotThumb.qml"
        onLoaded: { item.host = root; item.show_(root.lastShot) }
    }
    function samePath(a, b) {
        try { return decodeURIComponent(String(a)) === decodeURIComponent(String(b)) } catch (e) { return String(a) === String(b) }
    }
    // Spectacle no siempre avisa (p. ej. con su ventana abierta): además se vigila la carpeta
    // la marca de tiempo se guarda como texto, tal cual la da el vigía: al redondearla volvía a avisar
    // de la misma captura una y otra vez y eso frenaba la interfaz
    property string shotSince: String(Date.now() / 1000)
    property int shotSeq: 0
    function shotWatch() {
        if (shotsWanted) shotWatcher.connectSource("python3 \"" + scriptDir + "/vigia.py\" " + shotSince + " # " + (shotSeq = (shotSeq + 1) % 8))
    }
    P5Support.DataSource {
        id: shotWatcher
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (source.slice(source.lastIndexOf(" # ") + 3) !== String(root.shotSeq) || !root.shotsWanted) return
            var line = (data["stdout"] || "").trim(), cut = line.indexOf(" ")
            if (cut > 0) {
                root.shotSince = line.slice(0, cut)
                var u = line.slice(cut + 1)
                if (!root.samePath(u, root.lastShot)) root.showShot(u)
            }
            shotAgain.restart()    // nunca en bucle cerrado, pase lo que pase
        }
    }
    Timer { id: shotAgain; interval: 250; onTriggered: root.shotWatch() }
    function showShot(u) {
        lastShot = u
        if (thumbs.item) thumbs.item.show_(u); else thumbs.active = true
    }
    // Spectacle solo guarda solo si está la opción puesta (vuelve como estaba al apagarlo)
    readonly property bool shotsWanted: prefs.capturas === true
    onShotsWantedChanged: {
        if (!shotsWanted) return
        ctl.run("python3 \"" + scriptDir + "/capturas.py\" on # " + Turno.s("main:253"))
        shotSince = String(Date.now() / 1000)
        shotWatch()
    }

    // widgets: solo los que pongas
    Loader {
        id: widgets
        Component.onCompleted: setSource("WidgetBoard.qml", { "host": root, "scriptDir": root.scriptDir })
        onStatusChanged: if (status === Loader.Error) console.warn("IslaUI: no se pudieron cargar los widgets")
    }
    // galería y editor propios
    signal galleryDirty()
    property string pendingEdit: ""
    Loader {
        id: gallery
        active: false
        source: "Gallery.qml"
        onLoaded: { item.host = root; item.scriptDir = root.scriptDir; item.present() }
    }
    function openGallery() { if (gallery.item) gallery.item.present(); else gallery.active = true }
    Loader {
        id: editor
        active: false
        source: "Editor.qml"
        onLoaded: { item.host = root; item.edit(root.pendingEdit) }
    }
    Connections { target: editor.item; function onSaved() { root.galleryDirty() } }
    function editImage(u) { pendingEdit = u; if (editor.item) editor.item.edit(u); else editor.active = true }

    function editWidgets() { if (widgets.item) widgets.item.edit() }
    readonly property int stageEdge: stage.item ? stage.item.edge : 0
    Instantiator {
        model: ["tl", "tr", "bl", "br"]
        delegate: Loader {
            required property string modelData
            readonly property string action: root.prefs["esq_" + modelData] || "nada"
            onActionChanged: {
                if (action === "nada") source = ""
                else setSource("Esquina.qml", { "corner": modelData, "action": action, "host": root })
            }
        }
    }
    function cornerAction(a) {
        if (a === "mission") toggleMission()
        else if (a === "stage") toggleStage()
        else if (a === "spotlight") { if (spotlight.item) spotlight.item.toggle() }
        else if (a === "escritorio") ctl.run("busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s 'Show Desktop' # " + Turno.s("main:300"))
        else if (a === "bloquear") ctl.run("loginctl lock-session # " + Turno.s("main:301"))
    }
    // apariencia automática: se revisa cada pocos minutos
    Timer { interval: 300000; repeat: true; running: root.prefs.apariencia === "auto"; onTriggered: root.readPrefs("horario") }

    // ---------------- Concentración: No molestar con final ----------------
    property real focusUntil: 0
    function focusFor(minutes) { focusUntil = minutes > 0 ? Date.now() + minutes * 60000 : 0; setDnd(true) }
    function focusOff() { focusUntil = 0; setDnd(false) }
    Timer { interval: 15000; repeat: true; running: root.focusUntil > 0; onTriggered: if (Date.now() >= root.focusUntil) root.focusOff() }

    // ---------------- No molestar (propio del widget, se recuerda entre sesiones) ----------------
    property bool dnd: false
    function setDnd(v) {
        dnd = v
        ctl.run("kwriteconfig6 --file dynamicislandrc --group General --key dnd " + (v ? "true" : "false"))
    }
    P5Support.DataSource {
        id: dndRead
        engine: "executable"
        onNewData: (source, data) => {
            root.dnd = (data["stdout"] || "").trim() === "true"
            disconnectSource(source)
        }
    }

    // ---------------- OSD propio (volumen / brillo), estilo iOS ----------------
    property bool osdVisible: false
    property string osdKind: "volume"
    property real osdValue: 0
    property bool osdMuted: false
    property real lastVol: -1
    property bool lastMuted: false
    property real lastBri: -1

    property real pillPulse: 0
    Timer { id: pillPulseBack; interval: 140; onTriggered: root.pillPulse = 0 }
    function kickPill() { pillPulse = 1; pillPulseBack.restart() }

    // ---- la app que suena se minimiza hacia la píldora ----
    property rect pillSpot: Qt.rect(0, 0, 0, 0)      // la píldora en pantalla (la da la barra)
    property int titulos: 0
    property string mediaApp: ""                     // «pid|nombre|.desktop|nombre visible»
    property real pillHop: 0
    P5Support.DataSource {
        id: mediaAppSrc
        engine: "executable"
        interval: 10000
        // con la canción en la orden, al cambiar se vuelve a mirar al momento
        connectedSources: root.barMode && root.mediaActive
            ? ["sh '" + root.scriptDir + "/mediaapp.sh' # " + root.mStatus + " " + root.titulos] : []
        onNewData: (source, data) => root.mediaApp = (data["stdout"] || "").trim()
    }
    function openMediaApp() {
        if (!dockLoader.item) return
        kickPill()
        dockLoader.item.openMedia()
    }
    // rebote al recibir la ventana: se infla, baja por el golpe y se asienta
    function bouncePill() { pillPulse = 2.4; pillPulseBack.restart(); hop.restart() }
    SequentialAnimation {
        id: hop
        NumberAnimation { target: root; property: "pillHop"; to: -4; duration: 110; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
        NumberAnimation { target: root; property: "pillHop"; to: 0; duration: 480; easing.type: Easing.OutBounce }
    }
    property bool assistantCovering: false   // la píldora se convirtió en el asistente
    readonly property bool barHidden: barLoader.item !== null && barLoader.item.maximized && !barLoader.item.raised
    property bool pillPlayerOpen: false  // reproductor desplegado desde la píldora del panel
    // todas las órdenes de música van al reproductor que está sonando
    readonly property string pc: "bash \"" + scriptDir + "/reproductor.sh\" "
    function mediaCmd(c) { if (c.indexOf("playerctl position") === 0) seekHold.restart(); ctl.run(c) }
    // Control con el ratón (arrastrar, clic o rueda sobre la cápsula)
    property real osdPending: -1
    function osdSetByMouse(v) {
        v = Math.max(0, Math.min(1, v))
        osdValue = v; osdMuted = false
        osdPending = v
        if (!osdApply.running) osdApply.start()
        osdTimer.restart()
    }
    Timer {
        id: osdApply
        interval: 70
        onTriggered: {
            if (root.osdPending < 0) return
            var p = Math.round(root.osdPending * 100)
            root.osdPending = -1
            if (root.osdKind === "brightness") root.mediaCmd("brightnessctl set " + Math.max(1, p) + "%")
            else root.ponerVolumen(p / 100)
        }
    }
    property bool bigPlayer: false     // reproductor grande (del tamaño del centro de control)
    property real bigVol: 0.5
    property bool bigVolPress: false
    property bool osdPress: false
    Timer { id: osdGrace; interval: 600 }   // ignora el eco del sistema justo después de usar el ratón
    property bool osdHover: false        // el ratón está sobre la cápsula
    property bool osdExpanded: false     // cápsula expandida (reproductor)
    property double osdTouched: 0     // última vez que el ratón se movió o pulsó sobre la cápsula
    property double osdSince: 0       // última vez que cambió algo de verdad
    onOsdHoverChanged: { osdTouched = Date.now(); if (!osdHover && osdVisible) osdTimer.restart() }

    // Mientras el ratón está encima no se oculta; expandida dura más
    Timer {
        id: osdTimer
        interval: root.osdExpanded ? 5000 : 2800
        // el ratón encima la retiene solo si de verdad se está usando: si el aviso de que el
        // puntero salió se pierde, antes se quedaba puesta para siempre
        onTriggered: {
            if ((root.osdHover || root.osdPress) && Date.now() - root.osdTouched < (root.osdExpanded ? 15000 : 5000)) restart()
            else { root.osdPress = false; root.osdVisible = false }
        }
    }
    Timer { id: osdHide; interval: 950; onTriggered: if (!root.osdVisible) root.osdExpanded = false }
    onOsdVisibleChanged: { if (osdVisible) { osdHide.stop(); osdTouched = Date.now() } else osdHide.restart() }

    // Posición y duración. El contador local avanza SIEMPRE que se reproduce (con la cápsula cerrada también),
    // y se corrige con la posición real del reproductor cuando este la informa.
    property real mPos: 0
    property real lastPolledPos: -1
    property double lastPollT: 0
    property bool posReliable: false     // el reproductor informa una posición que avanza al ritmo del reloj
    property int stillPolls: 0
    property double tickT: 0
    readonly property bool posOpen: root.osdExpanded || root.pillPlayerOpen || root.bigPlayer || root.assistantCovering
    Timer { id: seekHold; interval: 1800 }
    Timer {
        interval: root.posOpen ? 250 : 1000; repeat: true
        running: root.mStatus === "Playing"
        onRunningChanged: root.tickT = Date.now()
        onTriggered: {
            var n = Date.now()
            var dt = Math.min(3, (n - root.tickT) / 1000)
            root.tickT = n
            root.mPos = root.mLen > 0 ? Math.min(root.mLen, root.mPos + dt) : root.mPos + dt
        }
    }
    onMTitleChanged: { titulos = (titulos + 1) % 8; mPos = 0; mLen = 0; lastPolledPos = -1; stillPolls = 0 }
    property real mLen: 0
    P5Support.DataSource {
        engine: "executable"
        interval: root.posOpen ? 1000 : 4000
        connectedSources: (root.mStatus === "Playing" || root.posOpen)
            ? ["echo \"$(" + root.pc + "position 2>/dev/null)@@$(" + root.pc + "metadata mpris:length 2>/dev/null)\""] : []
        onNewData: (source, data) => {
            var o = (data["stdout"] || "").trim().split("@@")
            var p = parseFloat(o[0]) || 0
            var len = (parseFloat(o[1]) || 0) / 1000000
            if (len > 0) root.mLen = len
            var now = Date.now()
            var elapsed = root.lastPollT > 0 ? (now - root.lastPollT) / 1000 : 0
            var last = root.lastPolledPos
            if (!seekHold.running) {
                if (last < 0) {
                    // primera lectura de esta canción: se acepta solo si parece una posición real
                    if (p > 0.5 && Math.abs(p - root.mPos) > 1.5) root.mPos = p
                } else {
                    var dev = Math.abs(p - (last + (root.mStatus === "Playing" ? elapsed : 0)))
                    if (p - last > 0.3 && dev < 0.9) { root.posReliable = true; root.stillPolls = 0 }
                    else if (Math.abs(p - last) < 0.05 && root.mStatus === "Playing" && elapsed > 0.8) {
                        if (++root.stillPolls >= 3) root.posReliable = false
                    }
                    if (root.posReliable) root.mPos = p                                  // el reproductor manda
                    else if (Math.abs(p - last) > 0.05 && dev > 1.5) root.mPos = p        // salto (seek) en el reproductor
                }
            }
            root.lastPolledPos = p
            root.lastPollT = now
        }
    }
    function bigVolSet(v) { bigVol = v; if (!bigVolApply.running) bigVolApply.start() }
        Timer {
            id: bigVolApply
            interval: 70
            onTriggered: root.ponerVolumen(root.bigVol)
        }
        P5Support.DataSource {
            engine: "executable"
            interval: 2000
            connectedSources: root.bigPlayer ? ["sh \"" + root.scriptDir + "/levels.sh\""] : []
            onNewData: (source, data) => {
                if (root.bigVolPress || bigVolApply.running) return
                var m = (data["stdout"] || "").match(/vol=Volume:\s*([0-9.]+)/)
                if (m) root.bigVol = Math.max(0, Math.min(1, parseFloat(m[1])))
            }
        }

    function fmtTime(t) {
        t = Math.max(0, Math.floor(t))
        var m = Math.floor(t / 60), sec = t % 60
        return m + ":" + (sec < 10 ? "0" + sec : sec)
    }

    property int osdStreak: 0     // cambios seguidos de volumen: al encadenar varios la cápsula se adelgaza
    Timer { id: streakT; interval: 1500 }   // el contador se reinicia solo al ocultarse el OSD (si no, se ensanchaba justo antes de desaparecer)
    signal osdPoked()
    function showOsd(kind, value, muted) {
        // Con el panel de volumen abierto (menú del icono) no se muestra el OSD de volumen
        if (kind === "volume" && statusMenu === "vol") return
        if (osdPress || osdGrace.running || osdApply.running) { osdTimer.restart(); return }
        // Cada pulsación de volumen cuenta: al encadenar varias la cápsula se adelgaza (aunque el valor no cambie, p. ej. al tope)
        if (kind === "volume" && osdVisible && osdKind === "volume") { osdStreak++; streakT.restart() }
        else { osdStreak = 0; streakT.stop() }
        // avisos repetidos sin ningún cambio (p. ej. al tope) no la alargan más de unos segundos
        var same = kind === osdKind && Math.abs(value - osdValue) < 0.004 && muted === osdMuted
        if (!same || !osdVisible) osdSince = Date.now()
        else if (Date.now() - osdSince > 5000) return
        if (!osdVisible) osdExpanded = false
        osdPoked()
        osdKind = kind; osdValue = value; osdMuted = muted
        osdVisible = true
        osdTimer.restart()
    }

    // Volumen sin procesos: Plasma avisa de cada cambio (ver Volumen.qml)
    Loader { id: volNat; source: "Volumen.qml" }
    readonly property bool volNativo: volNat.item ? volNat.item.listo === true : false
    property double volAviso: 0
    onVolNativoChanged: if (volNativo) { lastVol = volNat.item.volume; lastMuted = volNat.item.muted }
    Connections {
        target: volNat.item
        function onCambio() {
            if (!root.volNativo) return
            var v = volNat.item.volume, m = volNat.item.muted
            var cambio = root.lastVol >= 0 && (Math.abs(v - root.lastVol) > 0.004 || m !== root.lastMuted)
            root.lastVol = v; root.lastMuted = m
            if (cambio && !root.ccOpen) { root.volAviso = Date.now(); root.showOsd("volume", v, m) }
            if (cambio && waitRest.running) waitRest.restart()
        }
    }
    // Brillo, igual que el volumen: directo y sin procesos (ver Brillo.qml)
    Loader { id: briNat; source: "Brillo.qml" }
    readonly property bool briNativo: briNat.item ? briNat.item.listo === true : false
    property double briAviso: 0
    onBriNativoChanged: if (briNativo) lastBri = briNat.item.value
    Connections {
        target: briNat.item
        function onCambio() {
            if (!root.briNativo) return
            var v = briNat.item.value
            var cambio = root.lastBri >= 0 && Math.abs(v - root.lastBri) > 0.004
            root.lastBri = v
            if (cambio && !root.ccOpen) { root.briAviso = Date.now(); root.showOsd("brightness", v, false) }
            if (cambio && waitRest.running) waitRest.restart()
        }
    }
    function ponerVolumen(x) {
        if (volNativo) volNat.item.poner(x)
        else mediaCmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ 0; wpctl set-volume @DEFAULT_AUDIO_SINK@ " + Math.round(x * 100) + "%")
    }

    function handleLevels(out, announce) {
        var m = {}
        out.split("\n").forEach(function (l) {
            var i = l.indexOf("=")
            if (i > 0) m[l.substring(0, i)] = l.substring(i + 1).trim()
        })
        var vol = -1
        var vm = (m.vol || "").match(/([0-9.]+)/)
        if (vm) vol = Math.min(1, parseFloat(vm[1]))
        var muted = (m.vol || "").indexOf("MUTED") !== -1
        if (volNativo) { vol = volNat.item.volume; muted = volNat.item.muted }
        var bri = -1
        var b = parseFloat(m.bri), bm = parseFloat(m.bmax)
        if (bm > 0 && b >= 0) bri = b / bm
        if (briNativo) bri = briNat.item.value

        if (announce && !root.ccOpen) {
            var evt = m.evt || ""
            var volChanged = root.lastVol >= 0 && vol >= 0 && (Math.abs(vol - root.lastVol) > 0.004 || muted !== root.lastMuted)
            var briChanged = root.lastBri >= 0 && bri >= 0 && Math.abs(bri - root.lastBri) > 0.004
            // Si el sistema pidió un OSD (teclas de volumen/brillo) se muestra aunque el valor no cambie (p. ej. al tope)
            if (evt === "brightness" && bri >= 0) { if (Date.now() - root.briAviso > 300) root.showOsd("brightness", bri, false) }
            // la tecla ya pudo mostrarlo la escucha nativa: no contarla dos veces
            else if (evt === "volume" && vol >= 0) { if (Date.now() - root.volAviso > 300) root.showOsd("volume", vol, muted) }
            else if (volChanged) root.showOsd("volume", vol, muted)
            else if (briChanged) root.showOsd("brightness", bri, false)
        }
        root.lastVol = vol; root.lastMuted = muted; root.lastBri = bri
        root.waitInit = false
    }

    // Bucle de espera por eventos. Cada ejecución usa una orden distinta (n) y se relanza AL INSTANTE
    // al terminar: el motor "executable" no permite re-ejecutar más de una vez por segundo con "interval".
    property int waitSeq: 0
    property bool waitInit: true      // la primera lectura responde enseguida
    property bool waitFast: false     // hubo un cambio: la siguiente espera responde al momento
    function startWait() {
        waitSeq = (waitSeq + 1) % 8
        levelsWait.connectSource("bash \"" + scriptDir + "/wait.sh\" " + waitSeq + (waitInit ? " i" : (waitFast ? " r" : " -")) + (volNativo || briNativo ? " " + (volNativo ? "n" : "") + (briNativo ? "b" : "") : ""))
    }
    P5Support.DataSource {
        id: levelsWait
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            var out = data["stdout"] || ""
            if (out === "") { retryTimer.restart(); return }
            var v = root.lastVol, b = root.lastBri
            root.handleLevels(out, true)
            // el volumen nativo se escucha aparte: aquí solo cuenta si no lo hay
            root.waitFast = (b >= 0 && Math.abs(root.lastBri - b) > 0.0005)
                            || (!root.volNativo && v >= 0 && Math.abs(root.lastVol - v) > 0.004)
            // Con la tecla pulsada Plasma ya avisa solo: no lanzar más procesos hasta que se suelte,
            // que cada uno frena el dibujo del indicador
            if (Date.now() - Math.max(root.volAviso, root.briAviso) < 500) waitRest.restart()
            else root.startWait()
        }
    }
    Timer { id: retryTimer; interval: 2000; onTriggered: root.startWait() }
    Timer { id: waitRest; interval: 500; onTriggered: root.startWait() }

    // el mismo altavoz que el de la barra (TVol)
    function barSpeaker(c, waves, muted) {
        function line(d, a) { return "<path fill='none' stroke='" + c + "' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round' stroke-opacity='" + a + "' d='" + d + "'/>" }
        var b = "<path fill='" + c + "' stroke='" + c + "' stroke-width='1.6' stroke-linejoin='round' d='M1 6.8L3.6 6.8L7.4 3.2L7.4 14.8L3.6 11.2L1 11.2Z'/>"
        if (muted) b += line("M11 6.5L16 11.5M16 6.5L11 11.5", 1)
        else b += line("M9.81 6.32A3.6 3.6 0 0 1 9.81 11.68", waves >= 1 ? 1 : 0.3) + line("M11.68 4.24A6.4 6.4 0 0 1 11.68 13.76", waves >= 2 ? 1 : 0.3)
                + line("M13.56 2.16A9.2 9.2 0 0 1 13.56 15.84", waves >= 3 ? 1 : 0.3)
        return "<g transform='scale(1.3333)'>" + b + "</g>"
    }
    function osdSvg(n, col) {
        var h = function (v) { var t = Math.round(v * 255).toString(16); return t.length < 2 ? "0" + t : t }
        var c = "#" + h(col.r) + h(col.g) + h(col.b)
        var S = "fill='none' stroke='" + c + "' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'"
        var F = "fill='" + c + "' stroke='" + c + "' stroke-width='1.4' stroke-linejoin='round'"
        var b = ""
        if (n === "sun") b = "<circle cx='12' cy='12' r='4.3' fill='" + c + "'/><path " + S + " d='M12 2.8v2.4M12 18.8v2.4M2.8 12h2.4M18.8 12h2.4M5.5 5.5l1.7 1.7M16.8 16.8l1.7 1.7M5.5 18.5l1.7-1.7M16.8 7.2l1.7-1.7'/>"
        else if (n === "note") b = "<path " + S + " d='M9 17.5V5.5l10-2v12'/><circle cx='6.5' cy='17.5' r='2.5' fill='" + c + "'/><circle cx='16.5' cy='15.5' r='2.5' fill='" + c + "'/>"
        else if (n === "back") b = "<path " + S + " d='M15 5l-7 7 7 7'/>"
        else if (n === "cast") b = "<path " + S + " d='M6 17H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-1'/><path " + F + " d='M12 14.5l5 6H7z'/>"
        else if (n === "close") b = "<path " + S + " d='M6.5 6.5l11 11M17.5 6.5l-11 11'/>"
        else if (n === "prev") b = "<path " + F + " d='M19.5 6.2l-8 5.8 8 5.8z'/><path " + F + " d='M11.5 6.2l-8 5.8 8 5.8z'/>"
        else if (n === "next") b = "<path " + F + " d='M4.5 6.2l8 5.8-8 5.8z'/><path " + F + " d='M12.5 6.2l8 5.8-8 5.8z'/>"
        else if (n === "play") b = "<path " + F + " d='M7.5 4.8l12 7.2-12 7.2z'/>"
        else if (n === "pause") b = "<rect " + F + " x='6' y='4.8' width='4' height='14.4' rx='1.2'/><rect " + F + " x='14' y='4.8' width='4' height='14.4' rx='1.2'/>"
        else b = barSpeaker(c, n === "speakerMuted" ? 0 : (n === "speakerLow" ? 1 : 3), n === "speakerMuted")
        return "data:image/svg+xml;charset=utf-8," + encodeURIComponent("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' width='96' height='96'>" + b + "</svg>")
    }

    // ---------------- Notificaciones estilo Tahoe (ventana propia) ----------------
    readonly property bool pillShowsNotifications: false
    ListModel { id: toasts }
    Timer { id: toastHide; interval: 600 }
    Connections {
        target: toasts
        function onCountChanged() { root.toastRev++; if (toasts.count === 0) { toastHide.restart(); root.toastExpanded = false } }
    }

    // ---------------- Estado del sistema para los iconos de la píldora ----------------
    property bool stWifiHw: false
    property bool stWifiOn: true
    property bool stWifiConn: false
    property real stWifiDbm: -999
    property real stWifiPct: -1
    property bool stEthHw: false
    property bool stEthConn: false
    property string stEthDev: ""
    property string stEthName: ""
    property string stNetPrimary: "wifi"
    readonly property bool showEthIcon: stNetPrimary === "ethernet"
    readonly property bool showWifiIcon: !showEthIcon && (stWifiHw || !stEthHw)
    property string stBatState: ""
    property string stTt: ""
    property string stProf: ""
    property double profHoldUntil: 0     // tras elegir un perfil se ignora la lectura unos segundos
    property string stSink: ""
    property bool stSinkBt: false
    property string stHost: ""
    // "Bocinas de <equipo>" o, si la salida es un dispositivo Bluetooth, "Bocinas de <dispositivo>"
    readonly property string sinkTitle: stSinkBt && stSink !== "" ? "Bocinas de " + stSink : (stHost !== "" ? "Bocinas de " + stHost : "Bocinas")
    property string statusMenu: ""      // menú desplegable abierto desde un icono: vol | bat
    property real menuX: 0
    readonly property int wifiLevel: (!stWifiOn || !stWifiConn) ? 0
        : (stWifiDbm > -999 ? (stWifiDbm >= -60 ? 3 : (stWifiDbm >= -70 ? 2 : 1))
                            : (stWifiPct >= 67 ? 3 : (stWifiPct >= 34 ? 2 : 1)))
    function ttText() {
        var m = stTt.match(/time to (empty|full):\s*([0-9.,]+)\s*(\w+)/)
        if (!m) return ""
        var v = parseFloat(m[2].replace(",", "."))
        var mins = /hour/.test(m[3]) ? v * 60 : (/day/.test(m[3]) ? v * 1440 : v)
        mins = Math.round(mins)
        var t = (mins >= 60 ? Math.floor(mins / 60) + " h " : "") + (mins % 60) + " min"
        return m[1] === "full" ? t + " para cargar" : t + " restantes"
    }
    property bool stBtOn: false
    property bool stBtConn: false
    property real stVol: -1
    property bool stMuted: false
    property int stBat: -1
    property bool stCharging: false
    // Cargador: se vigila aparte para reaccionar al momento (el estado de la batería tarda en actualizarse)
    property string acState: ""
    P5Support.DataSource {
        engine: "executable"
        interval: 100
        connectedSources: ["bash \"" + root.scriptDir + "/acwait.sh\" \"" + root.acState + "\""]
        onNewData: (source, data) => {
            var v = (data["stdout"] || "").trim()
            if (v !== "0" && v !== "1") return
            // suena solo al conectar (no al arrancar ya conectado); al desconectar, silencio
            if (v === "1" && root.acState === "0") root.sound("cargar")
            root.stCharging = v === "1"
            root.acState = v
        }
    }
    readonly property real iconVol: lastVol >= 0 ? lastVol : stVol
    readonly property bool iconMuted: lastVol >= 0 ? lastMuted : stMuted
    P5Support.DataSource {
        engine: "executable"
        interval: root.statusMenu !== "" ? 3000 : 6000
        connectedSources: ["sh \"" + root.scriptDir + "/pillstatus.sh\"" + (root.volNativo ? " n" : "")]
        onNewData: (source, data) => {
            var m = {}
            ;(data["stdout"] || "").split("\n").forEach(function (l) {
                var i = l.indexOf("="); if (i > 0) m[l.substring(0, i)] = l.substring(i + 1).trim()
            })
            root.stWifiHw = m.whw === "1"
            root.stWifiOn = (m.wifi || "enabled") === "enabled"
            root.stWifiConn = (m.wst || "") === "connected"
            var dd = parseFloat(m.wdbm); root.stWifiDbm = isNaN(dd) ? -999 : dd
            var wp = parseFloat(m.wpct); root.stWifiPct = isNaN(wp) ? -1 : wp
            root.stEthHw = m.ehw === "1"
            root.stEthConn = (m.est || "") === "connected"
            root.stEthDev = m.eth || ""
            root.stEthName = m.ename || ""
            root.stNetPrimary = m.netprimary || ((root.stEthConn && !root.stWifiConn) || (!root.stWifiHw && root.stEthHw) ? "ethernet" : "wifi")
            root.stBatState = m.bats || ""
            root.stTt = m.tt || ""
            if (Date.now() > root.profHoldUntil && (m.prof || "") !== "") root.stProf = m.prof
            root.stSink = m.sink || ""
            root.stSinkBt = parseInt(m.sinkbt) > 0
            root.stHost = m.host || ""
            root.stBtOn = parseInt(m.bt) > 0
            root.stBtConn = parseInt(m.btn) > 0
            var vm = (m.vol || "").match(/([0-9.]+)/)
            root.stVol = vm ? Math.min(1, parseFloat(vm[1])) : -1
            root.stMuted = (m.vol || "").indexOf("MUTED") !== -1
            var b = parseInt(m.bat); root.stBat = isNaN(b) ? -1 : b
            if (root.acState === "") root.stCharging = (m.bats || "") === "Charging"   // solo si no hay cargador que vigilar
        }
    }

    function fmtClock() {
        var d = new Date()
        var h = d.getHours()
        var m = d.getMinutes()
        var ap = h >= 12 ? "PM" : "AM"
        h = h % 12
        if (h === 0) h = 12
        return h + ":" + (m < 10 ? "0" + m : m) + " " + ap
    }
    property string clockText: fmtClock()

    onMArtChanged: fetchArt(mArt)

    // La píldora solo se mantiene expandida mientras suena; en pausa vuelve a reposo tras unos segundos
    property bool mediaActive: false
    onMStatusChanged: {
        if (mStatus === "Playing") { pauseTimer.stop(); mediaActive = true }
        else if (mStatus === "Paused") pauseTimer.restart()
        else { pauseTimer.stop(); mediaActive = false }
    }
    Timer { id: pauseTimer; interval: 8000; onTriggered: root.mediaActive = false }

    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: root.clockText = root.fmtClock()
    }

    P5Support.DataSource {
        engine: "executable"
        connectedSources: [root.pc + "metadata --format '{{status}}@@{{artist}}@@{{title}}@@{{mpris:artUrl}}' 2>/dev/null"]
        interval: root.prefs.ahorro === true ? 6000 : 4000
        onNewData: (source, data) => root.applyMedia(data["stdout"] || "")
    }

    function applyMedia(raw) {
        var out = raw.trim()
        if (out === "") {
            mStatus = ""; mArtist = ""; mTitle = ""; mArt = ""
            return
        }
        var p = out.split("@@")
        mStatus = p[0] || ""
        mArtist = p[1] || ""
        mTitle  = p[2] || ""
        mArt    = p[3] || ""
    }
    // Aviso al instante de pausa, reanudación o cambio de canción (sin esperar al sondeo)
    property int mediaSeq: 0
    function mediaWatch() { mediaEvents.connectSource("bash \"" + scriptDir + "/mediawait.sh\" # " + (mediaSeq = (mediaSeq + 1) % 8)) }
    P5Support.DataSource {
        id: mediaEvents
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            root.refreshMedia()
            Qt.callLater(root.mediaWatch)
        }
    }
    // Lectura inmediata (sin esperar al sondeo de 1 s): se usa al llegar una notificación de música
    P5Support.DataSource {
        id: mediaNow
        engine: "executable"
        onNewData: (source, data) => { root.applyMedia(data["stdout"] || ""); disconnectSource(source) }
    }
    function refreshMedia() {
        mediaNow.connectSource(pc + "metadata --format '{{status}}@@{{artist}}@@{{title}}@@{{mpris:artUrl}}' 2>/dev/null; :")
    }
    // Ráfaga de lecturas rápidas: el reproductor suele actualizar la carátula un instante DESPUÉS de la notificación
    Timer {
        id: mediaBurst
        interval: 200
        repeat: true
        property int n: 0
        onTriggered: { root.refreshMedia(); if (++n >= 15) stop() }
    }

    P5Support.DataSource {
        id: ctl
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
        function run(c) { connectSource(c.indexOf("playerctl ") === 0 ? root.pc + c.slice(10) : c) }
    }


    // ===== Bandeja del sistema (StatusNotifierItem): iconos junto a la hora cuando está separada =====
    property var trayItems: []
    property var trayMenuItem: null
    property var trayRows: []
    function trayQ(t) { return "'" + String(t).replace(/'/g, "'\\''") + "'" }
    function trayCall(args) { ctl.run("python3 " + scriptDir + "/tray.py " + args + " # " + Turno.s("main:795")) }
    P5Support.DataSource {
        engine: "executable"
        interval: 5000
        connectedSources: ["python3 " + root.scriptDir + "/tray.py list"]
        onNewData: (source, data) => {
            var arr = []
            ;(data["stdout"] || "").split("\n").forEach(function (l) {
                var f = l.split("\t")
                if (f.length >= 8) arr.push({ "svc": f[0], "path": f[1], "id": f[2], "title": f[3], "icon": f[4],
                                              "file": f[5], "menu": f[6], "isMenu": f[7] === "1", "glyph": f[8] || f[5] })
            })
            var a = JSON.stringify(arr), b = JSON.stringify(root.trayItems)
            if (a !== b) root.trayItems = arr
        }
    }
    P5Support.DataSource {
        id: trayMenuSrc
        engine: "executable"
        onNewData: (source, data) => {
            var rows = []
            ;(data["stdout"] || "").split("\n").forEach(function (l) {
                var f = l.split("\t")
                if (f.length >= 7) rows.push({ "id": f[0], "label": f[1], "enabled": f[2] === "1", "type": f[3],
                                               "checked": f[4] === "1", "depth": parseInt(f[5]) || 0, "parent": f[6] === "1" })
            })
            root.trayRows = rows
            root.trayLoaded = true
            disconnectSource(source)
        }
    }
    property bool trayLoaded: false
    // anfitrión de bandeja propio (solo en modo barra, donde ya no hay panel de Plasma)
    P5Support.DataSource {
        engine: "executable"
        connectedSources: root.barMode ? ["exec python3 \"" + root.scriptDir + "/trayhost.py\""] : []
    }
    function closeTrayMenu() { if (statusMenu === "tray") statusMenu = "" }
    function openTrayMenu(item) {
        trayMenuItem = item
        trayRows = []
        trayLoaded = false
        if (item.menu !== "" && item.menu !== "/NO_DBUSMENU")
            trayMenuSrc.connectSource("python3 " + scriptDir + "/tray.py menu " + trayQ(item.svc) + " " + trayQ(item.menu) + " # " + Turno.s("main:838"))
        else trayLoaded = true
    }
    // Menús del lado izquierdo (app de la ventana maximizada): usan la misma tarjeta que la bandeja
    property var appBarItem: null
    function openAppMenu(key, title, rows, subId) {
        var svc = rows ? "" : appBarItem.svc, path = rows ? "" : appBarItem.path
        trayMenuItem = { "app": true, "svc": svc, "path": path, "key": key, "title": title, "menu": path }
        trayRows = rows || []
        trayLoaded = rows !== null
        if (!rows)
            trayMenuSrc.connectSource("python3 " + scriptDir + "/tray.py menu " + trayQ(svc) + " " + trayQ(path) + " " + subId + " # " + Turno.s("main:849"))
    }
    function trayClickRow(id) {
        if (!trayMenuItem) return
        if (trayMenuItem.app && String(id).indexOf("more:") === 0) {
            var m = appBarItem.openMore(id)
            openAppMenu(m.key, m.title, m.rows, m.subId); return
        }
        if (trayMenuItem.app && trayMenuItem.svc === "") {
            appBarItem.run(id); closeTrayMenu(); return
        }
        trayCall("click " + trayQ(trayMenuItem.svc) + " " + trayQ(trayMenuItem.menu) + " " + id)
        ccOpen = false; closeTrayMenu()
    }
    function trayActivate(item) {
        trayCall("act " + trayQ(item.svc) + " " + trayQ(item.path) + " Activate 0 0")
        ccOpen = false; closeTrayMenu()
    }
    // Plan B: si la app no publica su menú por dbusmenu, se le pide que muestre el suyo
    function trayContext(item, x, y) {
        trayCall("act " + trayQ(item.svc) + " " + trayQ(item.path) + " ContextMenu " + Math.round(x) + " " + Math.round(y))
        ccOpen = false; closeTrayMenu()
    }


    // ===== Clima (junto a la hora cuando está separada de la píldora) =====
    property real wxTemp: -999
    property int wxCode: 0
    property bool wxDay: true
    P5Support.DataSource {
        engine: "executable"
        interval: 300000
        connectedSources: ["python3 " + root.scriptDir + "/weather.py"]
        onNewData: (source, data) => root.wxApply(data["stdout"] || "")
    }
    function wxApply(out) {
        try {
            var w = JSON.parse(out.trim())
            // Si acabas de elegir un lugar, se ignoran respuestas viejas (de antes de elegirlo)
            if (wxPin !== "" && (w.city || "") !== wxPin) return
            wxTemp = w.temp; wxCode = w.code; wxDay = w.day !== 0
            wxFeels = w.feels; wxHum = w.hum; wxWind = w.wind; wxCity = w.city || ""
            wxHourly = w.hourly || []; wxDaily = w.daily || []
        } catch (e) {}
    }
    P5Support.DataSource {
        id: wxRefresh
        engine: "executable"
        onNewData: (source, data) => { root.wxApply(data["stdout"] || ""); disconnectSource(source) }
    }
    property string wxPin: ""
    property var wxResults: []
    property bool wxSearched: false
    P5Support.DataSource {
        id: wxSearchSrc
        engine: "executable"
        onNewData: (source, data) => {
            var rows = []
            ;(data["stdout"] || "").split("\n").forEach(function (l) {
                var f = l.split("\t")
                if (f.length >= 5) rows.push({ "name": f[0], "region": f[1], "country": f[2], "lat": f[3], "lon": f[4] })
            })
            root.wxResults = rows
            root.wxSearched = true
            disconnectSource(source)
        }
    }
    function wxSearch(q) {
        if (q.trim() === "") return
        wxSearched = false
        wxSearchSrc.connectSource("python3 " + scriptDir + "/weather.py search " + trayQ(q.trim()) + " # " + Turno.s("main:919"))
    }
    function wxSetPlace(r) {
        wxPin = r.name
        wxCity = r.name     // se ve al instante; el resto de datos llega en cuanto responde el servicio
        wxRefresh.connectSource("python3 " + scriptDir + "/weather.py set " + r.lat + " " + r.lon + " " + trayQ(r.name) + " && python3 " + scriptDir + "/weather.py # " + Turno.s("main:924"))
    }
    function wxAuto() {
        wxPin = ""
        wxRefresh.connectSource("python3 " + scriptDir + "/weather.py auto && python3 " + scriptDir + "/weather.py # " + Turno.s("main:928"))
    }
    property real wxFeels: 0
    property real wxHum: 0
    property real wxWind: 0
    property string wxCity: ""
    property var wxHourly: []
    property var wxDaily: []
    function wxName(c) {
        if (c === 0) return "Despejado"
        if (c === 1) return "Mayormente despejado"
        if (c === 2) return "Parcialmente nublado"
        if (c === 3) return "Nublado"
        if (c === 45 || c === 48) return "Niebla"
        if (c >= 51 && c <= 57) return "Llovizna"
        if (c >= 61 && c <= 67) return "Lluvia"
        if (c >= 71 && c <= 77) return "Nieve"
        if (c >= 80 && c <= 82) return "Chubascos"
        if (c === 85 || c === 86) return "Nevadas"
        if (c >= 95) return "Tormenta"
        return "Nublado"
    }
    // 0 = despejado, 1 = nubes, 2 = lluvia, 3 = nieve, 4 = tormenta, 5 = niebla
    function wxKind(c) {
        if (c <= 1) return 0
        if (c <= 3) return 1
        if (c === 45 || c === 48) return 5
        if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82)) return 2
        if ((c >= 71 && c <= 77) || c === 85 || c === 86) return 3
        if (c >= 95) return 4
        return 1
    }
    // Fondo del menú según el clima y la hora
    function wxSky(c, day) {
        var k = wxKind(c)
        if (k === 0) return day ? ["#2f86e8", "#7cc4ff"] : ["#0b1230", "#26336b"]
        if (k === 1) return day ? ["#4b6a93", "#9fb4cc"] : ["#151b2e", "#3a4562"]
        if (k === 2) return day ? ["#33465f", "#6b819b"] : ["#10161f", "#2b3748"]
        if (k === 3) return day ? ["#6d7f95", "#c4d0dd"] : ["#1b2231", "#4b5a70"]
        if (k === 4) return ["#161a26", "#3b3f5c"]
        return day ? ["#7b8794", "#b9c2cc"] : ["#1e232b", "#47505c"]
    }
    // Icono del clima (códigos WMO de Open-Meteo) como SVG
    function wxSvg(code, day, mono) {
        var sun = "<circle cx='12' cy='12' r='4.6' fill='#FFC93C'/><g stroke='#FFC93C' stroke-width='2' stroke-linecap='round'>"
                + "<path d='M12 2.6v2.2M12 19.2v2.2M2.6 12h2.2M19.2 12h2.2M5.4 5.4l1.6 1.6M17 17l1.6 1.6M18.6 5.4L17 7M7 17l-1.6 1.6'/></g>"
        var moon = "<path d='M19.5 14.6A8 8 0 1 1 9.4 4.5a6.3 6.3 0 0 0 10.1 10.1z' fill='#DCE3F5'/>"
        var cloud = "<path d='M7.2 19a4.4 4.4 0 0 1-.5-8.77A5.6 5.6 0 0 1 17.4 9.4 4.8 4.8 0 0 1 17 19z' fill='#E9EEF7'/>"
        var cloudS = "<path d='M7.2 17.5a4 4 0 0 1-.4-7.98A5.2 5.2 0 0 1 16.9 8.9 4.4 4.4 0 0 1 16.6 17.5z' fill='#E9EEF7'/>"
        var rain = "<g stroke='#5AA9FF' stroke-width='2' stroke-linecap='round'><path d='M8 20.5l.8-2M12 21l.8-2M16 20.5l.8-2'/></g>"
        var snow = "<g fill='#FFFFFF'><circle cx='8.5' cy='20' r='1.2'/><circle cx='12.5' cy='21' r='1.2'/><circle cx='16.5' cy='20' r='1.2'/></g>"
        var bolt = "<path d='M12.8 13l-3 4.6h2.6l-1 4 4-5.2h-2.7l1.2-3.4z' fill='#FFC93C'/>"
        var fog = "<g stroke='#C9D1E0' stroke-width='2' stroke-linecap='round'><path d='M4 9h16M6 13h13M4 17h16'/></g>"
        var b
        if (code === 0) b = day ? sun : moon
        else if (code <= 2) b = (day ? sun.replace("cx='12' cy='12' r='4.6'", "cx='9' cy='9' r='3.6'").replace(/<g .*<\/g>/, "") : moon.replace("M19.5", "M17.5")) + "<g transform='translate(1,2)'>" + cloudS + "</g>"
        else if (code === 3) b = cloud
        else if (code === 45 || code === 48) b = fog
        else if (code >= 51 && code <= 67) b = cloudS + rain
        else if (code >= 71 && code <= 77 || code === 85 || code === 86) b = cloudS + snow
        else if (code >= 80 && code <= 82) b = cloudS + rain
        else if (code >= 95) b = cloudS + bolt
        else b = cloud
        var box = "0 0 24 24"
        if (mono) {
            // en la barra: un solo color, como los demás iconos
            if (code === 1 || code === 2) {
                // el sol o la luna asoman arriba sin tocar la nube (en un solo color se fundirían)
                var peek = day ? "<circle cx='8' cy='8' r='3.4' fill='#000000'/><g stroke='#000000' stroke-width='1.7' stroke-linecap='round'><path d='M8 1.8v1.3M1.8 8h1.3M3.6 3.6l.9.9M12.4 3.6l-.9.9M3.6 12.4l.9-.9'/></g>"
                               : "<g transform='translate(-.6,-.6) scale(.68)'>" + moon + "</g>"
                b = peek + "<g transform='translate(5.4,8.4) scale(.76)'>" + cloudS + "</g>"
            }
            var ink = String(Qt.rgba(mono.r, mono.g, mono.b, 1))
            b = b.replace(/(fill|stroke)='#[0-9A-Fa-f]{6}'/g, "$1='" + ink + "'")
            box = "1.5 1.5 21 21"
        }
        return "data:image/svg+xml;utf8," + encodeURIComponent("<svg xmlns='http://www.w3.org/2000/svg' viewBox='" + box + "'>" + b + "</svg>")
    }

    // La portada se copia una sola vez a la caché y todos (píldora, centro de control y widget) usan
    // esa copia: hay reproductores que borran su archivo temporal enseguida
    P5Support.DataSource {
        id: artFetch
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (source.slice(source.lastIndexOf(" # ") + 3) !== String(root.artSeq)) return   // ya es otra canción
            var copy = (data["stdout"] || "").trim()
            root.artSource = copy !== "" ? copy : root.mArt
        }
    }
    property int artSeq: 0
    function fetchArt(url) {
        artSeq = (artSeq + 1) % 8
        if (!url) { artSource = ""; return }
        artFetch.connectSource("python3 \"" + scriptDir + "/arte.py\" '" + url.replace(/'/g, "%27") + "' # " + artSeq)
    }

    // ---------------- Notificaciones ----------------
    property bool startupDone: false
    property bool notifVisible: false
    property string nSummary: ""
    property string nBody: ""
    property string nIcon: "preferences-desktop-notification"

    Timer { interval: 1500; running: true; onTriggered: root.startupDone = true }
    Timer { id: notifTimer; interval: 5000; onTriggered: root.notifVisible = false }

    function decodeEntities(t) {
        return (t || "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"")
                        .replace(/&#39;|&apos;/g, "'").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&")
    }

    property int toastSeq: 0
    property var iconCache: ({})
    property var iconPending: ({})
    function sane(t) { return (t || "").replace(/[^A-Za-z0-9._\- \/:]/g, "") }

    function applyIcon(nid, path) {
        if (path === "") return
        for (var i = 0; i < toasts.count; i++) {
            if (toasts.get(i).nid === nid) {
                toasts.setProperty(i, "iconName", path)
                toasts.setProperty(i, "iconOk", true)
                return
            }
        }
    }
    // Busca el icono real de la aplicación (a partir de su archivo .desktop) y lo aplica a la notificación
    function resolveIcon(nid, entry, app, hint) {
        var k = sane(entry) + "|" + sane(app) + "|" + sane(hint)
        if (iconCache[k] !== undefined) { applyIcon(nid, iconCache[k]); return }
        iconPending[nid] = k
        iconResolver.connectSource("bash \"" + scriptDir + "/appicon.sh\" \"" + sane(entry) + "\" \"" + sane(app) + "\" \""
                                   + sane(hint) + "\" " + nid)
    }
    P5Support.DataSource {
        id: iconResolver
        engine: "executable"
        onNewData: (source, data) => {
            var parts = source.split(" ")
            var nid = parseInt(parts[parts.length - 1])
            var out = (data["stdout"] || "").trim()
            var path = out === "" ? "" : (out.charAt(0) === "/" ? "file://" + encodeURI(out) : out)
            root.iconCache[root.iconPending[nid]] = path
            root.applyIcon(nid, path)
            disconnectSource(source)
        }
    }

    // Tarjeta de reproductor reutilizable (OSD y píldora). Solo usa "host" (= root) para leer estado.
    component MediaCard: Item {
        id: mc
        property var host
        property color ink: "white"
        property color inkSoft: Qt.rgba(1, 1, 1, 0.66)
        property color trackCol: Qt.rgba(1, 1, 1, 0.24)
        property color fillCol: "white"
        property bool showLevel: false
        property bool showClose: false
        property bool active: true
        signal closeRequested()
        readonly property bool playing: host ? host.mStatus === "Playing" : false
        implicitWidth: 268
        implicitHeight: showLevel ? 200 : 170
        width: implicitWidth
        height: implicitHeight

        // Portada
        Item {
            id: xcov
            width: 80; height: 80
            scale: mc.playing ? 1.0 : 0.9
            Behavior on scale { SpringAnimation { spring: 3.0; damping: 0.4 } }
            Image {
                id: xImg
                anchors.fill: parent
                source: mc.host ? mc.host.artSource : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(256, 256)
                visible: false
                layer.enabled: true
            }
            Rectangle { id: xMask; anchors.fill: parent; radius: 16; visible: false; layer.enabled: true }
            MultiEffect {
                anchors.fill: parent
                source: xImg
                maskEnabled: true
                maskSource: xMask
                visible: xImg.status === Image.Ready
            }
            Rectangle {
                anchors.fill: parent
                radius: 16
                color: Qt.rgba(mc.ink.r, mc.ink.g, mc.ink.b, 0.14)
                visible: xImg.status !== Image.Ready
                Image {
                    anchors.centerIn: parent
                    width: 34; height: 34
                    sourceSize: Qt.size(96, 96)
                    source: mc.host ? mc.host.osdSvg("note", mc.ink) : ""
                }
            }
        }

        // Título, artista y ecualizador
        Text {
            renderType: root.txtRender
            id: xTitle
            x: 92; y: 2
            width: mc.showClose ? 150 : 176
            text: mc.host ? mc.host.mTitle : ""
            color: mc.ink
            font.pixelSize: 15
            font.weight: Font.Bold
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
        Text {
            renderType: root.txtRender
            x: 92
            y: xTitle.y + xTitle.height + 2
            width: 176
            text: mc.host ? mc.host.mArtist : ""
            color: mc.inkSoft
            font.pixelSize: 12
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
        Item {
            id: xeq
            x: 92; y: 62
            width: 30; height: 18
            property real phase: 0
            property real amp: mc.playing ? 1 : 0
            Behavior on amp { NumberAnimation { duration: 600; easing.type: Easing.InOutSine } }
            NumberAnimation on phase {
                from: 0; to: Math.PI * 2
                duration: 2400
                loops: Animation.Infinite
                running: mc.playing && mc.active
            }
            Row {
                anchors.bottom: parent.bottom
                spacing: 3
                Repeater {
                    model: 5
                    Rectangle {
                        width: 3
                        radius: 1.5
                        color: mc.ink
                        anchors.bottom: parent.bottom
                        height: 3 + xeq.amp * 13 * (0.5 + 0.5 * (0.6 * Math.sin(xeq.phase * (1 + index % 2) + index * 1.3) + 0.4 * Math.sin(xeq.phase * 3 + index * 2.1)))
                    }
                }
            }
        }

        // Botón cerrar
        Rectangle {
            visible: mc.showClose
            x: parent.width - 24; y: 0
            width: 24; height: 24; radius: 12
            color: Qt.rgba(mc.ink.r, mc.ink.g, mc.ink.b, xcm.pressed ? 0.34 : 0.18)
            Image {
                anchors.centerIn: parent
                width: 12; height: 12
                sourceSize: Qt.size(96, 96)
                source: mc.host ? mc.host.osdSvg("close", mc.ink) : ""
            }
            MouseArea { id: xcm; anchors.fill: parent; anchors.margins: -4; onClicked: mc.closeRequested() }
        }

        // Progreso (clic o arrastre para saltar)
        Item {
            id: xprog
            y: 94
            width: parent.width
            height: 34
            readonly property real frac: (mc.host && mc.host.mLen > 0) ? Math.max(0, Math.min(1, mc.host.mPos / mc.host.mLen)) : 0
            Rectangle {
                y: 6
                width: parent.width
                height: xpm.pressed ? 8 : 6
                radius: height / 2
                color: mc.trackCol
                Behavior on height { NumberAnimation { duration: 120 } }
                Rectangle {
                    width: Math.max(parent.height, xprog.frac * parent.width)
                    height: parent.height
                    radius: height / 2
                    color: mc.fillCol
                    Behavior on width { NumberAnimation { duration: mc.playing ? 1000 : 200; easing.type: Easing.Linear } }
                }
            }
            Text { y: 18; text: mc.host ? mc.host.fmtTime(mc.host.mPos) : ""; color: mc.inkSoft; font.pixelSize: 11; renderType: root.txtRender }
            Text {
                renderType: root.txtRender
                y: 18
                anchors.right: parent.right
                text: (mc.host && mc.host.mLen > 0) ? mc.host.fmtTime(mc.host.mLen) : "--:--"
                color: mc.inkSoft
                font.pixelSize: 11
            }
            MouseArea {
                id: xpm
                width: parent.width; height: 20
                enabled: mc.host && mc.host.mLen > 0
                function seek(mx) {
                    var f = Math.max(0, Math.min(1, mx / width))
                    mc.host.mPos = f * mc.host.mLen
                    mc.host.mediaCmd("playerctl position " + (f * mc.host.mLen).toFixed(1))
                }
                onPressed: (m) => seek(m.x)
                onPositionChanged: (m) => seek(m.x)
            }
        }

        // Controles
        Row {
            y: 132
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 38
            Image {
                width: 28; height: 28
                anchors.verticalCenter: parent.verticalCenter
                sourceSize: Qt.size(96, 96)
                source: mc.host ? mc.host.osdSvg("prev", mc.ink) : ""
                scale: bkm.pressed ? 0.8 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                MouseArea { id: bkm; anchors.fill: parent; anchors.margins: -6; onClicked: mc.host.mediaCmd("playerctl previous") }
            }
            Image {
                width: 36; height: 36
                anchors.verticalCenter: parent.verticalCenter
                sourceSize: Qt.size(96, 96)
                source: mc.host ? mc.host.osdSvg(mc.playing ? "pause" : "play", mc.ink) : ""
                scale: ppm2.pressed ? 0.8 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                MouseArea { id: ppm2; anchors.fill: parent; anchors.margins: -6; onClicked: mc.host.mediaCmd("playerctl play-pause") }
            }
            Image {
                width: 28; height: 28
                anchors.verticalCenter: parent.verticalCenter
                sourceSize: Qt.size(96, 96)
                source: mc.host ? mc.host.osdSvg("next", mc.ink) : ""
                scale: nxm.pressed ? 0.8 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                MouseArea { id: nxm; anchors.fill: parent; anchors.margins: -6; onClicked: mc.host.mediaCmd("playerctl next") }
            }
        }

        // Nivel actual de volumen / brillo (solo en el OSD)
        Item {
            visible: mc.showLevel
            y: 178
            width: parent.width
            height: 20
            Image {
                width: 18; height: 18
                anchors.verticalCenter: parent.verticalCenter
                sourceSize: Qt.size(96, 96)
                source: mc.host ? mc.host.osdSvg(mc.host.osdKind === "brightness" ? "sun"
                        : ((mc.host.osdMuted || mc.host.osdValue <= 0.001) ? "speakerMuted"
                        : (mc.host.osdValue < 0.5 ? "speakerLow" : "speakerHigh")), mc.ink) : ""
            }
            Rectangle {
                x: 28
                width: parent.width - 28
                height: 6
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: mc.trackCol
                Rectangle {
                    width: Math.max(parent.height, (mc.host && !mc.host.osdMuted ? mc.host.osdValue : 0) * parent.width)
                    height: parent.height
                    radius: height / 2
                    color: mc.fillCol
                    Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                }
            }
        }
    }

    // Botón del reproductor estilo iOS (círculo gris al pulsar)
    component IBtn: Item {
        id: ib
        property string glyph
        property real gw: 34
        property real gh: 34
        property color tint: Qt.rgba(1, 1, 1, 1)
        property var host
        signal clicked()
        width: 54; height: 54
        Rectangle {
            anchors.centerIn: parent
            width: 52; height: 52; radius: 26
            color: Qt.rgba(1, 1, 1, 0.2)
            opacity: ibm.pressed ? 1 : 0
            scale: ibm.pressed ? 1 : 0.6
            Behavior on opacity { NumberAnimation { duration: 160 } }
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } }
        }
        Image {
            anchors.centerIn: parent
            width: ib.gw; height: ib.gh
            sourceSize: Qt.size(ib.gw * 4, ib.gh * 4)
            fillMode: Image.PreserveAspectFit
            source: ib.host ? ib.host.osdSvg(ib.glyph, ib.tint) : ""
            scale: ibm.pressed ? 0.86 : 1
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        }
        MouseArea { id: ibm; anchors.fill: parent; onClicked: ib.clicked() }
    }

    // Reproductor estilo isla de iOS (366×184): una gota se desprende de la píldora y se expande en la tarjeta
    component IosPlayer: Item {
        id: ip
        property var host
        property bool open: false
        readonly property bool playing: host ? host.mStatus === "Playing" : false
        readonly property real frac: (host && host.mLen > 0) ? Math.max(0, Math.min(1, host.mPos / host.mLen)) : 0
        readonly property color white: Qt.rgba(1, 1, 1, 1)
        readonly property color drop: "#16151f"
        readonly property real cw: 366
        readonly property real ch: 184
        readonly property real cx: cw / 2
        // medidas de la píldora: de ahí nace la tarjeta y ahí vuelve
        property real pillW: 330
        property real pillH: 32
        width: cw
        height: ch
        visible: open || wAnim.running || hAnim.running
        opacity: open ? 1 : clamp(mh / 0.14)
        readonly property bool covering: open || mh > 0.14      // mientras tanto la píldora se esconde
        onCoveringChanged: if (!covering && ip.host) ip.host.kickPill()   // la píldora "absorbe" la tarjeta

        // ---- transformación líquida: el ancho va un poco por delante del alto ----
        property real mw: open ? 1 : 0
        Behavior on mw {
            NumberAnimation { id: wAnim; duration: ip.open ? 460 : 400; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
        }
        property real mh: open ? 1 : 0
        Behavior on mh {
            NumberAnimation { id: hAnim; duration: ip.open ? 580 : 440; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
        }
        // el contenido (0 → 1) se enfoca al abrir y se desenfoca enseguida al cerrar
        property real tl: open ? 1 : 0
        Behavior on tl {
            NumberAnimation { duration: ip.open ? 640 : 220; easing.type: Easing.Linear }
        }
        function clamp(x) { return Math.max(0, Math.min(1, x)) }
        // misma curva que el centro de control (con su pequeño rebote)
        function rv(d) { var x = clamp((tl - 0.12 - d * 0.6) / 0.6) - 1; return 1 + 1.9 * x * x * x + 0.9 * x * x }
        function st(d) { return clamp(rv(d) * 1.5) }

        readonly property real bw: Math.max(pillH, pillW + (cw - pillW) * mw)
        readonly property real bh: Math.max(pillH * 0.9, pillH + (ch - pillH) * mh)
        readonly property real brad: Math.min(bh / 2, bw / 2, pillH / 2 + (40 - pillH / 2) * clamp(mh))

        // ---- cuerpo: píldora → tarjeta (el fondo inmersivo aparece al expandirse) ----
        Item {
            id: body
            x: ip.cx - width / 2
            y: 0
            width: ip.bw
            height: ip.bh

            Rectangle {
                anchors.fill: parent
                radius: ip.brad
                color: ip.drop
                opacity: ip.clamp(0.30 + ip.mh * 2.2)
                antialiasing: true
            }
            Item {
                anchors.fill: parent
                opacity: ip.clamp((ip.mh - 0.08) / 0.55)
                Item {
                    id: ibgSrc
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: "#2c2a3f" }
                            GradientStop { position: 1; color: "#101018" }
                        }
                    }
                    Repeater {
                        model: [
                            { s: 420, dx: 70,  dy: 40,  rd: 42000, dir: 1,  t: 9000,  op: 1.0 },
                            { s: 340, dx: -80, dy: 60,  rd: 31000, dir: -1, t: 11000, op: 0.9 },
                            { s: 300, dx: 60,  dy: -50, rd: 26000, dir: 1,  t: 8000,  op: 0.85 }
                        ]
                        delegate: Image {
                            required property var modelData
                            required property int index
                            source: ip.host ? ip.host.artSource : ""
                            sourceSize: Qt.size(96, 96)
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            opacity: status === Image.Ready ? modelData.op : 0
                            Behavior on opacity { NumberAnimation { duration: 700 } }
                            width: modelData.s; height: modelData.s
                            property real driftX: 0
                            property real driftY: 0
                            x: ibgSrc.width * (0.2 + index * 0.3) - width / 2 + driftX
                            y: ibgSrc.height / 2 - height / 2 + driftY + (index - 1) * 24
                            NumberAnimation on rotation { from: 0; to: 360 * modelData.dir; duration: modelData.rd; loops: Animation.Infinite; running: ip.open }
                            SequentialAnimation on driftX {
                                loops: Animation.Infinite; running: ip.open
                                NumberAnimation { to: modelData.dx; duration: modelData.t; easing.type: Easing.InOutSine }
                                NumberAnimation { to: -modelData.dx; duration: modelData.t; easing.type: Easing.InOutSine }
                            }
                            SequentialAnimation on driftY {
                                loops: Animation.Infinite; running: ip.open
                                NumberAnimation { to: modelData.dy; duration: modelData.t * 1.3; easing.type: Easing.InOutSine }
                                NumberAnimation { to: -modelData.dy; duration: modelData.t * 1.3; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }
                Rectangle { id: ibgMask; anchors.fill: parent; radius: ip.brad; visible: false; layer.enabled: true }
                MultiEffect {
                    anchors.fill: parent
                    source: ibgSrc
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 64
                    saturation: 0.35
                    autoPaddingEnabled: false
                    maskEnabled: true
                    maskSource: ibgMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }
                Rectangle {
                    anchors.fill: parent
                    radius: ip.brad
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.50) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.66) }
                    }
                }
            }
            Rectangle {
                anchors.fill: parent
                radius: ip.brad
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.18)
            }
            MouseArea { anchors.fill: parent }
        }

        Item {
            id: face
            width: ip.cw; height: ip.ch
            transformOrigin: Item.Top
            scale: 0.86 + 0.14 * ip.clamp(ip.mw)
            opacity: ip.clamp((ip.mh - 0.45) / 0.45)        // nunca asoma fuera de la tarjeta
            layer.enabled: ip.tl < 0.999
            layer.smooth: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blurMax: 32
                blur: 1 - ip.clamp((ip.tl - 0.25) / 0.75)
            }

        // ---- carátula: se encoge al pausar y se "aplasta" al cambiar de canción ----
        Item {
            id: icv
            x: 22; y: 19
            width: 60; height: 60
            opacity: ip.st(0.05)
            property real sx: 1
            transformOrigin: Item.Center
            scale: ip.playing ? 1.0 : 0.8
            Behavior on scale { NumberAnimation { duration: 620; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } }
            transform: [ Scale { origin.x: 30; origin.y: 30; xScale: icv.sx }, Emerge { v: ip.rv(0.05); ox: ip.cx; px: icv.x; py: icv.y } ]
            Image {
                id: icvImg
                anchors.fill: parent
                source: ip.host ? ip.host.artSource : ""
                asynchronous: true
                sourceSize: Qt.size(240, 240)
                fillMode: Image.PreserveAspectCrop
                smooth: true
                visible: false
                layer.enabled: true
            }
            Rectangle { id: icvMask; anchors.fill: parent; radius: 13; visible: false; layer.enabled: true }
            Rectangle {
                anchors.fill: parent; radius: 13
                color: Qt.rgba(1, 1, 1, 0.16)
                visible: icvImg.status !== Image.Ready
                Image {
                    anchors.centerIn: parent; width: 26; height: 26; sourceSize: Qt.size(104, 104)
                    source: ip.host ? ip.host.osdSvg("note", Qt.rgba(1, 1, 1, 0.8)) : ""
                }
            }
            MultiEffect {
                anchors.fill: parent
                source: icvImg
                visible: icvImg.status === Image.Ready
                maskEnabled: true
                maskSource: icvMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
            SequentialAnimation {
                id: swap
                NumberAnimation { target: icv; property: "sx"; to: 0.05; duration: 150; easing.type: Easing.InCubic }
                NumberAnimation { target: icv; property: "sx"; to: 1; duration: 460; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
            }
        }
        Connections {
            target: ip.host
            function onMTitleChanged() { if (ip.open) swap.restart() }
        }

        // ---- título y artista ----
        Text {
            renderType: root.txtRender
            id: ititle
            x: 98; y: 24
            transform: Emerge { v: ip.rv(0.1); ox: ip.cx; px: ititle.x; py: ititle.y }
            width: ip.width - 98 - 70
            text: ip.host ? ip.host.mTitle : ""
            color: ip.white
            font.pixelSize: 16
            font.weight: Font.Bold
            elide: Text.ElideRight
            textFormat: Text.PlainText
            opacity: ip.st(0.12)
        }
        Text {
            renderType: root.txtRender
            id: iartist
            x: 98; y: 46
            transform: Emerge { v: ip.rv(0.14); ox: ip.cx; px: iartist.x; py: iartist.y }
            width: ip.width - 98 - 70
            text: ip.host ? ip.host.mArtist : ""
            color: Qt.rgba(1, 1, 1, 0.62)
            font.pixelSize: 15
            elide: Text.ElideRight
            textFormat: Text.PlainText
            opacity: ip.st(0.16)
        }

        // ---- ondas (puntos en reposo, barras con la música) ----
        Item {
            id: iwave
            x: ip.width - 24 - width; y: 36
            transform: Emerge { v: ip.rv(0.16); ox: ip.cx; px: iwave.x; py: iwave.y }
            width: 33; height: 24
            opacity: ip.st(0.2)
            property var lv: [0.1, 0.1, 0.1, 0.1, 0.1, 0.1]
            Timer {
                interval: 130; repeat: true
                running: ip.open && ip.playing
                onTriggered: {
                    var a = []
                    for (var i = 0; i < 6; i++) a.push(0.15 + Math.random() * 0.85)
                    iwave.lv = a
                }
            }
            Connections { target: ip; function onPlayingChanged() { if (!ip.playing) iwave.lv = [0.1, 0.1, 0.1, 0.1, 0.1, 0.1] } }
            Row {
                spacing: 2
                anchors.fill: parent
                Repeater {
                    model: 6
                    delegate: Item {
                        required property int index
                        width: 3; height: iwave.height
                        Rectangle {
                            anchors.centerIn: parent
                            width: 3; radius: 1.5
                            height: Math.max(3, iwave.lv[index] * iwave.height * (ip.playing ? 1 : 0.15))
                            color: Qt.rgba(1, 1, 1, 0.6)
                            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                        }
                    }
                }
            }
        }

        // ---- progreso ----
        Item {
            id: iprog
            x: 0; y: 92
            transform: Emerge { v: ip.rv(0.24); ox: ip.cx; px: iprog.x; py: iprog.y }
            width: ip.width; height: 22
            opacity: ip.st(0.25)
            Text { x: 24; anchors.verticalCenter: parent.verticalCenter; text: ip.host ? ip.host.fmtTime(ip.host.mPos) : ""; color: Qt.rgba(1, 1, 1, 0.6); font.pixelSize: 11; renderType: root.txtRender }
            Text {
                renderType: root.txtRender
                x: ip.width - 24 - width; anchors.verticalCenter: parent.verticalCenter
                text: (ip.host && ip.host.mLen > 0) ? "-" + ip.host.fmtTime(Math.max(0, ip.host.mLen - ip.host.mPos)) : "--:--"
                color: Qt.rgba(1, 1, 1, 0.6); font.pixelSize: 11
            }
            Rectangle {
                id: itrack
                x: 54; width: ip.width - 54 - 66
                anchors.verticalCenter: parent.verticalCenter
                height: ipm.pressed ? 9 : 4
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.22)
                Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                Rectangle {
                    width: Math.max(parent.height, ip.frac * parent.width)
                    height: parent.height; radius: height / 2
                    color: ip.white
                    Behavior on width { NumberAnimation { duration: ip.playing ? 1000 : 200; easing.type: Easing.Linear } }
                }
                MouseArea {
                    id: ipm
                    anchors.fill: parent
                    anchors.topMargin: -10; anchors.bottomMargin: -10
                    enabled: ip.host && ip.host.mLen > 0
                    function seek(mx) {
                        var f = Math.max(0, Math.min(1, mx / width))
                        ip.host.mPos = f * ip.host.mLen
                        ip.host.mediaCmd("playerctl position " + (f * ip.host.mLen).toFixed(1))
                    }
                    onPressed: (m) => seek(m.x)
                    onPositionChanged: (m) => { if (pressed) seek(m.x) }
                }
            }
        }

        // ---- controles (con el círculo gris al pulsar, como iOS) ----
        Item {
            id: ictl
            x: 0; y: 114
            transform: Emerge { v: ip.rv(0.32); ox: ip.cx; px: ictl.x; py: ictl.y }
            width: ip.width; height: 54
            opacity: ip.st(0.35)
            IBtn { x: 118 - width / 2; host: ip.host; glyph: "prev"; gw: 38; gh: 30; onClicked: ip.host.mediaCmd("playerctl previous") }
            IBtn { x: 183 - width / 2; host: ip.host; glyph: ip.playing ? "pause" : "play"; gw: 36; gh: 36; onClicked: ip.host.mediaCmd("playerctl play-pause") }
            IBtn { x: 248 - width / 2; host: ip.host; glyph: "next"; gw: 38; gh: 30; onClicked: ip.host.mediaCmd("playerctl next") }
        }
        // ---- botón para cerrar (dentro de la tarjeta, esquina superior derecha) ----
        Item {
            id: ipClose
            x: ip.cw - 36; y: 9
            transform: Emerge { v: ip.rv(0.2); ox: ip.cx; px: ipClose.x; py: ipClose.y }
            width: 22; height: 22
            opacity: ip.st(0.25)
            scale: xcloseMa.pressed ? 0.9 : (xcloseMa.containsMouse ? 1.08 : 1)
            Behavior on scale { NumberAnimation { duration: 120 } }
            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: xcloseMa.containsMouse ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(1, 1, 1, 0.16)
            }
            Shape {
                anchors.centerIn: parent
                width: 8; height: 8
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "white"; strokeWidth: 1.7; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathSvg { path: "M0 0L8 8 M8 0L0 8" }
                }
            }
            MouseArea { id: xcloseMa; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; onClicked: ip.closeRequested() }
        }
        }

        // ---- cierre automático: tras 9 s sin que el ratón esté encima ----
        HoverHandler { id: ipHover }
        Timer {
            interval: 9000
            running: ip.open && ip.tl > 0.99 && !ipHover.hovered && !ipm.pressed
            onTriggered: ip.closeRequested()
        }
        signal closeRequested()
    }



    // Iconos de aplicación para el historial del centro de control
    property var appIcons: ({})
    property var appIconIds: ({})
    property var appIconAsked: ({})
    property int appIconsRev: 0
    property int appIconSeq: 0
    function appIconKey(entry, app, hint) { return sane(entry) + "|" + sane(app) + "|" + sane(hint) }
    function appIconFor(entry, app, hint) {
        var r = appIconsRev
        var v = appIcons[appIconKey(entry, app, hint)]
        return v === undefined ? "" : v
    }
    function requestAppIcon(entry, app, hint) {
        var k = appIconKey(entry, app, hint)
        if (appIcons[k] !== undefined || appIconAsked[k]) return
        appIconAsked[k] = true
        var id = (appIconSeq = (appIconSeq + 1) % 200)
        appIconIds[id] = k
        appIconRes.connectSource("bash \"" + scriptDir + "/appicon.sh\" \"" + sane(entry) + "\" \"" + sane(app) + "\" \""
                                 + sane(hint) + "\" " + id)
    }
    P5Support.DataSource {
        id: appIconRes
        engine: "executable"
        onNewData: (source, data) => {
            var parts = source.split(" ")
            var id = parseInt(parts[parts.length - 1])
            var out = (data["stdout"] || "").trim()
            root.appIcons[root.appIconIds[id]] = out === "" ? "" : (out.charAt(0) === "/" ? "file://" + encodeURI(out) : out)
            root.appIconsRev++
            disconnectSource(source)
        }
    }

    function pushNotification(summary, body, appIcon, app, desktopEntry, iconName, info) {
        if (shotsWanted && /spectacle/i.test((app || "") + " " + (desktopEntry || ""))) {
            var u = shotFrom(body, info)
            if (u) {
                if (!samePath(u, lastShot)) showShot(u)
                // se cierra el aviso para que solo se vea la píldora
                if (info) Qt.callLater(function () { if (notifLoader.item) notifLoader.item.dismiss(info.key) })
                return
            }
        }
        if (dnd) return
        var b = decodeEntities((body || "").replace(/<[^>]*>/g, "")).replace(/\n/g, " ")
        var sm = decodeEntities(summary || "")
        var name = app || desktopEntry || ""
        var key = ((desktopEntry || "") + " " + (app || "")).toLowerCase()
        var music = /spotify|elisa|vlc|rhythmbox|amberol|lollypop|strawberry|clementine|audacious|deezer|tidal|plexamp|cider|youtube-music|youtube music|apple-music|musicpod|mpd/.test(key)
        if (!music && mStatus === "Playing" && mTitle !== "") {
            var t = mTitle.toLowerCase()
            music = sm.toLowerCase().indexOf(t) >= 0 || b.toLowerCase().indexOf(t) >= 0
        }
        if (music) { refreshMedia(); mediaBurst.n = 0; mediaBurst.restart() }
        toastSeq++
        var nid = toastSeq
        // Se muestra un icono solo si la app lo indicó; si no, una letra hasta resolver el icono real
        toastCover = 0; toastArriving = true; toastArrive.restart()     // antes de insertar, para que la anterior no parpadee
        toasts.insert(0, { "nid": nid, "summary": sm, "body": b, "iconName": appIcon || "", "iconOk": !!appIcon,
                           "app": name, "isMusic": music, "h": (music ? 100 : 58) + 20, "closing": false,
                           "born": Date.now(), "closeAt": 0,
                           "nkey": info ? info.key : -1, "entry": desktopEntry || "",
                           "actionsJson": JSON.stringify(info ? info.actions : []),
                           "hasDefault": info ? info.hasDefault : false, "hasReply": info ? info.hasReply : false,
                           "replyLabel": (info && info.replyLabel) || "Responder",
                           "replyHint": (info && info.replyHint) || "Escribe una respuesta…",
                           "keep": false })
        if (toasts.count > 5) toasts.remove(5, toasts.count - 5)     // como mucho 5 apiladas
        resolveIcon(nid, desktopEntry, app, appIcon)

        if (pillShowsNotifications) {
            nSummary = sm
            nBody = b
            nIcon = appIcon || iconName || "preferences-desktop-notification"
            notifVisible = true
            notifTimer.restart()
        }
    }

    // Acciones de las notificaciones (abrir app, botones, responder)
    P5Support.DataSource { id: launchSrc; engine: "executable"; onNewData: (source, data) => disconnectSource(source) }
    function launchApp(entry) {
        if (!entry) return
        var e = sane(entry).replace(/\.desktop$/, "")
        launchSrc.connectSource("gtk-launch '" + e + "' 2>/dev/null || kioclient6 exec 'applications:" + e + ".desktop' 2>/dev/null || kioclient5 exec 'applications:" + e + ".desktop' # " + Turno.s("main:1793"))
    }
    function toastAct(i, actId) {
        var t = toasts.get(i)
        var ok = notifLoader.item ? notifLoader.item.invoke(t.nkey, actId) : false
        if (!ok && actId === "default") launchApp(t.entry)
        toasts.setProperty(i, "keep", false)
        toasts.setProperty(i, "closing", true)
    }
    function toastReply(i, text) {
        var t = toasts.get(i)
        if (notifLoader.item) notifLoader.item.reply(t.nkey, text)
        toasts.setProperty(i, "keep", false)
        toasts.setProperty(i, "closing", true)
    }

    // Pila estilo Tahoe: la más nueva delante y las anteriores asomando por debajo;
    // al pasar el ratón la pila se despliega en lista.
    property bool toastExpanded: false
    property int toastRev: 0                 // cambia cuando cambia el alto de alguna tarjeta
    property bool toastArriving: false       // la nueva aún está formándose: la anterior sigue a la vista debajo
    property bool toastFrontClosing: false
    property real toastCover: 1
    Timer { id: toastArrive; interval: 700; onTriggered: root.toastArriving = false }
    Timer { id: toastCollapse; interval: 500; onTriggered: root.toastExpanded = false }
    // Guardián: pase lo que pase con el ratón/foco, ninguna notificación se queda para siempre
    Timer {
        interval: 1000; repeat: true
        running: toasts.count > 0
        onTriggered: {
            var now = Date.now()
            var lim = root.toastExpanded ? 30000 : 9000
            for (var i = toasts.count - 1; i >= 0; i--) {
                var t = toasts.get(i)
                if (t.closing) {
                    if (!t.closeAt) toasts.setProperty(i, "closeAt", now)
                    else if (now - t.closeAt > 1500) toasts.remove(i)
                } else if (!t.keep && now - t.born > lim) {
                    toasts.setProperty(i, "closing", true)
                    toasts.setProperty(i, "closeAt", now)
                }
            }
            if (toasts.count === 0) root.toastExpanded = false
        }
    }
    function toastOffset(i, rev) {
        var o = 0
        for (var k = 0; k < i && k < toasts.count; k++) o += toasts.get(k).h + 8
        return o
    }

    // el botón para cambiar de app de notas sobre Keep y OneNote
    Loader { Component.onCompleted: setSource("NotasBoton.qml", { "scriptDir": root.scriptDir, "pinFn": root.pinScreen }) }

    // Faro ocupa el lugar de KRunner; si no carga, KRunner vuelve
    Loader {
        id: spotlight
        Component.onCompleted: setSource("Spotlight.qml", { "scriptDir": root.scriptDir, "targetScreen": root.targetScreen, "pinFn": root.pinScreen })
        onStatusChanged: if (status === Loader.Error) spotlightWait.connectSource("sh \"" + root.scriptDir + "/spotlight-atajo.sh\" quitar")
    }
    Binding { target: spotlight.item; when: spotlight.item !== null; property: "targetScreen"; value: root.targetScreen }
    // el asistente
    Loader {
        id: assistant
        Component.onCompleted: setSource("Assistant.qml", { "scriptDir": root.scriptDir, "host": root })
    }
    P5Support.DataSource {
        id: spotlightWait
        engine: "executable"
        property int n: 0
        property int serial: 0
        function arm() {
            connectSource("busctl --user --json=short --timeout=3600 call org.kde.krunner /org/islaui org.islaui.Spotlight Wait u "
                          + serial + " || sleep 5 # " + Turno.s("main:1862"))
        }
        Component.onCompleted: arm()
        onNewData: (source, data) => {
            disconnectSource(source)
            if (source.indexOf("busctl") !== 0) return
            try {
                var reply = JSON.parse(data["stdout"]).data
                serial = reply[0]
                var order = JSON.parse(reply[1])
                if (order.kind === "assistant" && order.text.indexOf("@timer:") === 0) { if (spotlight.item) spotlight.item.close(); root.addTimer(parseInt(order.text.slice(7))) }
                else if (order.kind === "assistant" && order.text === "@isladrop") { if (spotlight.item) spotlight.item.close(); root.openDrop() }
                else if (order.kind === "assistant" && order.text.indexOf("@isladrop:") === 0) { if (spotlight.item) spotlight.item.close(); root.sendToPhone(["file://" + order.text.slice(10).split("/").map(encodeURIComponent).join("/")]) }
                else if (order.kind === "assistant" && order.text === "@galeria") { if (spotlight.item) spotlight.item.close(); root.openGallery() }
                else if (order.kind === "assistant" && order.text === "@widgets") { if (spotlight.item) spotlight.item.close(); root.editWidgets() }
                else if (order.kind === "assistant" && order.text === "@escenario") { if (spotlight.item) spotlight.item.close(); root.toggleStage() }
                else if (order.kind === "assistant" && order.text === "@prefs") root.readPrefs("get")
                else if (order.kind === "assistant" && order.text.indexOf("@focus:") === 0) root.focusFor(parseInt(order.text.slice(7)))
                else if (order.kind === "assistant" && order.text === "@focusoff") root.focusOff()
                else if (order.kind === "assistant" && order.text === "@ajustes") { if (spotlight.item) spotlight.item.close(); root.openSettings() }
                else if (assistant.item && order.kind === "assistant") { if (spotlight.item) spotlight.item.close(); assistant.item.toggle(order.text) }
                else if (spotlight.item && order.kind === "toggle") spotlight.item.toggle()
                else if (spotlight.item && order.kind === "query") spotlight.item.query(order.text)
            } catch (e) { }
            arm()
        }
    }

    Loader {
        id: notifLoader
        Component.onCompleted: setSource("Notifications.qml", { "host": root })
        onStatusChanged: if (status === Loader.Error) console.warn("DynamicIsland: no se pudo cargar Notifications.qml")
    }

    // El centro de control es un diálogo propio (ver dentro de la isla);
    // esta representación solo existe por compatibilidad y no se usa.
    fullRepresentation: Item {
        implicitWidth: 1
        implicitHeight: 1
    }

    // ---------------- La isla ----------------
    compactRepresentation: islandComp

    // Fuera del panel (widget en el escritorio) la isla vive en su propia barra
    readonly property bool barMode: Plasmoid.formFactor === PlasmaCore.Types.Planar
    preferredRepresentation: barMode ? fullRepresentation : compactRepresentation
    Plasmoid.backgroundHints: barMode ? PlasmaCore.Types.NoBackground : PlasmaCore.Types.DefaultBackground
    Loader {
        id: barLoader
        Component.onCompleted: if (root.barMode) setSource("Bar.qml", { "island": islandComp, "targetScreen": root.targetScreen, "pinFn": root.pinScreen, "remapFn": root.needsRemap })
        onStatusChanged: if (status === Loader.Error) console.warn("DynamicIsland: no se pudo crear la barra")
    }
    Binding { target: barLoader.item; when: barLoader.item !== null; property: "targetScreen"; value: root.targetScreen }

    // Dock propio (abajo). Si fallara, la barra sigue funcionando
    Loader {
        id: dockLoader
        Component.onCompleted: if (root.barMode) setSource("Dock.qml", { "scriptDir": root.scriptDir, "targetScreen": root.targetScreen, "pinFn": root.pinScreen, "remapFn": root.needsRemap })
        onStatusChanged: if (status === Loader.Error) console.warn("DynamicIsland: no se pudo crear el dock")
    }
    Binding { target: dockLoader.item; when: dockLoader.item !== null; property: "targetScreen"; value: root.targetScreen }
    // en el modo de edición de Plasma el dock se quita para no tapar sus ajustes
    Binding { target: dockLoader.item; when: dockLoader.item !== null; property: "pillSpot"; value: root.pillSpot }
    Binding { target: dockLoader.item; when: dockLoader.item !== null; property: "prefs"; value: root.prefs }
    Binding { target: dockLoader.item; when: dockLoader.item !== null; property: "mediaApp"; value: root.mediaActive ? root.mediaApp : "" }
    Connections { target: dockLoader.item; function onSentToPill() { root.bouncePill() } }
    Binding {
        target: dockLoader.item
        when: dockLoader.item !== null
        property: "editing"
        value: !!(Plasmoid.containment && Plasmoid.containment.corona && Plasmoid.containment.corona.editMode)
    }

    Component {
    id: islandComp
    Item {
        id: compact

        // señal de vida (modo rescate e instalador): va en la isla, así solo late si de verdad se ve
        property int latidoN: 0
        Timer {
            interval: 5000; repeat: true; running: true; triggeredOnStart: true
            onTriggered: ctl.run("mkdir -p \"${XDG_CACHE_HOME:-$HOME/.cache}/islaui\" && touch \"${XDG_CACHE_HOME:-$HOME/.cache}/islaui/latido\" # " + Turno.s("main:1942"))
        }

        readonly property bool hasMedia: root.mediaActive
        readonly property bool playing: root.mStatus === "Playing"
        // copia o descarga en curso: sin música, la píldora misma muestra su progreso
        readonly property var job: jobsLoader.item && jobsLoader.item.lead && !jobsLoader.item.lead.leaving ? jobsLoader.item.lead : null
        readonly property string mode: root.notifVisible ? "notif" : (hasMedia ? "media" : (job ? "job" : (root.timerText !== "" ? "timer" : "idle")))
        readonly property bool hovered: hh.hovered
        readonly property bool pillHovered: pillHover.hovered
        readonly property bool popupOpen: root.ccOpen || root.statusMenu !== "" || root.pillPlayerOpen
        readonly property bool darkTheme: Kirigami.Theme.backgroundColor.hslLightness < 0.5
        // Panel sin fondo: el color (blanco o negro) se elige según la claridad del fondo de pantalla detrás del panel
        property string wpPath: ""
        property real wpLum: -1
        readonly property var hostWin: Window.window
        readonly property color fg: (hostWin && hostWin.solid === true) || wpLum < 0 ? Kirigami.Theme.textColor : (wpLum > 0.68 ? "#17171c" : "#ffffff")
        readonly property var panelWin: Window.window && Window.window.geo ? Window.window.geo : Window.window

        P5Support.DataSource {
            engine: "executable"
            connectedSources: ["python3 \"" + root.scriptDir + "/wallpaper.py\""]
            interval: 8000
            onNewData: (source, data) => {
                var p = (data["stdout"] || "").trim()
                if (p !== compact.wpPath) { compact.wpPath = p; if (p === "") compact.wpLum = -1 }
                else if (p !== "") wpCv.requestPaint()
            }
        }
        Image {
            id: wpImg
            visible: false
            asynchronous: true
            sourceSize.width: 480
            source: compact.wpPath === "" ? "" : "file://" + compact.wpPath.split("/").map(encodeURIComponent).join("/")
            onStatusChanged: if (status === Image.Ready) { if (wpCv.isImageLoaded(source)) wpCv.requestPaint(); else wpCv.loadImage(source) }
        }
        Canvas {
            id: wpCv
            width: 64; height: 8
            opacity: 0.01; z: -10
            onImageLoaded: requestPaint()
            onPaint: {
                if (wpImg.status !== Image.Ready || !compact.panelWin || !isImageLoaded(wpImg.source)) return
                var c = getContext("2d")
                var iw = wpImg.implicitWidth, ih = wpImg.implicitHeight, sw = Screen.width, sh = Screen.height
                if (iw <= 0 || ih <= 0 || sw <= 0) return
                // misma correspondencia que "escalado y recortado" (el modo habitual del fondo)
                var k = Math.max(sw / iw, sh / ih)
                var ox = (iw - sw / k) / 2, oy = (ih - sh / k) / 2
                var px = Math.max(0, compact.panelWin.x - Screen.virtualX), py = Math.max(0, compact.panelWin.y - Screen.virtualY)
                // se dibuja la imagen entera desplazada para que la zona bajo el panel llene el lienzo
                var cut = root.barMode ? 0.66 : 0          // en la barra, solo la zona de los iconos
                px += compact.panelWin.width * cut
                var rx = ox + px / k, ry = oy + py / k, rw = Math.max(1, compact.panelWin.width * (1 - cut) / k), rh = Math.max(1, compact.panelWin.height / k)
                c.clearRect(0, 0, width, height)
                c.drawImage(wpImg.source, -rx * width / rw, -ry * height / rh, iw * width / rw, ih * height / rh)
                var d = c.getImageData(0, 0, width, height).data, sum = 0
                for (var i = 0; i < d.length; i += 4) sum += 0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2]
                compact.wpLum = sum / (d.length / 4) / 255
            }
        }

        // Ancho de la píldora (se anima SOLO dentro del widget, con un leve rebote)
        // La píldora en reposo lleva dentro la hora y los iconos; con música se separan a los lados
        TextMetrics { id: clockTM; font.pixelSize: 14; font.weight: Font.Medium; text: "00:00 PM" }
        readonly property real clockW: clockTM.width + 2
        readonly property real iconsW: iconsRow.implicitWidth
        readonly property bool wxOn: root.wxTemp > -900
        readonly property real wxW: wxOn ? wxRow.implicitWidth : 0
        readonly property real wing: Math.max(clockW + (wxOn ? 12 + wxW : 0), iconsW)
        readonly property real idlePillW: 16 + clockW + (wxOn ? 12 + wxW + 12 : 0) + 16 + iconsW + 16
        readonly property real targetW: mode === "notif" ? 400 : (mode === "media" || mode === "job" ? 330 : (mode === "timer" ? 230 : idlePillW))
        readonly property real targetSlot: (mode === "idle" ? targetW : targetW + 2 * (wing + 14)) + 24
        // 0 = hora e iconos dentro de la píldora, 1 = separados a los lados
        property real detach: mode === "idle" ? 0 : 1
        Behavior on detach { NumberAnimation { duration: 640; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        property real w: targetW
        Behavior on w { NumberAnimation { duration: 480; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

        // Ancho que el widget reserva en el panel: cambia de golpe y nunca durante la animación.
        // Si cambiara fotograma a fotograma, el panel entero se redimensionaría y "temblaría".
        property real slotW: targetSlot
        onTargetSlotChanged: {
            if (targetSlot > slotW) { shrinkTimer.stop(); slotW = targetSlot }   // crecer: antes
            else shrinkTimer.restart()                                           // encoger: después
        }
        Timer {
            id: shrinkTimer
            interval: 600
            onTriggered: compact.slotW = compact.targetSlot
        }

        implicitWidth: slotW
        implicitHeight: Kirigami.Units.gridUnit * 2
        Layout.minimumWidth: slotW
        Layout.preferredWidth: slotW
        Layout.preferredHeight: Kirigami.Units.gridUnit * 2
        Layout.minimumHeight: Kirigami.Units.gridUnit

        // Aparición de la píldora: nace como una gota, rebota y se estira hasta su ancho
        property real grow: 1
        property real pop: 1
        property string prevMode: "idle"
        onModeChanged: {
            if (prevMode === "idle" && mode !== "idle") appearAnim.restart()
            else if (mode === "idle") { appearAnim.stop(); grow = 1; pop = 1 }
            prevMode = mode
        }
        ParallelAnimation {
            id: appearAnim
            NumberAnimation { target: compact; property: "grow"; from: 0; to: 1; duration: 680; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
            SequentialAnimation {
                NumberAnimation { target: compact; property: "pop"; from: 0.3; to: 1.16; duration: 230; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                NumberAnimation { target: compact; property: "pop"; to: 0.94; duration: 160; easing.type: Easing.InOutSine }
                NumberAnimation { target: compact; property: "pop"; to: 1.03; duration: 150; easing.type: Easing.InOutSine }
                NumberAnimation { target: compact; property: "pop"; to: 1; duration: 140; easing.type: Easing.OutSine }
            }
        }

        onHoveredChanged: {
            if (root.notifVisible) {
                if (hovered) notifTimer.stop(); else notifTimer.restart()
            }
        }

        // Animación al cambiar de canción: el título entra deslizándose
        Connections {
            target: root
            function onMTitleChanged() { trackIn.restart() }
        }
        ParallelAnimation {
            id: trackIn
            NumberAnimation { target: titleText; property: "opacity"; from: 0; to: 1; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
            NumberAnimation { target: titleShift; property: "y"; from: 6; to: 0; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
        }

        // dónde está la píldora, para que el dock mande allí la ventana del reproductor
        Binding {
            target: root; property: "pillSpot"
            when: root.barMode && compact.panelWin !== null
            value: compact.panelWin ? Qt.rect(compact.panelWin.x + pill.x, compact.panelWin.y + pill.y, pill.width, pill.height) : Qt.rect(0, 0, 0, 0)
        }

        HoverHandler { id: hh }
        MouseArea {
            anchors.fill: parent
            // El centro de control se abre con su botón dedicado (a la derecha de los iconos)
            onPressAndHold: {
                // con una copia en la píldora, se abren sus opciones y no el reproductor
                if (compact.mode === "job") jobsLoader.item.openFromHold()
                else if (root.mStatus !== "") { root.ccOpen = false; root.pillPlayerOpen = true }
            }
            onClicked: {
                if (compact.mode === "timer" && pillHover.hovered) { var c = root.islandCard(); if (c) c.show_("timer") }
                if (compact.mode === "notif") { notifTimer.stop(); root.notifVisible = false }
            }
            onDoubleClicked: if (compact.mode === "media" && pillHover.hovered) root.openMediaApp()
        }

        // ===== Menús de los iconos de estado =====
        // Para animar también la salida de los menús de los iconos
        property string prevMenu: ""
        property string leavingMenu: ""
        Timer { id: menuExit; interval: 260 }
        Connections {
            target: root
            function onStatusMenuChanged() {
                if (root.statusMenu !== compact.prevMenu) {
                    menuExit.restart()
                    compact.leavingMenu = compact.prevMenu
                    compact.prevMenu = root.statusMenu
                }
            }
        }
        property string menuWas: ""
        property string ccWasPage: ""
        function snap() {
            menuWas = root.statusMenu
            ccWasPage = (root.ccOpen && ccLoader.item) ? ccLoader.item.page : ""
        }
        function iconX(item) { return item.mapToItem(null, item.width / 2, 0).x + (panelWin ? panelWin.x : 0) }
        // centra una ventana bajo el icono sin salirse de la pantalla
        function popupX(w) {
            return Math.round(Math.max(panelWin.x + 8, Math.min(root.menuX - w / 2, panelWin.x + panelWin.width - w - 8)))
        }
        function toggleTray(data, item) {
            var same = root.trayMenuItem && root.trayMenuItem.svc === data.svc && root.trayMenuItem.path === data.path
            root.ccOpen = false
            if (menuWas === "tray" && same) { root.statusMenu = ""; return }
            root.openTrayMenu(data)
            root.menuX = iconX(item)
            root.statusMenu = "tray"
        }
        function toggleMenu(kind, item) {
            if (kind === "cc" || kind === "wifi" || kind === "bt") root.menuX = iconX(item)
            if (kind === "cc") {
                root.statusMenu = ""
                if (ccWasPage === "main") { root.ccOpen = false; return }
                root.ccOpen = true
                if (ccLoader.item) ccLoader.item.page = "main"
                return
            }
            if (kind === "wifi" || kind === "bt") {
                // Wi-Fi y Bluetooth abren el centro de control directamente en su página
                root.statusMenu = ""
                if (ccWasPage === kind) { root.ccOpen = false; return }
                root.ccOpen = true
                if (ccLoader.item) ccLoader.item.page = kind
                return
            }
            root.ccOpen = false
            if (menuWas === kind) { root.statusMenu = ""; return }
            root.menuX = iconX(item)
            root.statusMenu = kind
        }
        property real volDrag: -1
        readonly property real volShown: volDrag >= 0 ? volDrag : Math.max(0, root.iconVol)

        // Volumen (fondo y desenfoque del sistema)
        Frost { id: volFrost; target: volMenu.mainItem; running: volMenu.visible; interval: 16 }
        PlasmaCore.Dialog {
            id: volMenu
            backgroundHints: PlasmaCore.Types.NoBackground
            visible: root.statusMenu === "vol" || compact.prevMenu === "vol" || (compact.leavingMenu === "vol" && menuExit.running)
            location: PlasmaCore.Types.Floating
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.statusMenu === "vol") root.statusMenu = ""
            onVisibleChanged: if (!visible && root.statusMenu === "vol") root.statusMenu = ""
            x: compact.panelWin ? compact.popupX(width) : 0
            y: compact.panelWin ? Math.round(compact.panelWin.y + compact.panelWin.height + 4) : 0
            mainItem: Item {
                id: volBox
                implicitWidth: 340
                implicitHeight: 112
                readonly property bool appear: root.statusMenu === "vol"
                Cascade { id: volC; on: volBox.appear }
                property real ox: width / 2     // x del icono dentro del panel
                Binding on ox { when: volBox.appear; restoreMode: Binding.RestoreNone; value: Math.max(0, Math.min(volBox.width, root.menuX - volMenu.x)) }
                opacity: volC.alpha
                transform: Scale { origin.x: volBox.ox; origin.y: 0; xScale: volC.size; yScale: xScale }
                property real grow: appear ? 1 : 0
                Behavior on grow { SequentialAnimation { PauseAnimation { duration: volBox.appear ? 140 : 0 } NumberAnimation { duration: volBox.appear ? 650 : 150; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } } }
                Rectangle {
                    property bool isGlass: true
                    anchors.fill: parent
                    radius: 24
                    color: Qt.alpha(Kirigami.Theme.backgroundColor, volFrost.ok ? 0.30 : 0.92)
                    border.width: 1; border.color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                    LiquidRim { radius: parent.radius }
                }
                Item {
                x: 10; y: 10; width: 320; height: 92
                Text {
                    renderType: root.txtRender
                    x: 6; y: 4
                    width: parent.width - 12
                    elide: Text.ElideRight
                    text: root.sinkTitle
                    color: Kirigami.Theme.textColor; font.pixelSize: 15; font.weight: Font.DemiBold
                }
                Item {
                    id: vArea
                    x: 6; y: 36; width: parent.width - 12; height: 44
                    readonly property real tx: 28                       // inicio de la barra
                    readonly property real tw: width - 56               // largo de la barra
                    readonly property real frac: (root.iconMuted ? 0 : compact.volShown) * volBox.grow
                    TIcon { x: 0; y: 3; d: "M3.5 9.6v4.8h3.4L11.4 18.6V5.4L6.9 9.6z"; tint: Kirigami.Theme.textColor; filled: true; sw: 1.6 }
                    TVol { x: vArea.width - 21; y: 3; level: 1; tint: Kirigami.Theme.textColor }
                    Rectangle {
                        x: vArea.tx; y: 10; width: vArea.tw; height: 5; radius: 3
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.25)
                        Rectangle {
                            width: Math.max(0, vArea.tw * vArea.frac); height: parent.height; radius: 3
                            color: Kirigami.Theme.textColor
                            Behavior on width { enabled: compact.volDrag < 0; NumberAnimation { duration: 190; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                        }
                    }
                    Rectangle {
                        width: 18; height: 18; radius: 9; color: Kirigami.Theme.textColor
                        x: vArea.tx + vArea.tw * vArea.frac - 9; y: 4
                        border.width: 1; border.color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.5)
                        Behavior on x { enabled: compact.volDrag < 0; NumberAnimation { duration: 190; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                    }
                    // marcas bajo la barra
                    Repeater {
                        model: 17
                        Rectangle {
                            x: vArea.tx + vArea.tw * index / 16 - 1.5; y: 32; width: 3; height: 3; radius: 1.5
                            // los puntos por debajo del nivel actual se iluminan
                            color: Qt.alpha(Kirigami.Theme.textColor, (index / 16) <= vArea.frac + 0.001 ? 0.95 : 0.4)
                            Behavior on color { ColorAnimation { duration: 140 } }
                            opacity: volBox.appear ? 1 : 0
                            scale: volBox.appear ? 1 : 0.2
                            Behavior on opacity { SequentialAnimation { PauseAnimation { duration: volBox.appear ? 160 + index * 22 : 0 } NumberAnimation { duration: 220 } } }
                            Behavior on scale { SequentialAnimation { PauseAnimation { duration: volBox.appear ? 160 + index * 22 : 0 } NumberAnimation { duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } } }
                        }
                    }
                    MouseArea {
                        x: vArea.tx - 10; width: vArea.tw + 20; height: parent.height
                        function setFrom(mx) {
                            var v = Math.max(0, Math.min(1, (mx - 10) / vArea.tw))
                            compact.volDrag = v
                            root.bigVolSet(v)
                        }
                        onPressed: (m) => setFrom(m.x)
                        onPositionChanged: (m) => { if (pressed) setFrom(m.x) }
                        onReleased: volRelease.restart()
                        onWheel: (w) => { setFrom(10 + vArea.tw * Math.max(0, Math.min(1, compact.volShown + (w.angleDelta.y > 0 ? 0.04 : -0.04)))); volRelease.restart() }
                    }
                    Timer { id: volRelease; interval: 700; onTriggered: compact.volDrag = -1 }
                    // tocar el altavoz izquierdo silencia
                    MouseArea { x: 0; width: 24; height: 28; onClicked: root.mediaCmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle") }
                }
                }
            }
        }

        // Batería: panel con "ola" de líquido que sube hasta el nivel de carga
        Frost { id: batFrost; target: batMenu.mainItem; running: batMenu.visible; interval: 16 }
        PlasmaCore.Dialog {
            id: batMenu
            visible: root.statusMenu === "bat" || compact.prevMenu === "bat" || (compact.leavingMenu === "bat" && menuExit.running)
            location: PlasmaCore.Types.Floating
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.statusMenu === "bat") root.statusMenu = ""
            backgroundHints: PlasmaCore.Types.NoBackground
            onVisibleChanged: {
                if (!visible && root.statusMenu === "bat") root.statusMenu = ""
                if (visible) { waveBox.shown = 0; waveBox.shown = Math.max(0, root.stBat) }
            }
            x: compact.panelWin ? compact.popupX(width) : 0
            y: compact.panelWin ? Math.round(compact.panelWin.y + compact.panelWin.height + 4) : 0
            mainItem: Item {
                id: waveBox
                implicitWidth: 300
                implicitHeight: 236
                readonly property bool appear: root.statusMenu === "bat"
                Cascade { id: batC; on: waveBox.appear }
                property real ox: width / 2     // x del icono dentro del panel
                Binding on ox { when: waveBox.appear; restoreMode: Binding.RestoreNone; value: Math.max(0, Math.min(waveBox.width, root.menuX - batMenu.x)) }
                opacity: batC.alpha
                transform: Scale { origin.x: waveBox.ox; origin.y: 0; xScale: batC.size; yScale: xScale }
                property real shown: 0
                Behavior on shown { NumberAnimation { duration: 1100; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                property real phase: 0
                NumberAnimation on phase { from: 0; to: Math.PI * 2; duration: 3600; loops: Animation.Infinite; running: batMenu.visible }
                readonly property real level: root.stBat >= 0 ? Math.min(shown, root.stBat) : 0
                readonly property color c1: root.stCharging ? "#34c759" : (root.stBat <= 20 ? "#ff453a" : "#1f7bff")
                readonly property color c2: root.stCharging ? "#7be495" : (root.stBat <= 20 ? "#ff9f8f" : "#3ed0ff")
                onPhaseChanged: wave.requestPaint()
                onLevelChanged: wave.requestPaint()
                onC1Changed: wave.requestPaint()

                // fondo de vidrio, el mismo del centro de control y el OSD
                Rectangle {
                    property bool isGlass: true
                    anchors.fill: parent
                    radius: 26
                    color: Qt.alpha(Kirigami.Theme.backgroundColor, batFrost.ok ? 0.34 : 0.94)
                }

                Canvas {
                    id: wave
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d")
                        var w = width, h = height, r = 26
                        function roundPath() {
                            ctx.beginPath()
                            ctx.moveTo(r, 0); ctx.lineTo(w - r, 0); ctx.arcTo(w, 0, w, r, r)
                            ctx.lineTo(w, h - r); ctx.arcTo(w, h, w - r, h, r)
                            ctx.lineTo(r, h); ctx.arcTo(0, h, 0, h - r, r)
                            ctx.lineTo(0, r); ctx.arcTo(0, 0, r, 0, r)
                            ctx.closePath()
                        }
                        ctx.reset()
                        roundPath()
                        ctx.save()
                        ctx.clip()
                        var top = h - (h * waveBox.level / 100)
                        function layer(amp, freq, ph, alpha, grad) {
                            ctx.beginPath()
                            ctx.moveTo(0, h)
                            for (var x = 0; x <= w; x += 3)
                                ctx.lineTo(x, top + amp * Math.sin(x / w * Math.PI * 2 * freq + ph))
                            ctx.lineTo(w, h)
                            ctx.closePath()
                            var g = ctx.createLinearGradient(0, top - amp, 0, h)
                            g.addColorStop(0, grad[0]); g.addColorStop(1, grad[1])
                            ctx.globalAlpha = alpha
                            ctx.fillStyle = g
                            ctx.fill()
                        }
                        if (waveBox.level > 0.5) {
                            var amp = Math.min(9, 3 + waveBox.level * 0.12, (100 - waveBox.level) * 0.5 + 1)
                            layer(amp, 1.3, -waveBox.phase * 1.0 + 1.2, 0.55, [waveBox.c2, waveBox.c1])
                            layer(amp * 0.85, 1.9, waveBox.phase * 1.0, 0.95, [waveBox.c1, Qt.darker(waveBox.c1, 1.35)])
                        }
                        ctx.restore()
                        ctx.globalAlpha = 1
                    }
                }
                LiquidRim { radius: 26 }

                Text {
                    renderType: root.txtRender
                    id: bTitle
                    readonly property real v: batC.reveal(40)
                    transform: Emerge { v: bTitle.v; ox: waveBox.ox; px: bTitle.x; py: bTitle.y }
                    x: 24; y: 16
                    text: "Batería"
                    color: "white"; opacity: 0.85 * batC.fade(v)
                    font.pixelSize: 14; font.weight: Font.DemiBold
                }
                Text {
                    id: bPct
                    readonly property real v: batC.reveal(100)
                    transform: Emerge { v: bPct.v; ox: waveBox.ox; px: bPct.x; py: bPct.y }
                    opacity: batC.fade(v)
                    x: 22; y: 34
                    text: root.stBat + "%"
                    color: "white"
                    font.pixelSize: 58; font.weight: Font.Bold
                }
                Text {
                    renderType: root.txtRender
                    id: bState
                    readonly property real v: batC.reveal(160)
                    transform: Emerge { v: bState.v; ox: waveBox.ox; px: bState.x; py: bState.y }
                    x: 24; y: 104
                    width: parent.width - 48
                    elide: Text.ElideRight
                    text: {
                        var st = root.stBatState === "Charging" ? "Cargando" : (root.stBatState === "Full" ? "Carga completa"
                              : (root.stBatState === "Discharging" ? "Con batería" : "Conectado"))
                        var t = root.ttText()
                        return t ? st + " · " + t : st
                    }
                    color: "white"; opacity: 0.85 * batC.fade(v); font.pixelSize: 13
                }
                Row {
                    x: 16; y: 178; spacing: 6
                    Repeater {
                        model: [ { id: "power-saver", t: "Ahorro" }, { id: "balanced", t: "Equilibrado" }, { id: "performance", t: "Rendimiento" } ]
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            id: prof
                            readonly property real v: batC.reveal(220 + index * 45)
                            opacity: batC.fade(v)
                            transform: Emerge { v: prof.v; ox: waveBox.ox; px: 16 + prof.x; py: 178 }
                            width: (waveBox.width - 32 - 12) / 3; height: 40; radius: 14
                            readonly property bool act: root.stProf === modelData.id
                            color: act ? Qt.rgba(1, 1, 1, 0.95) : Qt.rgba(1, 1, 1, pma.containsMouse ? 0.3 : 0.2)
                            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.25)
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Text { anchors.centerIn: parent; text: modelData.t; font.pixelSize: 12; font.weight: Font.DemiBold
                                   renderType: root.txtRender
                                   color: act ? "#10162e" : "white" }
                            MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true
                                        onClicked: {
                                            root.stProf = modelData.id
                                            root.profHoldUntil = Date.now() + 6000
                                            root.mediaCmd("sh '" + root.scriptDir.replace(/'/g, "'\\''") + "/perfil.sh' set " + modelData.id)
                                        } }
                        }
                    }
                }
            }
        }

        // Centro de control: centrado horizontalmente respecto a la ventana del panel
        PlasmaCore.Dialog {
            id: ccDialog
            property bool keep: false
            visible: root.ccOpen || keep     // sigue visible mientras dura la salida
            backgroundHints: PlasmaCore.Types.NoBackground   // sin ventana de fondo: solo flotan los controles
            // Por defecto el marco se dibuja "pegado" al borde inferior (sin borde ni esquinas abajo)
            location: PlasmaCore.Types.Floating
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.ccOpen) root.ccOpen = false
            onVisibleChanged: if (!visible) root.ccOpen = false

            readonly property var panelWin: compact.panelWin
            // En modo barra la ventana es más ancha y alta que los controles: ahí va el degradado,
            // que llega hasta el borde derecho de la pantalla
            // se ajusta al alto de cada pantalla: cabe entero entre la barra y el dock
            readonly property real room: compact.Screen.virtualY + compact.Screen.height - y - (root.prefs.dockTamano || 52) - 30
            readonly property real ccS: panelWin ? Math.max(0.7, Math.min(1, room / dlgRoot.baseH)) : 1
            readonly property real cw: Math.round(352 * ccS)
            readonly property real ccX: !panelWin ? 0 : (root.barMode ? compact.popupX(cw) : Math.round(panelWin.x + panelWin.width / 2 - cw / 2))
            readonly property real padL: root.barMode ? 240 : 0
            // hasta casi la orilla de abajo, para que el degradado tenga sitio de sobra para desvanecerse
            readonly property real padB: root.barMode && panelWin && panelWin.screenH ? Math.max(0, panelWin.y + panelWin.screenH - y - dlgRoot.wantedH - 2) : 0
            readonly property real padR: root.barMode && panelWin ? Math.max(0, panelWin.x + panelWin.width - ccX - cw) : 0
            x: ccX - padL
            y: panelWin ? Math.round(panelWin.y + panelWin.height + 2) : 0

            mainItem: Item {
                id: dlgRoot
                readonly property real baseH: ccLoader.item ? ccLoader.item.fixedHeight : 734
                readonly property real wantedH: Math.round(baseH * ccDialog.ccS)
                readonly property real fullW: ccDialog.padL + ccDialog.cw + ccDialog.padR
                implicitWidth: fullW
                implicitHeight: wantedH + ccDialog.padB
                Layout.minimumWidth: fullW
                Layout.preferredWidth: fullW
                Layout.maximumWidth: fullW
                Layout.minimumHeight: wantedH + ccDialog.padB
                Layout.preferredHeight: wantedH + ccDialog.padB
                Layout.maximumHeight: wantedH + ccDialog.padB

                SoftShade {
                    id: ccShade
                    visible: root.barMode
                    anchors.fill: parent
                    tone: Kirigami.Theme.textColor.hslLightness < 0.5 ? "#ffffff" : "#000000"
                    readonly property real v: ccLoader.item && ccLoader.item.veil !== undefined ? ccLoader.item.veil : 0
                    opacity: v
                    // crece desde arriba a la derecha (donde está el icono), sin despegarse de la orilla
                    transform: Scale { origin.x: ccShade.width; origin.y: 0; xScale: 0.55 + 0.45 * ccShade.v; yScale: xScale }
                }
                // tocar el margen del degradado cierra el centro de control, como tocar fuera
                MouseArea { width: ccDialog.padL; height: parent.height; onClicked: root.ccOpen = false }
                MouseArea { x: ccDialog.padL; y: dlgRoot.wantedH; width: ccDialog.cw; height: ccDialog.padB; onClicked: root.ccOpen = false }

                Loader {
                    id: ccLoader
                    x: ccDialog.padL
                    width: 352
                    height: dlgRoot.baseH
                    scale: ccDialog.ccS
                    transformOrigin: Item.TopLeft
                    readonly property bool appear: root.ccOpen
                    // cada página anima sus piezas por separado (ver ControlCenter.qml)
                    Component.onCompleted: setSource("ControlCenter.qml", { "host": root })
                }
                Frost {
                    id: ccFrost
                    target: ccLoader
                    running: root.ccOpen || ccDialog.keep
                    interval: 16
                }
                Binding { target: ccLoader.item; property: "frost"; value: ccFrost.ok; when: ccLoader.item !== null }
                Binding { target: ccLoader.item; property: "originX"; value: (root.menuX - ccDialog.ccX) / ccDialog.ccS; when: ccLoader.item !== null && root.barMode && root.ccOpen }
                Text {
                    renderType: root.txtRender
                    anchors.centerIn: ccLoader
                    visible: ccLoader.status === Loader.Error
                    color: Kirigami.Theme.textColor
                    text: "No se pudo cargar el centro de control"
                }
            }
        }

        Timer { id: ccExit; interval: 240; onTriggered: ccDialog.keep = false }
        Connections {
            target: root
            function onCcOpenChanged() {
                if (root.ccOpen) { ccExit.stop(); ccDialog.keep = true }
                else ccExit.restart()
            }
        }

        Frost { id: osdFrost; target: osdDialog.mainItem; running: osdDialog.visible; interval: 16 }
        // Menú de una aplicación de la bandeja, en su propia tarjeta de cristal
        Frost { id: trayFrost; target: trayDlg.mainItem; running: trayDlg.visible; interval: 16 }
        PlasmaCore.Dialog {
            id: trayDlg
            visible: root.statusMenu === "tray" || compact.prevMenu === "tray" || (compact.leavingMenu === "tray" && menuExit.running)
            location: PlasmaCore.Types.Floating
            backgroundHints: PlasmaCore.Types.NoBackground
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.statusMenu === "tray") root.statusMenu = ""
            onVisibleChanged: if (!visible && root.statusMenu === "tray") root.statusMenu = ""
            x: compact.panelWin ? compact.popupX(width) : 0
            y: compact.panelWin ? Math.round(compact.panelWin.y + compact.panelWin.height + 4) : 0
            mainItem: Item {
                id: trayBox
                readonly property real wantedH: Math.min(560, trayCol.implicitHeight + 20)
                implicitWidth: 270
                implicitHeight: wantedH
                Layout.minimumWidth: 270
                Layout.preferredWidth: 270
                Layout.maximumWidth: 270
                Layout.minimumHeight: wantedH
                Layout.preferredHeight: wantedH
                Layout.maximumHeight: wantedH
                readonly property bool appear: root.statusMenu === "tray"
                Cascade { id: trayC; on: trayBox.appear }
                property real ox: width / 2     // x del icono dentro del panel
                Binding on ox { when: trayBox.appear; restoreMode: Binding.RestoreNone; value: Math.max(0, Math.min(trayBox.width, root.menuX - trayDlg.x)) }
                opacity: trayC.alpha
                transform: Scale { origin.x: trayBox.ox; origin.y: 0; xScale: trayC.size; yScale: xScale }
                Rectangle {
                    property bool isGlass: true
                    anchors.fill: parent
                    radius: 20
                    color: Qt.alpha(Kirigami.Theme.backgroundColor, trayFrost.ok ? 0.34 : 0.94)
                    border.width: 1; border.color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                    LiquidRim { radius: parent.radius }
                }
                Flickable {
                    anchors.fill: parent
                    anchors.margins: 10
                    contentHeight: trayCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: trayCol
                        width: parent.width
                        Text {
                            renderType: root.txtRender
                            width: parent.width; height: 26; leftPadding: 10
                            visible: text !== ""
                            verticalAlignment: Text.AlignVCenter
                            text: root.trayMenuItem ? root.trayMenuItem.title : ""
                            elide: Text.ElideRight
                            color: Qt.alpha(Kirigami.Theme.textColor, 0.6); font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                        Text {
                            renderType: root.txtRender
                            visible: !root.trayLoaded
                            x: 10; height: 30; verticalAlignment: Text.AlignVCenter
                            text: "Cargando…"; font.pixelSize: 13
                            color: Qt.alpha(Kirigami.Theme.textColor, 0.6)
                        }
                        // si la app no publica menú
                        Rectangle {
                            visible: root.trayLoaded && root.trayRows.length === 0 && !!root.trayMenuItem && !root.trayMenuItem.app
                            width: parent.width; height: 30; radius: 9
                            color: openMa.containsMouse ? Kirigami.Theme.highlightColor : "transparent"
                            Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: "Abrir"; font.pixelSize: 13
                                   renderType: root.txtRender
                                   color: openMa.containsMouse ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor }
                            MouseArea { id: openMa; anchors.fill: parent; hoverEnabled: true; onClicked: root.trayActivate(root.trayMenuItem) }
                        }
                        Repeater {
                            model: root.statusMenu === "tray" || compact.leavingMenu === "tray" ? root.trayRows : []
                            delegate: Item {
                                id: tr
                                required property var modelData
                                required property int index
                                readonly property real v: trayC.reveal(50 + Math.min(index, 12) * 28)
                                opacity: trayC.fade(v)
                                transform: Emerge { v: tr.v; ox: trayBox.ox - 10; px: 0; py: tr.y }
                                readonly property bool sep: modelData.type === "separator"
                                readonly property bool usable: !sep && modelData.enabled && !modelData.parent
                                width: trayCol.width
                                height: sep ? 9 : 30
                                Rectangle { visible: tr.sep; anchors.centerIn: parent; width: parent.width - 20; height: 1; color: Qt.alpha(Kirigami.Theme.textColor, 0.18) }
                                Rectangle {
                                    visible: !tr.sep
                                    anchors.fill: parent; radius: 9
                                    color: (trMa.containsMouse && tr.usable) ? Kirigami.Theme.highlightColor : "transparent"
                                }
                                Text {
                                    renderType: root.txtRender
                                    visible: !tr.sep
                                    x: 10 + tr.modelData.depth * 14
                                    width: parent.width - x - 28
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: tr.modelData.label
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                    opacity: tr.usable ? 1 : 0.5
                                    color: (trMa.containsMouse && tr.usable) ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                                }
                                Text {
                                    renderType: root.txtRender
                                    visible: tr.modelData.checked
                                    anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                    text: "\u2713"; color: Kirigami.Theme.textColor
                                }
                                MouseArea { id: trMa; anchors.fill: parent; hoverEnabled: true; enabled: tr.usable; onClicked: root.trayClickRow(tr.modelData.id) }
                            }
                        }
                    }
                }
            }
        }

        // ===== OSD estilo One UI: cápsula gris; al mantener pulsada se expande en reproductor con la carátula desenfocada =====
        PlasmaCore.Dialog {
            id: osdDialog
            visible: root.osdVisible || osdHide.running
            backgroundHints: PlasmaCore.Types.NoBackground
            location: PlasmaCore.Types.Floating
            type: PlasmaCore.Dialog.Notification    // capa de notificaciones: siempre por encima de las ventanas
            flags: Qt.WindowDoesNotAcceptFocus      // no roba el foco del teclado
            outputOnly: false
            x: Math.round(compact.Screen.virtualX)     // pegada a la orilla: de ahí sale la gota
            y: Math.round(compact.Screen.virtualY + (compact.Screen.height - height) / 2)

            mainItem: Item {
                id: osdRoot

                readonly property color bgCol: Qt.rgba(0.73, 0.71, 0.72, 0.92)
                readonly property color fillCol: Qt.rgba(1, 1, 1, 0.96)
                readonly property color inkCol: Qt.rgba(0.11, 0.11, 0.12, 1)

                // La ventana (con margen de sobra para el rebote) crece de golpe y se encoge al terminar
                property bool winBig: false
                implicitWidth: winBig ? 366 : 100
                implicitHeight: winBig ? 284 : 238
                Connections {
                    target: root
                    function onOsdExpandedChanged() {
                        if (root.osdExpanded) { shrinkT.stop(); osdRoot.winBig = true }
                        else shrinkT.restart()
                    }
                }
                Timer { id: shrinkT; interval: 950; onTriggered: osdRoot.winBig = false }

                HoverHandler {
                    onHoveredChanged: root.osdHover = hovered
                    onPointChanged: if (hovered) root.osdTouched = Date.now()
                }

                // ---- La gota: asoma en la orilla, se estira, se desprende y se expande (y al revés al irse) ----
                property real drop: 0
                NumberAnimation { id: dropAnim; target: osdRoot; property: "drop" }
                // en equipos modestos («Animaciones rápidas») no hay gota: la cápsula sale ya formada y se desvanece
                opacity: root.rapido && !root.osdVisible ? 0 : 1
                Behavior on opacity { enabled: root.rapido; NumberAnimation { duration: 120 } }
                function runDrop() {
                    dropAnim.stop()
                    if (root.rapido) { drop = 1; return }
                    dropAnim.from = drop
                    dropAnim.to = root.osdVisible ? 1 : 0
                    dropAnim.duration = Math.max(1, Math.abs(dropAnim.to - drop) * (root.osdVisible ? 420 : 600) * (root.rapido ? 0.4 : 1))
                    dropAnim.start()
                }
                Connections { target: root; function onOsdVisibleChanged() { osdRoot.runDrop() } }
                Component.onCompleted: if (root.osdVisible) runDrop()
                function phase(a, b) { var t = Math.max(0, Math.min(1, (drop - a) / (b - a))); return t * t * (3 - 2 * t) }
                function spring(a, b) { var x = Math.max(0, Math.min(1, (drop - a) / (b - a))) - 1; return 1 + 2.2 * x * x * x + 1.2 * x * x }
                readonly property real dropD: 40 * (0.55 + 0.45 * phase(0, 0.16))     // diámetro de la gota
                readonly property real travel: phase(0.1, 0.56)
                readonly property real grow: spring(0.46, 1.0)
                readonly property real contentA: phase(0.7, 0.95)

                DropNeck {
                    anchors.fill: parent
                    cx: capWrap.cxNow
                    cy: osdRoot.height / 2
                    r: osdRoot.dropD / 2
                    n: root.rapido || osdRoot.drop <= 0 ? 0 : 1 - osdRoot.phase(0.26, 0.54)
                    tint: baseGlass.color
                }

                Item {
                    id: capWrap
                    // Se "congela" mientras se oculta: si no, al reiniciarse el contador volvía a ensancharse justo antes de desvanecerse
                    property bool thin: false
                    Binding on thin { when: root.osdVisible; restoreMode: Binding.RestoreNone; value: root.osdStreak >= 2 && root.osdKind === "volume" && !root.osdHover }
                    // tamaño de la cápsula ya formada (también congelado al irse, para que encoja desde donde está)
                    property real fullW: 54
                    property real fullH: 206
                    Binding on fullW { when: root.osdVisible; restoreMode: Binding.RestoreNone; value: root.osdExpanded ? 300 : (capWrap.thin ? 18 : 54) }
                    Binding on fullH { when: root.osdVisible; restoreMode: Binding.RestoreNone; value: root.osdExpanded ? 232 : 206 }
                    // Rebote solo al llegar al límite (0 % o 100 %)
                    Behavior on fullW { NumberAnimation { duration: 320
                        easing.type: (root.osdValue >= 0.995 || root.osdValue <= 0.005) ? Easing.OutBack : Easing.OutCubic
                        easing.overshoot: 1.6 } }
                    Behavior on fullH { NumberAnimation { duration: 440; easing.type: Easing.OutCubic } }
                    // de gota a cápsula
                    readonly property real cxNow: -osdRoot.dropD * 0.45 + (28 + fullW / 2 + osdRoot.dropD * 0.45) * osdRoot.travel
                    width: osdRoot.dropD + (fullW - osdRoot.dropD) * osdRoot.grow
                    height: osdRoot.dropD + (fullH - osdRoot.dropD) * osdRoot.grow
                    x: cxNow - width / 2
                    y: (osdRoot.height - height) / 2
                    transformOrigin: Item.Left
                    readonly property real rad: {
                        var g = Math.max(0, Math.min(1, osdRoot.grow)), round = Math.min(width, height) / 2
                        return round + (Math.min(round, fullW / 2, 30) - round) * g
                    }
                    opacity: Math.min(1, osdRoot.drop * 10)

                    // Fondo base (gris en reposo, oscuro al expandir)
                    Rectangle {
                        id: baseGlass
                        property bool isGlass: true
                        anchors.fill: parent
                        radius: capWrap.rad
                        antialiasing: true
                        color: root.osdExpanded ? Qt.rgba(0.20, 0.20, 0.23, osdFrost.ok ? 0.40 : 0.96) : Qt.rgba(0.73, 0.71, 0.72, osdFrost.ok ? 0.26 : 0.90)
                        Behavior on color { ColorAnimation { duration: 300 } }
                    }
                    // Brillo suave arriba (cristal estilo iOS)
                    Rectangle {
                        anchors.fill: parent
                        radius: capWrap.rad
                        antialiasing: true
                        opacity: root.osdExpanded ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: 250 } }
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.22) }
                            GradientStop { position: 0.35; color: Qt.rgba(1, 1, 1, 0.0) }
                        }
                    }

                    // Carátula desenfocada como fondo (solo expandido)
                    Item {
                        anchors.fill: parent
                        opacity: (root.osdExpanded && bgImg.status === Image.Ready) ? (osdFrost.ok ? 0.72 : 1) : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                        Image {
                            id: bgImg
                            anchors.fill: parent
                            source: root.artSource
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize: Qt.size(28, 28)     // ya reducida: suaviza antes de desenfocar
                            smooth: true
                            visible: false
                            layer.enabled: true
                        }
                        Rectangle {
                            id: bgMask
                            anchors.fill: parent
                            radius: capWrap.rad
                            visible: false
                            layer.enabled: true
                        }
                        MultiEffect {
                            anchors.fill: parent
                            source: bgImg
                            blurEnabled: true
                            blur: 1.0
                            blurMax: 64
                            autoPaddingEnabled: false
                            maskEnabled: true
                            maskSource: bgMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                        // Oscurecido para que el texto se lea sobre cualquier carátula
                        Rectangle {
                            anchors.fill: parent
                            radius: capWrap.rad
                            antialiasing: true
                            color: Qt.rgba(0, 0, 0, 0.36)
                        }
                    }

                    // Borde fino
                    Rectangle {
                        anchors.fill: parent
                        radius: capWrap.rad
                        antialiasing: true
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.32)
                    }

                    // Mantener pulsada la cápsula (si hay música) la expande
                    MouseArea {
                        id: osdMouse
                        anchors.fill: parent
                        property bool dragged: false
                        property bool held: false
                        property real sy: 0
                        function val(y) { return 1 - y / height }
                        onPressed: (m) => { dragged = false; held = false; sy = m.y; root.osdPress = true }
                        onCanceled: { root.osdPress = false; osdGrace.restart() }
                        onPositionChanged: (m) => {
                            if (!pressed || root.osdExpanded) return
                            if (!dragged && Math.abs(m.y - sy) > 4) dragged = true
                            if (dragged) root.osdSetByMouse(val(m.y))
                        }
                        onReleased: (m) => { root.osdPress = false; osdGrace.restart(); if (!dragged && !held && !root.osdExpanded) root.osdSetByMouse(val(m.y)) }
                        onPressAndHold: if (!dragged && root.mStatus !== "" && !root.osdExpanded) { held = true; root.osdExpanded = true }
                        onWheel: (w) => { if (!root.osdExpanded) root.osdSetByMouse(root.osdValue + (w.angleDelta.y > 0 ? 0.05 : -0.05)) }
                    }

                    Item {
                    anchors.fill: parent
                    opacity: osdRoot.contentA
                    visible: opacity > 0.01
                    // ---------- Cápsula normal (estilo iOS, colores One UI) ----------
                    Item {
                        anchors.fill: parent
                        opacity: root.osdExpanded ? 0 : 1
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: root.osdExpanded ? 140 : 260; easing.type: Easing.OutCubic } }

                        // El relleno ocupa todo el ancho y lo recorta la forma de la cápsula (borde superior recto, como en iOS)
                        // El efecto se aplica como layer.effect del propio relleno (visible): así se redibuja en cada cuadro de la animación
                        Rectangle {
                            id: fillMask
                            anchors.fill: parent
                            radius: capWrap.rad
                            visible: false
                            layer.enabled: true
                        }
                        Item {
                            id: fillSrc
                            anchors.fill: parent
                            layer.enabled: true
                            layer.smooth: true
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: fillMask
                                maskThresholdMin: 0.5
                                maskSpreadAtMin: 1.0
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: (root.osdMuted ? 0 : root.osdValue) * parent.height
                                color: osdRoot.fillCol
                                Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                            }
                        }
                        Image {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 15
                            opacity: capWrap.width > 36 ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 200 } }
                            width: 24
                            height: 24
                            sourceSize: Qt.size(96, 96)
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            source: root.osdSvg(root.osdKind === "brightness" ? "sun"
                                    : ((root.osdMuted || root.osdValue <= 0.001) ? "speakerMuted"
                                    : (root.osdValue < 0.5 ? "speakerLow" : "speakerHigh")), osdRoot.inkCol)
                        }
                    }
                    }

                    // Latido al llegar al límite
                    Connections {
                        target: root
                        // Solo late al tocar el límite (0 % o 100 %); el valor se actualiza justo después de la señal
                        function onOsdPoked() { Qt.callLater(function() {
                            if (!root.osdExpanded && (root.osdValue >= 0.995 || root.osdValue <= 0.005)) pulse.restart() }) }
                    }
                    SequentialAnimation {
                        id: pulse
                        NumberAnimation { target: capWrap; property: "scale"; to: 1.06; duration: 90; easing.type: Easing.OutCubic }
                        NumberAnimation { target: capWrap; property: "scale"; to: 1.0; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.0 }
                    }

                    // ---------- Reproductor expandido ----------
                    MediaCard {
                        id: osdCard
                        x: 16; y: 16
                        host: root
                        showLevel: true
                        showClose: true
                        active: root.osdExpanded
                        opacity: root.osdExpanded ? 1 : 0
                        visible: opacity > 0.01 && osdRoot.drop > 0.6
                        scale: 0.7 + 0.3 * osdRoot.contentA
                        transformOrigin: Item.Left
                        Behavior on opacity {
                            SequentialAnimation {
                                PauseAnimation { duration: root.osdExpanded ? 170 : 0 }
                                NumberAnimation { duration: root.osdExpanded ? 300 : 120; easing.type: Easing.OutCubic }
                            }
                        }
                        property real shift: root.osdExpanded ? 0 : 10
                        Behavior on shift { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        transform: Translate { y: osdCard.shift }
                        onCloseRequested: root.osdVisible = false
                    }
                }
            }
        }

        // (fuera del diálogo: un Dialog solo admite elementos visuales como hijos)
        property bool pillKeep: false     // mantiene la ventana abierta mientras dura la animación de cierre
        Timer { id: pillHide; interval: 650; onTriggered: compact.pillKeep = false }
        Connections {
            target: root
            function onPillPlayerOpenChanged() {
                if (root.pillPlayerOpen) { compact.pillKeep = true; pillHide.stop() }
                else pillHide.restart()
            }
        }

        // ===== Reproductor de la píldora: estilo isla de iOS con fondo inmersivo, centrado bajo el panel =====
        PlasmaCore.Dialog {
            id: pillPlayerDialog
            // Sobre una ventana maximizada la barra está en una capa superior y lo tapaba: entonces el
            // reproductor pasa a la capa de avisos, que queda por encima
            readonly property bool overBar: !!(compact.Window.window && compact.Window.window.raised === true)
            type: overBar ? PlasmaCore.Dialog.Notification : PlasmaCore.Dialog.Normal
            visible: root.pillPlayerOpen || compact.pillKeep
            backgroundHints: PlasmaCore.Types.NoBackground
            location: PlasmaCore.Types.Floating
            // Al perder el foco (clic fuera) no se oculta de golpe: se cierra con la animación
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.pillPlayerOpen) root.pillPlayerOpen = false
            onVisibleChanged: if (!visible) root.pillPlayerOpen = false

            readonly property var panelWin: compact.panelWin
            readonly property real m: 28     // margen para el rebote de la animación
            x: panelWin ? Math.round(panelWin.x + panelWin.width / 2 - width / 2) : 0
            // la tarjeta empieza justo donde está la píldora y crece hacia abajo, tapándola
            y: panelWin ? Math.round(panelWin.y) : 0

            mainItem: Item {
                implicitWidth: 366 + 2 * pillPlayerDialog.m
                implicitHeight: Math.round(pill.y) + 184 + pillPlayerDialog.m
                // en esa capa puede que "clic fuera" no llegue: si se deja sin usar unos segundos, se cierra
                HoverHandler { id: ppHover }
                Timer {
                    interval: 6000
                    running: root.pillPlayerOpen && pillPlayerDialog.overBar && !pillPlayerDialog.active && !ppHover.hovered
                    onTriggered: root.pillPlayerOpen = false
                }
                IosPlayer {
                    id: pillCard
                    x: pillPlayerDialog.m; y: Math.round(pill.y)
                    pillW: compact.w
                    pillH: pill.height
                    host: root
                    open: root.pillPlayerOpen
                    onCloseRequested: root.pillPlayerOpen = false
                }
            }
        }

        // ===== Notificaciones estilo Tahoe: toda la pila vive en UNA sola ventana =====
        // Así las orillas no parpadean al llegar otra y al desplegar las tarjetas salen en cascada
        Loader {
            id: jobsLoader
            anchors.fill: parent
            z: 5
            Component.onCompleted: setSource("Jobs.qml", { "host": root, "compact": compact, "pill": pill })
            onStatusChanged: if (status === Loader.Error) console.warn("DynamicIsland: no se pudo cargar Jobs.qml")
        }
        Loader {
            id: timerDrop
            anchors.fill: parent
            z: 5
            Component.onCompleted: setSource("TimerDrop.qml", { "host": root, "compact": compact, "pill": pill })
        }
        Binding { target: timerDrop.item; property: "leftSide"; when: timerDrop.item !== null; value: compact.mode === "job" ? false : !!(jobsLoader.item && jobsLoader.item.lead) }
        // con notificaciones a la vista, el progreso se coloca debajo de ellas
        Binding { target: jobsLoader.item; property: "extraY"; when: jobsLoader.item !== null; value: toasts.count > 0 ? (jobsLoader.item && jobsLoader.item.floating ? 140 : 112) : 0 }

        Connections { target: root; function onIslandLiftChanged() { toastWin.place() } }

        PlasmaCore.Dialog {
            id: toastWin
            visible: toasts.count > 0
            location: PlasmaCore.Types.Floating
            backgroundHints: PlasmaCore.Types.NoBackground
            // Mientras se escribe una respuesta la ventana sí debe poder recibir el teclado
            property bool replying: false
            type: replying ? PlasmaCore.Dialog.Normal : PlasmaCore.Dialog.Notification   // el compositor no les da foco ni captura
            flags: replying ? (Qt.Dialog | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint) : Qt.WindowDoesNotAcceptFocus
            x: compact.panelWin ? Math.round(compact.panelWin.x + compact.panelWin.width / 2 - width / 2)
                                : Math.round(compact.Screen.virtualX + (compact.Screen.width - width) / 2)
            // La gota nace en la orilla superior de la pantalla (como la del OSD en la izquierda), así el
            // cuello nunca queda colgando en el aire. lead = espacio desde ahí hasta la tarjeta
            property real attach: 0
            property real lead: 20
            function place() {
                var p = compact.panelWin
                var top = !p ? compact.Screen.virtualY : p.y
                var from = (p && !root.barMode) ? top + p.height : top
                var card = (!p ? top + 70 : (root.barMode ? top + 58 : top + p.height + 20)) + root.islandLift
                attach = Math.round(from)
                lead = Math.round(card - 2 - from)
            }
            onVisibleChanged: if (visible) place()
            Component.onCompleted: place()
            y: attach

            mainItem: Item {
                id: stack
                property real frontH: 82
                property bool tall: false      // la ventana crece antes de desplegar y se encoge al terminar de recoger
                Behavior on frontH { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                // Cada cambio de tamaño de la ventana hace que KWin suelte el desenfoque un instante (parpadeo).
                // Por eso solo cambia al desplegar y al recoger, nunca al cerrar o recibir tarjetas.
                property real frontNow: 82
                readonly property real wantedH: Math.ceil(toastWin.lead + (tall ? Math.max(500, root.toastOffset(toasts.count, root.toastRev) + 4)
                                                                               : Math.max(156, frontNow + 28)))
                implicitWidth: 384
                implicitHeight: wantedH
                Layout.minimumWidth: 384
                Layout.preferredWidth: 384
                Layout.maximumWidth: 384
                Layout.minimumHeight: wantedH
                Layout.preferredHeight: wantedH
                Layout.maximumHeight: wantedH

                // el mismo reloj en cascada del centro de control
                Cascade { id: ex; on: root.toastExpanded }
                readonly property bool needTall: root.toastExpanded && toasts.count > 1
                onNeedTallChanged: if (needTall) { shrinkStack.stop(); tall = true }
                Connections {
                    target: root
                    function onToastExpandedChanged() {
                        if (root.toastExpanded) shrinkStack.stop()
                        else if (stack.tall) shrinkStack.restart()
                    }
                }
                Timer { id: shrinkStack; interval: 230; onTriggered: stack.tall = false }

                // Mientras el ratón está encima se despliega y ninguna se oculta
                HoverHandler {
                    id: stackHover
                    readonly property bool over: hovered && point.position.y >= toastWin.lead - 4
                        && point.position.y <= toastWin.lead + (root.toastExpanded ? root.toastOffset(toasts.count, root.toastRev) : stack.frontNow + 28) + 4
                    onOverChanged: {
                        if (over) { root.toastExpanded = true; toastCollapse.stop() }
                        else toastCollapse.restart()
                    }
                }
                Frost { id: stackFrost; target: stack; running: toastWin.visible; interval: 16; eager: true }

                // La orilla nueva sale cuando la gota ya cayó, no antes
                property int edgeN: 0
                readonly property bool falling: root.toastArriving && root.toastCover < 0.82
                Binding { target: stack; property: "edgeN"; value: Math.max(0, Math.min(4, toasts.count - 1)); when: !stack.falling; restoreMode: Binding.RestoreNone }

                // Orillas de las que están debajo: fijas, cada una asoma 7 px y es un poco más angosta
                Repeater {
                    model: 4
                    delegate: Item {
                        required property int index
                        property real k: stack.edgeN > index ? 1 : 0
                        Behavior on k { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        x: 2 + 11 * (index + 1); width: stack.width - 4 - 22 * (index + 1)
                        y: toastWin.lead + stack.frontH - 2 + 7 * index; height: 7 * k
                        clip: true
                        visible: k > 0.01 && opacity > 0.01
                        opacity: 1 - ex.fade(ex.reveal(0))
                        Rectangle {
                            property bool isGlass: true
                            width: parent.width; height: 48; y: parent.height - height
                            radius: 22
                            color: Qt.alpha(Kirigami.Theme.backgroundColor, stackFrost.ok ? 0.30 : 0.94)
                            border.width: 1
                            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.20)
                        }
                    }
                }

                Repeater {
                    model: toasts
                    delegate: Item {
                        id: td
                        required property int index
                        required property var model
                        property bool replying: false
                        readonly property real effLead: toastWin.lead
                        // la que queda debajo se sigue viendo mientras la nueva se forma o la de enfrente se va
                        readonly property bool under: index === 1 && !root.toastExpanded && (root.toastArriving || root.toastFrontClosing)
                        readonly property bool stacked: index > 0 && !root.toastExpanded && !under
                        // 0 = recogida detrás de la primera, 1 = en su sitio (con pequeño rebote)
                        readonly property real p: index === 0 ? 0 : ex.reveal((index - 1) * 60)
                        property real off: root.toastOffset(index, root.toastRev)
                        Behavior on off { enabled: root.toastExpanded; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        y: off * (index === 0 ? 1 : p)      // al quitar la de enfrente, la siguiente sube deslizándose
                        z: 10 - index
                        width: stack.width; height: tItem.height
                        transformOrigin: Item.Top
                        scale: index === 0 ? 1 : 0.9 + 0.1 * Math.min(1.04, p + (under ? 1 : 0))
                        opacity: {
                            if (index === 0) return 1
                            if (under) return root.toastArriving ? 1 - Math.max(0, Math.min(1, (root.toastCover - 0.5) / 0.3)) : 1
                            return ex.fade(p)
                        }
                        enabled: index === 0 || (root.toastExpanded && opacity > 0.5)
                        onReplyingChanged: {
                            toastWin.replying = replying
                            if (replying) Qt.callLater(function() { toastWin.requestActivate(); replyField.forceActiveFocus() })
                        }
                        Component.onDestruction: if (replying) toastWin.replying = false

                        Item {
                    id: tItem
                    width: parent.width; height: implicitHeight
                    implicitWidth: 384
                    readonly property real cardH: Math.max(model.isMusic ? 100 : 58, textCol.implicitHeight + 16) + 24
                    implicitHeight: cardH + td.effLead
                    onCardHChanged: { toasts.setProperty(td.index, "h", cardH); root.toastRev++ }
                    Binding { target: stack; property: "frontH"; value: tItem.cardH; when: td.index === 0 }
                    Binding { target: stack; property: "frontNow"; value: tItem.cardH; when: td.index === 0 }
                    Binding { target: root; property: "toastCover"; value: tItem.drop; when: td.index === 0 }
                    Binding { target: root; property: "toastFrontClosing"; value: model.closing; when: td.index === 0 }
                    readonly property bool live: drop > 0.05 && !model.closing

                    // ---- la misma gota del OSD: se desprende, se expande, y al irse regresa ----
                    property real drop: 0
                    readonly property bool closing: model.closing
                    NumberAnimation { id: tDrop; target: tItem; property: "drop" }
                    // Solo la de enfrente vuelve al borde como gota; las de abajo se recogen en su sitio
                    // (si no, la gota cruzaba por encima de las demás)
                    property bool side: false
                    property real gone: 0
                    NumberAnimation { id: tGone; target: tItem; property: "gone"; to: 1; duration: 230; easing.type: Easing.InCubic }
                    opacity: 1 - gone
                    scale: 1 - 0.16 * gone
                    transformOrigin: Item.Center
                    function runDrop() {
                        if (closing && td.index > 0) { side = true; tGone.start(); return }
                        tDrop.stop()
                        tDrop.from = drop; tDrop.to = closing ? 0 : 1
                        tDrop.duration = (closing ? 480 : 660) * (root.rapido ? 0.4 : 1)
                        tDrop.start()
                    }
                    onClosingChanged: runDrop()
                    Component.onCompleted: { runDrop(); toasts.setProperty(td.index, "h", cardH); root.toastRev++ }
                    function phase(a, b) { var v = Math.max(0, Math.min(1, (drop - a) / (b - a))); return v * v * (3 - 2 * v) }
                    function spring(a, b) { var x = Math.max(0, Math.min(1, (drop - a) / (b - a))) - 1; return 1 + 2.2 * x * x * x + 1.2 * x * x }
                    readonly property real dropD: 36 * (0.55 + 0.45 * phase(0, 0.16))
                    readonly property real grow: { var g = spring(0.46, 1.0); return g > 1 ? 1 + (g - 1) * 0.2 : g }
                    readonly property real dropY: -dropD * 0.45 + (td.effLead + cardH / 2 + dropD * 0.45) * phase(0.1, 0.56)

                    // el contenido entra en cascada, como en la barra (y de nuevo al desplegar)
                    Cascade { id: tc; on: tItem.live && (td.index === 0 || root.toastExpanded || (td.index === 1 && (root.toastArriving || root.toastFrontClosing))) }
                    readonly property real lag: td.index === 0 ? 0 : td.index * 60 - 240
                    HoverHandler { id: toastHover }
                    readonly property var acts: { try { return JSON.parse(model.actionsJson) } catch (e) { return [] } }
                    Timer {
                        interval: 6500
                        running: !model.closing && !root.toastExpanded && !model.keep
                        onTriggered: toasts.setProperty(index, "closing", true)
                    }
                    Timer {
                        interval: tItem.side ? 240 : 520
                        running: model.closing
                        onTriggered: toasts.remove(index)
                    }

                    // Tocar la notificación abre la aplicación que la envió (o ejecuta su acción por defecto)
                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: td.effLead
                                                acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (!td.stacked && !model.closing) root.toastAct(index, "default")
                    }

                    // cuello líquido (el del OSD, girado para que baje desde arriba)
                    Item {
                        x: tItem.width; width: tItem.height; height: tItem.width
                        transformOrigin: Item.TopLeft
                        rotation: 90
                        DropNeck {
                            anchors.fill: parent
                            cx: tItem.dropY
                            cy: tItem.width / 2
                            r: tItem.dropD / 2
                            n: (index !== 0 || tItem.drop <= 0) ? 0 : 1 - tItem.phase(0.26, 0.54)
                            tint: toastGlass.color
                            blurred: false      // sus piezas de desenfoque dejaban una marca arriba
                        }
                    }
                    // Tarjeta de cristal
                    Rectangle {
                        id: toastGlass
                        property bool isGlass: true
                        width: tItem.dropD + (tItem.width - 4 - tItem.dropD) * tItem.grow
                        height: tItem.dropD + (tItem.cardH - 4 - tItem.dropD) * tItem.grow
                        x: (tItem.width - width) / 2
                        y: tItem.dropY - height / 2
                        readonly property real round: Math.min(width, height) / 2
                        radius: round + (Math.min(round, 24) - round) * Math.max(0, Math.min(1, tItem.grow))
                        opacity: Math.min(1, tItem.drop * 10)
                        color: Qt.alpha(Kirigami.Theme.backgroundColor, stackFrost.ok ? 0.26 : 0.94)
                        border.width: 1
                        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                        LiquidRimVivo { radius: parent.radius }
                    }
                    
                    Item {
                        id: tBody
                        // medido sobre la tarjeta, no sobre la ventana (que puede ser más alta)
                        x: 12; y: 12 + td.effLead
                        width: tItem.width - 24; height: tItem.cardH - 24
                        readonly property bool live: tItem.live
                        opacity: tc.fade(tc.reveal(300 + tItem.lag))
                        
                        scale: toastHover.hovered ? 1.015 : 1.0
                        transformOrigin: Item.Top
                        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 12

                            // Carátula completa (solo notificaciones de música)
                            Item {
                                visible: model.isMusic
                                Layout.preferredWidth: 92
                                Layout.preferredHeight: 92
                                Layout.alignment: Qt.AlignVCenter
                                id: coverBox
                                readonly property real v: tc.reveal(300 + tItem.lag)
                                opacity: tc.fade(v)
                                transform: Emerge { v: coverBox.v; ox: tBody.width / 2; px: coverBox.x; py: coverBox.y + 20 }
                                Image {
                                    id: coverImg
                                    anchors.fill: parent
                                    source: model.isMusic ? root.artSource : ""
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    sourceSize: Qt.size(256, 256)
                                    visible: false
                                    layer.enabled: true
                                }
                                Rectangle {
                                    id: coverMask
                                    anchors.fill: parent
                                    radius: 12
                                    visible: false
                                    layer.enabled: true
                                }
                                MultiEffect {
                                    anchors.fill: parent
                                    source: coverImg
                                    maskEnabled: true
                                    maskSource: coverMask
                                    visible: coverImg.status === Image.Ready
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 12
                                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.14)
                                    visible: coverImg.status !== Image.Ready
                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        width: 44
                                        height: 44
                                        source: model.iconOk ? model.iconName : "audio-x-generic"
                                    }
                                }
                            }

                            // Icono de la aplicación que envía la notificación (o su inicial si no se encuentra)
                            Item {
                                visible: !model.isMusic
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 44
                                Layout.alignment: Qt.AlignVCenter
                                id: iconBox
                                readonly property real v: tc.reveal(300 + tItem.lag)
                                opacity: tc.fade(v)
                                transform: Emerge { v: iconBox.v; ox: tBody.width / 2; px: iconBox.x; py: iconBox.y + 20 }
                                Kirigami.Icon {
                                    anchors.fill: parent
                                    visible: model.iconOk
                                    source: model.iconName
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    visible: !model.iconOk
                                    radius: 13
                                    color: Kirigami.Theme.highlightColor
                                    Text {
                                        renderType: root.txtRender
                                        anchors.centerIn: parent
                                        text: (model.app || "?").charAt(0).toUpperCase()
                                        color: Kirigami.Theme.highlightedTextColor
                                        font.pixelSize: 22
                                        font.weight: Font.Bold
                                    }
                                }
                            }

                            ColumnLayout {
                                id: textCol
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1

                                RowLayout {
                                    id: nApp
                                    readonly property real v: tc.reveal(340 + tItem.lag)
                                    opacity: tc.fade(v)
                                    transform: Emerge { v: nApp.v; ox: tBody.width / 2 - textCol.x; px: 0; py: textCol.y + nApp.y + 20 }
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Item {
                                        visible: model.isMusic
                                        Layout.preferredWidth: 16
                                        Layout.preferredHeight: 16
                                        Kirigami.Icon {
                                            anchors.fill: parent
                                            visible: model.iconOk
                                            source: model.iconName
                                        }
                                        Rectangle {
                                            anchors.fill: parent
                                            visible: !model.iconOk
                                            radius: 5
                                            color: Kirigami.Theme.highlightColor
                                            Text {
                                                renderType: root.txtRender
                                                anchors.centerIn: parent
                                                text: (model.app || "?").charAt(0).toUpperCase()
                                                color: Kirigami.Theme.highlightedTextColor
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                    Text {
                                        renderType: root.txtRender
                                        Layout.fillWidth: true
                                        text: model.app
                                        color: Kirigami.Theme.textColor
                                        opacity: 0.6
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                    }
                                    Text {
                                        renderType: root.txtRender
                                        opacity: toastHover.hovered ? 0 : 0.6   // su sitio lo ocupa la X
                                        text: "ahora"
                                        color: Kirigami.Theme.textColor
                                        font.pixelSize: 11
                                    }
                                }
                                Text {
                                    renderType: root.txtRender
                                    id: nSum
                                    readonly property real v: tc.reveal(390 + tItem.lag)
                                    opacity: tc.fade(v)
                                    transform: Emerge { v: nSum.v; ox: tBody.width / 2 - textCol.x; px: 0; py: textCol.y + nSum.y + 20 }
                                    Layout.fillWidth: true
                                    text: model.summary
                                    color: Kirigami.Theme.textColor
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                                Text {
                                    renderType: root.txtRender
                                    id: nBody
                                    readonly property real v: tc.reveal(440 + tItem.lag)
                                    opacity: 0.82 * tc.fade(v)
                                    transform: Emerge { v: nBody.v; ox: tBody.width / 2 - textCol.x; px: 0; py: textCol.y + nBody.y + 20 }
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: model.body
                                    color: Kirigami.Theme.textColor
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                    maximumLineCount: model.isMusic ? 3 : 2
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                                Flow {
                                    id: nActs
                                    readonly property real v: tc.reveal(490 + tItem.lag)
                                    opacity: tc.fade(v)
                                    transform: Emerge { v: nActs.v; ox: tBody.width / 2 - textCol.x; px: 0; py: textCol.y + nActs.y + 20 }
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 6
                                    visible: !td.replying && (tItem.acts.length > 0 || model.hasReply)
                                    Repeater {
                                        model: tItem.acts
                                        delegate: Rectangle {
                                            required property var modelData
                                            height: 26; width: lbl.implicitWidth + 24; radius: 13
                                            color: bma.pressed ? Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.30)
                                                               : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, bma.containsMouse ? 0.24 : 0.14)
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                            Text { id: lbl; anchors.centerIn: parent; text: modelData.label; color: Kirigami.Theme.textColor
                                                   renderType: root.txtRender
                                                   font.pixelSize: 12; font.weight: Font.Medium; textFormat: Text.PlainText }
                                            MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.toastAct(index, modelData.id) }
                                        }
                                    }
                                    Rectangle {
                                        visible: model.hasReply
                                        height: 26; width: rlbl.implicitWidth + 24; radius: 13
                                        color: Kirigami.Theme.highlightColor
                                        opacity: rma.pressed ? 0.75 : 1
                                        Text { id: rlbl; anchors.centerIn: parent; text: model.replyLabel; color: Kirigami.Theme.highlightedTextColor
                                               renderType: root.txtRender
                                               font.pixelSize: 12; font.weight: Font.Medium; textFormat: Text.PlainText }
                                        MouseArea { id: rma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: { td.replying = true; toasts.setProperty(index, "keep", true) } }
                                    }
                                }
                                // Respuesta en línea
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 6
                                    visible: td.replying
                                    QQC.TextField {
                                        id: replyField
                                        Layout.fillWidth: true
                                        placeholderText: model.replyHint
                                        font.pixelSize: 12
                                        onAccepted: if (text.trim() !== "") root.toastReply(index, text)
                                        Keys.onEscapePressed: { td.replying = false; toasts.setProperty(index, "keep", false) }
                                    }
                                    Rectangle {
                                        width: 28; height: 28; radius: 14
                                        color: Kirigami.Theme.highlightColor
                                        opacity: replyField.text.trim() !== "" ? 1 : 0.4
                                        Text { anchors.centerIn: parent; text: "\u2191"; font.pixelSize: 15; font.weight: Font.Bold
                                               renderType: root.txtRender
                                               color: Kirigami.Theme.highlightedTextColor }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: if (replyField.text.trim() !== "") root.toastReply(index, replyField.text) }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        width: 20; height: 20; radius: 10
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 12 + td.effLead
                        anchors.rightMargin: 12
                        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.18)
                        opacity: (toastHover.hovered && !model.closing && !td.stacked && tItem.drop > 0.9) ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                        Text {
                            renderType: root.txtRender
                            anchors.centerIn: parent
                            text: "\u2715"
                            font.pixelSize: 10
                            color: Kirigami.Theme.textColor
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: toasts.setProperty(index, "closing", true)
                        }
                    }
                }
                    }
                }
            }
        }

        // ===== Calendario (al hacer clic en el reloj) =====
        Rectangle {   // el reloj queda marcado mientras está abierto
            x: clockItem.x - 6; y: clockItem.y - 3; width: clockItem.width + 12; height: clockItem.height + 6; z: 1
            radius: 8; color: Qt.alpha(compact.fg, 0.2); visible: root.statusMenu === "cal"
        }
        MouseArea {
            x: clockItem.x - 4; y: clockItem.y - 6; width: clockItem.width + 8; height: clockItem.height + 12; z: 3
            cursorShape: Qt.PointingHandCursor
            onPressed: compact.snap()
            onClicked: compact.toggleMenu("cal", clockItem)
        }
        Frost { id: calFrost; target: calMenu.mainItem; running: calMenu.visible; interval: 16 }
        PlasmaCore.Dialog {
            id: calMenu
            visible: root.statusMenu === "cal" || compact.prevMenu === "cal" || (compact.leavingMenu === "cal" && menuExit.running)
            location: PlasmaCore.Types.Floating
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.statusMenu === "cal") root.statusMenu = ""
            backgroundHints: PlasmaCore.Types.NoBackground
            onVisibleChanged: if (!visible && root.statusMenu === "cal") root.statusMenu = ""
            x: compact.panelWin ? compact.popupX(width) : 0
            y: compact.panelWin ? Math.round(compact.panelWin.y + compact.panelWin.height + 4) : 0
            mainItem: Calendar {
                id: calBox
                appear: root.statusMenu === "cal"
                frosted: calFrost.ok
                Binding on ox { when: calBox.appear; restoreMode: Binding.RestoreNone; value: Math.max(0, Math.min(calBox.width, root.menuX - calMenu.x)) }
            }
        }

        // ===== Hora e iconos del sistema: dentro de la píldora en reposo; separados cuando suena música =====
        Text {
            renderType: root.txtRender
            id: clockItem
            z: 2
            width: compact.clockW
            horizontalAlignment: Text.AlignLeft
            y: Math.round((compact.height - height) / 2)
            readonly property real inX: pill.x + 16
            readonly property real outX: pill.x - 14 - compact.wing     // borde izquierdo del lado, junto al borde del panel
            x: root.barMode ? compact.width - 16 - compact.clockW : inX + (outX - inX) * compact.detach
            text: root.clockText
            color: compact.fg
            font.pixelSize: 14
            font.weight: Font.Medium
        }
        Row {
            id: wxRow
            z: 2
            spacing: 4
            height: 20
            y: Math.round((compact.height - height) / 2)
            x: root.barMode ? iconsRow.x - 24 - implicitWidth : clockItem.x + compact.clockW + 12
            visible: compact.wxOn
            Image {
                width: 20; height: 20
                anchors.verticalCenter: parent.verticalCenter
                sourceSize: Qt.size(48, 48)
                source: root.wxSvg(root.wxCode, root.wxDay, compact.fg)
                smooth: true
            }
            Text {
                renderType: root.txtRender
                anchors.verticalCenter: parent.verticalCenter
                text: root.wxTemp + "\u00b0"
                color: compact.fg
                font.pixelSize: 14
                font.weight: Font.Medium
            }
        }
        MouseArea {
            x: wxRow.x - 4; y: wxRow.y - 4; width: wxRow.width + 8; height: wxRow.height + 8
            z: 3
            visible: wxRow.visible
            cursorShape: Qt.PointingHandCursor
            onPressed: compact.snap()
            onClicked: compact.toggleMenu("wx", wxRow)
        }

        // Clima actual: ciudad, estado, detalles, próximas horas y días
        PlasmaCore.Dialog {
            id: wxMenu
            visible: root.statusMenu === "wx" || compact.prevMenu === "wx" || (compact.leavingMenu === "wx" && menuExit.running)
            location: PlasmaCore.Types.Floating
            hideOnWindowDeactivate: false
            onActiveChanged: if (!active && root.statusMenu === "wx") root.statusMenu = ""
            backgroundHints: PlasmaCore.Types.NoBackground
            onVisibleChanged: if (!visible && root.statusMenu === "wx") root.statusMenu = ""
            x: compact.panelWin ? compact.popupX(width) : 0
            y: compact.panelWin ? Math.round(compact.panelWin.y + compact.panelWin.height + 4) : 0
            mainItem: Item {
                id: wxBox
                implicitWidth: 316
                implicitHeight: 506
                readonly property bool appear: root.statusMenu === "wx"
                readonly property var sky: root.wxSky(root.wxCode, root.wxDay)
                readonly property int kind: root.wxKind(root.wxCode)
                Cascade { id: wxC; on: wxBox.appear }
                property real ox: width / 2     // x del icono dentro del panel
                Binding on ox { when: wxBox.appear; restoreMode: Binding.RestoreNone; value: Math.max(0, Math.min(wxBox.width, root.menuX - wxMenu.x)) }
                opacity: wxC.alpha
                transform: Scale { origin.x: wxBox.ox; origin.y: 0; xScale: wxC.size; yScale: xScale }
                // Las secciones entran una tras otra
                readonly property real grow: Math.max(0, Math.min(1, (wxC.clock - 60) / 780)) * (1 - wxC.shut)
                function sec(d) { return Math.max(0, Math.min(1, (grow - d) / 0.35)) }
                property bool searching: false
                onAppearChanged: if (!appear) searching = false

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 6
                    radius: 30
                    gradient: Gradient {
                        GradientStop { position: 0; color: wxBox.sky[0] }
                        GradientStop { position: 1; color: wxBox.sky[1] }
                    }
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.22)
                }

                // ----- Cabecera -----
                Item {
                    id: wxHead
                    x: 24; y: 24; width: parent.width - 48; height: 150
                    opacity: wxBox.sec(0); transform: Translate { y: -(1 - wxBox.sec(0)) * 18 }
                    Column {
                        spacing: 0
                        Item {
                            width: cityTxt.width + 8 + penTxt.width
                            height: 24
                            Text { id: cityTxt; text: root.wxCity !== "" ? root.wxCity : "Clima"; color: "white"; font.pixelSize: 17; font.weight: Font.DemiBold
                                   renderType: root.txtRender
                                   anchors.verticalCenter: parent.verticalCenter }
                            Text { id: penTxt; text: "\u270E"; color: "white"; opacity: 0.7; font.pixelSize: 13
                                   renderType: root.txtRender
                                   anchors.left: cityTxt.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter }
                            MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                        onClicked: { wxBox.searching = true; wxField.text = ""; root.wxResults = []; root.wxSearched = false; wxField.forceActiveFocus() } }
                        }
                        Text { text: root.wxTemp + "\u00b0"; color: "white"; font.pixelSize: 62; font.weight: Font.Light }
                        Text { text: root.wxName(root.wxCode); color: "white"; opacity: 0.9; font.pixelSize: 15; renderType: root.txtRender }
                        Text {
                            renderType: root.txtRender
                            visible: root.wxDaily.length > 0
                            text: root.wxDaily.length > 0 ? "M\u00e1x " + root.wxDaily[0].max + "\u00b0   M\u00edn " + root.wxDaily[0].min + "\u00b0" : ""
                            color: "white"; opacity: 0.8; font.pixelSize: 13
                        }
                    }
                    // Icono animado
                    Item {
                        id: wxArt
                        width: 104; height: 104
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: 14
                        Rectangle {   // halo del sol / la luna
                            anchors.centerIn: parent
                            width: 86; height: 86; radius: 43
                            visible: wxBox.kind === 0 || root.wxCode === 2
                            color: root.wxDay ? Qt.rgba(1, 0.85, 0.3, 0.28) : Qt.rgba(0.8, 0.85, 1, 0.16)
                            SequentialAnimation on scale {
                                running: wxBox.appear; loops: Animation.Infinite
                                NumberAnimation { from: 0.9; to: 1.18; duration: 2200; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 1.18; to: 0.9; duration: 2200; easing.type: Easing.InOutSine }
                            }
                        }
                        Image {
                            id: wxBig
                            width: 96; height: 96
                            x: 4; y: 4
                            sourceSize: Qt.size(192, 192)
                            source: root.wxSvg(root.wxCode, root.wxDay)
                            smooth: true
                            transformOrigin: Item.Center
                            // Flota suavemente; el sol además gira despacio
                            SequentialAnimation on y {
                                running: wxBox.appear; loops: Animation.Infinite
                                NumberAnimation { from: 4; to: -1; duration: 2400; easing.type: Easing.InOutSine }
                                NumberAnimation { from: -1; to: 4; duration: 2400; easing.type: Easing.InOutSine }
                            }
                            RotationAnimation on rotation {
                                running: wxBox.appear && wxBox.kind === 0 && root.wxDay && root.wxCode === 0
                                loops: Animation.Infinite; from: 0; to: 360; duration: 40000
                            }
                        }
                        // Lluvia / nieve / tormenta
                        Repeater {
                            model: (wxBox.kind === 2 || wxBox.kind === 3 || wxBox.kind === 4) ? 8 : 0
                            delegate: Rectangle {
                                id: dropR
                                required property int index
                                readonly property bool snowy: wxBox.kind === 3
                                width: snowy ? 5 : 2; height: snowy ? 5 : 11
                                radius: snowy ? 3 : 1
                                x: 18 + index * 10 + (index % 2) * 3
                                color: snowy ? "white" : "#7fbcff"
                                opacity: 0
                                SequentialAnimation {
                                    running: wxBox.appear; loops: Animation.Infinite
                                    PauseAnimation { duration: index * 170 }
                                    ParallelAnimation {
                                        NumberAnimation { target: dropR; property: "y"; from: 58; to: 104; duration: dropR.snowy ? 2000 : 760; easing.type: Easing.InQuad }
                                        SequentialAnimation {
                                            NumberAnimation { target: dropR; property: "opacity"; from: 0; to: 0.95; duration: 160 }
                                            PauseAnimation { duration: dropR.snowy ? 1500 : 400 }
                                            NumberAnimation { target: dropR; property: "opacity"; to: 0; duration: dropR.snowy ? 340 : 200 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ----- Sensación / humedad / viento -----
                Row {
                    x: 24; y: wxHead.y + wxHead.height + 12
                    width: parent.width - 48
                    spacing: 8
                    opacity: wxBox.sec(0.12); transform: Translate { y: -(1 - wxBox.sec(0.12)) * 18 }
                    Repeater {
                        model: [ { l: "Sensaci\u00f3n", v: root.wxFeels + "\u00b0" }, { l: "Humedad", v: root.wxHum + "%" }, { l: "Viento", v: root.wxWind + " km/h" } ]
                        delegate: Rectangle {
                            required property var modelData
                            width: (parent.width - 16) / 3; height: 52; radius: 16
                            color: Qt.rgba(1, 1, 1, 0.16)
                            Column {
                                anchors.centerIn: parent
                                spacing: 1
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.l; color: "white"; opacity: 0.75; font.pixelSize: 11; renderType: root.txtRender }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.v; color: "white"; font.pixelSize: 15; font.weight: Font.DemiBold; renderType: root.txtRender }
                            }
                        }
                    }
                }

                // ----- Próximas horas -----
                Rectangle {
                    id: wxHours
                    x: 24; y: wxHead.y + wxHead.height + 12 + 52 + 12
                    width: parent.width - 48; height: 96; radius: 20
                    color: Qt.rgba(1, 1, 1, 0.16)
                    opacity: wxBox.sec(0.24); transform: Translate { y: -(1 - wxBox.sec(0.24)) * 18 }
                    Row {
                        anchors.fill: parent
                        anchors.margins: 6
                        Repeater {
                            model: root.wxHourly
                            delegate: Column {
                                required property var modelData
                                width: (parent.width) / Math.max(1, root.wxHourly.length)
                                spacing: 4
                                topPadding: 6
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.h + "h"; color: "white"; opacity: 0.8; font.pixelSize: 12; renderType: root.txtRender }
                                Image {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 26; height: 26
                                    sourceSize: Qt.size(52, 52)
                                    source: root.wxSvg(modelData.c, modelData.d !== 0)
                                }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.t + "\u00b0"; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold; renderType: root.txtRender }
                            }
                        }
                    }
                }

                // ----- Próximos días -----
                Rectangle {
                    x: 24; y: wxHours.y + wxHours.height + 12
                    width: parent.width - 48; height: 116; radius: 20
                    color: Qt.rgba(1, 1, 1, 0.16)
                    opacity: wxBox.sec(0.36); transform: Translate { y: -(1 - wxBox.sec(0.36)) * 18 }
                    Column {
                        anchors.fill: parent
                        anchors.margins: 6
                        Repeater {
                            model: root.wxDaily.slice(1, 4)
                            delegate: Item {
                                required property int index
                                required property var modelData
                                width: parent.width; height: 34
                                Text {
                                    renderType: root.txtRender
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 90
                                    text: index === 0 ? "Ma\u00f1ana" : new Date(modelData.date + "T12:00:00").toLocaleDateString(Qt.locale(), "dddd")
                                    color: "white"; font.pixelSize: 14
                                    elide: Text.ElideRight
                                }
                                Image {
                                    x: 112; anchors.verticalCenter: parent.verticalCenter
                                    width: 24; height: 24
                                    sourceSize: Qt.size(48, 48)
                                    source: root.wxSvg(modelData.c, true)
                                }
                                Text {
                                    renderType: root.txtRender
                                    visible: modelData.p >= 20
                                    x: 142; anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.p + "%"; color: "#bfe0ff"; font.pixelSize: 12
                                }
                                Text {
                                    renderType: root.txtRender
                                    anchors.right: parent.right; anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.min + "\u00b0   " + modelData.max + "\u00b0"
                                    color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                // Botón de cerrar
                Rectangle {
                    z: 5
                    x: parent.width - 6 - 14 - 26; y: 6 + 14
                    width: 26; height: 26; radius: 13
                    color: Qt.rgba(1, 1, 1, xcm.pressed ? 0.38 : (xcm.containsMouse ? 0.30 : 0.20))
                    opacity: wxBox.searching ? 0 : wxBox.sec(0.05)
                    visible: opacity > 0.01
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text { anchors.centerIn: parent; text: "\u2715"; color: "white"; font.pixelSize: 11; renderType: root.txtRender }
                    MouseArea { id: xcm; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.statusMenu = "" }
                }

                // ----- Cambiar ubicación -----
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 6
                    radius: 30
                    visible: opacity > 0.01
                    opacity: wxBox.searching ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                    gradient: Gradient {
                        GradientStop { position: 0; color: wxBox.sky[0] }
                        GradientStop { position: 1; color: wxBox.sky[1] }
                    }
                    MouseArea { anchors.fill: parent }
                    Text { x: 20; y: 20; text: "Ubicaci\u00f3n"; color: "white"; font.pixelSize: 17; font.weight: Font.DemiBold; renderType: root.txtRender }
                    Text {
                        renderType: root.txtRender
                        anchors.right: parent.right; anchors.rightMargin: 20; y: 22
                        text: "Listo"; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold
                        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: wxBox.searching = false }
                    }
                    QQC.TextField {
                        id: wxField
                        x: 20; y: 56; width: parent.width - 40
                        placeholderText: "Buscar ciudad o pueblo"
                        font.pixelSize: 14
                        onAccepted: root.wxSearch(text)
                    }
                    Column {
                        x: 20; y: 108; width: parent.width - 40
                        spacing: 6
                        Text {
                            renderType: root.txtRender
                            visible: root.wxSearched && root.wxResults.length === 0
                            text: "Sin resultados"; color: "white"; opacity: 0.8; font.pixelSize: 13
                        }
                        Repeater {
                            model: root.wxResults
                            delegate: Rectangle {
                                required property var modelData
                                width: parent.width; height: 48; radius: 14
                                color: Qt.rgba(1, 1, 1, rm.containsMouse ? 0.30 : 0.18)
                                Column {
                                    x: 14; anchors.verticalCenter: parent.verticalCenter
                                    Text { text: modelData.name; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold; renderType: root.txtRender }
                                    Text { text: [modelData.region, modelData.country].filter(function (v) { return v !== "" }).join(", "); color: "white"; opacity: 0.75; font.pixelSize: 11; renderType: root.txtRender }
                                }
                                MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: { root.wxSetPlace(modelData); wxBox.searching = false } }
                            }
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 18
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 40; height: 42; radius: 21
                        color: Qt.rgba(1, 1, 1, am.containsMouse ? 0.30 : 0.18)
                        Text { anchors.centerIn: parent; text: "Usar ubicaci\u00f3n autom\u00e1tica"; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold; renderType: root.txtRender }
                        MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.wxAuto(); wxBox.searching = false } }
                    }
                }
            }
        }

        // Menú de KDE y menús de la app abierta, a la izquierda
        readonly property bool overWindow: root.barMode && !!compact.Window.window && compact.Window.window.solid === true
        Loader {
            id: appBarLoader
            z: 3
            x: 14
            height: compact.height
            active: root.barMode
            source: "AppBar.qml"
            onLoaded: {
                root.appBarItem = item
                item.scriptDir = root.scriptDir
                item.fg = Qt.binding(() => compact.fg)
                item.overWindow = Qt.binding(() => compact.overWindow)
                // con la píldora desplegada se deja más aire a su izquierda
                item.maxWidth = Qt.binding(() => Math.max(120, pill.x - (compact.mode === "idle" ? 34 : 120)))
                item.locked = Qt.binding(() => root.statusMenu === "tray" && !!root.trayMenuItem && !!root.trayMenuItem.app)
            }
            Connections {
                target: appBarLoader.item
                function onPressedDown() { compact.snap() }
                function onOpenMenu(key, title, rows, subId, button) {
                    var same = !!root.trayMenuItem && root.trayMenuItem.app === true && root.trayMenuItem.key === key
                    root.ccOpen = false
                    if (compact.menuWas === "tray" && same) { root.statusMenu = ""; return }
                    root.openAppMenu(key, title, rows, subId)
                    root.menuX = compact.iconX(button)
                    root.statusMenu = "tray"
                }
            }
        }

        // Aplicaciones de la bandeja, a un solo color, a la izquierda de los demás iconos
        Row {
            id: trayRow
            z: 3
            spacing: 24
            height: 24
            visible: root.barMode
            y: Math.round((compact.height - height) / 2)
            x: (compact.wxOn ? wxRow.x : iconsRow.x) - 24 - implicitWidth
            Repeater {
                model: root.barMode ? root.trayItems : []
                delegate: Item {
                    id: ti
                    required property var modelData
                    width: 19; height: 24
                    scale: tma.pressed ? 0.88 : 1
                    Behavior on scale { NumberAnimation { duration: 120 } }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 31; height: 26; radius: 13
                        color: Qt.alpha(compact.fg, 0.18)
                        opacity: tma.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                    MonoIcon { anchors.centerIn: parent; file: ti.modelData.glyph; tint: compact.fg }
                    MouseArea {
                        id: tma
                        anchors.fill: parent; anchors.leftMargin: -8; anchors.rightMargin: -8
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        onPressed: compact.snap()
                        onClicked: (ev) => {
                            if (ev.button === Qt.MiddleButton) root.trayActivate(ti.modelData)
                            else compact.toggleTray(ti.modelData, ti)
                        }
                    }
                }
            }
        }

        Row {
            id: iconsRow
            z: 2
            spacing: root.barMode ? 24 : 14
            height: 24
            y: Math.round((compact.height - height) / 2)
            readonly property real inX: pill.x + pill.width - 16 - implicitWidth
            readonly property real outX: pill.x + pill.width + 14
            x: root.barMode ? clockItem.x - 24 - implicitWidth : inX + (outX - inX) * compact.detach

            TBt { id: icBt; active: !!(root.ccOpen && ccLoader.item && ccLoader.item.page === "bt"); visible: root.stBtOn; tint: compact.fg; opacity: root.stBtConn ? 1 : 0.75
                  onPressedDown: compact.snap(); onClicked: compact.toggleMenu("bt", icBt) }
            TVol { id: icVol; active: root.statusMenu === "vol"; level: root.iconVol; muted: root.iconMuted; tint: compact.fg
                   onPressedDown: compact.snap(); onClicked: compact.toggleMenu("vol", icVol) }
            TWifi { id: icWifi; active: !!(root.ccOpen && ccLoader.item && ccLoader.item.page === "wifi"); visible: root.showWifiIcon; on: root.stWifiOn; level: root.wifiLevel; tint: compact.fg
                    onPressedDown: compact.snap(); onClicked: compact.toggleMenu("wifi", icWifi) }
            TEthernet { id: icEth; active: !!(root.ccOpen && ccLoader.item && ccLoader.item.page === "wifi"); visible: root.showEthIcon; on: root.stEthConn; tint: compact.fg
                        onPressedDown: compact.snap(); onClicked: compact.toggleMenu("wifi", icEth) }
            TBattery { id: icBat; active: root.statusMenu === "bat"; visible: root.stBat >= 0; pct: root.stBat; charging: root.stCharging; tint: compact.fg
                       onPressedDown: compact.snap(); onClicked: compact.toggleMenu("bat", icBat) }
            TCc { id: icCc; active: !!(root.ccOpen && ccLoader.item && ccLoader.item.page === "main"); tint: compact.fg
                  onPressedDown: compact.snap(); onClicked: compact.toggleMenu("cc", icCc) }
        }

        Item {
            id: pill
            // En reposo la píldora es un poco más baja y "respira" al expandirse
            property real hf: compact.mode === "idle" ? 0.9 : 1.0
            Behavior on hf { NumberAnimation { duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }

            anchors.centerIn: parent
            scale: 1 + 0.07 * root.pillPulse
            Behavior on scale { SpringAnimation { spring: 5; damping: 0.3; epsilon: 0.002 } }
            opacity: root.assistantCovering || root.islandCovering || pillCard.covering || (jobsLoader.item && jobsLoader.item.covering) ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 120 } }
            width: root.barMode && appearAnim.running ? height + (compact.targetW - height) * compact.grow : compact.w
            transform: [
                Scale { origin.x: pill.width / 2; origin.y: pill.height / 2; xScale: compact.pop; yScale: compact.pop },
                Translate { y: root.pillHop }
            ]
            height: (root.barMode ? 32 : Math.max(28, Math.min(parent.height - 6, 46))) * hf
            HoverHandler { id: pillHover }
            // soltar archivos sobre la isla los envía al teléfono
            DropArea {
                id: pillDrop
                anchors.fill: parent; anchors.margins: -10; z: 50
                onEntered: (drag) => { drag.accepted = drag.hasUrls; if (drag.hasUrls) root.bouncePill() }
                onDropped: (drop) => { if (drop.hasUrls) { root.sendToPhone(drop.urls.map(String)); drop.accept(Qt.CopyAction) } }
                Rectangle {
                    anchors.fill: parent; anchors.margins: 6; radius: height / 2
                    visible: pillDrop.containsDrag; color: "#402f8bff"; border.width: 2; border.color: "#8fc4ff"
                }
            }

            // concentración: una luna junto a la píldora en reposo
            Rectangle {
                anchors.left: parent.right; anchors.leftMargin: 6; anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24; radius: 12; color: Qt.alpha(compact.fg, 0.14)
                visible: root.dnd && compact.mode === "idle"
                Text { anchors.centerIn: parent; text: "\u263E"; color: compact.fg; font.pixelSize: 15; renderType: root.txtRender }
            }

            // Vidrio líquido: casi transparente, con un filo de luz
            Rectangle {
                id: glassPill
                anchors.fill: parent
                radius: height / 2
                property bool isGlass: true    // se desenfoca lo que hay detrás
                color: root.barMode ? Qt.alpha(compact.fg, 0.10) : "transparent"
                // El contorno solo aparece cuando hay algo en reproducción (o una notificación)
                opacity: compact.mode === "idle" ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: compact.mode === "idle" ? 380 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                LiquidRimVivo { radius: glassPill.radius; k: 1.45; visible: root.barMode }
                border.width: root.barMode ? 0 : 1
                border.color: Qt.alpha(compact.fg, 0.2)
            }

            // ===== Temporizador (la propia píldora) =====
            Item {
                anchors.fill: parent
                visible: opacity > 0.01
                opacity: compact.mode === "timer" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 260 } }
                Rectangle {
                    x: 5; anchors.verticalCenter: parent.verticalCenter; width: parent.height - 10; height: width; radius: width / 2
                    color: Qt.alpha("#ff9f0a", 0.28)
                    Kirigami.Icon { anchors.centerIn: parent; width: parent.width * 0.66; height: width; source: "chronometer-symbolic"; isMask: true; color: "#ff9f0a" }
                }
                Text { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; text: root.timerText; color: "#ff9f0a"; font.pixelSize: 16; font.weight: Font.DemiBold; renderType: root.txtRender }
                Text { anchors.centerIn: parent; text: "Temporizador"; color: compact.fg; font.pixelSize: 13; renderType: root.txtRender }
            }

            // ===== Música =====
            RowLayout {
                id: mediaLayer
                anchors.fill: parent
                anchors.leftMargin: 6
                anchors.rightMargin: 14
                spacing: 10
                property bool shown: compact.mode === "media"
                opacity: shown ? 1 : 0
                scale: shown ? 1 : 0.92
                visible: opacity > 0.01
                Behavior on opacity {
                    SequentialAnimation {
                        PauseAnimation { duration: mediaLayer.shown ? 260 : 0 }
                        NumberAnimation { duration: mediaLayer.shown ? 320 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                    }
                }
                Behavior on scale { NumberAnimation { duration: 460; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

                // Portada: se encoge suavemente en pausa
                Item {
                    id: artBox
                    Layout.preferredWidth: pill.height - 10
                    Layout.preferredHeight: pill.height - 10
                    Layout.alignment: Qt.AlignVCenter
                    scale: compact.playing ? 1.0 : 0.86
                    Behavior on scale { SpringAnimation { spring: 3.0; damping: 0.4 } }

                    Image {
                        id: artImg
                        anchors.fill: parent
                        source: root.artSource
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(96, 96)
                        visible: false
                        layer.enabled: true
                    }
                    Rectangle {
                        id: artMask
                        anchors.fill: parent
                        radius: width * 0.3
                        visible: false
                        layer.enabled: true
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: artImg
                        maskEnabled: true
                        maskSource: artMask
                        opacity: artImg.status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width * 0.3
                        color: Qt.rgba(compact.fg.r, compact.fg.g, compact.fg.b, 0.12)
                        opacity: artImg.status === Image.Ready ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: parent.width * 0.6
                            height: width
                            source: "audio-x-generic"
                            color: compact.fg
                        }
                    }
                }

                Text {
                    renderType: root.txtRender
                    id: titleText
                    Layout.fillWidth: true
                    text: root.mArtist !== "" ? root.mTitle + " — " + root.mArtist : root.mTitle
                    color: compact.fg
                    elide: Text.ElideRight
                    font.pixelSize: 13
                    verticalAlignment: Text.AlignVCenter
                    transform: Translate { id: titleShift }
                }

                // Zona derecha: ecualizador o controles, con fundido cruzado
                Item {
                    id: rightBox
                    property real rw: compact.pillHovered ? 78 : 30
                    Behavior on rw { NumberAnimation { duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                    Layout.preferredWidth: rw
                    Layout.fillHeight: true
                }
            }

            // Onda y controles van fuera de la fila: su sitio es fijo y no se redondea
            // en cada fotograma mientras el título se estrecha (eso los hacía temblar)
            Item {
                anchors.fill: mediaLayer
                opacity: mediaLayer.opacity
                scale: mediaLayer.scale
                visible: mediaLayer.visible

                Text {
                    renderType: root.txtRender
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    visible: !root.barMode && root.timerText !== "" && !compact.pillHovered
                    text: root.timerText; color: "#ff9f0a"; font.pixelSize: 13; font.weight: Font.DemiBold
                    MouseArea { anchors.fill: parent; anchors.margins: -6; enabled: compact.mode === "media"; onClicked: { var c = root.islandCard(); if (c) c.show_("timer") } }
                }

                // Onda de música
                MusicWave {
                    id: eq
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 20
                    playing: compact.playing
                    active: compact.mode === "media" && opacity > 0
                    ink: compact.fg
                    art: root.artSource
                    opacity: compact.pillHovered || (!root.barMode && root.timerText !== "") ? 0 : 1
                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: compact.pillHovered ? 0 : 160 }
                            NumberAnimation { duration: compact.pillHovered ? 120 : 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                        }
                    }
                }

                // Controles
                Row {
                    id: controls
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12
                    opacity: compact.pillHovered ? 1 : 0
                    enabled: compact.pillHovered
                    Behavior on opacity {
                        SequentialAnimation {
                            PauseAnimation { duration: compact.pillHovered ? 140 : 0 }
                            NumberAnimation { duration: compact.pillHovered ? 220 : 100; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                        }
                    }

                    Kirigami.Icon {
                        source: "media-skip-backward"
                        width: 18; height: 18
                        color: compact.fg
                        scale: bk.pressed ? 0.8 : (bk.containsMouse ? 1.12 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                        MouseArea { id: bk; anchors.fill: parent; hoverEnabled: true; onClicked: ctl.run("playerctl previous") }
                    }
                    Kirigami.Icon {
                        source: compact.playing ? "media-playback-pause" : "media-playback-start"
                        width: 18; height: 18
                        color: compact.fg
                        scale: pp.pressed ? 0.8 : (pp.containsMouse ? 1.12 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                        MouseArea { id: pp; anchors.fill: parent; hoverEnabled: true; onClicked: ctl.run("playerctl play-pause") }
                    }
                    Kirigami.Icon {
                        source: "media-skip-forward"
                        width: 18; height: 18
                        color: compact.fg
                        scale: nx.pressed ? 0.8 : (nx.containsMouse ? 1.12 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                        MouseArea { id: nx; anchors.fill: parent; hoverEnabled: true; onClicked: ctl.run("playerctl next") }
                    }
                }
            }

            // ===== Copiar / mover / descargar =====
            Item {
                id: jobLayer
                anchors.fill: parent
                property bool shown: compact.mode === "job"
                property var job: null          // conserva lo último para desvanecerse sin vaciarse
                Binding { target: jobLayer; property: "job"; value: compact.job; when: compact.job !== null; restoreMode: Binding.RestoreNone }
                opacity: shown ? 1 : 0
                scale: shown ? 1 : 0.92
                visible: opacity > 0.01
                Behavior on opacity {
                    SequentialAnimation {
                        PauseAnimation { duration: jobLayer.shown ? 260 : 0 }
                        NumberAnimation { duration: jobLayer.shown ? 320 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                    }
                }
                Behavior on scale { NumberAnimation { duration: 460; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                readonly property color tone: !job ? "#0a84ff" : (job.failed ? "#ff453a" : (job.done ? "#30d158" : (job.paused ? "#ff9f0a" : "#0a84ff")))

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    spacing: 7
                    Kirigami.Icon {
                        Layout.preferredWidth: 20; Layout.preferredHeight: 20
                        source: !jobLayer.job ? "folder" : (jobLayer.job.failed ? "dialog-error" : (jobLayer.job.done ? "emblem-success" : jobLayer.job.icon))
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            renderType: root.txtRender
                            Layout.fillWidth: true
                            text: !jobLayer.job ? "" : jobLayer.job.title + (jobLayer.job.what ? " · " + jobLayer.job.what : "")
                            color: compact.fg
                            font.pixelSize: 11; font.weight: Font.DemiBold
                            elide: Text.ElideMiddle
                        }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 3
                            radius: 1.5
                            color: Qt.alpha(compact.fg, 0.18)
                            Rectangle {
                                height: parent.height; radius: 1.5
                                width: parent.width * (jobLayer.job ? jobLayer.job.frac : 0)
                                color: jobLayer.tone
                                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            }
                        }
                    }
                    Text {
                        renderType: root.txtRender
                        text: jobLayer.job ? Math.round(jobLayer.job.frac * 100) + " %" : ""
                        color: compact.fg; opacity: 0.75
                        font.pixelSize: 11
                    }
                    Repeater {
                        model: ["pause", "close"]
                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool isPause: modelData === "pause"
                            visible: !!jobLayer.job && !jobLayer.job.done && (isPause ? jobLayer.job.canPause : jobLayer.job.canStop)
                            Layout.preferredWidth: 22; Layout.preferredHeight: 22
                            radius: 11
                            color: Qt.alpha(compact.fg, jma.containsMouse ? 0.24 : 0.12)
                            Image {
                                anchors.centerIn: parent
                                width: 11; height: 11; sourceSize: Qt.size(22, 22)
                                source: root.osdSvg(parent.isPause && jobLayer.job && jobLayer.job.paused ? "play" : parent.modelData, compact.fg)
                            }
                            MouseArea {
                                id: jma
                                anchors.fill: parent; hoverEnabled: true; enabled: jobLayer.shown
                                onClicked: parent.isPause ? jobsLoader.item.togglePause() : jobsLoader.item.cancel()
                            }
                        }
                    }
                }
            }

            // ===== Notificación =====
            RowLayout {
                id: notifLayer
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 16
                spacing: 10
                property bool shown: compact.mode === "notif"
                opacity: shown ? 1 : 0
                scale: shown ? 1 : 0.92
                visible: opacity > 0.01
                Behavior on opacity {
                    SequentialAnimation {
                        PauseAnimation { duration: notifLayer.shown ? 260 : 0 }
                        NumberAnimation { duration: notifLayer.shown ? 320 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] }
                    }
                }
                Behavior on scale { NumberAnimation { duration: 460; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

                Kirigami.Icon {
                    source: root.nIcon
                    Layout.preferredWidth: pill.height - 12
                    Layout.preferredHeight: pill.height - 12
                    Layout.alignment: Qt.AlignVCenter
                }
                Text {
                    renderType: root.txtRender
                    text: root.nSummary
                    color: compact.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    Layout.maximumWidth: 150
                    verticalAlignment: Text.AlignVCenter
                }
                Text {
                    renderType: root.txtRender
                    Layout.fillWidth: true
                    text: root.nBody
                    color: Qt.rgba(compact.fg.r, compact.fg.g, compact.fg.b, 0.75)
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    // ---------------- Iconos estilo macOS Tahoe (trazo fino, puntas redondas) ----------------
    component TIcon: Item {
        id: ti
        property string d
        property color tint: "white"
        property real alpha: 1
        property real sw: 2
        property bool filled: false
        property bool active: false
        signal clicked()
        signal pressedDown()
        width: 18; height: 18
        opacity: alpha * (ma.containsMouse ? 0.7 : 1)
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Shape {
            width: 24; height: 24
            scale: ti.width / 24
            transformOrigin: Item.TopLeft
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: ti.tint; strokeWidth: ti.sw
                fillColor: ti.filled ? ti.tint : "transparent"
                capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: ti.d }
            }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(ti.tint, 0.2); visible: ti.active; z: -1 }
        MouseArea { id: ma; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: ti.pressedDown(); onClicked: ti.clicked() }
    }
    }

    // Juego de iconos propio: misma altura óptica (~15 px), mismo grosor y sin márgenes laterales
    component TBt: Item {
        id: tbt
        property color tint: "white"
        property bool active: false
        signal clicked()
        signal pressedDown()
        width: 9; height: 18
        opacity: tbtMa.containsMouse ? 0.7 : 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // sobremuestreo 4x: bordes suaves con cualquier escala de pantalla
            layer.enabled: true
            layer.smooth: true
            layer.mipmap: true
            layer.samples: 4
            layer.textureSize: Qt.size(width * 4, height * 4)
            ShapePath { strokeColor: tbt.tint; strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M1.2 5.6 L7.8 12.4 L4.5 15.6 L4.5 2.4 L7.8 5.6 L1.2 12.4" } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(tbt.tint, 0.2); visible: tbt.active; z: -1 }
        MouseArea { id: tbtMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: tbt.pressedDown(); onClicked: tbt.clicked() }
    }
    // Altavoz: las ondas apagadas quedan tenues para que el icono no cambie de tamaño
    component TVol: Item {
        id: tv
        property real level: 0.5
        property bool muted: false
        readonly property int waves: muted || level < 0.01 ? 0 : (level < 0.34 ? 1 : (level < 0.67 ? 2 : 3))
        property color tint: "white"
        property bool active: false
        signal clicked()
        signal pressedDown()
        width: 18; height: 18
        opacity: tvMa.containsMouse ? 0.7 : 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // sobremuestreo 4x: bordes suaves con cualquier escala de pantalla
            layer.enabled: true
            layer.smooth: true
            layer.mipmap: true
            layer.samples: 4
            layer.textureSize: Qt.size(width * 4, height * 4)
            ShapePath { strokeColor: tv.tint; strokeWidth: 1.6; fillColor: tv.tint; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M1 6.8 L3.6 6.8 L7.4 3.2 L7.4 14.8 L3.6 11.2 L1 11.2 Z" } }
            ShapePath { strokeColor: Qt.alpha(tv.tint, tv.muted ? 0 : (tv.waves >= 1 ? 1 : 0.3)); strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M9.81 6.32 A3.6 3.6 0 0 1 9.81 11.68" } }
            ShapePath { strokeColor: Qt.alpha(tv.tint, tv.muted ? 0 : (tv.waves >= 2 ? 1 : 0.3)); strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M11.68 4.24 A6.4 6.4 0 0 1 11.68 13.76" } }
            ShapePath { strokeColor: Qt.alpha(tv.tint, tv.muted ? 0 : (tv.waves >= 3 ? 1 : 0.3)); strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M13.56 2.16 A9.2 9.2 0 0 1 13.56 15.84" } }
            ShapePath { strokeColor: Qt.alpha(tv.tint, tv.muted ? 1 : 0); strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M11 6.5 L16 11.5 M16 6.5 L11 11.5" } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(tv.tint, 0.2); visible: tv.active; z: -1 }
        MouseArea { id: tvMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: tv.pressedDown(); onClicked: tv.clicked() }
    }
    // Wi-Fi: dos arcos y una cuña, se encienden según la señal
    component TWifi: Item {
        id: tw
        property bool on: true
        property int level: 3
        property color tint: "white"
        property bool active: false
        signal clicked()
        signal pressedDown()
        width: 20; height: 18
        opacity: twMa.containsMouse ? 0.7 : 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // sobremuestreo 4x: bordes suaves con cualquier escala de pantalla
            layer.enabled: true
            layer.smooth: true
            layer.mipmap: true
            layer.samples: 4
            layer.textureSize: Qt.size(width * 4, height * 4)
            ShapePath { strokeColor: Qt.alpha(tw.tint, tw.level >= 3 ? 1 : 0.3); strokeWidth: 2.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M2.22 6.9 A11 11 0 0 1 17.78 6.9" } }
            ShapePath { strokeColor: Qt.alpha(tw.tint, tw.level >= 2 ? 1 : 0.3); strokeWidth: 2.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M5.33 10 A6.6 6.6 0 0 1 14.67 10" } }
            ShapePath { strokeColor: Qt.alpha(tw.tint, tw.on ? 1 : 0.35); strokeWidth: 1.6; fillColor: Qt.alpha(tw.tint, tw.on ? 1 : 0.35); capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M10 14.7 L8 12.7 A2.8 2.8 0 0 1 12 12.7 Z" } }
            ShapePath { strokeColor: tw.on ? "transparent" : tw.tint; strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M3 2.5 L17 16" } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(tw.tint, 0.2); visible: tw.active; z: -1 }
        MouseArea { id: twMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: tw.pressedDown(); onClicked: tw.clicked() }
    }
    // Ethernet: topología cableada (nodo superior + bus + dos nodos inferiores)
    component TEthernet: Item {
        id: te
        property bool on: true
        property color tint: "white"
        property bool active: false
        signal clicked()
        signal pressedDown()
        width: 20; height: 18
        opacity: teMa.containsMouse ? 0.7 : 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            layer.enabled: true
            layer.smooth: true
            layer.mipmap: true
            layer.samples: 4
            layer.textureSize: Qt.size(width * 4, height * 4)
            ShapePath { strokeColor: Qt.alpha(te.tint, te.on ? 1 : 0.38); strokeWidth: 1.7; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M7.8 2.2 H12.2 A0.9 0.9 0 0 1 13.1 3.1 V5.5 A0.9 0.9 0 0 1 12.2 6.4 H7.8 A0.9 0.9 0 0 1 6.9 5.5 V3.1 A0.9 0.9 0 0 1 7.8 2.2 Z M2.4 12.1 H6.8 A0.9 0.9 0 0 1 7.7 13 V15.4 A0.9 0.9 0 0 1 6.8 16.3 H2.4 A0.9 0.9 0 0 1 1.5 15.4 V13 A0.9 0.9 0 0 1 2.4 12.1 Z M13.2 12.1 H17.6 A0.9 0.9 0 0 1 18.5 13 V15.4 A0.9 0.9 0 0 1 17.6 16.3 H13.2 A0.9 0.9 0 0 1 12.3 15.4 V13 A0.9 0.9 0 0 1 13.2 12.1 Z M10 6.4 V9.4 M4.6 12.1 V9.4 H15.4 V12.1" } }
            ShapePath { strokeColor: te.on ? "transparent" : te.tint; strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M3 2 L17 16" } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(te.tint, 0.2); visible: te.active; z: -1 }
        MouseArea { id: teMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: te.pressedDown(); onClicked: te.clicked() }
    }
    // Centro de control: dos interruptores del mismo alto que la batería
    component TCc: Item {
        id: tcc
        property color tint: "white"
        property bool active: false
        signal clicked()
        signal pressedDown()
        width: 17; height: 18
        opacity: tccMa.containsMouse ? 0.7 : 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // sobremuestreo 4x: bordes suaves con cualquier escala de pantalla
            layer.enabled: true
            layer.smooth: true
            layer.mipmap: true
            layer.samples: 4
            layer.textureSize: Qt.size(width * 4, height * 4)
            ShapePath { strokeColor: tcc.tint; strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M3.5 2.25 L13.5 2.25 A2.75 2.75 0 0 1 13.5 7.75 L3.5 7.75 A2.75 2.75 0 0 1 3.5 2.25 Z" } }
            ShapePath { strokeColor: "transparent"; strokeWidth: 0; fillColor: tcc.tint; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M4 3.4 A1.6 1.6 0 0 1 4 6.6 A1.6 1.6 0 0 1 4 3.4 Z" } }
            ShapePath { strokeColor: "transparent"; strokeWidth: 0; fillColor: tcc.tint; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; fillRule: ShapePath.OddEvenFill
                PathSvg { path: "M3.25 10 L13.75 10 A3.25 3.25 0 0 1 13.75 16.5 L3.25 16.5 A3.25 3.25 0 0 1 3.25 10 Z M13.5 11.45 A1.8 1.8 0 0 1 13.5 15.05 A1.8 1.8 0 0 1 13.5 11.45 Z" } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(tcc.tint, 0.2); visible: tcc.active; z: -1 }
        MouseArea { id: tccMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: tcc.pressedDown(); onClicked: tcc.clicked() }
    }
    // Batería estilo Tahoe: píldora ancha con el número recortado. Al enchufar se estira y muestra un degradado
    component TBattery: Item {
        id: tb
        property int pct: 100
        property bool charging: false
        property color tint: "white"
        property bool active: false
        signal clicked()
        signal pressedDown()
        readonly property color fillCol: charging ? Qt.rgba(0.30, 0.85, 0.39, 1) : (pct <= 20 ? Qt.rgba(1, 0.27, 0.23, 1) : tint)
        readonly property real bw: 29
        readonly property real bh: 15
        readonly property real rad: bh / 2
        readonly property real fw: pct <= 0 ? 0 : 0.5 + (bw - 0.5) * Math.min(100, pct) / 100
        property real fwA: fw
        Behavior on fwA { NumberAnimation { duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }

        // ---- Animación al enchufar (unos 4 s), después queda la batería normal en verde
        property real grow: 0      // 0 = tamaño normal, 1 = cápsula estirada
        property real flow: 0      // 0 = verde a la izquierda, 1 = azul a la izquierda
        property real fillIn: 1    // el relleno entra desde cero hasta el porcentaje
        property bool ready: false // para no animar si ya estaba enchufada al iniciar
        Timer { interval: 5000; running: true; onTriggered: tb.ready = true }
        onChargingChanged: {
            if (!ready) return
            if (charging) { flow = 0; fillIn = 0; unplugAnim.stop(); plugAnim.restart() }
            else { plugAnim.stop(); grow = 0; unplugAnim.restart() }
        }
        SequentialAnimation {
            id: plugAnim
            ParallelAnimation {
                NumberAnimation { target: tb; property: "grow"; to: 1; duration: 340; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
                NumberAnimation { target: tb; property: "fillIn"; from: 0; to: 1; duration: 1000; easing.type: Easing.InOutCubic }
                SequentialAnimation {
                    PauseAnimation { duration: 1100 }
                    NumberAnimation { target: tb; property: "flow"; to: 1; duration: 900; easing.type: Easing.InOutSine }
                    PauseAnimation { duration: 500 }
                    NumberAnimation { target: tb; property: "flow"; to: 0; duration: 900; easing.type: Easing.InOutSine }
                    PauseAnimation { duration: 300 }
                }
            }
            NumberAnimation { target: tb; property: "grow"; to: 0; duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
        }
        SequentialAnimation {
            id: unplugAnim
            NumberAnimation { target: tb; property: "scale"; to: 0.86; duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
            NumberAnimation { target: tb; property: "scale"; to: 1; duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] }
        }

        width: bw + 23 * grow; height: 18      // al crecer empuja suavemente a los iconos de la izquierda
        opacity: bma.containsMouse ? 0.75 : 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: Qt.alpha(tb.tint, 0.2); visible: tb.active; z: -1 }
        Item {
            id: bodyBox
            x: 0
            y: 1.5          // mismo centro (9 px) que los demás iconos
            width: tb.bw; height: tb.bh
            opacity: 1 - Math.min(1, tb.grow * 2)
            // Cuerpo, relleno y número en un solo lienzo: el número se "recorta" y deja ver el fondo (semitransparente)
            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.smooth: true
                layer.mipmap: true
                layer.textureSize: Qt.size(width * 4, height * 4)
                Canvas {
                    id: cv
                    readonly property int ss: 4   // se dibuja a 4x y se reduce
                    width: tb.bw * ss; height: tb.bh * ss
                    scale: 1 / ss
                    transformOrigin: Item.TopLeft
                    smooth: true
                    property real f: tb.fwA
                    property color fc: tb.fillCol
                    property color tc: tb.tint
                    property int n: tb.pct
                    onFChanged: requestPaint()
                    onFcChanged: requestPaint()
                    onTcChanged: requestPaint()
                    onNChanged: requestPaint()
                    property bool chg: tb.charging
                    onChgChanged: requestPaint()
                    onPaint: {
                        var c = getContext("2d"), w = tb.bw, h = tb.bh, r = tb.rad
                        c.reset()
                        c.scale(ss, ss)
                        c.beginPath()
                        c.moveTo(r, 0); c.arcTo(w, 0, w, h, r); c.arcTo(w, h, 0, h, r); c.arcTo(0, h, 0, 0, r); c.arcTo(0, 0, w, 0, r)
                        c.closePath()
                        c.clip()
                        c.fillStyle = Qt.alpha(tc, 0.52)
                        c.fillRect(0, 0, w, h)
                        if (f > 0.2) { c.clearRect(0, 0, f, h); c.fillStyle = fc; c.fillRect(0, 0, f, h) }
                        c.globalCompositeOperation = "destination-out"
                        c.globalAlpha = 0.9
                        c.fillStyle = "black"
                        c.font = "bold 11px \"" + Qt.application.font.family + "\""
                        c.textAlign = "center"
                        c.textBaseline = "middle"
                        c.fillText(n, w / 2 + (chg ? 3 : 0), h / 2 + 0.5)
                        if (chg) {   // rayo dentro de la píldora, a la izquierda del número
                            var bx = n >= 100 ? 1.8 : 3.6
                            c.beginPath()
                            c.moveTo(bx + 3.6, 3.3); c.lineTo(bx, 8.2); c.lineTo(bx + 2.2, 8.2); c.lineTo(bx + 1.6, 11.7)
                            c.lineTo(bx + 5.2, 6.7); c.lineTo(bx + 3, 6.7); c.closePath()
                            c.fill()
                        }
                    }
                }
            }
        }
        // Cápsula estirada de la animación: degradado verde/azul que cambia de lado
        Rectangle {
            id: cap
            readonly property color green: "#06c270"
            readonly property color blue: "#0a85e0"
            visible: tb.grow > 0.01
            opacity: Math.min(1, tb.grow * 2.5)
            anchors.centerIn: parent
            width: parent.width
            height: tb.bh + 7 * tb.grow
            radius: height / 2
            antialiasing: true
            color: Qt.rgba(0.30, 0.32, 0.37, 0.85)      // la parte sin cargar
            // fracción cargada (nunca tan estrecha que no se vea)
            readonly property real frac: Math.max(0.001, Math.min(1, tb.pct / 100) * tb.fillIn)
            Item {
                width: cap.width * cap.frac
                height: cap.height
                clip: true
                Rectangle {
                    width: cap.width; height: cap.height; radius: cap.radius
                    antialiasing: true
                    // el degradado verde/azul ocupa solo la parte cargada
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.tint(cap.green, Qt.alpha(cap.blue, tb.flow)) }
                        GradientStop { position: cap.frac * 0.5; color: Qt.tint(cap.green, Qt.alpha(cap.blue, 0.12)) }
                        GradientStop { position: cap.frac; color: Qt.tint(cap.blue, Qt.alpha(cap.green, tb.flow)) }
                    }
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 2
                scale: 0.75 + 0.25 * tb.grow
                Shape {
                    width: 8; height: 13
                    anchors.verticalCenter: parent.verticalCenter
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: -1; fillColor: "white"
                        PathSvg { path: "M5.2 0 L0 7.4 H3 L2.4 13 L8 5.2 H4.8 Z" }
                    }
                }
                Text {
                    renderType: root.txtRender
                    anchors.verticalCenter: parent.verticalCenter
                    text: tb.pct
                    color: "white"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
            }
        }
        MouseArea { id: bma; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                    onPressed: tb.pressedDown(); onClicked: tb.clicked() }
    }
}
