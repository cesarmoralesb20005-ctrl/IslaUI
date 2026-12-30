import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Cristal
import CristalBackend

// Ethernet y Wi‑Fi con nmcli: detección automática de adaptadores, conexión y detalles.
Column {
    id: w
    spacing: 14
    property bool hasWifi: Theme.hasWifi
    property bool radioOn: false
    property bool on: false
    property bool probed: false
    property var eths: []
    property var ethProfiles: []
    property var nets: []
    property var known: []
    property int scanId: -1
    property int actId: -1
    property int devId: -1
    property int connId: -1
    property int radioId: -1
    property int wifiToggleId: -1
    property int ethGen: 0
    property int ethPending: 0
    property var ethBatch: []
    property var ethShowJobs: ({})
    property bool wantWifiRescan: false
    property bool pendingScan: false
    property bool queuedRescanWifi: false
    property string busy: ""
    property string msg: ""

    // nmcli -t separa con ':' y escapa '\:'
    function splitT(l) {
        var out = [], cur = ""
        for (var i = 0; i < l.length; i++) {
            if (l[i] === "\\" && i + 1 < l.length) { cur += l[++i]; continue }
            if (l[i] === ":") { out.push(cur); cur = ""; continue }
            cur += l[i]
        }
        out.push(cur)
        return out
    }
    function parseDeviceShow(dev, out) {
        var info = { dev: dev, active: false, conn: "", mac: "", carrier: false, speed: "", ip4: "", gateway: "", dns: [] }
        out.split("\n").forEach(function (l) {
            if (!l) return
            var idx = l.indexOf(":")
            if (idx < 0) return
            var k = l.substring(0, idx)
            var v = splitT(l.substring(idx + 1)).join(":")
            if (k === "GENERAL.STATE") info.active = v.indexOf("100") === 0
            else if (k === "GENERAL.CONNECTION") info.conn = (v && v !== "--") ? v : ""
            else if (k === "GENERAL.HWADDR") info.mac = v
            else if (k === "WIRED-PROPERTIES.CARRIER") info.carrier = (v === "on")
            else if (k === "CAPABILITIES.SPEED") info.speed = v
            else if (k.indexOf("IP4.ADDRESS") === 0 && !info.ip4) info.ip4 = v
            else if (k === "IP4.GATEWAY" && v && v !== "--") info.gateway = v
            else if (k.indexOf("IP4.DNS") === 0 && v) info.dns.push(v)
        })
        info.dnsText = info.dns.join(", ")
        return info
    }
    function metaScanning() {
        return devId !== -1 || connId !== -1 || radioId !== -1 || ethPending > 0
    }
    function maybeStartWifiScan() {
        if (devId !== -1 || radioId !== -1) return
        if (!hasWifi || !on) { nets = []; return }
        if (scanId === -1)
            scanId = Backend.runAsync("nmcli", ["-t", "-f", "IN-USE,SSID,SECURITY,SIGNAL", "device", "wifi", "list", "--rescan", wantWifiRescan ? "auto" : "no"])
    }
    function maybeFinishBatch() {
        if (metaScanning()) return
        probed = true
        if (pendingScan) {
            var rescan = queuedRescanWifi
            pendingScan = false
            queuedRescanWifi = false
            scan(rescan)
        }
    }
    function scan(rescanWifi) {
        if (metaScanning()) {
            pendingScan = true
            if (rescanWifi) queuedRescanWifi = true
            return
        }
        wantWifiRescan = !!rescanWifi
        devId = Backend.runAsync("nmcli", ["-t", "-f", "DEVICE,TYPE,STATE", "device"])
        connId = Backend.runAsync("nmcli", ["-t", "-f", "NAME,TYPE,DEVICE", "connection", "show"])
        radioId = Backend.runAsync("nmcli", ["radio", "wifi"])
    }
    function toggleEth(d) {
        if (!d || busy) return
        busy = d.dev; msg = ""
        actId = Backend.runAsync("nmcli", ["-w", "2", "device", d.active ? "disconnect" : "connect", d.dev])
    }
    function activateEthProfile(name) {
        if (!name || busy) return
        busy = name; msg = ""
        actId = Backend.runAsync("nmcli", ["connection", "up", "id", name])
    }
    function connectTo(n, pass) {
        busy = n.ssid; msg = ""
        if (n.active) actId = Backend.runAsync("nmcli", ["connection", "down", "id", n.ssid])
        else if (known.indexOf(n.ssid) >= 0) actId = Backend.runAsync("nmcli", ["connection", "up", "id", n.ssid])
        else if (pass !== undefined) actId = Backend.runAsync("nmcli", ["device", "wifi", "connect", n.ssid, "password", pass])
        else actId = Backend.runAsync("nmcli", ["device", "wifi", "connect", n.ssid])
    }

    Connections {
        target: Backend
        function onProcessFinished(id, code, out) {
            if (id === w.devId) {
                w.devId = -1
                if (code === 0) {
                    var devsRaw = out.split("\n").map(w.splitT)
                    var wifiFound = false, ethDevs = []
                    devsRaw.forEach(function (d) {
                        if (d[1] === "wifi") wifiFound = true
                        else if (d[1] === "ethernet" && d[2] !== "unmanaged" && d[0]) ethDevs.push(d[0])
                    })
                    w.hasWifi = wifiFound
                    Theme.hasWifi = wifiFound
                    if (w.wifiToggleId === -1) w.on = wifiFound && w.radioOn
                    if (!wifiFound) w.nets = []

                    w.ethGen += 1
                    w.ethShowJobs = ({})
                    if (ethDevs.length === 0) {
                        w.ethPending = 0
                        w.ethBatch = []
                        Theme.hasEthernet = false
                        w.eths = []
                    } else {
                        var batch = new Array(ethDevs.length)
                        var jobs = ({})
                        var gen = w.ethGen
                        w.ethBatch = batch
                        w.ethPending = ethDevs.length
                        for (var i = 0; i < ethDevs.length; i++) {
                            var dev = ethDevs[i]
                            var jid = Backend.runAsync("nmcli", [
                                "-t", "-f",
                                "GENERAL.STATE,GENERAL.CONNECTION,GENERAL.HWADDR,WIRED-PROPERTIES.CARRIER,CAPABILITIES.SPEED,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS",
                                "device", "show", dev
                            ])
                            jobs[jid] = { dev: dev, idx: i, gen: gen }
                        }
                        w.ethShowJobs = jobs
                    }
                }
                w.maybeStartWifiScan()
                w.maybeFinishBatch()
            } else if (w.ethShowJobs[id] !== undefined) {
                var meta = w.ethShowJobs[id]
                delete w.ethShowJobs[id]
                if (meta.gen === w.ethGen) {
                    w.ethBatch[meta.idx] = w.parseDeviceShow(meta.dev, code === 0 ? out : "")
                    w.ethPending -= 1
                    if (w.ethPending <= 0) {
                        w.eths = w.ethBatch
                        Theme.hasEthernet = w.eths.length > 0
                        w.maybeFinishBatch()
                    }
                }
            } else if (id === w.connId) {
                w.connId = -1
                if (code === 0) {
                    var conns = out.split("\n").map(w.splitT)
                    w.known = conns.filter(p => p[1] === "802-11-wireless").map(p => p[0])
                    w.ethProfiles = conns.filter(p => p[1] === "802-3-ethernet").map(p => ({ name: p[0], active: !!(p[2] && p[2] !== "--") }))
                }
                w.maybeFinishBatch()
            } else if (id === w.radioId) {
                w.radioId = -1
                if (code === 0) w.radioOn = (out.trim() === "enabled")
                if (w.wifiToggleId === -1)
                    w.on = w.hasWifi && w.radioOn
                w.maybeStartWifiScan()
                w.maybeFinishBatch()
            } else if (id === w.scanId) {
                w.scanId = -1
                if (code === 0 && w.hasWifi && w.on) {
                    var seen = {}, list = []
                    out.split("\n").forEach(function (l) {
                        var p = w.splitT(l)
                        if (p.length < 4 || !p[1] || seen[p[1]]) return
                        seen[p[1]] = 1
                        list.push({ active: p[0] === "*", ssid: p[1], secure: p[2] !== "" && p[2] !== "--", signal: parseInt(p[3]) || 0 })
                    })
                    list.sort((a, b) => (b.active - a.active) || (b.signal - a.signal))
                    w.nets = list
                }
            } else if (id === w.wifiToggleId) {
                w.wifiToggleId = -1
                if (code !== 0)
                    w.msg = "No se pudo cambiar el estado del Wi‑Fi: " + out.trim().split("\n").pop()
                scanDelay.restart()
            } else if (id === w.actId) {
                w.actId = -1
                w.busy = ""
                w.msg = code === 0 ? "" : "No se pudo completar la acción: " + out.trim().split("\n").pop()
                w.scan(false)
            }
        }
    }
    Component.onCompleted: scan(true)
    Timer { interval: 5000; running: w.visible; repeat: true; onTriggered: w.scan(false) }

    // ================= ETHERNET =================
    Label { visible: w.eths.length > 0 && w.hasWifi; text: "Ethernet"; color: Theme.text; font.weight: Font.DemiBold; leftPadding: 6 }
    Repeater {
        model: w.eths
        delegate: Card {
            width: parent.width
            TextRow {
                width: parent.width; first: true
                icon: "c-ethernet"
                label: modelData.conn || ("Ethernet (" + modelData.dev + ")")
                sub: modelData.active
                    ? ("Conectado" + (modelData.speed && modelData.speed !== "unknown" ? " · " + modelData.speed : ""))
                    : (modelData.carrier ? "Cable conectado · Desconectado" : "Cable desconectado")
                BusyIndicator { visible: w.busy === modelData.dev; implicitWidth: 22; implicitHeight: 22; running: visible }
                GSwitch {
                    checked: modelData.active
                    enabled: (modelData.carrier || modelData.active) && w.busy !== modelData.dev
                    onToggled: w.toggleEth(modelData)
                }
            }
            TextRow {
                width: parent.width
                icon: modelData.active ? "g-ethernet" : "g-ethernet-off"
                label: "Adaptador " + modelData.dev
                sub: modelData.mac ? "MAC: " + modelData.mac : ""
                Label {
                    text: modelData.active ? "Enlace activo" : (modelData.carrier ? "Inactivo" : "Sin cable")
                    color: modelData.active ? Theme.accent : Theme.sub
                }
            }
            TextRow {
                visible: !!modelData.ip4
                width: parent.width
                label: "Dirección IPv4"
                sub: (modelData.gateway ? "Puerta de enlace: " + modelData.gateway : "")
                   + (modelData.dnsText ? (modelData.gateway ? " · DNS: " : "DNS: ") + modelData.dnsText : "")
                Label {
                    text: modelData.ip4
                    color: Theme.text
                    font.weight: Font.Medium
                }
            }
        }
    }

    Label { visible: w.ethProfiles.length > 1; text: "Perfiles por cable"; color: Theme.text; font.weight: Font.DemiBold; leftPadding: 6 }
    Card {
        width: parent.width
        visible: w.ethProfiles.length > 1
        Repeater {
            model: w.ethProfiles
            delegate: TextRow {
                width: parent.width
                first: index === 0
                icon: modelData.active ? "g-ethernet" : "g-ethernet-off"
                label: modelData.name
                sub: modelData.active ? "Perfil activo" : "Perfil guardado"
                clickable: !modelData.active && !w.busy
                onClicked: w.activateEthProfile(modelData.name)
                BusyIndicator { visible: w.busy === modelData.name; implicitWidth: 22; implicitHeight: 22; running: visible }
                Label {
                    visible: w.busy !== modelData.name
                    text: modelData.active ? "Activa" : "Conectar"
                    color: modelData.active ? Theme.sub : Theme.accent
                }
            }
        }
    }

    // ================= WI‑FI =================
    Label { visible: w.hasWifi && w.eths.length > 0; text: "Wi‑Fi"; color: Theme.text; font.weight: Font.DemiBold; leftPadding: 6 }
    Card {
        width: parent.width
        visible: w.hasWifi
        TextRow {
            width: parent.width; first: true
            icon: "c-wifi"
            label: "Wi‑Fi"
            sub: w.on ? (w.nets.length && w.nets[0].active ? "Conectado a " + w.nets[0].ssid : "Activado") : "Desactivado"
            GSwitch {
                checked: w.on
                enabled: w.wifiToggleId === -1
                onToggled: {
                    w.on = checked
                    if (!checked) w.nets = []
                    w.wifiToggleId = Backend.runAsync("nmcli", ["radio", "wifi", checked ? "on" : "off"])
                    scanDelay.restart()
                }
            }
        }
    }
    Timer { id: scanDelay; interval: 1500; onTriggered: w.scan(true) }

    Card {
        width: parent.width
        visible: w.probed && !w.hasWifi && w.eths.length === 0
        TextRow {
            width: parent.width; first: true
            icon: "g-ethernet-off"
            label: "Sin adaptadores de red"
            sub: "No se detectó ninguna interfaz Ethernet ni Wi‑Fi."
        }
    }

    Label { visible: !!w.msg; text: w.msg; color: "#e5484d"; leftPadding: 8; width: parent.width; wrapMode: Text.WordWrap }

    Label { visible: w.hasWifi && w.on; text: "Redes disponibles"; color: Theme.text; font.weight: Font.DemiBold; leftPadding: 6 }
    Card {
        width: parent.width
        visible: w.hasWifi && w.on
        TextRow {
            visible: w.nets.length === 0
            width: parent.width; first: true
            label: "Buscando redes…"
            BusyIndicator { implicitWidth: 22; implicitHeight: 22; running: true }
        }
        Repeater {
            model: w.nets
            delegate: TextRow {
                width: parent.width
                first: index === 0
                icon: "g-wifi-" + (modelData.signal > 75 ? 4 : modelData.signal > 50 ? 3 : modelData.signal > 25 ? 2 : 1) + (modelData.secure ? "-lock" : "")
                label: modelData.ssid
                sub: modelData.active ? "Conectada" : (w.known.indexOf(modelData.ssid) >= 0 ? "Guardada" : (modelData.secure ? "Protegida" : "Abierta"))
                clickable: true
                onClicked: {
                    if (!modelData.active && modelData.secure && w.known.indexOf(modelData.ssid) < 0) { pw.net = modelData; pw.open() }
                    else w.connectTo(modelData)
                }
                BusyIndicator { visible: w.busy === modelData.ssid; implicitWidth: 22; implicitHeight: 22; running: visible }
                Label { text: modelData.active ? "Desconectar" : "Conectar"; color: Theme.accent; visible: w.busy !== modelData.ssid }
            }
        }
    }

    Popup {
        id: pw
        property var net: ({})
        x: (w.width - width) / 2
        y: 60
        modal: true
        width: 360
        padding: 20
        onOpened: pass.forceActiveFocus()
        background: Rectangle { radius: 16; color: Theme.popup; border.color: Theme.line }
        contentItem: Column {
            spacing: 12
            Label { text: "Contraseña de «" + (pw.net.ssid || "") + "»"; color: Theme.text; font.weight: Font.Bold; width: parent.width; wrapMode: Text.WordWrap }
            TextField {
                id: pass
                width: parent.width
                echoMode: TextInput.Password
                color: Theme.text
                placeholderText: "Contraseña"
                background: Rectangle { radius: 8; color: Theme.ctl; border.color: pass.activeFocus ? Theme.accent : Theme.line }
                Keys.onReturnPressed: ok.clicked()
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                GButton { text: "Cancelar"; onClicked: { pass.text = ""; pw.close() } }
                GButton { id: ok; text: "Conectar"; primary: true; enabled: pass.text.length >= 8
                          onClicked: { w.connectTo(pw.net, pass.text); pass.text = ""; pw.close() } }
            }
        }
    }
}