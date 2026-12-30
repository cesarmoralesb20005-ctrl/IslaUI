// La píldora convertida en tarjeta: temporizador e IslaDrop (enviar al teléfono).
// Es el mismo cristal y la misma transformación del reproductor; lo que venga después se añade aquí.
import QtQuick
import "turno.js" as Turno
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.layershell as LayerShell
import org.kde.plasma.plasma5support as P5Support

Window {
    id: win
    property var host: null
    property string scriptDir: ""
    property string kind: "timer"           // timer | send
    property bool open: false
    property var files: []
    property string clipTextFile: ""
    property string clipTempFile: ""
    property string clipLabel: ""
    property string clipPreview: ""
    readonly property bool hasPayload: files.length > 0 || clipTextFile !== ""
    property var devices: []
    property string note: ""
    property string sentTo: ""              // muestra la palomita de enviado
    property bool picking: false            // el selector de archivos está abierto
    property rect pill: Qt.rect(0, 0, 0, 0)
    property int n: 0

    transientParent: null
    visible: open || closing.running
    color: "transparent"
    flags: Qt.FramelessWindowHint
    width: 460
    height: 340
    LayerShell.Window.scope: "isla-tarjeta"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: (open && kind === "send" && !picking) ? LayerShell.Window.KeyboardInteractivityOnDemand : LayerShell.Window.KeyboardInteractivityNone
    function repin() {
        if (host && host.pinScreen) {
            host.pinScreen(win)
            host.pinScreen(outsideWin)
        }
    }
    Component.onCompleted: repin()
    Connections {
        target: win.host
        function onTargetScreenChanged() { win.repin() }
    }
    Connections {
        target: Qt.application
        function onScreensChanged() { Qt.callLater(win.repin) }
    }
    Shortcut {
        sequence: StandardKey.Paste
        enabled: win.open && win.kind === "send" && win.sentTo === "" && !win.picking
        onActivated: win.pasteClipboard()
    }
    Shortcut {
        sequence: "Escape"
        enabled: win.open && !win.picking
        onActivated: win.close()
    }

    readonly property color ink: Kirigami.Theme.textColor
    function q(t) { return "'" + String(t).replace(/'/g, "'\\''") + "'" }
    function run(c) { exec.connectSource(c + " # " + Turno.s("islandcard:37")) }
    function toUrl(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }
    function deleteClipTemp() {
        if (clipTempFile !== "") {
            var f = clipTempFile
            clipTempFile = ""
            run("sh " + q(scriptDir + "/telefono.sh") + " limpiar " + q(f))
        }
    }
    function clearClip() {
        deleteClipTemp()
        clipTextFile = ""
        clipLabel = ""
        clipPreview = ""
    }
    function pasteClipboard() {
        idle.restart()
        run("sh " + q(scriptDir + "/telefono.sh") + " pegar")
    }
    function pick() {
        picking = true
        run("kdialog --title IslaDrop --multiple --separate-output --getopenfilename \"$HOME\" 2>/dev/null")
    }
    readonly property string state_: host ? host.dropState : ""
    onState_Changed: if (sentTo !== "" && (state_ === "ok" || state_ === "fail")) { deleteClipTemp(); sent.restart() }
    Component.onDestruction: deleteClipTemp()
    function sendTo(d) {
        if (host) host.dropStart()
        sentTo = d.name
        if (win.clipTextFile !== "") {
            win.run("sh " + win.q(win.scriptDir + "/telefono.sh") + " enviar-texto " + win.q(d.id) + " " + win.q(d.name) + " " + win.q(win.clipTextFile))
        } else {
            win.run("sh " + win.q(win.scriptDir + "/telefono.sh") + " enviar " + win.q(d.id) + " " + win.q(d.name) + " " + win.files.map(win.q).join(" "))
        }
        handoff.restart()
    }
    // si KDE Connect ya muestra su progreso en la píldora, esta tarjeta le deja el sitio
    Timer { id: handoff; interval: 1400; onTriggered: if (win.host && win.host.dropJob && win.host.dropState === "sending") win.close() }

    // de dónde nace: la píldora; si la barra está escondida, baja desde el borde
    function locate() {
        var r = host ? host.pillSpot : Qt.rect(0, 0, 0, 0)
        var w = r.width > 0 ? r.width : 150, h = r.height > 0 ? r.height : 32
        var x = r.width > 0 ? r.x - Screen.virtualX : (Screen.width - w) / 2
        var y = r.width > 0 && !host.barHidden ? r.y - Screen.virtualY : -h - 4
        pill = Qt.rect(x - (Screen.width - width) / 2, y, w, h)
    }
    function show_(k) {
        repin()
        if (k === "send" && !open && host) host.sound("abrir")
        if (!open) locate()
        kind = k
        open = true
        if (k === "send") requestActivate()
        idle.restart()
    }
    function close() {
        if (!open) return
        // cerrar con archivos o portapapeles sin enviar es cancelar el envío
        if (kind === "send" && hasPayload && sentTo === "") { if (host) host.sound("fallo"); files = []; clearClip() }
        closing.restart(); open = false
    }
    property double openedAt: 0
    // suena cuando asoma la burbuja, sin pisar el sonido de apertura
    Timer { id: appear; onTriggered: if (win.open && win.kind === "send" && win.sentTo === "" && win.host) win.host.sound("aparece") }
    function send(urls) {
        if (!open || kind !== "send") { devices = []; openedAt = Date.now() }
        clearClip()
        files = urls; sentTo = ""; note = devices.length ? "" : "Buscando dispositivos…"
        show_("send")
        run("sh " + q(scriptDir + "/telefono.sh") + " lista")
    }

    // con la tarjeta abierta se sigue buscando: el equipo aparece en cuanto se conecta
    Timer { interval: 1800; repeat: true; running: win.open && win.kind === "send" && win.sentTo === ""; onTriggered: win.run("sh " + win.q(win.scriptDir + "/telefono.sh") + " lista") }

    // clic fuera: el temporizador se cierra con cualquier clic; IslaDrop solo al tocar el escritorio,
    // para poder arrastrar archivos desde una ventana sin que se cierre
    Window {
        id: outsideWin
        transientParent: null
        visible: win.open && !win.picking && (win.kind === "timer" || win.sentTo === "")
        color: "transparent"
        flags: Qt.FramelessWindowHint
        width: Screen.width; height: Screen.height
        LayerShell.Window.scope: "isla-fuera"
        LayerShell.Window.layer: win.kind === "timer" ? LayerShell.Window.LayerTop : LayerShell.Window.LayerBottom
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Component.onCompleted: if (win.host && win.host.pinScreen) win.host.pinScreen(outsideWin)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: win.close() }
    }

    Timer { id: sent; interval: 1700; onTriggered: win.close() }
    Timer { id: closing; interval: 480 }
    Timer {
        id: idle
        interval: win.kind === "timer" ? 6000 : 30000
        onTriggered: {
            if (hover.hovered || win.picking || (win.kind === "timer" && win.host && win.host.timerDone)) restart()
            else win.close()
        }
    }
    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (source.indexOf("kdialog ") === 0) {
                win.picking = false
                var sel = (data["stdout"] || "").trim()
                if (sel !== "") { win.clearClip(); win.files = sel.split("\n").map(win.toUrl); win.open = true; win.requestActivate(); idle.restart() }
                return
            }
            if (source.indexOf(" pegar ") > 0) {
                var pout = (data["stdout"] || "").trim()
                if (pout === "@sinclip|x11") { win.note = "Instala xclip (o xsel) para pegar con Ctrl+V."; return }
                if (pout === "@sinclip|wayland" || pout === "@sinclip") { win.note = "Instala wl-clipboard para pegar con Ctrl+V."; return }
                if (pout === "@secreto") { win.note = "Contenido protegido de gestor de contraseñas ignorado."; return }
                if (pout === "" || pout === "@vacio") { win.note = "El portapapeles está vacío."; return }
                var lines = pout.split("\n")
                var pastedFiles = []
                for (var i = 0; i < lines.length; i++) {
                    var ln = lines[i]
                    if (ln.indexOf("F|") === 0) pastedFiles.push(ln.slice(2))
                    else if (ln.indexOf("I|") === 0) {
                        var irest = ln.slice(2)
                        var isep = irest.indexOf("|")
                        var iurl = isep >= 0 ? irest.slice(0, isep) : irest
                        var ipath = isep >= 0 ? irest.slice(isep + 1) : ""
                        win.clearClip()
                        win.clipTempFile = ipath
                        win.files = [iurl]
                        win.clipLabel = "Imagen del portapapeles lista"
                        win.note = win.devices.length ? "" : win.note
                        idle.restart()
                        return
                    } else if (ln.indexOf("T|") === 0) {
                        var rest = ln.slice(2)
                        var sep = rest.indexOf("|")
                        var tpath = sep >= 0 ? rest.slice(0, sep) : rest
                        win.clearClip()
                        win.files = []
                        win.clipTextFile = tpath
                        win.clipTempFile = tpath
                        win.clipLabel = "Texto del portapapeles listo"
                        win.clipPreview = sep >= 0 ? rest.slice(sep + 1) : ""
                        win.note = win.devices.length ? "" : win.note
                        idle.restart()
                        return
                    }
                }
                if (pastedFiles.length > 0) {
                    win.clearClip()
                    win.files = pastedFiles
                    win.note = win.devices.length ? "" : win.note
                    idle.restart()
                }
                return
            }
            if (source.indexOf(" enviar ") > 0 || source.indexOf(" enviar-texto ") > 0) {
                if (win.host) win.host.dropQueued((data["stdout"] || "").indexOf("@ok") >= 0)
                return
            }
            if (source.indexOf(" lista ") < 0) return
            var out = (data["stdout"] || "").trim()
            if (out === "@falta") { win.note = "Instala KDE Connect para enviar archivos."; return }
            var found = out === "" ? [] : out.split("\n").map(function (l) { var i = l.indexOf(" "); return { id: l.slice(0, i), name: l.slice(i + 1) } })
            // solo se redibujan si cambia la lista
            if (JSON.stringify(found) !== JSON.stringify(win.devices)) {
                var known = win.devices.map(function (d) { return d.id })
                if (win.open && found.some(function (d) { return known.indexOf(d.id) < 0 })) {
                    appear.interval = Math.max(260, 500 - (Date.now() - win.openedAt)); appear.restart()
                }
                win.devices = found
            }
            win.note = win.devices.length ? "" : "No hay teléfonos conectados. Abre KDE Connect en el tuyo."
        }
    }

    component Boton: Rectangle {
        property string texto: ""
        property color tinta: win.ink
        signal pulsado()
        width: Math.max(34, et.implicitWidth + 26); height: 34; radius: 17
        color: Qt.alpha(win.ink, ma.containsMouse ? 0.24 : 0.12)
        scale: ma.pressed ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: 110 } }
        Text { id: et; anchors.centerIn: parent; text: parent.texto; color: parent.tinta; font.pixelSize: 13; font.weight: Font.DemiBold }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: { idle.restart(); parent.pulsado() } }
    }

    readonly property real cardW: 380
    readonly property real cardH: kind === "send" ? 330
                                  : 24 + Math.max(1, host ? host.timers.count : 1) * 62

    // el ancho va un poco por delante del alto, como el reproductor de la píldora
    property real mw: open ? 1 : 0
    Behavior on mw { NumberAnimation { duration: win.open ? 460 : 400; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
    property real mh: open ? 1 : 0
    Behavior on mh { NumberAnimation { duration: win.open ? 580 : 440; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
    function clamp(x) { return Math.max(0, Math.min(1, x)) }
    readonly property bool covering: visible && (open || mh > 0.14)
    onCoveringChanged: if (host) { host.islandCovering = covering; if (!covering) host.kickPill() }

    Rectangle {
        id: body
        property bool isGlass: true
        width: Math.max(32, win.pill.width + (win.cardW - win.pill.width) * win.mw)
        height: Math.max(29, win.pill.height + (win.cardH - win.pill.height) * win.mh)
        x: Math.round(Math.max(4, Math.min(win.width - width - 4, win.pill.x + win.pill.width / 2 - width / 2)))
        y: win.pill.y + (Math.max(6, win.pill.y) - win.pill.y) * win.clamp(win.mh * 2)
        radius: Math.min(height / 2, width / 2, 16 + 24 * win.clamp(win.mh))
        opacity: win.open ? 1 : win.clamp(win.mh / 0.14)
        color: Qt.alpha(Kirigami.Theme.backgroundColor, frost.ok ? 0.30 : 0.94)
        border.width: 1; border.color: Qt.alpha(win.ink, 0.12)
        clip: true
        // KWin repinta el desenfoque solo donde algo cambia y en IslaDrop dejaba una franja:
        // un velo invisible que cambia en cada fotograma le hace repintar la tarjeta entera
        Rectangle {
            id: veil
            property bool flip: false
            anchors.fill: parent; radius: body.radius
            visible: win.kind === "send"
            color: flip ? "#02000000" : "#01000000"
            FrameAnimation { running: win.visible && veil.visible; onTriggered: veil.flip = !veil.flip }
        }
        LiquidRimVivo { radius: body.radius; z: 5 }
        HoverHandler { id: hover }
        Behavior on height { enabled: win.open && win.mh > 0.99; NumberAnimation { duration: 310; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

        Item {
            width: win.cardW; height: win.cardH
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: win.clamp((win.mh - 0.45) / 0.45)
            scale: 0.86 + 0.14 * win.clamp(win.mw)
            transformOrigin: Item.Top

            // ---------- temporizadores ----------
            Column {
                visible: win.kind === "timer"
                x: 18; y: 12; width: parent.width - 36
                Repeater {
                    model: win.host ? win.host.timers : null
                    delegate: Item {
                        id: tm
                        required property int index
                        required property int total
                        required property double until
                        required property double rest
                        required property bool done
                        readonly property double ms: done ? 0 : (rest > 0 ? rest : Math.max(0, until - (win.host ? win.host.timerNow : 0)))
                        width: parent.width; height: 62
                        Text { x: 4; y: 4; text: tm.done ? "¡Tiempo!" : win.host.fmtTimer(tm.ms); color: "#ff9f0a"; font.pixelSize: 32; font.weight: Font.DemiBold }
                        Rectangle {
                            x: 4; y: 50; width: parent.width - 8; height: 4; radius: 2; color: Qt.alpha(win.ink, 0.14)
                            Rectangle { width: parent.width * Math.max(0, Math.min(1, tm.ms / (tm.total * 1000))); height: 4; radius: 2; color: "#ff9f0a" }
                        }
                        Row {
                            anchors.right: parent.right; y: 8; spacing: 8
                            Boton { visible: !tm.done; texto: tm.rest > 0 ? "Seguir" : "Pausa"; onPulsado: win.host.pauseTimer(tm.index) }
                            Boton { texto: "\u2715"; onPulsado: win.host.removeTimer(tm.index) }
                        }
                    }
                }
            }

            // ---------- IslaDrop ----------
            Item {
                id: dropView
                visible: win.kind === "send"
                anchors.fill: parent
                readonly property bool live: win.visible && win.kind === "send"

                Text { x: 20; y: 16; text: "IslaDrop"; color: win.ink; font.pixelSize: 17; font.weight: Font.Bold }
                Boton { anchors.right: parent.right; anchors.rightMargin: 14; y: 10; texto: "\u2715"; onPulsado: win.close() }

                // ondas buscando
                Item {
                    id: radar
                    anchors.horizontalCenter: parent.horizontalCenter; y: 46; width: 1; height: 130
                    Repeater {
                        model: 3
                        Rectangle {
                            id: wave
                            required property int index
                            property real t: 0
                            anchors.centerIn: parent
                            width: 40 + t * 190; height: width; radius: width / 2
                            color: "transparent"; border.width: 1.5; border.color: "#64d2ff"
                            opacity: (1 - t) * 0.7
                            SequentialAnimation on t {
                                running: dropView.live; loops: Animation.Infinite
                                PauseAnimation { duration: wave.index * 700 }
                                NumberAnimation { from: 0; to: 1; duration: 2100; easing.type: Easing.OutSine }
                                PauseAnimation { duration: (2 - wave.index) * 700 }
                            }
                        }
                    }
                }
                // equipos encontrados, en burbujas
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 70; spacing: 18
                    visible: win.sentTo === ""
                    Repeater {
                        model: win.devices.slice(0, 4)
                        delegate: Item {
                            id: peer
                            required property var modelData
                            required property int index
                            width: 72; height: 92
                            scale: 0
                            SequentialAnimation on scale {
                                PauseAnimation { duration: 260 + peer.index * 90 }
                                NumberAnimation { to: 1; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] }
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 62; height: 62; radius: 31
                                scale: over.pressed ? 0.9 : (over.containsMouse ? 1.1 : 1)
                                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } }
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "#5ee7ff" }
                                    GradientStop { position: 1; color: "#2f5bff" }
                                }
                                Text { anchors.centerIn: parent; text: peer.modelData.name.charAt(0).toUpperCase(); color: "white"; font.pixelSize: 24; font.weight: Font.Bold }
                                MouseArea {
                                    id: over; anchors.fill: parent; hoverEnabled: true
                                    onClicked: if (win.hasPayload) win.sendTo(peer.modelData); else win.pick()
                                }
                            }
                            Text { y: 68; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: peer.modelData.name; textFormat: Text.PlainText; color: win.ink; font.pixelSize: 11 }
                        }
                    }
                }
                Text {
                    visible: win.note !== "" && win.sentTo === ""
                    x: 30; y: 150; width: parent.width - 60; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                    text: win.note; color: Qt.alpha(win.ink, 0.75); font.pixelSize: 12
                }
                // enviando / enviado / no se pudo
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 78; spacing: 10
                    visible: win.sentTo !== ""
                    Rectangle {
                        id: badge
                        readonly property bool busy: win.state_ === "sending"
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 66; height: 66; radius: 33
                        color: busy ? "#0a84ff" : (win.state_ === "fail" ? "#ff453a" : "#30d158")
                        Behavior on color { ColorAnimation { duration: 220 } }
                        onBusyChanged: if (!busy) pop.restart()
                        NumberAnimation { id: pop; target: badge; property: "scale"; from: 0.6; to: 1; duration: 480; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] }
                        Text { anchors.centerIn: parent; text: badge.busy ? "\u2191" : (win.state_ === "fail" ? "\u2715" : "\u2713"); color: "white"; font.pixelSize: 34; font.weight: Font.Bold }
                        SequentialAnimation on opacity {
                            running: badge.busy && dropView.live; loops: Animation.Infinite
                            NumberAnimation { to: 0.55; duration: 460 }
                            NumberAnimation { to: 1; duration: 460 }
                            onRunningChanged: if (!running) badge.opacity = 1
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: win.state_ === "fail" ? "No se pudo enviar a " + win.sentTo : (win.state_ === "ok" ? "Enviado a " : "Enviando a ") + win.sentTo
                        color: win.ink; font.pixelSize: 13
                    }
                }
                // zona para soltar o elegir
                Rectangle {
                    x: 18; y: parent.height - 122; width: parent.width - 36; height: 104; radius: 24
                    color: zone.containsDrag ? "#402f8bff" : Qt.alpha(win.ink, pickMa.containsMouse ? 0.14 : 0.07)
                    scale: zone.containsDrag ? 1.04 : 1
                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } }
                    border.width: 1.5; border.color: zone.containsDrag ? "#64d2ff" : Qt.alpha(win.ink, 0.18)
                    Text {
                        anchors.centerIn: parent; anchors.verticalCenterOffset: -12
                        width: parent.width - 28; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: win.clipLabel !== "" ? win.clipLabel
                            : (win.files.length ? win.files.length + (win.files.length === 1 ? " archivo listo" : " archivos listos") : "Arrastra archivos aquí")
                        color: win.ink; font.pixelSize: 15; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.centerIn: parent; anchors.verticalCenterOffset: 14
                        width: parent.width - 28; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: win.hasPayload
                            ? (win.clipPreview !== "" ? "«" + win.clipPreview + "» · Toca un equipo" : "Toca un equipo para enviar")
                            : "o haz clic para elegirlos · Ctrl+V para pegar"
                        color: Qt.alpha(win.ink, 0.6); font.pixelSize: 12
                    }
                    MouseArea { id: pickMa; anchors.fill: parent; hoverEnabled: true; onClicked: win.pick() }
                    DropArea {
                        id: zone; anchors.fill: parent
                        onEntered: (drag) => drag.accepted = drag.hasUrls
                        onDropped: (drop) => { win.clearClip(); win.files = drop.urls.map(String); drop.accept(Qt.CopyAction); win.requestActivate(); idle.restart() }
                    }
                }
            }
        }
    }
    Frost { id: frost; target: win.contentItem; running: win.visible; interval: 16 }
}
