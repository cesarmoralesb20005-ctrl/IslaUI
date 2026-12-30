import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasma5support as P5Support
import org.kde.notificationmanager as NotificationManager
import org.kde.kirigami as Kirigami

Item {
    id: cc
    property var host

    readonly property color fg: Kirigami.Theme.textColor
    // Sin ventana detrás, cada control lleva su propio cristal (casi opaco: un plasmoide no puede desenfocar pieza por pieza)
    property bool frost: false   // true si el complemento de desenfoque está instalado: cristal más transparente
    function glass(a, t) { return Qt.tint(Qt.alpha(Kirigami.Theme.backgroundColor, frost ? a * 0.34 : a), Qt.alpha(Kirigami.Theme.textColor, t)) }
    readonly property string scriptDir: Qt.resolvedUrl("../scripts").toString().replace("file://", "")
    readonly property string scriptPath: scriptDir + "/status.sh"
    readonly property bool darkTheme: Kirigami.Theme.backgroundColor.hslLightness < 0.5

    // Geometría: cuadrícula de 4 columnas (celda = (ancho - márgenes - 3 huecos) / 4)
    readonly property real baseW: 352
    readonly property real pad: 12
    readonly property real gap: 10
    readonly property real cell: (baseW - 2 * pad - 3 * gap) / 4
    readonly property real headerH: 30
    readonly property int gridRowsVisible: Screen.height >= 1000 ? 8 : (Screen.height >= 890 ? 7 : (Screen.height >= 820 ? 6 : 5))     // cabe a escala 1:1 también en 1366×768
    // si hay una fila de más, se muestra quitándole alto a las notificaciones (al editar se desplaza)
    // sin luz de teclado, la fila que quedaría vacía al final la aprovechan las notificaciones
    readonly property real extraH: editing ? 0 : gridRows > gridRowsVisible ? cell + gap
                                 : (kbdLeido && kbdMax <= 0 ? (gridRows - gridRowsVisible) * (cell + gap) : 0)
    readonly property real gridViewH: gridRowsVisible * cell + (gridRowsVisible - 1) * gap + extraH
    // en pantallas bajas la caja de notificaciones es más corta
    readonly property real notifFull: 12 + 20 + 6 + (Screen.height < 850 ? 72 : 120) + 12
    readonly property real notifH: Math.max(44, notifFull - extraH)
    // Altura CONSTANTE: el diálogo nunca cambia de tamaño tras abrirse (Wi-Fi y Bluetooth son páginas dentro del mismo espacio)
    readonly property real fixedHeight: pad + headerH + gap + (gridRowsVisible * cell + (gridRowsVisible - 1) * gap) + gap + notifFull + pad
    readonly property int txtRender: Screen.devicePixelRatio <= 1.05 ? Text.NativeRendering : Text.QtRendering

    // Estado del sistema
    property bool wifiHw: host ? host.stWifiHw === true : false
    property bool wifiOn: false
    property string ssid: ""
    property bool ethHw: host ? host.stEthHw === true : false
    property bool ethConn: host ? host.stEthConn === true : false
    property string ethDev: host ? (host.stEthDev || "") : ""
    property string ethName: host ? (host.stEthName || "") : ""
    property string netPrimary: host ? (host.stNetPrimary || "wifi") : "wifi"
    property var ethDevs: []
    property string ethBusyDev: ""
    property bool ethBusyTarget: false
    ListModel { id: ethModel }
    property bool btOn: false
    property int btCount: 0
    property string btNames: ""
    property real volume: 0
    property bool muted: false
    property int brightness: -1
    property int kbdLevel: 0         // luz del teclado: nivel actual y máximo (0 = no hay)
    property int kbdMax: 0
    property bool kbdLeido: false    // ya se sabe si este equipo la tiene
    property bool kbdDrag: false
    property int batt: -1
    property string battStatus: ""
    property bool caff: false
    property string profile: ""
    property bool volDrag: false
    property bool briDrag: false

    readonly property bool hasMedia: host ? (host.mStatus === "Playing" || host.mStatus === "Paused") : false
    readonly property bool playing: host ? host.mStatus === "Playing" : false
    readonly property bool dnd: host ? host.dnd === true : false
    readonly property bool charging: battStatus === "Charging"

    // ---------- Reproductor grande ----------
    readonly property string artSrc: host ? host.artSource : ""
    readonly property string mTitle: host ? host.mTitle : ""
    readonly property string mArtist: host ? host.mArtist : ""
    property real bigVol: host && host.bigVol !== undefined ? host.bigVol : 0.5
    property real pprog: page === "player" ? 1 : 0
    Behavior on pprog { NumberAnimation { duration: page === "player" ? 1000 : 260; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
    function pst(d) { return Math.max(0, Math.min(1, (pprog - d) / 0.45)) }
    function svg(n, col) { return host && host.osdSvg ? host.osdSvg(n, col) : "" }
    onHasMediaChanged: if (!hasMedia && page === "player") page = "main"

    // Interfaz
    property bool editing: false
    property bool settled: false
    onEditingChanged: if (!editing) gridFlick.contentY = 0
    Timer { id: settle; interval: 60; onTriggered: cc.settled = true }
    property bool dragging: false
    property string page: "main"      // main | wifi | bt | tray
    property int trayOpen: -1

    implicitWidth: baseW
    implicitHeight: fixedHeight

    // Al cerrar el centro de control se sale del modo edición y de las páginas
    Connections {
        target: cc.host
        function onCcOpenChanged() {
            if (cc.host && !cc.host.ccOpen) resetT.restart()
            else {
                resetT.stop()
                if (cc.host) {
                    cc.wifiHw = cc.host.stWifiHw === true
                    cc.ethHw = cc.host.stEthHw === true
                    cc.ethConn = cc.host.stEthConn === true
                    if (cc.host.stEthDev) cc.ethDev = cc.host.stEthDev
                    cc.ethName = cc.host.stEthName || ""
                    if (cc.host.stNetPrimary) cc.netPrimary = cc.host.stNetPrimary
                }
            }
        }
    }
    // se vuelve a la página principal cuando termina la animación de salida
    Timer { id: resetT; interval: 260; onTriggered: { cc.editing = false; cc.page = "main" } }

    // ---------- Utilidades ----------
    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }
    function run(c) { runner.connectSource(c.indexOf("playerctl ") === 0 && cc.host ? cc.host.pc + c.slice(10) : c) }
    function closeCC() { if (host) host.ccOpen = false }
    function shq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }

    // Ejecuta una orden y devuelve su salida y código de salida
    property var cbs: ({})
    P5Support.DataSource {
        id: execr
        engine: "executable"
        onNewData: (source, data) => {
            var f = cc.cbs[source]
            delete cc.cbs[source]
            disconnectSource(source)
            if (f) f(data["stdout"] || "", data["stderr"] || "", data["exit code"])
        }
    }
    function sh(cmd, cb) {
        if (cb) cbs[cmd] = cb
        execr.connectSource(cmd)
    }

    function ago(d) {
        if (!d) return ""
        var m = Math.floor((Date.now() - d.getTime()) / 60000)
        if (m < 1) return "ahora"
        if (m < 60) return "hace " + m + " min"
        var h = Math.floor(m / 60)
        if (h < 24) return "hace " + h + " h"
        return "hace " + Math.floor(h / 24) + " d"
    }

    // ---------- Sondeo del estado (solo con el popup abierto) ----------
    P5Support.DataSource {
        engine: "executable"
        interval: 3000
        connectedSources: (cc.host && cc.host.ccOpen) ? ["sh \"" + cc.scriptPath + "\""] : []
        onNewData: (source, data) => cc.parse(data["stdout"] || "")
    }
    function parse(out) {
        var m = {}
        out.split("\n").forEach(function (l) {
            var i = l.indexOf("=")
            if (i > 0) m[l.substring(0, i)] = l.substring(i + 1).trim()
        })
        wifiHw = m.whw === "1"
        wifiOn = wifiHw && m.wifi === "enabled"
        ssid = m.ssid || ""
        ethHw = m.ehw === "1"
        ethConn = m.est === "connected"
        ethDev = m.eth || ""
        ethName = m.ename || ""
        if (m.netprimary) netPrimary = m.netprimary
        btOn = parseInt(m.bt) > 0
        btCount = parseInt(m.btn) || 0
        btNames = m.btnames || ""
        var v = m.vol || ""
        var mm = v.match(/([0-9.]+)/)
        if (mm && !volDrag) volume = Math.min(1, parseFloat(mm[1]))
        muted = v.indexOf("MUTED") !== -1
        if (m.bri !== undefined && m.bri !== "") {
            if (!briDrag) brightness = parseInt(m.bri)
        } else {
            brightness = -1
        }
        var kb = (m.kbd || "").split("/")
        kbdMax = parseInt(kb[1]) || 0
        if (!kbdDrag) kbdLevel = parseInt(kb[0]) || 0
        kbdLeido = true
        batt = (m.bat !== undefined && m.bat !== "") ? parseInt(m.bat) : -1
        battStatus = m.bats || ""
        caff = m.caff === "1"
        profile = m.prof || ""
    }

    // ---------- Control con limitación de frecuencia ----------
    property real pendingVol: -1
    property real pendingBri: -1
    Timer {
        id: volTimer
        interval: 90
        onTriggered: {
            if (cc.pendingVol >= 0) {
                cc.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + cc.pendingVol.toFixed(2))
                cc.pendingVol = -1
            }
        }
    }
    Timer {
        id: briTimer
        interval: 120
        onTriggered: {
            if (cc.pendingBri >= 0) {
                cc.run("brightnessctl -q set " + Math.max(1, Math.round(cc.pendingBri * 100)) + "%")
                cc.pendingBri = -1
            }
        }
    }

    function setKbd(n) {
        if (kbdMax <= 0) return
        kbdLevel = Math.max(0, Math.min(kbdMax, n))
        run("brightnessctl -q -d \"$(ls /sys/class/leds | grep -m1 kbd_backlight)\" set " + kbdLevel)
    }

    // ---------- Historial de notificaciones ----------
    NotificationManager.Notifications {
        id: hist
        showExpired: true
        showDismissed: true
        showJobs: false
        groupMode: NotificationManager.Notifications.GroupDisabled
    }

    // =====================================================
    //           CUADRÍCULA PERSONALIZABLE (catálogo)
    // =====================================================
    // w x h = celdas que ocupa; g = icono; label = nombre al añadirlo
    readonly property var catalog: ({
        "wifi":        { w: 2, h: 1, g: "wifi",        label: "Wi-Fi" },
        "bluetooth":   { w: 2, h: 1, g: "bluetooth",   label: "Bluetooth" },
        "media":       { w: 2, h: 2, g: "play",        label: "Reproducción" },
        "battery":     { w: 2, h: 1, g: "battery",     label: "Batería" },
        "dnd":         { w: 2, h: 1, g: "moon",        label: "No molestar" },
        "stage":       { w: 1, h: 1, g: "stage",       label: "IslaStage" },
        "isladrop":    { w: 1, h: 1, g: "isladrop",    label: "IslaDrop" },
        "profile":     { w: 2, h: 1, g: "bolt",        label: "Perfil de energía" },
        "brightness":  { w: 4, h: 1, g: "sun",         label: "Pantalla" },
        "volume":      { w: 4, h: 1, g: "speakerHigh", label: "Sonido" },
        "kbdlight":    { w: 4, h: 1, g: "keyboard",    label: "Brillo del teclado" },
        "settings":    { w: 1, h: 1, g: "sliders",     label: "Ajustes" },
        "screenshot":  { w: 1, h: 1, g: "camera",      label: "Captura" },
        "lock":        { w: 1, h: 1, g: "lock",        label: "Bloquear" },
        "power":       { w: 1, h: 1, g: "power",       label: "Apagar" },
        "airplane":    { w: 1, h: 1, g: "plane",       label: "Modo avión" },
        "caffeine":    { w: 1, h: 1, g: "coffee",      label: "Mantener activa" },
        "theme":       { w: 1, h: 1, g: "contrast",    label: "Tema oscuro" },
        "files":       { w: 1, h: 1, g: "folder",      label: "Archivos" },
        "terminal":    { w: 1, h: 1, g: "terminal",    label: "Terminal" },
        "calculator":  { w: 1, h: 1, g: "calculator",  label: "Calculadora" }
    })
    readonly property var defaultTiles: ["wifi", "media", "bluetooth", "battery", "settings", "screenshot",
                                          "lock", "power", "dnd", "stage", "isladrop", "brightness", "volume", "kbdlight"]

    ListModel { id: tiles }
    property var slots: ({})        // id -> {c, r, w, h}
    property int gridRows: 1
    property var availIds: []       // controles que no están en la cuadrícula

    function setTiles(list) {
        tiles.clear()
        var seen = {}
        list.forEach(function (id) {
            if (catalog[id] !== undefined && !seen[id]) { seen[id] = true; tiles.append({ "tid": id }) }
        })
        relayout()
    }
    function tileIds() {
        var a = []
        for (var i = 0; i < tiles.count; i++) a.push(tiles.get(i).tid)
        return a
    }
    // sin luz de teclado su control no ocupa sitio (se conserva en tu lista por si la hay en otro arranque)
    function hay(id) { return id !== "kbdlight" || kbdMax > 0 }
    onKbdMaxChanged: relayout()
    // Coloca cada control en el primer hueco libre (de izquierda a derecha, de arriba a abajo)
    function relayout() {
        var occ = []
        function isFree(r, c, w, h) {
            for (var i = 0; i < h; i++)
                for (var j = 0; j < w; j++)
                    if (occ[r + i] && occ[r + i][c + j]) return false
            return true
        }
        var sl = {}
        var maxR = 0
        for (var i = 0; i < tiles.count; i++) {
            var id = tiles.get(i).tid
            if (!hay(id)) continue
            var sp = catalog[id]
            var placed = false
            for (var r = 0; !placed && r < 60; r++) {
                for (var c = 0; !placed && c <= 4 - sp.w; c++) {
                    if (isFree(r, c, sp.w, sp.h)) {
                        for (var a = 0; a < sp.h; a++) {
                            if (!occ[r + a]) occ[r + a] = [false, false, false, false]
                            for (var b = 0; b < sp.w; b++) occ[r + a][c + b] = true
                        }
                        sl[id] = { c: c, r: r, w: sp.w, h: sp.h }
                        maxR = Math.max(maxR, r + sp.h)
                        placed = true
                    }
                }
            }
        }
        slots = sl
        gridRows = Math.max(1, maxR)
        var av = []
        for (var k in catalog) if (!sl[k] && hay(k)) av.push(k)
        availIds = av
    }
    function indexOfTile(id) {
        for (var i = 0; i < tiles.count; i++) if (tiles.get(i).tid === id) return i
        return -1
    }
    // Al arrastrar: si el puntero pasa sobre otro control, se intercambian los lugares
    function dragOver(id, px, py) {
        var from = indexOfTile(id)
        for (var i = 0; i < tiles.count; i++) {
            var other = tiles.get(i).tid
            if (other === id) continue
            var s = slots[other]
            if (!s) continue
            var x = s.c * (cell + gap), y = s.r * (cell + gap)
            var w = s.w * cell + (s.w - 1) * gap, h = s.h * cell + (s.h - 1) * gap
            if (px >= x && px <= x + w && py >= y && py <= y + h) {
                tiles.move(from, i, 1)
                relayout()
                saveTiles()
                return
            }
        }
    }
    function removeTile(id) {
        var i = indexOfTile(id)
        if (i >= 0) { tiles.remove(i); relayout(); saveTiles() }
    }
    function addTile(id) {
        tiles.append({ "tid": id })
        relayout()
        saveTiles()
    }
    function placeStage() {
        var ids = tileIds(), sliders = ["brightness", "volume", "kbdlight"]
        var have = sliders.filter(function (g) { return ids.indexOf(g) >= 0 })
        var rest = ids.filter(function (t) { return t !== "stage" && sliders.indexOf(t) < 0 })
        var at = rest.indexOf("dnd")
        rest.splice.apply(rest, [at >= 0 ? at + 1 : rest.length, 0, "stage"].concat(have))
        setTiles(rest)
        // se guarda en el momento, junto con la marca
        run("kwriteconfig6 --file dynamicislandrc --group ControlCenter --key tiles " + shq(rest.join(",")) + " && kwriteconfig6 --file dynamicislandrc --group ControlCenter --key filasPuesto 1")
    }
    // una sola vez: IslaDrop junto a IslaStage
    function placeDrop() {
        var ids = tileIds().filter(function (t) { return t !== "isladrop" })
        var at = ids.indexOf("stage")
        ids.splice(at >= 0 ? at + 1 : ids.length, 0, "isladrop")
        setTiles(ids)
        run("kwriteconfig6 --file dynamicislandrc --group ControlCenter --key tiles " + shq(ids.join(",")) + " && kwriteconfig6 --file dynamicislandrc --group ControlCenter --key dropPuesto 1")
    }
    function resetTiles() { setTiles(defaultTiles); saveTiles() }

    // Persistencia
    function saveTiles() { persistTimer.restart() }
    Timer {
        id: persistTimer
        interval: 500
        onTriggered: cc.run("kwriteconfig6 --file dynamicislandrc --group ControlCenter --key tiles " + cc.shq(cc.tileIds().join(",")))
    }
    P5Support.DataSource {
        id: cfgRead
        engine: "executable"
        onNewData: (source, data) => {
            var lines = (data["stdout"] || "").split("\n")
            var out = (lines[0] || "").trim()
            if (out !== "") cc.setTiles(out.split(","))
            // quien ya tenía su cuadrícula guardada recibe la luz del teclado una sola vez
            if ((lines[1] || "").trim() !== "1") {
                if (cc.indexOfTile("kbdlight") < 0) cc.addTile("kbdlight")
                cc.run("kwriteconfig6 --file dynamicislandrc --group ControlCenter --key kbdAdded 1")
            }
            // una sola vez: el icono de IslaStage, debajo de «No molestar» y antes de los deslizadores
            if ((lines[2] || "").trim() !== "1") cc.placeStage()
            if ((lines[3] || "").trim() !== "1") cc.placeDrop()
            settle.start()
            disconnectSource(source)
        }
    }
    Component.onCompleted: {
        if (isOpen) { shut = 0; clock = 1100 }
        setTiles(defaultTiles)
        cfgRead.connectSource("echo \"$(kreadconfig6 --file dynamicislandrc --group ControlCenter --key tiles)\"; kreadconfig6 --file dynamicislandrc --group ControlCenter --key kbdAdded; kreadconfig6 --file dynamicislandrc --group ControlCenter --key filasPuesto; kreadconfig6 --file dynamicislandrc --group ControlCenter --key dropPuesto")
    }

    // ---------- Acciones de los controles ----------
    function setWifi(on) {
        wifiOn = on
        run("nmcli radio wifi " + (on ? "on" : "off"))
    }
    function setBt(on) {
        btOn = on
        run("bluetoothctl power " + (on ? "on" : "off"))
    }
    readonly property string profileLabel: profile === "performance" ? "Rendimiento"
                                         : profile === "power-saver" ? "Ahorro"
                                         : profile === "balanced" ? "Equilibrado" : "No disponible"
    function cycleProfile() {
        if (profile === "") return
        var next = profile === "power-saver" ? "balanced" : (profile === "balanced" ? "performance" : "power-saver")
        profile = next
        run("sh " + shq(scriptDir + "/perfil.sh") + " set " + next)
    }
    function circleGlyph(t) {
        return catalog[t] ? catalog[t].g : "sliders"
    }
    function circleActive(t) {
        if (t === "airplane") return (!wifiHw || !wifiOn) && !btOn && (!ethHw || !ethConn)
        if (t === "caffeine") return caff
        if (t === "theme") return darkTheme
        if (t === "stage") return !!(host && host.prefs && host.prefs.stage === true)
        return false
    }
    function circleAction(t) {
        switch (t) {
        case "stage":      if (host) host.toggleStage(); break
        case "isladrop":   closeCC(); if (host) host.openDrop(); break
        case "settings":   run("systemsettings"); closeCC(); break
        case "screenshot":
            run("python3 " + shq(scriptDir + "/capturas.py") + " pantalla" + (host && host.shotsWanted ? "" : " aviso"))
            closeCC(); break
        case "lock":       run("loginctl lock-session"); closeCC(); break
        case "power":      run("busctl --user call org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt promptAll"); closeCC(); break
        case "files":      run("dolphin"); closeCC(); break
        case "terminal":   run("konsole"); closeCC(); break
        case "calculator": run("kcalc"); closeCC(); break
        case "airplane":
            if ((!wifiHw || !wifiOn) && !btOn) {
                if (wifiHw) setWifi(true)
                setBt(true)
            } else {
                if (wifiHw) setWifi(false)
                setBt(false)
            }
            break
        case "caffeine":
            if (caff) run("pkill -f 'who=DynamicIsland'")
            else run("setsid -f systemd-inhibit --what=idle:sleep --who=DynamicIsland --why='Mantener activa' sleep infinity")
            caff = !caff
            break
        case "theme":
            run("plasma-apply-colorscheme " + (darkTheme ? "BreezeLight" : "BreezeDark"))
            break
        }
    }
    function compFor(t) {
        switch (t) {
        case "wifi": return cWifi
        case "bluetooth": return cBt
        case "media": return cMedia
        case "battery": return cBatt
        case "dnd": return cDnd
        case "profile": return cProfile
        case "brightness": return cBri
        case "volume": return cVol
        case "kbdlight": return cKbd
        default: return cCircle
        }
    }

    // =====================================================
    //                 WI-FI (página de detalle)
    // =====================================================
    property var activeNet: null
    property var otherNets: []
    property string wifiMsg: ""
    property bool wifiBusy: false
    property string wifiSel: ""     // red segura a la que se pide la contraseña
    property string wifiPw: ""

    function wifiScript(args) { return "bash " + shq(scriptDir + "/wifi.sh") + " " + args }
    function parseEthLines(out) {
        var eths = []
        out.split("\n").forEach(function (l) {
            if (l.indexOf("E|") === 0) {
                var e = l.substring(2).split("|")
                if (e.length >= 7) {
                    eths.push({
                        dev: e[0],
                        active: e[1] === "1",
                        carrier: e[2] === "1",
                        speed: e[3] || "",
                        ip4: e[4] || "",
                        mac: e[5] || "",
                        conn: e.slice(6).join("|")
                    })
                }
            }
        })
        ethDevs = eths
        if (eths.length > 0) {
            ethHw = true
            var actEth = eths.find(function (x) { return x.active }) || eths[0]
            ethConn = actEth.active
            ethDev = actEth.dev
            ethName = actEth.conn || ""
        } else {
            ethHw = false
            ethConn = false
        }
        var shown = wifiHw ? eths.filter(function (x) { return x.active || x.carrier || x.dev === ethBusyDev }) : eths
        for (var i = ethModel.count - 1; i >= 0; i--) {
            var cur = ethModel.get(i).dev
            if (!shown.some(function (x) { return x.dev === cur })) ethModel.remove(i)
        }
        for (var k = 0; k < shown.length; k++) {
            var d = shown[k]
            var idx = -1
            for (var j = 0; j < ethModel.count; j++) if (ethModel.get(j).dev === d.dev) { idx = j; break }
            if (idx < 0) ethModel.insert(Math.min(k, ethModel.count), d)
            else {
                if (idx !== k) ethModel.move(idx, k, 1)
                ethModel.set(k, d)
            }
        }
    }
    function parseWifi(out) {
        parseEthLines(out)
        var known = {}, nets = []
        out.split("\n").forEach(function (l) {
            if (l.indexOf("K|") === 0) known[l.substring(2)] = true
            else if (l.indexOf("N|") === 0) {
                var p = l.substring(2).split("|")
                if (p.length >= 4)
                    nets.push({ active: p[0] === "1", signal: parseInt(p[1]) || 0, sec: p[2], ssid: p.slice(3).join("|") })
            }
        })
        nets.forEach(function (n) { n.known = !!known[n.ssid] })
        nets.sort(function (a, b) { return b.signal - a.signal })
        var act = null, others = []
        nets.forEach(function (n) { if (n.active && !act) act = n; else others.push(n) })
        activeNet = act
        otherNets = others
    }
    function setEth(dev, on) {
        if (!dev || ethBusyDev !== "") return
        ethBusyDev = dev
        ethBusyTarget = on
        ethConn = on
        wifiMsg = ""
        sh(wifiScript((on ? "eth-up " : "eth-down ") + shq(dev)), function (out, err, code) {
            sh(wifiScript("eth-list"), function (eout) {
                parseEthLines(eout)
                ethBusyDev = ""
                if (code !== 0) wifiMsg = "No se pudo " + (on ? "conectar " : "desconectar ") + dev + "."
            })
            sh("sh \"" + cc.scriptPath + "\"", function (sout) { cc.parse(sout) })
        })
    }
    function refreshWifi() { sh(wifiScript("list"), function (out) { parseWifi(out) }) }
    function rescanWifi() {
        refreshWifi()
        if (!wifiHw || !wifiOn) return
        wifiMsg = "Buscando redes…"
        sh(wifiScript("rescan"), function () { wifiMsg = ""; refreshWifi() })
    }
    function wifiConnect(n, pw) {
        wifiBusy = true
        wifiMsg = "Conectando a " + n.ssid + "…"
        sh(wifiScript("connect " + shq(n.ssid) + (pw ? " " + shq(pw) : "")), function (out, err, code) {
            wifiBusy = false
            if (code === 0) {
                wifiMsg = "Conectado a " + n.ssid
                wifiSel = ""; wifiPw = ""
                refreshWifi()
            } else {
                wifiMsg = pw ? "No se pudo conectar. Revisa la contraseña." : "No se pudo conectar a " + n.ssid + "."
                if (n.sec !== "" && !n.known) wifiSel = n.ssid
            }
        })
    }
    function wifiTap(n) {
        if (wifiBusy || n.active) return
        if (n.sec !== "" && n.sec !== "--" && !n.known) {
            wifiSel = (wifiSel === n.ssid) ? "" : n.ssid
            wifiPw = ""
            wifiMsg = ""
        } else {
            wifiConnect(n, "")
        }
    }
    function wifiDisconnect() {
        wifiMsg = "Desconectando…"
        sh(wifiScript("disconnect"), function () { wifiMsg = "Desconectado"; refreshWifi() })
    }
    function wifiForget(n) {
        sh(wifiScript("forget " + shq(n.ssid)), function () { wifiMsg = "Red olvidada"; refreshWifi() })
    }
    P5Support.DataSource {
        engine: "executable"
        interval: 6000
        connectedSources: (cc.host && cc.host.ccOpen && cc.page === "wifi" && (cc.wifiOn || cc.ethHw)) ? [cc.wifiScript("list")] : []
        onNewData: (source, data) => cc.parseWifi(data["stdout"] || "")
    }

    // =====================================================
    //                BLUETOOTH (página de detalle)
    // =====================================================
    property var btDevs: []
    property string btMsg: ""
    property string btBusyMac: ""
    property bool btScanning: false

    function btScript(args) { return "bash " + shq(scriptDir + "/bt.sh") + " " + args }
    function parseBt(out) {
        var d = []
        out.split("\n").forEach(function (l) {
            if (l.indexOf("D|") !== 0) return
            var p = l.substring(2).split("|")
            if (p.length >= 4) d.push({ mac: p[0], connected: p[1] === "1", paired: p[2] === "1" || p[2] === "1", known: p[2] === "1", name: p.slice(3).join("|") })
        })
        d.sort(function (a, b) { return (b.connected - a.connected) || (b.known - a.known) || a.name.localeCompare(b.name) })
        btDevs = d
    }
    function refreshBt() { sh(btScript("list"), function (out) { parseBt(out) }) }
    function btScan() {
        btScanning = true
        btMsg = "Buscando dispositivos…"
        sh(btScript("scan"), function () { btScanning = false; btMsg = ""; refreshBt() })
    }
    function btTap(dv) {
        if (btBusyMac !== "") return
        btBusyMac = dv.mac
        var what = dv.connected ? "disconnect" : (dv.known ? "connect" : "pair")
        btMsg = (dv.connected ? "Desconectando " : (dv.known ? "Conectando a " : "Emparejando con ")) + dv.name + "…"
        sh(btScript(what + " " + shq(dv.mac)), function (out, err, code) {
            btBusyMac = ""
            btMsg = (code === 0) ? "" : "No se pudo completar la acción con " + dv.name + "."
            refreshBt()
        })
    }
    P5Support.DataSource {
        engine: "executable"
        interval: 5000
        connectedSources: (cc.host && cc.host.ccOpen && cc.page === "bt" && cc.btOn) ? [cc.btScript("list")] : []
        onNewData: (source, data) => cc.parseBt(data["stdout"] || "")
    }

    onPageChanged: {
        if (page === "wifi") { wifiMsg = ""; wifiSel = ""; rescanWifi() }
        if (page === "bt") { btMsg = ""; refreshBt() }
        if (host) host.bigPlayer = (page === "player")
    }

    // =====================================================
    //                    COMPONENTES
    // =====================================================

    // Iconos dibujados en SVG (no dependen del tema de iconos)
    component Glyph: Image {
        id: g
        property string name: ""
        property color tint: "white"
        property real level: 1

        sourceSize: Qt.size(96, 96)
        fillMode: Image.PreserveAspectFit
        smooth: true
        source: g.build(g.name, g.tint, g.level)

        function hex(c) {
            function h(v) { var s = Math.round(v * 255).toString(16); return s.length < 2 ? "0" + s : s }
            return "#" + h(c.r) + h(c.g) + h(c.b)
        }
        function barWifi(c, bars, on) {
            function arc(d, lit) { return "<path fill='none' stroke='" + c + "' stroke-width='2.4' stroke-linecap='round' stroke-opacity='" + (lit ? 1 : 0.3) + "' d='" + d + "'/>" }
            var o = on ? 1 : 0.35
            return "<g transform='translate(0,1.2) scale(1.2)'>" + arc("M2.22 6.9A11 11 0 0 1 17.78 6.9", bars >= 3) + arc("M5.33 10A6.6 6.6 0 0 1 14.67 10", bars >= 2)
                 + "<path fill='" + c + "' stroke='" + c + "' stroke-width='1.6' stroke-linejoin='round' fill-opacity='" + o + "' stroke-opacity='" + o + "' d='M10 14.7L8 12.7A2.8 2.8 0 0 1 12 12.7Z'/>"
                 + (on ? "" : "<path stroke='" + c + "' stroke-width='1.8' stroke-linecap='round' d='M3 2.5L17 16'/>") + "</g>"
        }
        function barSpeaker(c, waves, muted) {
            function line(d, a) { return "<path fill='none' stroke='" + c + "' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round' stroke-opacity='" + a + "' d='" + d + "'/>" }
            var b = "<path fill='" + c + "' stroke='" + c + "' stroke-width='1.6' stroke-linejoin='round' d='M1 6.8L3.6 6.8L7.4 3.2L7.4 14.8L3.6 11.2L1 11.2Z'/>"
            if (muted) b += line("M11 6.5L16 11.5M16 6.5L11 11.5", 1)
            else b += line("M9.81 6.32A3.6 3.6 0 0 1 9.81 11.68", waves >= 1 ? 1 : 0.3) + line("M11.68 4.24A6.4 6.4 0 0 1 11.68 13.76", waves >= 2 ? 1 : 0.3)
                    + line("M13.56 2.16A9.2 9.2 0 0 1 13.56 15.84", waves >= 3 ? 1 : 0.3)
            return "<g transform='scale(1.3333)'>" + b + "</g>"
        }
        function build(n, col, lvl) {
            var c = hex(col)
            var S = "fill='none' stroke='" + c + "' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'"
            var F = "fill='" + c + "' stroke='" + c + "' stroke-width='1.4' stroke-linejoin='round'"
            var b = ""
            switch (n) {
            case "wifi":
                // lvl: -1 apagado, 0 sin conexión, 1/3 · 2/3 · 1 según la señal
                b = barWifi(c, lvl >= 0.67 ? 3 : (lvl >= 0.34 ? 2 : (lvl > 0 ? 1 : 0)), lvl >= 0)
                break
            case "ethernet":
                var eo = lvl >= 0 ? 1 : 0.38
                b = "<g fill='none' stroke='" + c + "' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' stroke-opacity='" + eo + "'>"
                  + "<rect x='9.5' y='3.2' width='5' height='4.6' rx='1.1'/>"
                  + "<rect x='3' y='16.2' width='5' height='4.6' rx='1.1'/>"
                  + "<rect x='16' y='16.2' width='5' height='4.6' rx='1.1'/>"
                  + "<path d='M12 7.8v4.2M5.5 16.2v-4.2h13v4.2'/></g>"
                if (lvl < 0) b += "<path " + S + " d='M4 4l16 16'/>"
                break
            case "bluetooth":
                b = "<g transform='translate(6,0) scale(1.3333)'><path fill='none' stroke='" + c + "' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round' d='M1.2 5.6L7.8 12.4L4.5 15.6L4.5 2.4L7.8 5.6L1.2 12.4'/></g>"
                // apagado: tachado
                if (lvl < 0) b += "<path " + S + " d='M4 4l16 16'/>"
                break
            case "grid":
                b = "<g " + S + "><rect x='3.8' y='3.8' width='6.6' height='6.6' rx='2'/><rect x='13.6' y='3.8' width='6.6' height='6.6' rx='2'/><rect x='3.8' y='13.6' width='6.6' height='6.6' rx='2'/><rect x='13.6' y='13.6' width='6.6' height='6.6' rx='2'/></g>"
                break
            case "moon":
                b = "<path " + F + " d='M20.5 14.2A8.6 8.6 0 1 1 9.8 3.5a7 7 0 0 0 10.7 10.7z'/>"
                break
            case "keyboard":
                b = "<rect " + S + " x='2.5' y='6' width='19' height='12' rx='3'/><path " + S + " d='M6.5 10h.01M10.2 10h.01M13.8 10h.01M17.5 10h.01M8 14.2h8'/>"
                break
            case "keyboardLight":
                b = "<rect " + S + " x='2.5' y='10' width='19' height='11' rx='3'/><path " + S + " d='M6.5 13.6h.01M10.2 13.6h.01M13.8 13.6h.01M17.5 13.6h.01M8 17.4h8M12 2.8v3.4M5.2 4.4l2 2.6M18.8 4.4l-2 2.6'/>"
                break
            case "sun":
                b = "<circle cx='12' cy='12' r='4.3' fill='" + c + "'/><path " + S + " d='M12 2.8v2.4M12 18.8v2.4M2.8 12h2.4M18.8 12h2.4M5.5 5.5l1.7 1.7M16.8 16.8l1.7 1.7M5.5 18.5l1.7-1.7M16.8 7.2l1.7-1.7'/>"
                break
            case "speakerLow":
                b = barSpeaker(c, 1, false)
                break
            case "speakerHigh":
                b = barSpeaker(c, 3, false)
                break
            case "speakerMuted":
                b = barSpeaker(c, 0, true)
                break
            case "prev":
                b = "<path " + F + " d='M19.5 6.2l-8 5.8 8 5.8z'/><path " + F + " d='M11.5 6.2l-8 5.8 8 5.8z'/>"
                break
            case "next":
                b = "<path " + F + " d='M4.5 6.2l8 5.8-8 5.8z'/><path " + F + " d='M12.5 6.2l8 5.8-8 5.8z'/>"
                break
            case "play":
                b = "<path " + F + " d='M7.5 4.8l12 7.2-12 7.2z'/>"
                break
            case "pause":
                b = "<rect " + F + " x='6' y='4.8' width='4' height='14.4' rx='1.2'/><rect " + F + " x='14' y='4.8' width='4' height='14.4' rx='1.2'/>"
                break
            case "battery":
                b = "<rect " + S + " x='2' y='7' width='17.5' height='10' rx='3'/><path " + S + " d='M21.6 10.5v3'/><rect x='4' y='9' width='" + Math.max(1.5, 13.5 * Math.max(0, Math.min(1, lvl))) + "' height='6' rx='1.4' fill='" + c + "'/>"
                break
            case "sliders":
                b = "<path " + S + " d='M4 7h9M17 7h3M4 17h3M11 17h9'/><circle " + S + " cx='15' cy='7' r='2.2'/><circle " + S + " cx='9' cy='17' r='2.2'/>"
                break
            case "camera":
                b = "<path " + S + " d='M4 8.2h3l1.4-2.2h7.2L17 8.2h3v10.8H4z'/><circle " + S + " cx='12' cy='13.5' r='3.4'/>"
                break
            case "lock":
                b = "<rect " + S + " x='5.5' y='11' width='13' height='9.5' rx='2.4'/><path " + S + " d='M8.5 11V8.3a3.5 3.5 0 0 1 7 0V11'/>"
                break
            case "power":
                b = "<path " + S + " d='M12 3.5v8'/><path " + S + " d='M7 6.6a7.6 7.6 0 1 0 10 0'/>"
                break
            case "plane":
                b = "<path " + S + " d='M22 2L11 13M22 2l-7 20-4-9-9-4 20-7z'/>"
                break
            case "coffee":
                b = "<path " + S + " d='M18 8h1a4 4 0 0 1 0 8h-1'/><path " + S + " d='M2 8h16v9a4 4 0 0 1-4 4H6a4 4 0 0 1-4-4V8z'/><path " + S + " d='M6 1v3M10 1v3M14 1v3'/>"
                break
            case "contrast":
                b = "<circle " + S + " cx='12' cy='12' r='9'/><path " + F + " d='M12 3a9 9 0 0 1 0 18z'/>"
                break
            case "bolt":
                b = "<path " + S + " d='M13 2L3 14h9l-1 8 10-12h-9l1-8z'/>"
                break
            case "folder":
                b = "<path " + S + " d='M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z'/>"
                break
            case "terminal":
                b = "<path " + S + " d='M4 17l6-6-6-6M12 19h8'/>"
                break
            case "calculator":
                b = "<rect " + S + " x='4' y='2' width='16' height='20' rx='2.4'/><path " + S + " d='M8 6h8M8 11h.01M12 11h.01M16 11h.01M8 15h.01M12 15h.01M16 15h.01M8 19h.01M12 19h.01M16 19h.01'/>"
                break
            case "isladrop":
                b = "<path " + F + " d='M12 9.5c2.4 3 3.8 4.9 3.8 6.8a3.8 3.8 0 0 1-7.6 0c0-1.9 1.4-3.8 3.8-6.8z'/><path " + S + " d='M7.2 8.2a6.8 6.8 0 0 1 9.6 0M4 5a11.3 11.3 0 0 1 16 0'/>"
                break
            case "stage":
                b = "<rect " + F + " x='9.5' y='5' width='12' height='14' rx='2.4'/><path " + S + " d='M3 6.5h2.5M3 12h2.5M3 17.5h2.5'/>"
                break
            case "pencil":
                b = "<path " + S + " d='M17 3a2.8 2.8 0 0 1 4 4L7.5 20.5 2 22l1.5-5.5L17 3z'/>"
                break
            case "check":
                b = "<path " + S + " d='M20 6L9 17l-5-5'/>"
                break
            case "chevR":
                b = "<path " + S + " d='M9 6l6 6-6 6'/>"
                break
            case "chevL":
                b = "<path " + S + " d='M15 6l-6 6 6 6'/>"
                break
            case "minus":
                b = "<path " + S + " d='M5 12h14'/>"
                break
            case "plus":
                b = "<path " + S + " d='M12 5v14M5 12h14'/>"
                break
            case "refresh":
                b = "<path " + S + " d='M23 4v6h-6M1 20v-6h6'/><path " + S + " d='M3.5 9a9 9 0 0 1 14.9-3.4L23 10M1 14l4.6 4.4A9 9 0 0 0 20.5 15'/>"
                break
            case "trash":
                b = "<path " + S + " d='M3 6h18M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6M10 11v6M14 11v6M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2'/>"
                break
            case "wifiSig":
                b = barWifi(c, lvl >= 0.67 ? 3 : (lvl >= 0.34 ? 2 : 1), true)
                break
            case "close":
                b = "<path " + S + " d='M6.5 6.5l11 11M17.5 6.5l-11 11'/>"
                break
            }
            return "data:image/svg+xml;charset=utf-8," + encodeURIComponent("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' width='96' height='96'>" + b + "</svg>")
        }
    }

    // Cristal Tahoe: degradado suave + borde fino; "tinted" = relleno de color de acento
    component Glass: Rectangle {
        id: gl
        property bool isGlass: true
        property bool tinted: false
        LiquidRimVivo { radius: gl.radius }
        readonly property color fg: Kirigami.Theme.textColor
        readonly property color hl: Kirigami.Theme.highlightColor
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(gl.fg.r, gl.fg.g, gl.fg.b, 0.12)
        gradient: Gradient {
            GradientStop { position: 0.0; color: cc.glass(0.80, 0.16) }
            GradientStop { position: 1.0; color: cc.glass(0.76, 0.07) }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            opacity: gl.tinted ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.45)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(gl.hl.r, gl.hl.g, gl.hl.b, 0.95) }
                GradientStop { position: 1.0; color: Qt.rgba(gl.hl.r, gl.hl.g, gl.hl.b, 0.72) }
            }
        }
    }

    // Cápsula con círculo de icono + título + subtítulo (Wi-Fi, Bluetooth, Focus...)
    // split: el círculo activa/desactiva y el resto abre la página de detalle (con flecha)
    component Pill: Glass {
        id: p
        property string glyph: ""
        property string label: ""
        property string sub: ""
        property bool active: false
        property bool fillWhenActive: false
        property bool clickable: true
        property bool split: false
        property real level: 1
        property bool battery: false     // en vez del símbolo, la batería de la barra
        signal clicked()
        signal toggled()
        signal opened()

        radius: height / 2
        tinted: active && fillWhenActive
        scale: pma.pressed ? 0.97 : 1.0
        Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

        MouseArea {
            id: pma
            anchors.fill: parent
            hoverEnabled: true
            enabled: p.clickable
            onClicked: { if (p.split) p.opened(); else p.clicked() }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Qt.rgba(1, 1, 1, 0.07)
            opacity: (pma.containsMouse && p.clickable) ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: p.height * 0.16
            anchors.rightMargin: p.height * 0.14
            spacing: p.height * 0.12

            Rectangle {
                Layout.preferredWidth: p.height * 0.58
                Layout.preferredHeight: p.height * 0.58
                radius: width / 2
                // la batería va sin círculo, igual que en la barra
                color: p.battery ? "transparent"
                     : p.active ? (p.fillWhenActive ? Qt.rgba(1, 1, 1, 0.28) : "white")
                                : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.20)
                Behavior on color { ColorAnimation { duration: 220 } }
                scale: cma2.pressed ? 0.9 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                BatteryGlyph {
                    visible: p.battery
                    anchors.centerIn: parent
                    scale: parent.width * 0.9 / width
                    pct: Math.max(0, cc.batt)
                    charging: cc.charging
                    tint: Kirigami.Theme.textColor
                }
                Glyph {
                    visible: !p.battery
                    anchors.centerIn: parent
                    width: parent.width * 0.6
                    height: width
                    name: p.glyph
                    level: p.level
                    tint: p.active ? (p.fillWhenActive ? "white" : Kirigami.Theme.highlightColor) : Kirigami.Theme.textColor
                }
                MouseArea { id: cma2; anchors.fill: parent; enabled: p.split; onClicked: p.toggled() }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: cc.txtRender
                    Layout.fillWidth: true
                    text: p.label
                    color: p.tinted ? "white" : Kirigami.Theme.textColor
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    fontSizeMode: Text.HorizontalFit      // el nombre entero, sin recortar
                    minimumPixelSize: 10
                    elide: Text.ElideRight
                }
                Text {
                    renderType: cc.txtRender
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: p.sub
                    color: p.tinted ? "white" : Kirigami.Theme.textColor
                    opacity: 0.85
                    font.pixelSize: 12
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 10
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Botón circular
    component CircleBtn: Glass {
        id: cb
        property string glyph: ""
        property bool active: false
        property string label: ""           // su nombre, al dejar el ratón encima
        signal clicked()
        radius: width / 2
        Timer {
            interval: 450
            running: cma.containsMouse && cb.label !== ""
            onTriggered: {
                var p = cb.mapToItem(cc, cb.width / 2, 0)
                cc.tipX = p.x; cc.tipY = p.y; cc.tipAlto = cb.height
                cc.tipText = cb.label
                cc.tipDe = cb
            }
        }
        tinted: active
        scale: cma.pressed ? 0.92 : 1.0
        Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Qt.rgba(1, 1, 1, 0.07)
            opacity: cma.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        Glyph {
            anchors.centerIn: parent
            width: parent.width * 0.44
            height: width
            name: cb.glyph
            tint: cb.active ? "white" : Kirigami.Theme.textColor
        }
        MouseArea {
            id: cma
            anchors.fill: parent; hoverEnabled: true
            onContainsMouseChanged: if (!containsMouse && cc.tipDe === cb) cc.tipDe = null
            onClicked: { cc.tipDe = null; cb.clicked() }
        }
    }

    // Slider fino de Tahoe: sin pomo, relleno blanco
    component TahoeSlider: Item {
        id: ts
        property real value: 0
        property real dragValue: 0
        readonly property bool pressed: tma.pressed
        readonly property real shown: tma.pressed ? dragValue : value
        signal moved(real v)
        signal released(real v)
        implicitHeight: 28

        Rectangle {
            id: trk
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: tma.pressed ? 12 : 8
            radius: height / 2
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.22)
            Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
            Rectangle {
                width: Math.max(parent.height, ts.shown * parent.width)
                height: parent.height
                radius: height / 2
                color: Kirigami.Theme.textColor
                Behavior on width {
                    enabled: !tma.pressed
                    NumberAnimation { duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] }
                }
            }
        }
        MouseArea {
            id: tma
            anchors.fill: parent
            function setFrom(x) {
                var v = Math.max(0, Math.min(1, x / width))
                ts.dragValue = v
                ts.moved(v)
            }
            onPressed: (m) => setFrom(m.x)
            onPositionChanged: (m) => setFrom(m.x)
            onReleased: ts.released(ts.dragValue)
        }
    }


    // Interruptor
    // Interruptor de cristal líquido, verde al encender
    component Toggle: Rectangle {
        id: tg
        property bool on: false
        property bool isGlass: true
        signal toggled()
        width: 54; height: 30; radius: 15
        color: "transparent"
        gradient: Gradient {
            GradientStop { position: 0.0; color: tg.on ? "#e62fbd55" : "#8c5d5d63"; Behavior on color { ColorAnimation { duration: 220 } } }
            GradientStop { position: 1.0; color: tg.on ? "#f04cd471" : "#737a7a80"; Behavior on color { ColorAnimation { duration: 220 } } }
        }
        LiquidRim { radius: 15; k: 1.3 }
        // sombra suave de la perilla
        Rectangle { x: knob.x - 1; y: knob.y + 1.5; width: knob.width + 2; height: knob.height + 1; radius: height / 2; color: "#30000000" }
        Rectangle {
            id: knob
            // al pulsar se estira como una gota
            width: tgm.pressed ? 36 : 31; height: 25; radius: 12.5; y: 2.5
            x: tg.on ? tg.width - width - 2.5 : 2.5
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#ffffff" }
                GradientStop { position: 1.0; color: tgm.pressed ? "#b8ffffff" : "#eef1f4" }
            }
            border.width: 1
            border.color: "#ccffffff"
            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
            Behavior on width { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
        }
        MouseArea { id: tgm; anchors.fill: parent; onClicked: tg.toggled() }
    }

    // Botón pequeño con texto y/o icono
    component SmallBtn: Rectangle {
        id: sb
        property string text: ""
        property string glyph: ""
        property bool accent: false
        property bool busy: false
        signal clicked()
        implicitHeight: 30
        implicitWidth: Math.max(30, sbRow.implicitWidth + 22)
        Behavior on implicitWidth { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        radius: height / 2
        property bool isGlass: true
        color: accent ? Kirigami.Theme.highlightColor : cc.glass(0.82, sbm.pressed ? 0.30 : (sbm.containsMouse ? 0.22 : 0.14))
        Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
        border.width: accent ? 0 : 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.22)
        opacity: busy ? 0.72 : 1.0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        scale: sbm.pressed && !busy ? 0.95 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        Row {
            id: sbRow
            anchors.centerIn: parent
            spacing: 6
            Glyph {
                visible: sb.glyph !== ""
                width: 14; height: 14
                anchors.verticalCenter: parent.verticalCenter
                name: sb.glyph
                tint: sb.accent ? "white" : Kirigami.Theme.textColor
            }
            Text {
                renderType: cc.txtRender
                visible: sb.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: sb.text
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: sb.accent ? "white" : Kirigami.Theme.textColor
            }
        }
        MouseArea {
            id: sbm
            anchors.fill: parent
            hoverEnabled: true
            enabled: !sb.busy
            onClicked: sb.clicked()
        }
    }

    // Cabecera de las páginas de detalle
    component PageHeader: Item {
        id: ph
        property string title: ""
        property bool on: false
        property bool showToggle: true
        signal back()
        signal toggled()
        implicitHeight: 36
        Glass {
            anchors.verticalCenter: parent.verticalCenter
            width: phBack.width + 12 + phTitle.implicitWidth + 18 + 2; height: 38; radius: 19
            x: -3
        }
        Rectangle {
            id: phBack
            property bool isGlass: true
            width: 32; height: 32; radius: 16
            LiquidRim { radius: 16 }
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, phbm.pressed ? 0.30 : 0.16)
            Glyph { anchors.centerIn: parent; width: 16; height: 16; name: "chevL"; tint: Kirigami.Theme.textColor }
            MouseArea { id: phbm; anchors.fill: parent; anchors.margins: -4; onClicked: ph.back() }
        }
        Text {
            renderType: cc.txtRender
            id: phTitle
            anchors.left: phBack.right
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: ph.title
            color: Kirigami.Theme.textColor
            font.pixelSize: 18
            font.weight: Font.Bold
        }
        Toggle {
            visible: ph.showToggle
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            on: ph.on
            onToggled: ph.toggled()
        }
    }

    // Fila de lista (red Wi-Fi / dispositivo Bluetooth)
    component ListRow: Glass {
        id: lr
        property string glyph: "wifi"
        property real level: 1
        property string title: ""
        property string sub: ""
        property bool lock: false
        property bool hi: false
        signal clicked()
        radius: 20
        scale: lrm.pressed ? 0.98 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        MouseArea { id: lrm; anchors.fill: parent; onClicked: lr.clicked() }
        RowLayout {
            x: 12; width: parent.width - 24; height: 50
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32
                radius: 16
                color: lr.hi ? Kirigami.Theme.highlightColor : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.18)
                Glyph {
                    anchors.centerIn: parent
                    width: 18; height: 18
                    name: lr.glyph
                    level: lr.level
                    tint: lr.hi ? "white" : Kirigami.Theme.textColor
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: cc.txtRender
                    Layout.fillWidth: true
                    text: lr.title
                    color: Kirigami.Theme.textColor
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    renderType: cc.txtRender
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: lr.sub
                    color: Kirigami.Theme.textColor
                    opacity: 0.65
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
            Glyph {
                visible: lr.lock
                Layout.preferredWidth: 14; Layout.preferredHeight: 14
                name: "lock"
                tint: Kirigami.Theme.textColor
                opacity: 0.6
            }
        }
    }


    // =====================================================
    //          CONTENIDO DE CADA CONTROL (por tipo)
    // =====================================================
    Component {
        id: cWifi
        Pill {
            id: wPill
            readonly property bool ethPrimary: cc.netPrimary === "ethernet"
            anchors.fill: parent
            split: true
            glyph: ethPrimary ? "ethernet" : "wifi"
            level: ethPrimary ? (cc.ethConn ? 1 : -1)
                              : (!cc.wifiOn ? -1 : (cc.host && cc.host.wifiLevel !== undefined ? cc.host.wifiLevel / 3 : 1))
            label: ethPrimary ? "Ethernet" : "Wi-Fi"
            sub: ethPrimary ? (cc.ethConn ? (cc.ethName !== "" ? cc.ethName : "Conectado") : "Desconectado")
                            : (cc.wifiOn ? (cc.ssid !== "" ? cc.ssid + (cc.ethConn ? " · Ethernet" : "") : "Activado") : "Desactivado")
            active: ethPrimary ? cc.ethConn : cc.wifiOn
            onToggled: if (ethPrimary) cc.setEth(cc.ethDev, !cc.ethConn); else cc.setWifi(!cc.wifiOn)
            onOpened: cc.page = "wifi"
        }
    }
    Component {
        id: cBt
        Pill {
            anchors.fill: parent
            split: true
            glyph: "bluetooth"
            level: !cc.btOn ? -1 : (cc.btCount > 0 ? 2 : 1)
            label: "Bluetooth"
            sub: cc.btOn ? (cc.btNames !== "" ? cc.btNames : "Activado") : "Desactivado"
            active: cc.btOn
            onToggled: cc.setBt(!cc.btOn)
            onOpened: cc.page = "bt"
        }
    }
    Component {
        id: cBatt
        Pill {
            anchors.fill: parent
            glyph: "battery"
            battery: cc.batt >= 0
            level: cc.batt >= 0 ? cc.batt / 100 : 0
            label: "Batería"
            sub: cc.batt >= 0 ? cc.batt + "%" + (cc.charging ? " · Cargando" : "") : "No disponible"
            active: cc.charging
            clickable: false
        }
    }
    Component {
        id: cDnd
        Pill {
            anchors.fill: parent
            glyph: "moon"
            label: "No molestar"
            sub: cc.dnd ? "Activado" : ""
            active: cc.dnd
            fillWhenActive: true
            onClicked: { if (cc.host) cc.host.setDnd(!cc.host.dnd) }
        }
    }
    Component {
        id: cProfile
        Pill {
            anchors.fill: parent
            glyph: "bolt"
            label: cc.profileLabel
            sub: "Perfil de energía"
            active: cc.profile === "performance"
            fillWhenActive: true
            onClicked: cc.cycleProfile()
        }
    }
    Component {
        id: cCircle
        CircleBtn {
            property string tid: ""
            anchors.fill: parent
            glyph: cc.circleGlyph(tid)
            active: cc.circleActive(tid)
            label: cc.catalog[tid] ? cc.catalog[tid].label : ""
            onClicked: cc.circleAction(tid)
        }
    }
    Component {
        id: cMedia
        Glass {
            anchors.fill: parent
            radius: Math.min(width, height) * 0.25
            MouseArea {
                anchors.fill: parent
                enabled: cc.hasMedia && !cc.editing
                onPressAndHold: cc.page = "player"
            }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 0

                    Item {
                        Layout.preferredWidth: 46
                        Layout.preferredHeight: 46
                        Image {
                            id: cImg
                            anchors.fill: parent
                            source: cc.host ? cc.host.artSource : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize: Qt.size(128, 128)
                            visible: false
                            layer.enabled: true
                        }
                        Rectangle {
                            id: cMask
                            anchors.fill: parent
                            radius: 12
                            visible: false
                            layer.enabled: true
                        }
                        MultiEffect {
                            anchors.fill: parent
                            source: cImg
                            maskEnabled: true
                            maskSource: cMask
                            visible: cImg.status === Image.Ready && cc.hasMedia
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: Qt.rgba(cc.fg.r, cc.fg.g, cc.fg.b, 0.14)
                            visible: !(cImg.status === Image.Ready && cc.hasMedia)
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 24
                                height: 24
                                source: "audio-x-generic"
                                color: cc.fg
                            }
                        }
                    }

                    Item { Layout.preferredHeight: 8 }

                    Text {
                        renderType: cc.txtRender
                        Layout.fillWidth: true
                        text: cc.hasMedia && cc.host ? cc.host.mTitle : "Sin reproducción"
                        color: cc.fg
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: cc.txtRender
                        Layout.fillWidth: true
                        text: cc.hasMedia && cc.host ? cc.host.mArtist : ""
                        color: cc.fg
                        opacity: 0.8
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 22
                        opacity: cc.hasMedia ? 1 : 0.4

                        Glyph {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24
                            name: "prev"; tint: cc.fg
                            scale: pbm.pressed ? 0.8 : 1
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            MouseArea { id: pbm; anchors.fill: parent; onClicked: cc.run("playerctl previous") }
                        }
                        Glyph {
                            Layout.preferredWidth: 30; Layout.preferredHeight: 30
                            name: cc.playing ? "pause" : "play"; tint: cc.fg
                            scale: ppm.pressed ? 0.8 : 1
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            MouseArea { id: ppm; anchors.fill: parent; onClicked: cc.run("playerctl play-pause") }
                        }
                        Glyph {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24
                            name: "next"; tint: cc.fg
                            scale: nbm.pressed ? 0.8 : 1
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            MouseArea { id: nbm; anchors.fill: parent; onClicked: cc.run("playerctl next") }
                        }
                    }
                }
            }

    }
    Component {
        id: cBri
        // ---------- Pantalla ----------
        Glass {
            Layout.fillWidth: true
            Layout.preferredHeight: cc.cell
            opacity: cc.brightness >= 0 ? 1 : 0.45
            radius: height / 2

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 20
                anchors.topMargin: 11
                anchors.bottomMargin: 8
                spacing: 0
                Text {
                    renderType: cc.txtRender
                    text: "Pantalla"
                    color: cc.fg
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    Glyph { Layout.preferredWidth: 14; Layout.preferredHeight: 14; name: "sun"; tint: cc.fg; opacity: 0.85 }
                    TahoeSlider {
                        id: briSlider
                        enabled: cc.brightness >= 0
                        Layout.fillWidth: true
                        value: Math.max(0, cc.brightness) / 100
                        onPressedChanged: cc.briDrag = pressed
                        onMoved: (v) => { cc.pendingBri = v; if (!briTimer.running) briTimer.start() }
                        onReleased: (v) => {
                            cc.brightness = Math.round(v * 100)
                            cc.run("brightnessctl -q set " + Math.max(1, Math.round(v * 100)) + "%")
                        }
                    }
                    Glyph { Layout.preferredWidth: 21; Layout.preferredHeight: 21; name: "sun"; tint: cc.fg }
                }
            }
        }


    }
    Component {
        id: cKbd
        // ---------- Luz del teclado ----------
        Glass {
            anchors.fill: parent
            opacity: cc.kbdMax > 0 ? 1 : 0.45
            radius: height / 2

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 20
                anchors.topMargin: 11
                anchors.bottomMargin: 8
                spacing: 0
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: cc.txtRender
                        Layout.fillWidth: true
                        text: "Brillo del teclado"
                        color: cc.fg
                        font.pixelSize: 14
                        font.weight: Font.Bold
                    }
                    Text {
                        renderType: cc.txtRender
                        text: cc.kbdMax <= 0 ? "No disponible" : (cc.kbdLevel === 0 ? "Apagada" : "Nivel " + cc.kbdLevel + " de " + cc.kbdMax)
                        color: cc.fg
                        opacity: 0.65
                        font.pixelSize: 11
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    Glyph {
                        Layout.preferredWidth: 16; Layout.preferredHeight: 16; name: "keyboard"; tint: cc.fg; opacity: 0.85
                        MouseArea { anchors.fill: parent; anchors.margins: -5; onClicked: cc.setKbd(cc.kbdLevel - 1) }
                    }
                    TahoeSlider {
                        enabled: cc.kbdMax > 0
                        Layout.fillWidth: true
                        value: cc.kbdMax > 0 ? cc.kbdLevel / cc.kbdMax : 0
                        onPressedChanged: cc.kbdDrag = pressed
                        // el teclado solo tiene unos pocos niveles: se ajusta al más cercano
                        onMoved: (v) => { var n = Math.round(v * cc.kbdMax); if (n !== cc.kbdLevel) cc.setKbd(n) }
                        onReleased: (v) => cc.setKbd(Math.round(v * cc.kbdMax))
                    }
                    Glyph {
                        Layout.preferredWidth: 22; Layout.preferredHeight: 22; name: "keyboardLight"; tint: cc.fg
                        MouseArea { anchors.fill: parent; anchors.margins: -3; onClicked: cc.setKbd(cc.kbdLevel + 1) }
                    }
                }
            }
        }
    }
    Component {
        id: cVol
        // ---------- Sonido ----------
        Glass {
            anchors.fill: parent
            radius: height / 2

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 14
                anchors.topMargin: 11
                anchors.bottomMargin: 8
                spacing: 0
                Text {
                    renderType: cc.txtRender
                    text: "Sonido"
                    color: cc.fg
                    font.pixelSize: 14
                    font.weight: Font.Bold
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    Glyph { Layout.preferredWidth: 16; Layout.preferredHeight: 16; name: cc.muted ? "speakerMuted" : "speakerLow"; tint: cc.fg; opacity: 0.85 }
                    TahoeSlider {
                        id: volSlider
                        Layout.fillWidth: true
                        value: cc.volume
                        onPressedChanged: cc.volDrag = pressed
                        onMoved: (v) => { cc.pendingVol = v; if (!volTimer.running) volTimer.start() }
                        onReleased: (v) => {
                            cc.volume = v
                            cc.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + v.toFixed(2))
                        }
                    }
                    Glyph { Layout.preferredWidth: 22; Layout.preferredHeight: 22; name: "speakerHigh"; tint: cc.fg }
                    Rectangle {
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        radius: 15
                        color: cc.muted ? Qt.rgba(1, 1, 1, 0.9) : Qt.rgba(cc.fg.r, cc.fg.g, cc.fg.b, 0.18)
                        Behavior on color { ColorAnimation { duration: 200 } }
                        scale: mma.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        Glyph {
                            anchors.centerIn: parent
                            width: 17
                            height: 17
                            name: "speakerMuted"
                            tint: cc.muted ? Kirigami.Theme.highlightColor : cc.fg
                        }
                        MouseArea {
                            id: mma
                            anchors.fill: parent
                            onClicked: {
                                cc.muted = !cc.muted
                                cc.run("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle")
                            }
                        }
                    }
                }
            }
        }


    }


    // =====================================================
    //                      CONTENIDO
    // =====================================================
    // Como en Tahoe: los controles salen del icono de la barra, en cascada hacia abajo
    property real originX: baseW - 60      // posición del icono, en coordenadas de esta ventana
    readonly property bool isOpen: !!(cc.host && cc.host.ccOpen)
    // Reloj de la cascada: empieza de cero en cada apertura (así se repite igual todas las veces)
    property real clock: 0       // ms desde que se abrió
    property real shut: 1        // 0 = abierto, 1 = recogido
    NumberAnimation { id: openAnim; target: cc; property: "clock"; from: -40; to: 1100; duration: 1140 }
    NumberAnimation { id: closeAnim; target: cc; property: "shut"; to: 1; duration: 190 }
    onIsOpenChanged: {
        if (isOpen) { closeAnim.stop(); shut = 0; openAnim.restart() }
        else { openAnim.stop(); closeAnim.restart() }
    }
    // la sombra de detrás sigue el mismo reloj que los controles: nace con ellos y se va con ellos
    readonly property real veil: {
        var t = Math.max(0, Math.min(1, clock / 620))
        return t * t * (3 - 2 * t) * (1 - shut)
    }
    // Cada página (principal, Wi-Fi, Bluetooth, bandeja) tiene su propio reloj: al cambiar de página una
    // se recoge hacia el icono y la otra sale de él, igual que al abrir y cerrar el centro de control
    component Cascade: Item {
        id: cs
        property bool on: false
        property real clock: 0
        property real shut: 1
        readonly property bool alive: shut < 0.999
        visible: false
        NumberAnimation { id: csIn; target: cs; property: "clock"; to: 1100 }
        NumberAnimation { id: csOut; target: cs; property: "shut"; to: 1; duration: 190 }
        function sync() {
            if (on) {
                // si se cambia de página se espera un poco a que la anterior se recoja
                var from = cc.veil > 0.9 ? -130 : -40
                csOut.stop(); shut = 0
                csIn.stop(); csIn.from = from; csIn.duration = 1100 - from; csIn.start()
            } else { csIn.stop(); csOut.restart() }
        }
        onOnChanged: sync()
        Component.onCompleted: if (on) sync()
        function reveal(delay) {
            var x = Math.max(0, Math.min(1, (clock - delay) / 440)) - 1
            var out = 1 + 1.9 * x * x * x + 0.9 * x * x      // con un pequeño rebote al final
            return out * (1 - shut * shut * shut)
        }
    }
    Cascade { id: mainC; on: cc.isOpen && cc.page === "main" }
    Cascade { id: wifiC; on: cc.isOpen && cc.page === "wifi" }
    Cascade { id: btC; on: cc.isOpen && cc.page === "bt" }
    Cascade { id: trayC; on: cc.isOpen && cc.page === "tray" }
    // la pieza crece desde el icono; (px, py) es dónde está dentro de la ventana
    component Emerge: Scale {
        property real v: 1
        property real px: 0
        property real py: 0
        origin.x: cc.originX - px
        origin.y: -py
        xScale: cc.grow(v)
        yScale: xScale
    }
    function reveal(delay) { return mainC.reveal(delay) }
    function grow(v) { return 0.45 + 0.55 * v }      // 0 = recogido junto al icono, 1 = en su sitio
    function fade(v) { return Math.max(0, Math.min(1, v * 1.5)) }

    Item {
        id: content
        anchors.fill: parent

        opacity: 1 - cc.shut * cc.shut

        // ================= PÁGINA PRINCIPAL =================
        Item {
            id: mainArea
            width: parent.width
            height: parent.height
            visible: mainC.alive
            enabled: cc.page === "main"

            // Cabecera
            Item {
                id: header
                x: cc.pad; y: cc.pad
                width: cc.baseW - 2 * cc.pad
                height: cc.headerH
                readonly property real app: cc.reveal(30)
                transform: Scale { origin.x: cc.originX - header.x; origin.y: -header.y; xScale: cc.grow(header.app); yScale: xScale }
                opacity: cc.fade(app)
                Rectangle {
                    id: editChip
                    property bool isGlass: true
                    visible: cc.editing
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    height: 30; radius: 15
                    width: editTxt.implicitWidth + 28
                    color: cc.glass(0.82, 0.14)
                    border.width: 1
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.22)
                    LiquidRim { radius: 15 }
                    Text {
                        renderType: cc.txtRender
                        id: editTxt
                        anchors.centerIn: parent
                        text: "Editar controles"
                        color: cc.fg
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }
                }
                // día y fecha, en su cápsula de cristal (con desenfoque)
                Rectangle {
                    id: dateChip
                    property bool isGlass: true
                    visible: !cc.editing
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    height: 30; radius: 15
                    width: dateTxt.implicitWidth + 24
                    color: cc.glass(0.82, 0.14)
                    border.width: 1
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.22)
                    LiquidRim { radius: 15 }
                    property var now: new Date()
                    Timer {
                        interval: 20000; repeat: true; triggeredOnStart: true
                        running: cc.isOpen
                        onTriggered: dateChip.now = new Date()
                    }
                    Text {
                        renderType: cc.txtRender
                        id: dateTxt
                        anchors.centerIn: parent
                        text: {
                            var t = Qt.locale("es_MX").toString(dateChip.now, "dddd d MMM").replace(/\./g, "")
                            return t.charAt(0).toUpperCase() + t.slice(1)
                        }
                        color: cc.fg
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                }
                SmallBtn {
                    id: trayBtn
                    anchors.right: editBtn.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !cc.editing
                    glyph: "grid"
                    text: "Bandeja"
                    onClicked: { cc.trayOpen = -1; cc.page = "tray" }
                }
                SmallBtn {
                    id: editBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: cc.editing ? "check" : "pencil"
                    text: cc.editing ? "Listo" : "Editar"
                    accent: cc.editing
                    onClicked: cc.editing = !cc.editing
                }
            }

            // Cuadrícula
            Flickable {
                id: gridFlick
                readonly property real edge: 9      // aire para los botones de quitar y el temblor
                x: cc.pad - edge
                y: cc.pad + cc.headerH + cc.gap - edge
                width: cc.baseW - 2 * cc.pad + 2 * edge
                // si hay que desplazarse, abajo no lleva margen (asomaría el botón de la fila siguiente)
                readonly property bool scrolls: cc.gridRows * (cc.cell + cc.gap) - cc.gap > cc.gridViewH + 1
                height: cc.gridViewH + (scrolls ? 1 : 2) * edge
                clip: cc.gridRows * (cc.cell + cc.gap) - cc.gap + edge > height + 1    // también mientras cambia de alto
                contentWidth: width
                contentHeight: Math.max(height, cc.gridRows * (cc.cell + cc.gap) - cc.gap + (scrolls ? 2 * edge : 0))
                Behavior on height { NumberAnimation { duration: 310; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                interactive: !cc.dragging && contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                Behavior on contentHeight { NumberAnimation { duration: 250 } }

                Item {
                    id: gridItem
                    x: gridFlick.edge
                    y: gridFlick.edge
                    width: gridFlick.width - 2 * gridFlick.edge
                    height: gridFlick.contentHeight - 2 * gridFlick.edge

                    Repeater {
                        model: tiles
                        delegate: Item {
                            id: tile
                            readonly property string tid: model.tid
                            readonly property var sl: cc.slots[tid]
                            visible: sl !== undefined
                            readonly property real sx: sl ? sl.c * (cc.cell + cc.gap) : 0
                            readonly property real sy: sl ? sl.r * (cc.cell + cc.gap) : 0
                            property bool dragging: false
                            property real dragX: 0
                            property real dragY: 0
                            property real wob: 0
                            // primero las filas de arriba y las más cercanas al icono
                            readonly property real app: cc.reveal(40 + (sl ? sl.r * 58 + Math.max(0, 3 - sl.c) * 22 : 0))
                            transform: Scale { origin.x: cc.originX - cc.pad - tile.x; origin.y: -gridFlick.y - gridFlick.edge - tile.y + gridFlick.contentY; xScale: cc.grow(tile.app); yScale: xScale }

                            x: dragging ? dragX : sx
                            y: dragging ? dragY : sy
                            width: sl ? sl.w * cc.cell + (sl.w - 1) * cc.gap : cc.cell
                            height: sl ? sl.h * cc.cell + (sl.h - 1) * cc.gap : cc.cell
                            z: dragging ? 100 : 0
                            scale: dragging ? 1.06 : 1
                            opacity: sl ? (dragging ? 0.92 : 1) : 0
                            rotation: (cc.editing && !dragging) ? wob : 0
                            Behavior on x { enabled: cc.settled && !tile.dragging; NumberAnimation { duration: 410; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            Behavior on y { enabled: cc.settled && !tile.dragging; NumberAnimation { duration: 410; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            Behavior on width { enabled: cc.settled; NumberAnimation { duration: 410; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            Behavior on height { enabled: cc.settled; NumberAnimation { duration: 410; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            Behavior on opacity { NumberAnimation { duration: 220 } }
                            Behavior on rotation { enabled: !cc.editing; NumberAnimation { duration: 160 } }

                            // Temblor suave en modo edición (como los iconos de iOS)
                            SequentialAnimation on wob {
                                running: cc.editing && !tile.dragging
                                loops: Animation.Infinite
                                NumberAnimation { to: 1.3; duration: 120 + (index % 3) * 25; easing.type: Easing.InOutSine }
                                NumberAnimation { to: -1.3; duration: 120 + ((index + 1) % 3) * 25; easing.type: Easing.InOutSine }
                            }

                            Loader {
                                anchors.fill: parent
                                opacity: cc.fade(tile.app)
                                sourceComponent: cc.compFor(tile.tid)
                                enabled: !cc.editing
                                onLoaded: if (item && item.tid !== undefined) item.tid = tile.tid
                            }

                            // Modo edición: arrastrar para mover
                            MouseArea {
                                id: dragArea
                                anchors.fill: parent
                                enabled: cc.editing
                                visible: cc.editing
                                z: 5
                                property real grabX: 0
                                property real grabY: 0
                                onPressed: (m) => {
                                    grabX = m.x; grabY = m.y
                                    tile.dragX = tile.x; tile.dragY = tile.y
                                    tile.dragging = true
                                    cc.dragging = true
                                }
                                onPositionChanged: (m) => {
                                    if (!tile.dragging) return
                                    var p = dragArea.mapToItem(gridItem, m.x, m.y)
                                    tile.dragX = p.x - grabX
                                    tile.dragY = p.y - grabY
                                    cc.dragOver(tile.tid, p.x, p.y)
                                }
                                onReleased: { tile.dragging = false; cc.dragging = false }
                                onCanceled: { tile.dragging = false; cc.dragging = false }
                            }

                            // Modo edición: quitar el control
                            Rectangle {
                                visible: cc.editing
                                z: 10
                                x: -5; y: -5
                                width: 24; height: 24; radius: 12
                                color: "#e5484d"
                                border.width: 2
                                border.color: Qt.rgba(1, 1, 1, 0.9)
                                scale: cc.editing ? 1 : 0
                                Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.222, 0.12, 0.422, 0.173, 0.688, 0.227, 0.909, 0.28, 1.006, 0.347, 1.128, 0.413, 1.1, 0.48, 1.07, 0.56, 1.034, 0.64, 1, 0.72, 0.993, 0.813, 0.986, 0.907, 1, 1, 1] } }
                                Glyph { anchors.centerIn: parent; width: 12; height: 12; name: "minus"; tint: "white" }
                                MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: cc.removeTile(tile.tid) }
                            }
                        }
                    }
                }
            }

            // Panel "Añadir controles" (modo edición)
            Rectangle {
                id: addPanel
                x: cc.pad
                width: cc.baseW - 2 * cc.pad
                height: cc.notifH
                clip: true
                y: cc.pad + cc.headerH + cc.gap + cc.gridViewH + cc.gap
                radius: 24
                color: Qt.rgba(0.10, 0.11, 0.13, 0.94)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.16)
                opacity: cc.editing ? 1 : 0
                visible: opacity > 0.01
                z: 20
                Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                Behavior on opacity { NumberAnimation { duration: 220 } }
                Column {
                    id: addCol
                    x: 14; y: 9
                    width: parent.width - 28
                    spacing: 5
                    Text {
                        renderType: cc.txtRender
                        text: cc.availIds.length > 0 ? "Añadir controles" : "Todos los controles están en uso"
                        color: "white"
                        opacity: 0.85
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    Flow {
                        width: parent.width
                        spacing: 4
                        Repeater {
                            model: cc.availIds
                            delegate: SmallBtn {
                                glyph: cc.catalog[modelData].g
                                text: cc.catalog[modelData].label
                                onClicked: cc.addTile(modelData)
                            }
                        }
                        SmallBtn {
                            glyph: "refresh"
                            text: "Restablecer"
                            onClicked: cc.resetTiles()
                        }
                    }
                }
            }

                // ---------- Notificaciones recientes ----------
                Glass {
                    id: notifCard
                    readonly property real app: cc.reveal(400)
                    transform: Scale { origin.x: cc.originX - notifCard.x; origin.y: -notifCard.y; xScale: cc.grow(notifCard.app); yScale: xScale }
                    opacity: (cc.editing ? 0 : 1) * cc.fade(app)
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    x: cc.pad
                    y: cc.pad + cc.headerH + cc.gap + cc.gridViewH + cc.gap
                    width: cc.baseW - 2 * cc.pad
                    height: cc.notifH
                    radius: 28
                    Behavior on y { enabled: cc.settled; NumberAnimation { duration: 310; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                    Behavior on height { enabled: cc.settled; NumberAnimation { duration: 310; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: cc.extraH > 0 ? 8 : 12
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: cc.extraH > 0 ? 3 : 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                renderType: cc.txtRender
                                Layout.fillWidth: true
                                text: "Notificaciones"
                                color: cc.fg
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                            Text {
                                renderType: cc.txtRender
                                visible: list.count > 0
                                text: "Borrar"
                                color: cc.fg
                                opacity: 0.8
                                font.pixelSize: 12
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    onClicked: {
                                        // clear() no vacía el historial: se cierra cada notificación
                                        var n = list.count
                                        for (var i = n - 1; i >= 0; i--)
                                            hist.close(hist.index(i, 0))
                                        hist.clear(NotificationManager.Notifications.ClearExpired)
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            ListView {
                                id: list
                                anchors.fill: parent
                                clip: true
                                spacing: 6
                                model: hist
                                boundsBehavior: Flickable.StopAtBounds

                                delegate: Rectangle {
                                    width: list.width
                                    height: Math.max(44, Math.min(58, list.height))
                                    radius: 18
                                    color: Qt.rgba(cc.fg.r, cc.fg.g, cc.fg.b, 0.10)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 12
                                        anchors.topMargin: 6
                                        anchors.bottomMargin: 6
                                        spacing: 10
                                        // Icono real de la aplicación (resuelto desde su .desktop); si no hay, su inicial
                                        Item {
                                            id: nIconBox
                                            Layout.preferredWidth: 28
                                            Layout.preferredHeight: 28
                                            Layout.alignment: Qt.AlignVCenter
                                            readonly property string resolved: cc.host
                                                ? cc.host.appIconFor(model.desktopEntry || "", model.applicationName || "", model.applicationIconName || "") : ""
                                            readonly property string src: resolved !== "" ? resolved : (model.applicationIconName || "")
                                            Component.onCompleted: if (cc.host)
                                                cc.host.requestAppIcon(model.desktopEntry || "", model.applicationName || "", model.applicationIconName || "")
                                            Kirigami.Icon {
                                                anchors.fill: parent
                                                visible: nIconBox.src !== ""
                                                source: nIconBox.src
                                            }
                                            Rectangle {
                                                anchors.fill: parent
                                                visible: nIconBox.src === ""
                                                radius: 8
                                                color: Kirigami.Theme.highlightColor
                                                Text {
                                                    renderType: cc.txtRender
                                                    anchors.centerIn: parent
                                                    text: (model.applicationName || "?").charAt(0).toUpperCase()
                                                    color: Kirigami.Theme.highlightedTextColor
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                }
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 0
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text {
                                                    renderType: cc.txtRender
                                                    Layout.fillWidth: true
                                                    text: model.applicationName || ""
                                                    color: cc.fg
                                                    opacity: 0.6
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    renderType: cc.txtRender
                                                    text: cc.ago(model.created)
                                                    color: cc.fg
                                                    opacity: 0.6
                                                    font.pixelSize: 10
                                                }
                                            }
                                            Text {
                                                renderType: cc.txtRender
                                                Layout.fillWidth: true
                                                text: model.summary || ""
                                                color: cc.fg
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                            }
                                            Text {
                                                renderType: cc.txtRender
                                                Layout.fillWidth: true
                                                text: (model.body || "").replace(/<[^>]*>/g, "").replace(/\n/g, " ")
                                                color: cc.fg
                                                opacity: 0.8
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                            }
                                        }
                                        Glyph {
                                            Layout.preferredWidth: 14
                                            Layout.preferredHeight: 14
                                            Layout.alignment: Qt.AlignVCenter
                                            name: "close"
                                            tint: cc.fg
                                            opacity: 0.6
                                            MouseArea {
                                                anchors.fill: parent
                                                anchors.margins: -8
                                                onClicked: hist.close(hist.index(index, 0))
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                renderType: cc.txtRender
                                anchors.centerIn: parent
                                visible: list.count === 0
                                text: "Sin notificaciones"
                                color: cc.fg
                                opacity: 0.6
                                font.pixelSize: 12
                            }
                        }
                    }
                }

        }

        // ================= PÁGINA DE RED (WI-FI Y ETHERNET) =================
        Item {
            id: wifiPage
            width: parent.width
            height: parent.height
            visible: wifiC.alive
            enabled: cc.page === "wifi"

            PageHeader {
                id: wHead
                readonly property real v: wifiC.reveal(0)
                opacity: cc.fade(v)
                transform: Emerge { v: wHead.v; px: wHead.x; py: wHead.y }
                x: cc.pad; y: cc.pad
                width: cc.baseW - 2 * cc.pad
                title: !cc.wifiHw && cc.ethHw ? "Ethernet" : (cc.wifiHw && cc.ethHw ? "Wi-Fi y red" : "Wi-Fi")
                showToggle: cc.wifiHw || cc.ethDev !== ""
                on: cc.wifiHw ? cc.wifiOn : cc.ethConn
                onBack: cc.page = "main"
                onToggled: {
                    if (cc.wifiHw) cc.setWifi(!cc.wifiOn)
                    else if (cc.ethDev !== "") cc.setEth(cc.ethDev, !cc.ethConn)
                }
            }

            // Interfaces Ethernet detectadas
            Column {
                id: ethCol
                visible: ethModel.count > 0
                x: cc.pad
                y: wHead.y + wHead.height + 14
                width: cc.baseW - 2 * cc.pad
                spacing: 8
                Repeater {
                    model: ethModel
                    delegate: Glass {
                        id: ecard
                        required property string dev
                        required property bool active
                        required property bool carrier
                        required property string speed
                        required property string ip4
                        required property string mac
                        required property string conn
                        required property int index
                        readonly property bool isBusy: cc.ethBusyDev === ecard.dev
                        readonly property bool effectiveActive: isBusy ? cc.ethBusyTarget : ecard.active
                        readonly property real v: wifiC.reveal(40 + index * 35)
                        opacity: cc.fade(v)
                        transform: Emerge { v: ecard.v; px: ethCol.x; py: ethCol.y + ecard.y }
                        width: ethCol.width
                        height: 86
                        radius: 24
                        RowLayout {
                            x: 14; y: 10; width: parent.width - 28; height: 36
                            spacing: 10
                            Rectangle {
                                id: eIconBg
                                Layout.preferredWidth: 36; Layout.preferredHeight: 36
                                radius: 18
                                color: ecard.effectiveActive ? Kirigami.Theme.highlightColor
                                                             : Qt.rgba(cc.fg.r, cc.fg.g, cc.fg.b, 0.16)
                                Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                SequentialAnimation on opacity {
                                    running: ecard.isBusy
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.45; duration: 420; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1.0; duration: 420; easing.type: Easing.InOutSine }
                                }
                                onVisibleChanged: if (!ecard.isBusy) opacity = 1.0
                                Connections {
                                    target: ecard
                                    function onIsBusyChanged() { if (!ecard.isBusy) eIconBg.opacity = 1.0 }
                                }
                                Glyph {
                                    anchors.centerIn: parent; width: 20; height: 20
                                    name: "ethernet"; level: ecard.effectiveActive ? 1 : -1
                                    tint: ecard.effectiveActive ? "white" : cc.fg
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    renderType: cc.txtRender
                                    Layout.fillWidth: true
                                    text: ecard.conn !== "" ? ecard.conn : ("Ethernet (" + ecard.dev + ")")
                                    color: cc.fg
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: cc.txtRender
                                    Layout.fillWidth: true
                                    text: ecard.isBusy
                                        ? (cc.ethBusyTarget ? "Conectando..." : "Desconectando...")
                                        : (ecard.active
                                            ? ("Conectada" + (ecard.speed && ecard.speed !== "unknown" ? " · " + ecard.speed : ""))
                                            : (ecard.carrier ? "Desconectada · Cable conectado" : "Cable desconectado"))
                                    color: ecard.effectiveActive ? Kirigami.Theme.highlightColor : cc.fg
                                    Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                    opacity: ecard.effectiveActive ? 1 : 0.65
                                    Behavior on opacity { NumberAnimation { duration: 200 } }
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        RowLayout {
                            x: 14; y: 50; width: parent.width - 28
                            spacing: 8
                            SmallBtn {
                                busy: ecard.isBusy
                                glyph: ecard.isBusy ? "ethernet" : (ecard.active ? "close" : "ethernet")
                                text: ecard.isBusy
                                    ? (cc.ethBusyTarget ? "Conectando..." : "Desconectando...")
                                    : (ecard.active ? "Desconectar" : "Conectar")
                                accent: !ecard.effectiveActive && ecard.carrier
                                onClicked: cc.setEth(ecard.dev, !ecard.active)
                            }
                            Text {
                                renderType: cc.txtRender
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                text: ecard.dev + (ecard.ip4 !== "" ? " · " + ecard.ip4 : "")
                                color: cc.fg
                                opacity: 0.6
                                font.pixelSize: 11
                                elide: Text.ElideLeft
                            }
                        }
                    }
                }
            }

            // Tarjeta de detalles de red cuando el equipo no tiene Wi-Fi
            Glass {
                id: ethInfoCard
                readonly property var primaryEth: cc.ethDevs.length > 0 ? cc.ethDevs[0] : null
                readonly property real v: wifiC.reveal(100)
                opacity: cc.fade(v)
                transform: Emerge { v: ethInfoCard.v; px: ethInfoCard.x; py: ethInfoCard.y }
                visible: !cc.wifiHw && primaryEth !== null
                x: cc.pad
                y: ethCol.y + ethCol.height + 12
                width: cc.baseW - 2 * cc.pad
                height: ethInfoCol.implicitHeight + 28
                radius: 24
                ColumnLayout {
                    id: ethInfoCol
                    x: 14; y: 14
                    width: parent.width - 28
                    spacing: 8
                    Text {
                        renderType: cc.txtRender
                        text: "Detalles de la conexión"
                        color: cc.fg
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { renderType: cc.txtRender; text: "Interfaz"; color: cc.fg; opacity: 0.65; font.pixelSize: 12 }
                        Item { Layout.fillWidth: true }
                        Text { renderType: cc.txtRender; text: ethInfoCard.primaryEth ? ethInfoCard.primaryEth.dev : ""; color: cc.fg; font.pixelSize: 12; font.weight: Font.DemiBold }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!(ethInfoCard.primaryEth && ethInfoCard.primaryEth.ip4)
                        Text { renderType: cc.txtRender; text: "Dirección IPv4"; color: cc.fg; opacity: 0.65; font.pixelSize: 12 }
                        Item { Layout.fillWidth: true }
                        Text { renderType: cc.txtRender; text: ethInfoCard.primaryEth ? ethInfoCard.primaryEth.ip4 : ""; color: cc.fg; font.pixelSize: 12; font.weight: Font.DemiBold }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!(ethInfoCard.primaryEth && ethInfoCard.primaryEth.mac)
                        Text { renderType: cc.txtRender; text: "Dirección MAC"; color: cc.fg; opacity: 0.65; font.pixelSize: 12 }
                        Item { Layout.fillWidth: true }
                        Text { renderType: cc.txtRender; text: ethInfoCard.primaryEth ? ethInfoCard.primaryEth.mac : ""; color: cc.fg; font.pixelSize: 12 }
                    }
                    Row {
                        topPadding: 4
                        SmallBtn {
                            glyph: "sliders"
                            text: "Ajustes de red"
                            onClicked: {
                                cc.closeCC()
                                cc.run("if [ -x \"$HOME/.local/bin/cristal-settings\" ]; then \"$HOME/.local/bin/cristal-settings\" wifi; else systemsettings kcm_networkmanagement; fi")
                            }
                        }
                    }
                }
            }

            Text {
                renderType: cc.txtRender
                visible: cc.wifiHw && !cc.wifiOn
                anchors.horizontalCenter: parent.horizontalCenter
                y: ethCol.visible ? (ethCol.y + ethCol.height + 54) : (parent.height / 2 - height / 2)
                text: "Wi-Fi desactivado"
                color: cc.fg
                opacity: cc.fade(wifiC.reveal(80))
                Glass { z: -1; anchors.centerIn: parent; width: parent.paintedWidth + 30; height: parent.paintedHeight + 16; radius: height / 2 }
                font.pixelSize: 14
            }

            // Red Wi-Fi actual
            Glass {
                id: curCard
                readonly property real v: wifiC.reveal(60)
                opacity: cc.fade(v)
                transform: Emerge { v: curCard.v; px: curCard.x; py: curCard.y }
                visible: cc.wifiHw && cc.wifiOn && cc.activeNet !== null
                x: cc.pad
                y: ethCol.visible ? (ethCol.y + ethCol.height + 10) : (wHead.y + wHead.height + 14)
                width: cc.baseW - 2 * cc.pad
                height: 84
                radius: 24
                RowLayout {
                    x: 14; y: 10; width: parent.width - 28; height: 36
                    spacing: 10
                    Rectangle {
                        Layout.preferredWidth: 36; Layout.preferredHeight: 36
                        radius: 18
                        color: Kirigami.Theme.highlightColor
                        Glyph { anchors.centerIn: parent; width: 20; height: 20; name: "wifiSig"; level: cc.activeNet ? cc.activeNet.signal / 100 : 0; tint: "white" }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            renderType: cc.txtRender
                            Layout.fillWidth: true
                            text: cc.activeNet ? cc.activeNet.ssid : ""
                            color: cc.fg
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                        Text { text: "Conectada"; color: Kirigami.Theme.highlightColor; font.pixelSize: 12; renderType: cc.txtRender }
                    }
                }
                Row {
                    x: 14; y: 48
                    spacing: 8
                    SmallBtn { glyph: "close"; text: "Desconectar"; onClicked: cc.wifiDisconnect() }
                    SmallBtn { glyph: "trash"; text: "Olvidar"; onClicked: { if (cc.activeNet) cc.wifiForget(cc.activeNet) } }
                }
            }

            // Cabecera de la lista
            Item {
                id: listHead
                readonly property real v: wifiC.reveal(110)
                opacity: cc.fade(v)
                transform: Emerge { v: listHead.v; px: listHead.x; py: listHead.y }
                visible: cc.wifiHw && cc.wifiOn
                x: cc.pad + 4
                y: (curCard.visible ? curCard.y + curCard.height : (ethCol.visible ? ethCol.y + ethCol.height : wHead.y + wHead.height)) + 14
                width: cc.baseW - 2 * cc.pad - 8
                height: 30
                Glass {
                    anchors.verticalCenter: parent.verticalCenter
                    x: -4; width: wSec.implicitWidth + 24; height: 30; radius: 15
                }
                Text {
                    renderType: cc.txtRender
                    id: wSec
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Redes disponibles"
                    color: cc.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                SmallBtn {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "refresh"
                    text: "Buscar"
                    onClicked: cc.rescanWifi()
                }
            }

            ListView {
                id: wifiList
                visible: cc.wifiHw && cc.wifiOn
                x: cc.pad
                y: listHead.y + listHead.height + 6
                width: cc.baseW - 2 * cc.pad
                height: Math.max(0, wifiMsgText.y - y - 6)
                clip: true
                spacing: 0
                model: cc.otherNets
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: nrow
                    readonly property real v: wifiC.reveal(160 + Math.min(index, 6) * 45)
                    opacity: cc.fade(v)
                    transform: Emerge { v: nrow.v; px: wifiList.x; py: wifiList.y + nrow.y - wifiList.contentY }
                    width: wifiList.width
                    readonly property var n: modelData
                    readonly property bool sel: cc.wifiSel === n.ssid
                    height: sel ? 60 + 54 : 60
                    Behavior on height { NumberAnimation { duration: 290; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                    clip: true

                    ListRow {
                        x: 0; y: 0
                        width: parent.width
                        height: 54
                        glyph: "wifiSig"
                        level: n.signal / 100
                        title: n.ssid
                        sub: n.known ? "Guardada" : (n.sec !== "" && n.sec !== "--" ? n.sec : "Abierta")
                        lock: n.sec !== "" && n.sec !== "--"
                        onClicked: cc.wifiTap(n)
                    }
                    // Contraseña
                    Item {
                        visible: nrow.sel
                        x: 6; y: 58
                        width: parent.width - 12
                        height: 50
                        Rectangle {
                            id: pwBox
                            anchors.left: parent.left
                            anchors.right: goBtn.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            height: 38
                            radius: 19
                            color: Qt.rgba(cc.fg.r, cc.fg.g, cc.fg.b, 0.12)
                            border.width: pwIn.activeFocus ? 2 : 1
                            border.color: pwIn.activeFocus ? Kirigami.Theme.highlightColor : Qt.rgba(cc.fg.r, cc.fg.g, cc.fg.b, 0.25)
                            TextInput {
                                id: pwIn
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: TextInput.Password
                                color: cc.fg
                                font.pixelSize: 14
                                clip: true
                                text: cc.wifiPw
                                onTextChanged: cc.wifiPw = text
                                onAccepted: if (text !== "") cc.wifiConnect(n, text)
                                Component.onCompleted: if (nrow.sel) forceActiveFocus()
                            }
                            Text {
                                renderType: cc.txtRender
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                verticalAlignment: Text.AlignVCenter
                                visible: pwIn.text === ""
                                text: "Contraseña"
                                color: cc.fg
                                opacity: 0.45
                                font.pixelSize: 14
                            }
                        }
                        SmallBtn {
                            id: goBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Conectar"
                            accent: true
                            onClicked: if (cc.wifiPw !== "") cc.wifiConnect(n, cc.wifiPw)
                        }
                    }
                }
            }

            Text {
                renderType: cc.txtRender
                id: wifiMsgText
                readonly property real v: wifiC.reveal(300)
                opacity: cc.fade(v)
                transform: Emerge { v: wifiMsgText.v; px: wifiMsgText.x; py: wifiMsgText.y }
                x: cc.pad + 4
                y: parent.height - cc.pad - height - 2
                width: cc.baseW - 2 * cc.pad - 8
                height: 18
                text: cc.wifiMsg
                Glass { z: -1; visible: parent.text !== ""; x: -8; anchors.verticalCenter: parent.verticalCenter
                        width: parent.paintedWidth + 18; height: 26; radius: 13 }
                color: cc.fg
                font.pixelSize: 12
                elide: Text.ElideRight
            }
        }

        // ================= PÁGINA DE BLUETOOTH =================
        Item {
            id: btPage
            width: parent.width
            height: parent.height
            visible: btC.alive
            enabled: cc.page === "bt"

            PageHeader {
                id: bHead
                readonly property real v: btC.reveal(0)
                opacity: cc.fade(v)
                transform: Emerge { v: bHead.v; px: bHead.x; py: bHead.y }
                x: cc.pad; y: cc.pad
                width: cc.baseW - 2 * cc.pad
                title: "Bluetooth"
                on: cc.btOn
                onBack: cc.page = "main"
                onToggled: cc.setBt(!cc.btOn)
            }

            Text {
                renderType: cc.txtRender
                visible: !cc.btOn
                anchors.centerIn: parent
                text: "Bluetooth desactivado"
                color: cc.fg
                opacity: cc.fade(btC.reveal(80))
                Glass { z: -1; anchors.centerIn: parent; width: parent.paintedWidth + 30; height: parent.paintedHeight + 16; radius: height / 2 }
                font.pixelSize: 14
            }

            Item {
                id: btListHead
                readonly property real v: btC.reveal(90)
                opacity: cc.fade(v)
                transform: Emerge { v: btListHead.v; px: btListHead.x; py: btListHead.y }
                visible: cc.btOn
                x: cc.pad + 4
                y: bHead.y + bHead.height + 14
                width: cc.baseW - 2 * cc.pad - 8
                height: 30
                Glass {
                    anchors.verticalCenter: parent.verticalCenter
                    x: -4; width: bSec.implicitWidth + 24; height: 30; radius: 15
                }
                Text {
                    renderType: cc.txtRender
                    id: bSec
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Dispositivos"
                    color: cc.fg
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                SmallBtn {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "refresh"
                    text: cc.btScanning ? "Buscando…" : "Buscar"
                    onClicked: if (!cc.btScanning) cc.btScan()
                }
            }

            ListView {
                id: btList
                visible: cc.btOn
                x: cc.pad
                y: btListHead.y + btListHead.height + 6
                width: cc.baseW - 2 * cc.pad
                height: btMsgText.y - y - 6
                clip: true
                model: cc.btDevs
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: brow
                    readonly property real v: btC.reveal(140 + Math.min(index, 6) * 45)
                    opacity: cc.fade(v)
                    transform: Emerge { v: brow.v; px: btList.x; py: btList.y + brow.y - btList.contentY }
                    width: btList.width
                    height: 60
                    readonly property var dv: modelData
                    ListRow {
                        width: parent.width
                        height: 54
                        glyph: "bluetooth"
                        hi: dv.connected
                        title: dv.name
                        sub: cc.btBusyMac === dv.mac ? "Espera…" : (dv.connected ? "Conectado" : (dv.known ? "Emparejado" : "Disponible"))
                        onClicked: cc.btTap(dv)
                    }
                }
                Text {
                    renderType: cc.txtRender
                    anchors.centerIn: parent
                    visible: cc.btDevs.length === 0
                    text: "Sin dispositivos. Pulsa Buscar."
                    color: cc.fg
                    opacity: 1
                    Glass { z: -1; anchors.centerIn: parent; width: parent.paintedWidth + 30; height: parent.paintedHeight + 16; radius: height / 2 }
                    font.pixelSize: 13
                }
            }

            Text {
                renderType: cc.txtRender
                id: btMsgText
                readonly property real v: btC.reveal(300)
                opacity: cc.fade(v)
                transform: Emerge { v: btMsgText.v; px: btMsgText.x; py: btMsgText.y }
                x: cc.pad + 4
                y: parent.height - cc.pad - height - 2
                width: cc.baseW - 2 * cc.pad - 8
                height: 18
                text: cc.btMsg
                Glass { z: -1; visible: parent.text !== ""; x: -8; anchors.verticalCenter: parent.verticalCenter
                        width: parent.paintedWidth + 18; height: 26; radius: 13 }
                color: cc.fg
                font.pixelSize: 12
                elide: Text.ElideRight
            }
        }

        // ================= PÁGINA DE LA BANDEJA DEL SISTEMA =================
        Item {
            id: trayPage
            width: parent.width
            height: parent.height
            visible: trayC.alive
            enabled: cc.page === "tray"

            PageHeader {
                id: tHead
                readonly property real v: trayC.reveal(0)
                opacity: cc.fade(v)
                transform: Emerge { v: tHead.v; px: tHead.x; py: tHead.y }
                x: cc.pad; y: cc.pad
                width: cc.baseW - 2 * cc.pad
                title: "Bandeja del sistema"
                showToggle: false
                onBack: cc.page = "main"
            }
            Text {
                renderType: cc.txtRender
                visible: !cc.host || cc.host.trayItems.length === 0
                anchors.centerIn: parent
                text: "Ninguna aplicación en la bandeja"
                color: cc.fg
                opacity: cc.fade(trayC.reveal(80))
                Glass { z: -1; anchors.centerIn: parent; width: parent.paintedWidth + 30; height: parent.paintedHeight + 16; radius: height / 2 }
                font.pixelSize: 14
            }
            ListView {
                id: trayList
                x: cc.pad
                y: tHead.y + tHead.height + 14
                width: cc.baseW - 2 * cc.pad
                height: parent.height - y - cc.pad
                clip: true
                spacing: 8
                model: cc.host ? cc.host.trayItems : []
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: trd
                    readonly property real v: trayC.reveal(90 + Math.min(trd.index, 7) * 45)
                    opacity: cc.fade(v)
                    transform: Emerge { v: trd.v; px: trayList.x; py: trayList.y + trd.y - trayList.contentY }
                    required property int index
                    required property var modelData
                    readonly property bool open: cc.trayOpen === index
                    width: trayList.width
                    height: 54 + (open ? menuBox.implicitHeight + 8 : 0)
                    clip: true
                    Behavior on height { NumberAnimation { duration: 340; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

                    Glass {
                        id: trHead
                        width: parent.width
                        height: 54
                        radius: 20
                        scale: trm.pressed ? 0.98 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        MouseArea {
                            id: trm
                            anchors.fill: parent
                            onClicked: {
                                if (trd.open) { cc.trayOpen = -1; return }
                                cc.trayOpen = trd.index
                                if (cc.host) cc.host.openTrayMenu(trd.modelData)
                            }
                        }
                        Item {
                            x: 12; y: 11; width: 32; height: 32
                            Kirigami.Icon {
                                id: trKi
                                anchors.fill: parent
                                source: trd.modelData.icon !== "" ? trd.modelData.icon : (trd.modelData.file !== "" ? "file://" + trd.modelData.file : "")
                                visible: valid
                            }
                            Image {
                                anchors.fill: parent
                                source: trd.modelData.file !== "" ? "file://" + trd.modelData.file : ""
                                visible: !trKi.valid
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                            }
                        }
                        Text {
                            renderType: cc.txtRender
                            x: 56; width: parent.width - 56 - 40
                            anchors.verticalCenter: parent.verticalCenter
                            text: trd.modelData.title
                            color: cc.fg
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Glyph {
                            anchors.right: parent.right; anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14
                            name: "chevR"
                            tint: cc.fg
                            opacity: 0.6
                            rotation: trd.open ? 90 : 0
                            Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
                        }
                    }

                    // Menú propio de la aplicación (el que ella publica por dbusmenu)
                    Column {
                        id: menuBox
                        y: 62
                        width: parent.width
                        spacing: 2
                        opacity: trd.open ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }

                        // "Abrir" solo aparece si la app no publica un menú propio (si lo publica, ya trae su opción)
                        Rectangle {
                            visible: trd.open && cc.host && cc.host.trayLoaded && cc.host.trayRows.length === 0
                            width: parent.width; height: visible ? 34 : 0; radius: 10
                            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, oMa.containsMouse ? 0.16 : 0.06)
                            Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "Abrir"; color: cc.fg; font.pixelSize: 13; font.weight: Font.DemiBold; renderType: cc.txtRender }
                            MouseArea { id: oMa; anchors.fill: parent; hoverEnabled: true
                                        onClicked: if (cc.host) cc.host.trayActivate(trd.modelData) }
                        }
                        Repeater {
                            model: (trd.open && cc.host) ? cc.host.trayRows : []
                            delegate: Item {
                                id: mr
                                required property var modelData
                                width: menuBox.width
                                height: modelData.type === "separator" ? 9 : 34
                                Rectangle {
                                    visible: mr.modelData.type === "separator"
                                    anchors.centerIn: parent
                                    width: parent.width - 20; height: 1
                                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.18)
                                }
                                Rectangle {
                                    visible: mr.modelData.type !== "separator"
                                    anchors.fill: parent
                                    radius: 10
                                    readonly property bool usable: mr.modelData.enabled && !mr.modelData.parent
                                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b,
                                                   (mrMa.containsMouse && usable) ? 0.16 : 0.06)
                                    Text {
                                        renderType: cc.txtRender
                                        x: 14 + mr.modelData.depth * 14
                                        width: parent.width - x - 36
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: mr.modelData.label
                                        elide: Text.ElideRight
                                        color: cc.fg
                                        opacity: parent.usable ? 1 : 0.5
                                        font.pixelSize: 13
                                        font.weight: mr.modelData.parent ? Font.DemiBold : Font.Normal
                                    }
                                    Glyph {
                                        visible: mr.modelData.checked
                                        anchors.right: parent.right; anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 14; height: 14
                                        name: "check"; tint: cc.fg
                                    }
                                    MouseArea {
                                        id: mrMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: parent.usable
                                        onClicked: if (cc.host) cc.host.trayClickRow(mr.modelData.id)
                                    }
                                }
                            }
                        }
                        // Si la app no publica su menú, se le pide que muestre el suyo
                        Rectangle {
                            visible: trd.open && cc.host && cc.host.trayLoaded && cc.host.trayRows.length === 0
                            width: parent.width; height: visible ? 34 : 0; radius: 10
                            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, cMa.containsMouse ? 0.16 : 0.06)
                            Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "Mostrar el menú de la aplicación"; color: cc.fg; font.pixelSize: 13; renderType: cc.txtRender }
                            MouseArea { id: cMa; anchors.fill: parent; hoverEnabled: true
                                        onClicked: { var g = trd.mapToGlobal(trd.width / 2, 40); cc.host.trayContext(trd.modelData, g.x, g.y) } }
                        }
                    }
                }
            }
        }

        // ================= PÁGINA: REPRODUCTOR GRANDE (mantener pulsado el reproductor) =================
        Item {
            id: playerPage
            width: parent.width
            height: parent.height
            visible: opacity > 0.01
            opacity: cc.page === "player" ? 1 : 0
            scale: cc.page === "player" ? 1 : 0.94
            transformOrigin: Item.Top
            Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1] } }
            Behavior on scale { NumberAnimation { duration: 520; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }

            // tocar debajo de la tarjeta cierra, como tocar fuera
            MouseArea { y: bp.height; width: parent.width; height: Math.max(0, parent.height - bp.height); onClicked: if (cc.host) cc.host.ccOpen = false }
            Item {
                    id: bp
                    width: parent.width
                    height: Math.min(parent.height, 580)
                    readonly property real coverSize: Math.min(width - 104, height - 332)

                    // ---------- Fondo inmersivo: carátula desenfocada en movimiento ----------
                    Item {
                        id: bpSrc
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0; color: "#3a2f55" }
                                GradientStop { position: 1; color: "#1b1d2b" }
                            }
                        }
                        Image {
                            id: bpArt
                            source: cc.artSrc
                            asynchronous: true
                            sourceSize: Qt.size(96, 96)
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            visible: false
                            width: 4; height: 4
                        }
                        Repeater {
                            model: [
                                { s: 640, dx: 90,  dy: 60,  rd: 46000, dir: 1,  t: 11000, op: 1.0 },
                                { s: 520, dx: -110, dy: 120, rd: 33000, dir: -1, t: 13000, op: 0.9 },
                                { s: 430, dx: 80,  dy: -140, rd: 27000, dir: 1,  t: 9000,  op: 0.85 }
                            ]
                            delegate: Image {
                                required property var modelData
                                required property int index
                                source: cc.artSrc
                                sourceSize: Qt.size(96, 96)
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                opacity: (bpArt.status === Image.Ready) ? modelData.op : 0
                                Behavior on opacity { NumberAnimation { duration: 700 } }
                                width: modelData.s; height: modelData.s
                                property real driftX: 0
                                property real driftY: 0
                                x: bpSrc.width / 2 - width / 2 + driftX + (index - 1) * 40
                                y: bpSrc.height * (0.22 + index * 0.28) - height / 2 + driftY
                                NumberAnimation on rotation {
                                    from: 0; to: 360 * modelData.dir
                                    duration: modelData.rd
                                    loops: Animation.Infinite
                                    running: (cc.page === "player")
                                }
                                SequentialAnimation on driftX {
                                    loops: Animation.Infinite
                                    running: (cc.page === "player")
                                    NumberAnimation { to: modelData.dx; duration: modelData.t; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: -modelData.dx; duration: modelData.t; easing.type: Easing.InOutSine }
                                }
                                SequentialAnimation on driftY {
                                    loops: Animation.Infinite
                                    running: (cc.page === "player")
                                    NumberAnimation { to: modelData.dy; duration: modelData.t * 1.3; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: -modelData.dy; duration: modelData.t * 1.3; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                    }
                    Rectangle {
                        id: bpMask
                        anchors.fill: parent
                        radius: 26
                        visible: false
                        layer.enabled: true
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: bpSrc
                        blurEnabled: true
                        blur: 1.0
                        blurMax: 64
                        saturation: 0.45
                        brightness: -0.05
                        autoPaddingEnabled: false
                        maskEnabled: true
                        maskSource: bpMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                    // Oscurecido para legibilidad (más fuerte abajo)
                    Rectangle {
                        anchors.fill: parent
                        radius: 26
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.18) }
                            GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.30) }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.52) }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 26
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.22)
                    }
                    // Absorbe los clics sobre el fondo
                    MouseArea { anchors.fill: parent }

                    // ---------- Barra superior ----------
                    Item {
                        id: bpTop
                        x: 16; y: 16; width: parent.width - 32; height: 38
                        opacity: cc.pst(0.0)
                        transform: Translate { y: (1 - cc.pst(0.0)) * -14 }
                        Rectangle {
                            id: bpBack
                            width: 38; height: 38; radius: 19
                            color: Qt.rgba(1, 1, 1, bbm.containsMouse ? 0.30 : 0.18)
                            scale: bbm.pressed ? 0.9 : 1
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            Image {
                                anchors.centerIn: parent
                                width: 22; height: 22
                                sourceSize: Qt.size(88, 88)
                                source: cc.svg("back", Qt.rgba(1, 1, 1, 1))
                            }
                            MouseArea {
                                id: bbm
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: cc.page = "main"
                            }
                        }
                        Text {
                            renderType: cc.txtRender
                            anchors.centerIn: parent
                            text: "Reproduciendo"
                            color: Qt.rgba(1, 1, 1, 0.75)
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        Rectangle {
                            anchors.right: parent.right
                            width: 38; height: 38; radius: 19
                            color: Qt.rgba(1, 1, 1, xcm.containsMouse ? 0.30 : 0.18)
                            scale: xcm.pressed ? 0.9 : 1
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            Image {
                                anchors.centerIn: parent
                                width: 20; height: 20
                                sourceSize: Qt.size(80, 80)
                                source: cc.svg("close", Qt.rgba(1, 1, 1, 1))
                            }
                            MouseArea {
                                id: xcm
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: if (cc.host) cc.host.ccOpen = false
                            }
                        }
                    }

                    // ---------- Carátula grande ----------
                    Item {
                        id: bpCover
                        width: bp.coverSize; height: width
                        x: (bp.width - width) / 2
                        y: 66 + (1 - cc.pst(0.08)) * 36
                        opacity: cc.pst(0.08)
                        transformOrigin: Item.Center
                        scale: cc.playing ? 1.0 : 0.86
                        Behavior on scale { NumberAnimation { duration: 620; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                        Image {
                            id: bpCoverImg
                            anchors.fill: parent
                            source: cc.artSrc
                            asynchronous: true
                            sourceSize: Qt.size(640, 640)
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            visible: false
                            layer.enabled: true
                        }
                        Rectangle {
                            id: bpCoverMask
                            anchors.fill: parent
                            radius: 24
                            visible: false
                            layer.enabled: true
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 24
                            color: Qt.rgba(1, 1, 1, 0.14)
                            visible: bpCoverImg.status !== Image.Ready
                            Image {
                                anchors.centerIn: parent
                                width: 84; height: 84
                                sourceSize: Qt.size(240, 240)
                                source: cc.svg("note", Qt.rgba(1, 1, 1, 0.8))
                            }
                        }
                        MultiEffect {
                            anchors.fill: parent
                            source: bpCoverImg
                            visible: bpCoverImg.status === Image.Ready
                            maskEnabled: true
                            maskSource: bpCoverMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                            shadowEnabled: true
                            shadowColor: "black"
                            shadowOpacity: 0.55
                            shadowBlur: 1.0
                            shadowVerticalOffset: 14
                        }
                    }

                    // ---------- Título, artista y ecualizador ----------
                    Item {
                        id: bpInfo
                        x: 28; width: bp.width - 56
                        y: bpCover.y + bpCover.height + 18 + (1 - cc.pst(0.2)) * 20
                        height: 62
                        opacity: cc.pst(0.2)
                        Text {
                            renderType: cc.txtRender
                            id: bpTitle
                            width: parent.width - 40
                            text: cc.mTitle
                            color: Qt.rgba(1, 1, 1, 1)
                            font.pixelSize: 23
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                        Text {
                            renderType: cc.txtRender
                            y: bpTitle.height + 2
                            width: parent.width - 40
                            text: cc.mArtist
                            color: Qt.rgba(1, 1, 1, 0.68)
                            font.pixelSize: 17
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Repeater {
                                model: 4
                                delegate: Rectangle {
                                    required property int index
                                    width: 4; radius: 2
                                    anchors.bottom: parent.bottom
                                    color: Qt.rgba(1, 1, 1, 1)
                                    height: 6
                                    SequentialAnimation on height {
                                        running: cc.playing && (cc.page === "player")
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 24 - index * 3; duration: 330 + index * 90; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 6 + index * 2; duration: 380 + index * 70; easing.type: Easing.InOutSine }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Progreso ----------
                    Item {
                        id: bpProg
                        x: 28; width: bp.width - 56
                        y: bpInfo.y + bpInfo.height + 10 + (1 - cc.pst(0.3)) * 16
                        height: 42
                        opacity: cc.pst(0.3)
                        readonly property real frac: cc.host.mLen > 0 ? Math.max(0, Math.min(1, cc.host.mPos / cc.host.mLen)) : 0
                        Rectangle {
                            y: 6; width: parent.width
                            height: bpPm.pressed ? 10 : 6
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.25)
                            Behavior on height { NumberAnimation { duration: 120 } }
                            Rectangle {
                                width: Math.max(parent.height, bpProg.frac * parent.width)
                                height: parent.height
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 1)
                                Behavior on width { NumberAnimation { duration: cc.playing ? 1000 : 200; easing.type: Easing.Linear } }
                            }
                        }
                        Text { y: 22; text: cc.host.fmtTime(cc.host.mPos); color: Qt.rgba(1, 1, 1, 0.66); font.pixelSize: 12; renderType: cc.txtRender }
                        Text {
                            renderType: cc.txtRender
                            y: 22; anchors.right: parent.right
                            text: cc.host.mLen > 0 ? cc.host.fmtTime(cc.host.mLen) : "--:--"
                            color: Qt.rgba(1, 1, 1, 0.66); font.pixelSize: 12
                        }
                        MouseArea {
                            id: bpPm
                            width: parent.width; height: 22
                            enabled: cc.host.mLen > 0
                            function seek(mx) {
                                var f = Math.max(0, Math.min(1, mx / width))
                                cc.host.mPos = f * cc.host.mLen
                                cc.run("playerctl position " + (f * cc.host.mLen).toFixed(1))
                            }
                            onPressed: (m) => seek(m.x)
                            onPositionChanged: (m) => seek(m.x)
                        }
                    }

                    // ---------- Controles ----------
                    Row {
                        id: bpCtl
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: bpProg.y + bpProg.height + 10 + (1 - cc.pst(0.4)) * 16
                        spacing: 46
                        opacity: cc.pst(0.4)
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40; height: 40
                            sourceSize: Qt.size(160, 160)
                            source: cc.svg("prev", Qt.rgba(1, 1, 1, 1))
                            scale: bpPv.pressed ? 0.78 : 1
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            MouseArea { id: bpPv; anchors.fill: parent; anchors.margins: -8; onClicked: cc.run("playerctl previous") }
                        }
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 62; height: 62
                            sourceSize: Qt.size(248, 248)
                            source: cc.svg(cc.playing ? "pause" : "play", Qt.rgba(1, 1, 1, 1))
                            scale: bpPp.pressed ? 0.82 : 1
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            MouseArea { id: bpPp; anchors.fill: parent; anchors.margins: -8; onClicked: cc.run("playerctl play-pause") }
                        }
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40; height: 40
                            sourceSize: Qt.size(160, 160)
                            source: cc.svg("next", Qt.rgba(1, 1, 1, 1))
                            scale: bpNx.pressed ? 0.78 : 1
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1] } }
                            MouseArea { id: bpNx; anchors.fill: parent; anchors.margins: -8; onClicked: cc.run("playerctl next") }
                        }
                    }

                    // ---------- Volumen ----------
                    Item {
                        id: bpVol
                        x: 28; width: bp.width - 56
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 20 - (1 - cc.pst(0.5)) * 16
                        height: 28
                        opacity: cc.pst(0.5)
                        Image {
                            x: 0; anchors.verticalCenter: parent.verticalCenter
                            width: 20; height: 20; sourceSize: Qt.size(80, 80)
                            source: cc.svg("speakerLow", Qt.rgba(1, 1, 1, 0.75))
                        }
                        Image {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 22; sourceSize: Qt.size(88, 88)
                            source: cc.svg("speakerHigh", Qt.rgba(1, 1, 1, 0.75))
                        }
                        Rectangle {
                            id: bpVTrack
                            x: 34; width: parent.width - 68
                            anchors.verticalCenter: parent.verticalCenter
                            height: bpVm.pressed ? 10 : 6
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.25)
                            Behavior on height { NumberAnimation { duration: 120 } }
                            Rectangle {
                                width: Math.max(parent.height, cc.bigVol * parent.width)
                                height: parent.height; radius: height / 2
                                color: Qt.rgba(1, 1, 1, 1)
                            }
                            MouseArea {
                                id: bpVm
                                anchors.fill: parent
                                anchors.topMargin: -12; anchors.bottomMargin: -12
                                function setV(mx) {
                                    cc.host.bigVolSet(Math.max(0, Math.min(1, mx / width)))
                                }
                                onPressed: (m) => { cc.host.bigVolPress = true; setV(m.x) }
                                onPositionChanged: (m) => { if (pressed) setV(m.x) }
                                onReleased: cc.host.bigVolPress = false
                                onCanceled: cc.host.bigVolPress = false
                            }
                        }
                    }
                }
        }
    }

    // ---------- el nombre del botón redondo bajo el ratón ----------
    property var tipDe: null
    property string tipText: ""
    property real tipX: 0
    property real tipY: 0
    property real tipAlto: 0
    Rectangle {
        z: 100
        width: tipLabel.implicitWidth + 20; height: tipLabel.implicitHeight + 10
        radius: height / 2
        x: Math.max(4, Math.min(cc.width - width - 4, cc.tipX - width / 2))
        y: cc.tipY - height - 6 >= 2 ? cc.tipY - height - 6 : cc.tipY + cc.tipAlto + 6
        color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.95)
        border.width: 1; border.color: Qt.alpha(cc.fg, 0.16)
        opacity: cc.tipDe !== null && cc.tipDe.visible && !cc.editing ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Text { id: tipLabel; anchors.centerIn: parent; text: cc.tipText; color: cc.fg; font.pixelSize: 12; renderType: cc.txtRender }
    }
}
