// Dock propio con cristal líquido. Son tres ventanas: la que se ve (deja pasar los clics), una zona
// invisible del tamaño justo del dock que recibe el ratón, y la del menú del clic derecho.
import QtQuick
import "turno.js" as Turno
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.layershell as LayerShell
import org.kde.taskmanager as TaskManager
import org.kde.plasma.plasma5support as P5Support

Window {
    id: dock
    property string scriptDir: ""
    property var targetScreen: null
    property var pinFn: null
    property var remapFn: null
    property bool _remapping: false
    property bool _sawPlaceholder: false

    property var prefs: ({})              // Ajustes de IslaUI
    readonly property real base: Math.round(Math.max(36, Math.min(prefs.dockTamano || 52, (Screen.width - 160) / Math.max(1, count) - gap)))
    readonly property real gap: 8
    readonly property real sep: 17            // hueco del separador antes de la papelera
    readonly property real zoomMax: prefs.dockZoom === undefined ? 0.55 : prefs.dockZoom
    readonly property real slabH: base + 20
    readonly property int count: rep.count + 2                      // buscar + apps + papelera
    readonly property real restW: count * base + (count - 1) * gap + sep
    readonly property real restX: (width - restW) / 2

    property bool enabledByUser: false
    property rect pillSpot: Qt.rect(0, 0, 0, 0)
    property string mediaApp: ""          // «pid|nombre|.desktop|nombre visible» de lo que suena
    signal sentToPill()
    property bool editing: false          // Plasma en modo de edición
    property bool loaded: false
    property bool trashFull: false

    width: Screen.width
    height: 190
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
    transientParent: null
    LayerShell.Window.scope: "dock"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: 0
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    readonly property bool _wantVisible: enabledByUser && !editing
    visible: false
    function syncVisible() {
        var want = _wantVisible && !_remapping && targetScreen !== null
        if (dock.visible !== want) dock.visible = want
        if (pad.visible !== want) pad.visible = want
    }
    on_WantVisibleChanged: syncVisible()
    function repinDock() {
        if (!targetScreen || !pinFn) return
        var need = _sawPlaceholder || (remapFn && (remapFn(dock, targetScreen) || remapFn(pad, targetScreen) || remapFn(menu, targetScreen)))
        _sawPlaceholder = false
        if (!need) {
            pinFn(dock, targetScreen)
            pinFn(pad, targetScreen)
            pinFn(menu, targetScreen)
            syncVisible()
            return
        }
        _remapping = true
        syncVisible()
        pinFn(dock, targetScreen)
        pinFn(pad, targetScreen)
        pinFn(menu, targetScreen)
        remapBackDockT.restart()
    }
    Timer { id: remapBackDockT; interval: 60; onTriggered: { dock._remapping = false; dock.syncVisible(); Qt.callLater(dock.publish) } }
    Timer { id: repinDockT; interval: 180; onTriggered: dock.repinDock() }
    Connections {
        target: Qt.application
        function onScreensChanged() {
            if (!dock.targetScreen) dock._sawPlaceholder = true
            repinDockT.restart()
        }
    }
    onTargetScreenChanged: {
        if (!targetScreen) _sawPlaceholder = true
        repinDockT.restart()
    }
    Component.onCompleted: {
        if (pinFn && targetScreen) { pinFn(dock, targetScreen); pinFn(pad, targetScreen); pinFn(menu, targetScreen) }
        syncVisible()
    }

    // ---- órdenes y estado guardado ----
    function q(t) { return "'" + String(t).replace(/'/g, "'\\''") + "'" }
    function script(args) { return "sh " + q(scriptDir + "/dock.sh") + " " + args }
    P5Support.DataSource {
        id: state
        engine: "executable"
        interval: 8000
        connectedSources: dock.scriptDir === "" ? [] : [dock.script("get")]
        onNewData: (source, data) => {
            var p = (data["stdout"] || "").split("\n")
            if (p.length < 3) return
            dock.trashFull = p[1] === "1"
            if (!dock.loaded) {
                tasks.launcherList = p[2].split(",").filter(function (s) { return s !== "" })
                dock.loaded = true
            }
            dock.enabledByUser = p[0] === "on"
        }
    }
    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
        property int n: 0
        function run(c) { connectSource(c + " # " + Turno.s("dock:68")) }
    }

    TaskManager.ActivityInfo { id: ai }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupApplications
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: false
        launchInPlace: true
        activity: ai.currentActivity
        filterByActivity: true
        onLauncherListChanged: if (dock.loaded) exec.run(dock.script("set " + dock.q(launcherList.join(","))))
    }
    readonly property var _dodgeScr: dock.targetScreen || dock.screen
    readonly property rect dodgeScreenRect: _dodgeScr && _dodgeScr.geometry !== undefined
        ? _dodgeScr.geometry
        : Qt.rect(_dodgeScr ? _dodgeScr.virtualX : Screen.virtualX,
                  _dodgeScr ? _dodgeScr.virtualY : Screen.virtualY,
                  _dodgeScr ? _dodgeScr.width : Screen.width,
                  _dodgeScr ? _dodgeScr.height : Screen.height)
    Loader { id: maxInfo; source: "Maximized.qml" }
    Binding {
        target: maxInfo.item
        when: maxInfo.item !== null
        property: "screenRect"
        value: dock.dodgeScreenRect
    }
    Binding {
        target: maxInfo.item
        when: maxInfo.item !== null
        property: "dodgeRect"
        value: Qt.rect(
            Math.round(dock.dodgeScreenRect.x + dock.restX - 10),
            Math.round(dock.dodgeScreenRect.y + dock.dodgeScreenRect.height - dock.slabH - 8),
            Math.round(dock.restW + 20),
            Math.round(dock.slabH + 8)
        )
    }
    readonly property bool maximized: maxInfo.item !== null && maxInfo.item.any

    // ---- mostrar / ocultar ----
    property bool hidden: false
    // ---- arrastrar para cambiar de lugar ----
    property int dragK: -1                    // hueco del icono que se arrastra (-1 = ninguno)
    function dragTo() {
        // hueco 0 = buscar; las apps ocupan del 1 al penúltimo
        var to = Math.max(1, Math.min(count - 2, Math.round((mx - restX - base / 2) / (base + gap))))
        if (to === dragK) return
        var from = dragK
        dragK = to                            // antes de mover: así los demás se apartan deslizándose
        tasks.move(from - 1, to - 1)
    }
    function dragEnd() {
        if (dragK < 0) return
        dragK = -1
        tasks.syncLaunchers()                 // guarda el nuevo orden
        Qt.callLater(publish)
    }
    readonly property bool inUse: hover.hovered || menu.open || dragK >= 0
    function sync() {
        if (!maximized || inUse) { hideT.stop(); if (hidden) showT.restart() }
        else { showT.stop(); if (!hidden) hideT.restart() }
    }
    onInUseChanged: sync()
    onMaximizedChanged: sync()
    Timer { id: showT; interval: dock.maximized ? 120 : 1; onTriggered: dock.hidden = false }
    Timer { id: hideT; interval: 500; onTriggered: dock.hidden = true }

    // ---- ampliación ----
    property real mx: -1000                   // cursor en coordenadas de pantalla
    property real zoom: hover.hovered && !hidden && !menu.open && dragK < 0 ? 1 : 0
    Behavior on zoom { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    // posiciones de todos los huecos: se calculan con el dock sin ampliar, así no se persigue a sí mismo
    readonly property var lay: {
        var n = count, s = [], x = [], extra = 0, k
        for (k = 0; k < n; k++) {
            var c = restX + k * (base + gap) + base / 2 + (k === n - 1 ? sep : 0)
            var d = (mx - c) / (base * 1.35)
            s.push(1 + zoom * zoomMax * Math.exp(-d * d))
            extra += base * (s[k] - 1)
        }
        var at = restX - extra / 2
        for (k = 0; k < n; k++) {
            if (k === n - 1) at += sep
            x.push(at + base * s[k] / 2)
            at += base * s[k] + gap
        }
        return { s: s, x: x, left: restX - extra / 2, w: restW + extra }
    }
    // el icono más cercano: entre dos iconos no se "pierde" la selección
    readonly property int pointed: {
        if (!hover.hovered || hidden || menu.open) return -1
        var best = -1, dist = 1e9
        for (var k = 0; k < count; k++) {
            var d = Math.abs(mx - lay.x[k])
            if (d < dist) { dist = d; best = k }
        }
        return best >= 0 && dist <= base * lay.s[best] / 2 + sep ? best : -1
    }
    property int tipK: 0            // no vuelve a 0 al salir: la etiqueta se apaga donde estaba
    onPointedChanged: if (pointed >= 0) tipK = pointed
    property string tip: ""

    // apps que están rebotando: nombre -> segundo en que empezaron
    property var boing: ({})
    property real clock: 0
    readonly property real hop: 0.56         // lo que dura un salto
    function startBounce(key) {
        if (key === "" || boing[key] !== undefined) return
        var b = Object.assign({}, boing); b[key] = clock; boing = b
    }
    function liftFor(key) {
        if (boing[key] === undefined) return 0
        var f = ((clock - boing[key]) / hop) % 1
        return base * 0.6 * 4 * f * (1 - f)          // sube frenando y cae acelerando
    }
    // se detiene al tocar el suelo, cuando la ventana ya apareció (o a los 12 s)
    function settle() {
        var b = Object.assign({}, boing), changed = false
        for (var key in b) {
            var t = clock - b[key], ready = false
            for (var i = 0; i < rep.count; i++) {
                var it = rep.itemAt(i)
                if (it && it.key === key && it.running && !it.starting) ready = true
            }
            var landed = Math.floor(t / hop) > Math.floor((t - 0.05) / hop)
            if (landed && ((ready && t > 3 * hop - 0.05) || t > 12)) { delete b[key]; changed = true }
        }
        if (changed) boing = b
    }
    FrameAnimation {
        running: Object.keys(dock.boing).length > 0
        onTriggered: { dock.clock += Math.min(frameTime, 0.04); dock.settle() }
    }

    component Slot: Item {
        id: slot
        property int k: 0
        property var source: ""
        property string label: ""
        property bool running: false
        property bool active: false
        property bool attention: false
        property bool starting: false
        property string key: ""
        property url art: ""             // dibujo propio en vez del icono del tema
        // el icono «recibe» la ventana que se minimiza (se infla y vuelve) y se hunde al soltarla
        property bool minimizada: false
        property bool listo: false
        property real salto: 1
        onMinimizadaChanged: if (listo) (minimizada ? recibir : soltar).restart()
        SequentialAnimation {
            id: recibir
            PauseAnimation { duration: 210 }      // lo que tarda la ventana en llegar
            NumberAnimation { target: slot; property: "salto"; to: 1.3; duration: 130; easing.type: Easing.OutCubic }
            NumberAnimation { target: slot; property: "salto"; to: 1; duration: 360; easing.type: Easing.OutBack; easing.overshoot: 2.6 }
        }
        SequentialAnimation {
            id: soltar
            NumberAnimation { target: slot; property: "salto"; to: 0.8; duration: 100; easing.type: Easing.OutCubic }
            NumberAnimation { target: slot; property: "salto"; to: 1; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2 }
        }
        readonly property real s: dock.lay.s[k] === undefined ? 1 : dock.lay.s[k]
        readonly property bool dragged: dock.dragK === k
        x: dragged ? dock.mx - width / 2 : (dock.lay.x[k] === undefined ? 0 : dock.lay.x[k]) - width / 2
        Behavior on x { enabled: dock.dragK >= 0 && !slot.dragged; NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        z: dragged ? 5 : 0
        scale: dragged ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: 140 } }
        width: dock.base * s
        height: dock.base * s
        y: content.height - 8 - 11 - height - lift
        readonly property real lift: dock.liftFor(key)
onStartingChanged: if (starting) dock.startBounce(key)
        Component.onCompleted: { if (starting) dock.startBounce(key); Qt.callLater(function () { if (slot) slot.listo = true }) }
        onAttentionChanged: if (attention) dock.startBounce(key)
        Kirigami.Icon {
            // tamaño fijo y escalado: el icono no se vuelve a generar en cada fotograma
            width: Math.round(dock.base * (1 + dock.zoomMax)); height: width
            anchors.centerIn: parent
            scale: slot.width / width * slot.salto
            smooth: true
            source: slot.source
            visible: String(slot.art) === ""
        }
        Image {
            anchors.fill: parent
            visible: String(slot.art) !== ""
            source: slot.art
            sourceSize: Qt.size(160, 160)
            scale: slot.salto
            smooth: true; mipmap: true
        }
        Rectangle {   // punto de "está abierta"
            visible: slot.running
            width: slot.active ? 10 : 4; height: 4; radius: 2
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height + 3 + slot.lift
            color: Qt.alpha(Kirigami.Theme.textColor, slot.active ? 0.95 : 0.7)
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        }
        onSChanged: if (dock.pointed === k) dock.tip = label
        Connections { target: dock; function onPointedChanged() { if (dock.pointed === slot.k) dock.tip = slot.label } }
    }

    Item {
        id: content
        width: dock.width
        height: dock.height
        y: dock.hidden ? dock.slabH + 30 : 0
        opacity: dock.hidden ? 0 : 1
        Behavior on y { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: dock.hidden ? [0.32, 0, 0.67, 0, 1, 1] : [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        Behavior on opacity { NumberAnimation { duration: 260 } }

        Rectangle {
            id: slab
            property bool isGlass: true
            x: dock.lay.left - 10
            width: dock.lay.w + 20
            height: dock.slabH
            y: content.height - 8 - height
            radius: 26
            color: Qt.alpha(Kirigami.Theme.backgroundColor, frost.ok ? (dock.prefs.dockCristal || 0.30) : 0.92)
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.14)
            LiquidRimVivo { radius: slab.radius }
        }

        Slot {
            k: 0
            label: "Buscar"
            source: "plasma-search"
        }
        Repeater {
            id: rep
            model: tasks
            delegate: Slot {
                required property var model
                required property int index
                k: index + 1
                source: model.decoration
                label: model.AppName || model.display || ""
                running: model.IsWindow === true || model.IsGroupParent === true
                active: model.IsActive === true
                attention: model.IsDemandingAttention === true
                starting: model.IsStartup === true
                key: model.AppId || model.AppName || ""
                minimizada: model.IsMinimized === true
            }
        }
        Rectangle {   // separador
            width: 1; height: dock.base * 0.8; y: slab.y + 9
            x: (dock.lay.x[dock.count - 1] || 0) - dock.base * (dock.lay.s[dock.count - 1] || 1) / 2 - (dock.sep + dock.gap) / 2
            color: Qt.alpha(Kirigami.Theme.textColor, 0.22)
        }
        Slot {
            k: dock.count - 1
            label: "Papelera"
            art: dock.trashSvg(dock.trashFull)
        }

        Rectangle {   // nombre de la app señalada
            id: tipBox
            property bool isGlass: true
            visible: opacity > 0.01
            opacity: dock.pointed >= 0 && dock.dragK < 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            width: Math.min(280, tipText.implicitWidth + 24); height: 28; radius: 14
            x: Math.max(8, Math.min(content.width - width - 8, (dock.lay.x[dock.tipK] || 0) - width / 2))
            y: content.height - 8 - 11 - dock.base * (1 + dock.zoomMax) - height - 8
            color: Qt.alpha(Kirigami.Theme.backgroundColor, frost.ok ? 0.55 : 0.95)
            LiquidRim { radius: 14 }
            Text {
                id: tipText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, 256)
                elide: Text.ElideRight
                text: dock.tip
                color: Kirigami.Theme.textColor
                font.pixelSize: 13; font.weight: Font.Medium
            }
        }
    }
    Frost { id: frost; target: content; running: dock.visible; interval: dock.inUse || dock.zoom > 0 || moving.running ? 16 : 80 }
    Timer { id: moving; interval: 600 }
    onHiddenChanged: moving.restart()

    // ---- papelera: cesto de vidrio esmerilado con estrías; con papeles si tiene algo ----
    function trashSvg(full) {
        var g = function (id, stops, x2, y2) {
            return "<linearGradient id='" + id + "' x1='0' y1='0' x2='" + x2 + "' y2='" + y2 + "'>" + stops.map(function (s) {
                return "<stop offset='" + s[0] + "' stop-color='" + s[1] + "' stop-opacity='" + s[2] + "'/>" }).join("") + "</linearGradient>"
        }
        var v = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100' width='160' height='160'><defs>"
            + g("body", [[0, "#aeb4bd", 0.92], [0.18, "#f4f6f9", 0.88], [0.5, "#d5dae1", 0.76], [0.82, "#eef1f5", 0.88], [1, "#9ba2ac", 0.94]], 1, 0)
            + g("foot", [[0, "#ffffff", 0], [1, "#59606c", 0.35]], 0, 1)
            + g("rim", [[0, "#ffffff", 1], [0.5, "#cdd2d9", 1], [1, "#8f96a1", 1]], 0, 1)
            + g("in", [[0, "#636a76", 0.95], [1, "#aab0ba", 0.9]], 0, 1)
            + "</defs>"
        var shape = "M14 20 L22.5 87 Q23.5 95 50 95 Q76.5 95 77.5 87 L86 20 Z"
        v += "<ellipse cx='50' cy='20' rx='36' ry='10' fill='url(#in)'/>"
        if (full)
            v += "<g stroke='#aeb3bb' stroke-width='1' stroke-linejoin='round'>"
               + "<path fill='#e9ebee' d='M22 22 L27 9 L39 5 L49 13 L46 27 L30 28 Z'/>"
               + "<path fill='#ffffff' d='M42 20 L50 4 L64 7 L71 17 L63 28 L47 28 Z'/>"
               + "<path fill='#dfe2e7' d='M61 21 L70 11 L80 16 L78 27 L66 28 Z'/>"
               + "<path fill='none' d='M27 9 L36 17 L49 13 M50 4 L56 16 L71 17 M70 11 L70 22'/></g>"
        v += "<path d='" + shape + "' fill='url(#body)'/><path d='" + shape + "' fill='url(#foot)'/>"
        for (var i = 1; i < 8; i++) {
            var x0 = 14 + i * 9, x1 = 22.5 + i * 6.875
            v += "<path d='M" + x0 + " 31 L" + x1 + " 86' stroke='#7d8591' stroke-opacity='0.42' stroke-width='2.6' stroke-linecap='round'/>"
               + "<path d='M" + (x0 + 2) + " 31 L" + (x1 + 1.6) + " 86' stroke='#ffffff' stroke-opacity='0.85' stroke-width='1.2' stroke-linecap='round'/>"
        }
        v += "<path d='M14 20 A36 10 0 0 0 86 20' fill='none' stroke='url(#rim)' stroke-width='5'/>"
           + "<path d='M14 20 A36 10 0 0 1 86 20' fill='none' stroke='#e4e7ec' stroke-width='" + (full ? 1.5 : 4) + "'/>"
           + "<path d='M17 23.5 A34 8.5 0 0 0 83 23.5' fill='none' stroke='#ffffff' stroke-opacity='0.9' stroke-width='1'/></svg>"
        return "data:image/svg+xml;utf8," + encodeURIComponent(v)
    }

    // ---- al minimizar, cada ventana se va a su icono ----
    // Plasma no usa el rectángulo que se le pasa, sino la posición y el tamaño del elemento que lo
    // acompaña. Por eso hay un marcador invisible sobre cada icono; no se mueve al ampliar ni al ocultar
    Item {
        parent: dock.contentItem
        Repeater {
            id: spots
            model: rep.count
            delegate: Item {
                required property int index
                x: Math.round(dock.restX + (index + 1) * (dock.base + dock.gap))
                y: Math.round(dock.height - 19 - dock.base)
                width: Math.round(dock.base)
                height: width
            }
        }
    }
    // El destino de la app que suena es la píldora. KWin guarda un destino por ventana y por panel,
    // así que se publica desde el dock mismo (en sus coordenadas, hacia arriba) y reemplaza al del icono
    Item {
        parent: dock.contentItem
        Item {
            id: pillMark
            x: Math.round(dock.pillSpot.x - Screen.virtualX)
            y: Math.round(dock.pillSpot.y - (Screen.virtualY + Screen.height - dock.height))
            width: Math.round(dock.pillSpot.width)
            height: Math.round(dock.pillSpot.height)
        }
    }
    function simple(t) { return String(t || "").toLowerCase().replace(/^applications:/, "").replace(/\.desktop$/, "") }
    function isMedia(idx) {
        if (mediaApp === "" || pillSpot.width <= 0) return false
        var f = mediaApp.split("|")
        var pid = tasks.data(idx, TaskManager.AbstractTasksModel.AppPid)
        if (f[0] && pid && String(pid) === f[0]) return true
        var mine = [simple(tasks.data(idx, TaskManager.AbstractTasksModel.AppId)),
                    simple(tasks.data(idx, TaskManager.AbstractTasksModel.AppName))]
        for (var i = 1; i < Math.min(4, f.length); i++) {
            var w = simple(f[i])
            if (w === "") continue
            for (var j = 0; j < mine.length; j++)
                if (mine[j] !== "" && (mine[j] === w || mine[j].split(".").pop() === w.split(".").pop())) return true
        }
        return false
    }
    // rebota la píldora justo cuando la ventana termina de entrar
    property bool mediaWasMin: false
    function mediaMinimized() {
        for (var i = 0; i < rep.count; i++) {
            var idx = tasks.makeModelIndex(i), n = tasks.rowCount(idx)
            for (var j = n ? 0 : -1; j < n; j++) {
                var w = j < 0 ? idx : tasks.makeModelIndex(i, j)
                if (isMedia(w) && tasks.data(w, TaskManager.AbstractTasksModel.IsMinimized) === true) return true
            }
        }
        return false
    }
    function checkMin() {
        var now = mediaMinimized()
        if (now && !mediaWasMin) arrive.restart()
        mediaWasMin = now
    }
    Timer { id: arrive; interval: 220; onTriggered: dock.sentToPill() }
    // al cambiar de reproductor no se rebota por una ventana que ya estaba minimizada
    onMediaAppChanged: { mediaWasMin = mediaMinimized(); Qt.callLater(publish) }
    onPillSpotChanged: Qt.callLater(publish)

    // doble clic en la píldora: el reproductor vuelve a salir de ella
    function openMedia() {
        var found = null
        for (var i = 0; i < rep.count; i++) {
            var idx = tasks.makeModelIndex(i), n = tasks.rowCount(idx)
            for (var j = n ? 0 : -1; j < n; j++) {
                var w = j < 0 ? idx : tasks.makeModelIndex(i, j)
                if (tasks.data(w, TaskManager.AbstractTasksModel.IsWindow) !== true || !isMedia(w)) continue
                if (tasks.data(w, TaskManager.AbstractTasksModel.IsMinimized) === true) { publish(); tasks.requestActivate(w); return }
                if (!found) found = w
            }
        }
        if (found) { publish(); tasks.requestActivate(found); return }
        // sin ventana (guardado en la bandeja): se le pide que se muestre
        var service = mediaApp.split("|")[4]
        if (service) exec.run("busctl --user call " + q("org.mpris.MediaPlayer2." + service) + " /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 Raise")
    }

    function publish() {
        if (!dock.visible) return
        var sent = [], missing = 0
        try {
            for (var i = 0; i < rep.count; i++) {
                var spot = spots.itemAt(i), t = rep.itemAt(i)
                if (!spot) { missing++; continue }
                var r = Qt.rect(spot.x, spot.y, spot.width, spot.height)
                var idx = tasks.makeModelIndex(i)
                var to = isMedia(idx) ? pillMark : spot
                tasks.requestPublishDelegateGeometry(idx, r, to)
                for (var j = 0, n = tasks.rowCount(idx); j < n; j++) {     // ventanas agrupadas
                    var w = tasks.makeModelIndex(i, j)
                    tasks.requestPublishDelegateGeometry(w, r, isMedia(w) ? pillMark : spot)
                }
                if (t && t.running) sent.push(t.key + "@" + spot.x + "," + spot.y + " " + spot.width)
            }
        } catch (e) { console.warn("DynamicIsland dock: " + e) }
    }
    onRestXChanged: Qt.callLater(publish)
    onVisibleChanged: Qt.callLater(publish)
    Connections {
        target: tasks
        function onRowsInserted() { Qt.callLater(dock.publish) }
        function onRowsMoved() { Qt.callLater(dock.publish) }
        function onRowsRemoved() { Qt.callLater(dock.publish) }
        function onDataChanged() { Qt.callLater(dock.checkMin) }
    }
    // repaso por si una ventana nueva se unió a un grupo o KWin se reinició
    Timer { interval: 1500; repeat: true; running: dock.visible; onTriggered: dock.publish() }

    // ---- acciones ----
    function activate(k, item) {
        if (k === 0) { exec.run("busctl --user call org.kde.krunner /App org.kde.krunner.App toggleDisplay"); return }
        if (k === count - 1) { exec.run("setsid -f dolphin trash:/ >/dev/null 2>&1"); return }
        var t = rep.itemAt(k - 1)
        if (!t) return
        var m = t.model, idx = tasks.makeModelIndex(k - 1)
        if (m.IsGroupParent === true) {            // varias ventanas: se van alternando
            var n = tasks.rowCount(idx), cur = -1
            for (var i = 0; i < n; i++)
                if (tasks.data(tasks.makeModelIndex(k - 1, i), TaskManager.AbstractTasksModel.IsActive) === true) cur = i
            tasks.requestActivate(tasks.makeModelIndex(k - 1, (cur + 1) % Math.max(1, n)))
        } else if (m.IsLauncher === true) {
            startBounce(t.key); tasks.requestActivate(idx)
        } else if (m.IsActive === true && m.IsMinimized !== true) {
            publish(); tasks.requestToggleMinimized(idx)
        } else tasks.requestActivate(idx)
    }
    function menuFor(k) {
        var rows = []
        if (k === 0) return rows
        if (k === count - 1) return [{ id: "open", label: "Abrir" }, { id: "empty", label: "Vaciar papelera" }]
        var t = rep.itemAt(k - 1)
        if (!t) return rows
        var m = t.model, url = m.LauncherUrlWithoutIcon
        var pinned = tasks.launcherPosition(url) !== -1
        // Keep y OneNote se abren en el navegador: desde aquí se vuelve a elegir
        if (String(url).indexOf("org.islaui.notas") >= 0) rows.push({ id: "notas", label: "Cambiar app de notas…" })
        // sigue sonando con la ventana cerrada: desde aquí se cierra del todo
        if (String(url).indexOf("org.islaui.musica") >= 0) rows.push({ id: "musica", label: "Salir de Música" })
        if (m.IsLauncher === true) rows.push({ id: "open", label: "Abrir" })
        else if (m.CanLaunchNewInstance === true) rows.push({ id: "new", label: "Nueva ventana" })
        rows.push(pinned ? { id: "unpin", label: "Quitar del Dock" } : { id: "pin", label: "Mantener en el Dock" })
        if (pinned && k > 1) rows.push({ id: "left", label: "Mover a la izquierda" })
        if (pinned && k < count - 2) rows.push({ id: "right", label: "Mover a la derecha" })
        if (m.IsLauncher !== true) rows.push({ id: "close", label: m.IsGroupParent === true ? "Cerrar todas" : "Cerrar" })
        return rows
    }
    function doMenu(id, k) {
        if (k === count - 1) {
            if (id === "open") activate(k)
            else exec.run("ktrash6 --empty")
            return
        }
        var t = rep.itemAt(k - 1)
        if (!t) return
        var m = t.model, idx = tasks.makeModelIndex(k - 1), url = m.LauncherUrlWithoutIcon
        if (id === "open") activate(k)
        else if (id === "notas") exec.run("setsid -f sh " + q(scriptDir + "/notas.sh") + " abrir elegir >/dev/null 2>&1")
        else if (id === "musica") exec.run("busctl --user call org.mpris.MediaPlayer2.islaui_musica /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 Quit >/dev/null 2>&1")
        else if (id === "new") { startBounce(t.key); tasks.requestNewInstance(idx) }
        else if (id === "pin") tasks.requestAddLauncher(url)
        else if (id === "unpin") tasks.requestRemoveLauncher(url)
        else if (id === "close") tasks.requestClose(idx)
        else if (id === "left" || id === "right") {
            tasks.move(k - 1, k - 1 + (id === "left" ? -1 : 1))
            tasks.syncLaunchers()
        }
    }

    // ---- zona que recibe el ratón: oculto es una franja de 2 px pegada al borde ----
    Window {
        id: pad
        transientParent: null
        visible: false
        color: "transparent"
        flags: Qt.FramelessWindowHint
        width: Math.min(Screen.width, Math.round(dock.restW + 120))
        height: dock.hidden ? 2 : Math.round(hover.hovered ? dock.base * (1 + dock.zoomMax) + 26 : dock.slabH + 8)
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: LayerShell.Window.AnchorBottom
        LayerShell.Window.exclusionZone: 0
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Component.onCompleted: if (dock.pinFn) dock.pinFn(pad, dock.targetScreen)
        Item {
            anchors.fill: parent
            HoverHandler {
                id: hover
                onPointChanged: if (hovered) dock.mx = point.position.x + Math.round((dock.width - pad.width) / 2)
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: dock.dragK >= 0 ? Qt.ClosedHandCursor : (dock.pointed >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor)
                property int downK: -1
                property real downX: 0
                property bool moved: false
                onPressed: (e) => {
                    moved = false; downX = e.x
                    // solo las apps: buscar y papelera se quedan en los extremos
                    downK = e.button === Qt.LeftButton && dock.pointed > 0 && dock.pointed < dock.count - 1 ? dock.pointed : -1
                }
                onPositionChanged: (e) => {
                    if (!pressed || downK < 0) return
                    dock.mx = e.x + Math.round((dock.width - pad.width) / 2)
                    if (!moved && Math.abs(e.x - downX) > 8) { moved = true; dock.dragK = downK }
                    if (moved) dock.dragTo()
                }
                onReleased: dock.dragEnd()
                onCanceled: dock.dragEnd()
                onClicked: (e) => {
                    var k = dock.pointed
                    if (moved || k < 0) return
                    if (e.button === Qt.RightButton) menu.show(k)
                    else if (e.button === Qt.MiddleButton && k > 0 && k < dock.count - 1) { dock.startBounce(rep.itemAt(k - 1).key); tasks.requestNewInstance(tasks.makeModelIndex(k - 1)) }
                    else dock.activate(k)
                }
            }
        }
    }

    // ---- menú del clic derecho (pantalla completa: un clic fuera lo cierra) ----
    Window {
        id: menu
        transientParent: null
        property bool open: false
        property int k: -1
        property real cx: 0
        property var rows: []
        visible: open || closeT.running
        color: "transparent"
        flags: Qt.FramelessWindowHint
        width: Screen.width
        height: Screen.height
        LayerShell.Window.scope: "dock"
        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: 0
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        Component.onCompleted: if (dock.pinFn) dock.pinFn(menu, dock.targetScreen)
        function show(slot) {
            var r = dock.menuFor(slot)
            if (r.length === 0) return
            if (dock.pinFn && dock.targetScreen) dock.pinFn(menu, dock.targetScreen)
            k = slot; cx = dock.lay.x[slot]; rows = r; open = true
        }
        function close() { if (open) { closeT.restart(); open = false } }
        Timer { id: closeT; interval: 220 }
        Item {
            id: menuRoot
            anchors.fill: parent
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: menu.close() }
            Rectangle {
                id: card
                property bool isGlass: true
                width: 220
                height: list.implicitHeight + 12
                x: Math.max(8, Math.min(menu.width - width - 8, menu.cx - width / 2))
                y: menu.height - 8 - dock.slabH - 10 - height
                radius: 18
                color: Qt.alpha(Kirigami.Theme.backgroundColor, menuFrost.ok ? 0.45 : 0.95)
                Cascade { id: mc; on: menu.open }
                opacity: mc.alpha
                transform: Scale { origin.x: menu.cx - card.x; origin.y: card.height; xScale: mc.size; yScale: xScale }
                LiquidRim { radius: card.radius }
                Column {
                    id: list
                    x: 6; y: 6; width: parent.width - 12
                    Repeater {
                        model: menu.rows
                        delegate: Rectangle {
                            required property var modelData
                            width: list.width; height: 30; radius: 11
                            color: rm.containsMouse ? Kirigami.Theme.highlightColor : "transparent"
                            Text {
                                x: 10; anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: rm.containsMouse ? "white" : Kirigami.Theme.textColor
                                font.pixelSize: 13
                            }
                            MouseArea {
                                id: rm
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: { dock.doMenu(modelData.id, menu.k); menu.close() }
                            }
                        }
                    }
                }
            }
        }
        Frost { id: menuFrost; target: menuRoot; running: menu.visible; interval: 16 }
    }
}
