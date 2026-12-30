// Lado izquierdo de la barra, como en macOS: menú de KDE, nombre de la app abierta y sus menús.
import QtQuick
import QtQuick.Window
import "turno.js" as Turno
import QtQml.Models
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.plasma.plasma5support as P5Support

Item {
    id: ab
    property color fg: "white"
    property real maxWidth: 400
    property bool locked: false        // con un menú abierto no cambia de ventana
    property string scriptDir: ""
    property bool overWindow: false    // barra sobre una ventana maximizada
    onOverWindowChanged: Qt.callLater(pick)
    // pide abrir un menú: clave, título, filas fijas (o null), id de submenú y el botón pulsado
    signal pressedDown()
    signal openMenu(string key, string title, var rows, string subId, var button)

    property var cur: null             // ventana mostrada
    property var titles: []            // menús que publica la app: [{id, label}]
    readonly property bool has: cur !== null
    readonly property string svc: cur ? cur.svc : ""
    readonly property string path: cur ? cur.path : ""
    implicitWidth: row.implicitWidth

    function q(t) { return "'" + String(t).replace(/'/g, "'\\''") + "'" }

    TaskManager.VirtualDesktopInfo { id: vd }
    TaskManager.ActivityInfo { id: ai }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        virtualDesktop: vd.currentDesktop
        activity: ai.currentActivity
        filterByVirtualDesktop: true
        filterByActivity: true
    }
    Instantiator {
        id: inst
        model: tasks
        delegate: QtObject {
            required property var model
            required property int index
            readonly property bool full: (model.IsMaximized === true || model.IsFullScreen === true) && model.IsMinimized !== true
            readonly property bool active: model.IsActive === true
            readonly property int stack: model.StackingOrder || 0
            readonly property string appId: model.AppId || ""
            readonly property string name: model.AppName || model.display || ""
            readonly property bool minimized: model.IsMinimized === true
            readonly property string svc: model.ApplicationMenuServiceName || ""
            readonly property string path: model.ApplicationMenuObjectPath || ""
            readonly property bool canNew: model.CanLaunchNewInstance === true
            readonly property bool above: model.IsKeepAbove === true
            readonly property bool fullScreen: model.IsFullScreen === true
            onFullChanged: Qt.callLater(ab.pick)
            onActiveChanged: Qt.callLater(ab.pick)
            onMinimizedChanged: Qt.callLater(ab.pick)
        }
        onObjectAdded: Qt.callLater(ab.pick)
        onObjectRemoved: Qt.callLater(ab.pick)
    }
    // sobre una ventana maximizada: esa; en el escritorio: la activa o la que esté más arriba
    function pick() {
        var best = null, alive = false
        for (var i = 0; i < inst.count; i++) {
            var o = inst.objectAt(i)
            if (!o) continue
            if (o === cur) alive = true
            if (overWindow ? !o.full : o.minimized) continue
            if (o.active) { best = o; break }
            if (!best || o.stack > best.stack) best = o
        }
        if (locked && alive) return
        cur = best
    }
    onLockedChanged: if (!locked) Qt.callLater(pick)

    // ---- menús publicados por la app ----
    readonly property string menuKey: svc !== "" && path !== "" ? svc + " " + path : ""
    onMenuKeyChanged: {
        titles = []
        if (menuKey !== "") src.connectSource("python3 " + q(scriptDir + "/tray.py") + " menu " + q(svc) + " " + q(path) + " # " + Turno.s("appbar:83"))
    }
    P5Support.DataSource {
        id: src
        engine: "executable"
        onNewData: (source, data) => {
            var t = []
            ;(data["stdout"] || "").split("\n").forEach(function (l) {
                var f = l.split("\t")
                if (f.length >= 7 && f[5] === "0" && f[1] !== "") t.push({ "id": f[0], "label": f[1] })
            })
            ab.titles = t
            disconnectSource(source)
        }
    }

    // ---- menú de la propia app (ventana) ----
    function r(id, label, extra) {
        var o = { "id": id, "label": label, "enabled": true, "type": id === "" ? "separator" : "standard",
                  "checked": false, "depth": 0, "parent": false }
        for (var k in extra) o[k] = extra[k]
        return o
    }
    function appRows() {
        if (!cur) return []
        var rows = []
        if (cur.canNew) rows.push(r("new", "Nueva ventana"), r("", ""))
        rows.push(r("min", "Ocultar"),
                  r("max", "Restaurar tamaño"),
                  r("full", "Pantalla completa", { "checked": cur.fullScreen }),
                  r("above", "Mantener encima", { "checked": cur.above }),
                  r("", ""),
                  r("close", "Cerrar ventana"),
                  r("quit", "Salir de " + cur.name))
        return rows
    }
    // ---- menú de KDE (como el de la manzana) ----
    property string userName: ""
    property var recents: []
    P5Support.DataSource {
        engine: "executable"
        interval: 20000
        connectedSources: ["python3 " + ab.q(ab.scriptDir + "/recent.py")]
        onNewData: (source, data) => {
            var rec = []
            ;(data["stdout"] || "").split("\n").forEach(function (l) {
                var f = l.split("\t")
                if (f[0] === "user") ab.userName = f[1]
                else if (f[0] === "rec" && f.length >= 3) rec.push({ "path": f[1], "name": f[2] })
            })
            ab.recents = rec
        }
    }
    P5Support.DataSource {
        id: launcher
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }
    function start(cmd) { launcher.connectSource("setsid -f " + cmd + " >/dev/null 2>&1 # " + Turno.s("appbar:141")) }
    function prompt(what) { return "busctl --user call org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt " + what }
    function kdeRows() {
        var rows = [r("k:about", "Acerca de este equipo"),
                    r("", ""),
                    r("k:settings", "Preferencias del sistema…"),
                    r("k:store", "Discover…"),
                    r("", "")]
        if (recents.length) {
            rows.push(r("h", "Elementos recientes", { "enabled": false }))
            for (var i = 0; i < recents.length; i++) rows.push(r("k:rec" + i, recents[i].name, { "depth": 1 }))
            rows.push(r("", ""))
        }
        rows.push(r("k:kill", "Forzar salida…"),
                  r("", ""),
                  r("k:sleep", "Reposo"),
                  r("k:reboot", "Reiniciar…"),
                  r("k:off", "Apagar equipo…"),
                  r("", ""),
                  r("k:lock", "Bloquear pantalla"),
                  r("k:logout", "Cerrar sesión" + (userName ? " de " + userName : "") + "…"))
        return rows
    }
    function runKde(id) {
        var cmds = {
            "settings": "systemsettings",
            "store": "plasma-discover",
            "kill": "busctl --user call org.kde.KWin /KWin org.kde.KWin killWindow",
            "sleep": "systemctl suspend",
            "reboot": prompt("promptReboot"),
            "off": prompt("promptShutDown"),
            "lock": "loginctl lock-session",
            "logout": prompt("promptLogout")
        }
        if (id === "about") { if (about.item) about.item.open(); else about.active = true }
        else if (cmds[id]) start(cmds[id])
        else if (id.indexOf("rec") === 0 && recents[+id.substring(3)]) start("xdg-open " + q(recents[+id.substring(3)].path))
    }

    // ---- sin ventanas abiertas: menús del escritorio, como los del Finder ----
    readonly property var finderMenus: [{ "key": "dolphin", "label": "Escritorio" }, { "key": "file", "label": "Archivo" },
        { "key": "edit", "label": "Edición" }, { "key": "view", "label": "Ver" }, { "key": "go", "label": "Ir" },
        { "key": "window", "label": "Ventana" }, { "key": "help", "label": "Ayuda" }]
    function finderRows(key) {
        function f(id, label) { return r("f:" + id, label) }
        var sep = r("", "")
        if (key === "dolphin") return [f("dolphin", "Abrir Dolphin"), f("dolphinconf", "Ajustes de archivos…"), sep, f("emptytrash", "Vaciar papelera…")]
        if (key === "file") return [f("newwin", "Nueva ventana"), f("newfolder", "Nueva carpeta en el escritorio"), f("terminal", "Nueva terminal"), sep, f("search", "Buscar…")]
        if (key === "edit") return [f("clip", "Historial del portapapeles")]
        if (key === "view") return [f("overview", "Vista general"), f("showdesk", "Mostrar escritorio"), sep, f("wallpaper", "Cambiar fondo de pantalla…")]
        if (key === "go") return [f("go:HOME", "Inicio"), f("go:DESKTOP", "Escritorio"), f("go:DOCUMENTS", "Documentos"), f("go:DOWNLOAD", "Descargas"),
                                  f("go:PICTURES", "Imágenes"), f("go:MUSIC", "Música"), f("go:VIDEOS", "Vídeos"), sep, f("trash", "Papelera"), f("network", "Red")]
        if (key === "window") return [f("overview", "Vista general"), f("showdesk", "Mostrar escritorio"), f("nextdesk", "Siguiente escritorio virtual")]
        return [f("help", "Centro de ayuda"), f("keys", "Atajos de teclado")]
    }
    function shortcut(name) { return "busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s " + q(name) }
    function sh(script) { return "sh -c " + q(script) }
    function runFinder(id) {
        if (id.indexOf("go:") === 0) {
            start(sh('dolphin --new-window "$(xdg-user-dir ' + id.substring(3).replace(/[^A-Z]/g, "") + ')"'))
            return
        }
        var cmds = {
            "dolphin": "dolphin",
            "newwin": "dolphin --new-window",
            "dolphinconf": "systemsettings kcm_filetypes",
            "emptytrash": sh('kdialog --title Papelera --warningcontinuecancel "¿Vaciar la papelera? Los archivos se borrarán para siempre." && ktrash6 --empty'),
            "newfolder": sh('d="$(xdg-user-dir DESKTOP)"; n="Nueva carpeta"; i=2; while [ -e "$d/$n" ]; do n="Nueva carpeta $i"; i=$((i+1)); done; mkdir "$d/$n"'),
            "terminal": "konsole",
            "search": "busctl --user call org.kde.krunner /App org.kde.krunner.App toggleDisplay",
            "clip": "busctl --user call org.kde.klipper /klipper org.kde.klipper.klipper showKlipperPopupMenu",
            "overview": shortcut("Overview"),
            "showdesk": shortcut("Show Desktop"),
            "nextdesk": shortcut("Switch to Next Desktop"),
            "wallpaper": "systemsettings kcm_wallpaper",
            "trash": "dolphin --new-window trash:/",
            "network": "dolphin --new-window remote:/",
            "help": "khelpcenter",
            "keys": "systemsettings kcm_keys"
        }
        if (cmds[id]) start(cmds[id])
    }

    function run(id) {
        if (id.indexOf("f:") === 0) { runFinder(id.substring(2)); return }
        if (id.indexOf("k:") === 0) { runKde(id.substring(2)); return }
        if (!cur) return
        var idx = tasks.makeModelIndex(cur.index)
        if (id === "new") tasks.requestNewInstance(idx)
        else if (id === "min") tasks.requestToggleMinimized(idx)
        else if (id === "max") tasks.requestToggleMaximized(idx)
        else if (id === "full") tasks.requestToggleFullScreen(idx)
        else if (id === "above") tasks.requestToggleKeepAbove(idx)
        else if (id === "close") tasks.requestClose(idx)
        else if (id === "quit") {
            var all = [], app = cur.appId
            for (var i = 0; i < inst.count; i++) {
                var o = inst.objectAt(i)
                if (o && o.appId === app) all.push(tasks.makePersistentModelIndex(o.index))
            }
            all.forEach(function (p) { tasks.requestClose(p) })
        }
    }

    Loader {
        id: about
        active: false
        source: "About.qml"
        onLoaded: {
            item.scriptDir = ab.scriptDir
            item.targetScreen = ab.Window.window ? (ab.Window.window.targetScreen || ab.Window.window.screen) : null
            item.pinFn = ab.Window.window ? ab.Window.window.pinFn : null
            item.open()
        }
        Connections {
            target: about.item
            function onMoreInfo() { ab.start("kinfocenter") }
        }
    }

    // ---- cuántos menús caben; el resto va detrás del botón » ----
    readonly property var menus: has ? titles : finderMenus
    FontMetrics { id: fm; font.pixelSize: 13 }
    FontMetrics { id: fmBold; font.pixelSize: 13; font.bold: true }
    readonly property int fit: {
        var start = 36 + (has ? appTitle.width + 2 : 0)     // logotipo (y nombre de la app)
        var w = [], total = start
        for (var i = 0; i < menus.length; i++) {
            var m = (!has && i === 0) ? fmBold : fm
            w.push(Math.ceil(m.advanceWidth(menus[i].label)) + 20)
            total += w[i]
        }
        if (total <= maxWidth) return menus.length
        var x = start + 34                                  // hueco para »
        var n = 0
        while (n < w.length && x + w[n] <= maxWidth) x += w[n++]
        return n
    }
    function moreRows() {
        var rows = []
        for (var i = fit; i < menus.length; i++) rows.push(r("more:" + i, menus[i].label))
        return rows
    }
    // datos del submenú elegido dentro de »
    function openMore(id) {
        var m = menus[+id.substring(5)]
        return has ? { "key": "m" + m.id, "title": m.label, "rows": null, "subId": m.id }
                   : { "key": "f-" + m.key, "title": m.label, "rows": finderRows(m.key), "subId": "" }
    }

    component Title: Item {
        id: bt
        property alias text: label.text
        property alias bold: label.font.bold
        signal tapped()
        height: 26
        width: label.implicitWidth + 18
        Rectangle {
            anchors.fill: parent; radius: 13
            color: Qt.alpha(ab.fg, 0.18)
            opacity: ma.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }
        Text {
            id: label
            anchors.centerIn: parent
            color: ab.fg
            font.pixelSize: 13
            textFormat: Text.PlainText
            renderType: Screen.devicePixelRatio <= 1.05 ? Text.NativeRendering : Text.QtRendering
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onPressed: ab.pressedDown(); onClicked: bt.tapped() }
    }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        // el logotipo de IslaUI, siempre visible
        Item {
            id: logo
            width: 34; height: 26
            Rectangle {
                anchors.fill: parent; radius: 13
                color: Qt.alpha(ab.fg, 0.18)
                opacity: logoMa.containsMouse ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 23; height: 23
                roundToIconSize: false      // si no, se encoge al tamaño estándar de abajo (16 px)
                source: Qt.resolvedUrl("../icons/islaui-symbolic.svg")
                isMask: true
                color: ab.fg
            }
            MouseArea {
                id: logoMa
                anchors.fill: parent
                hoverEnabled: true
                onPressed: ab.pressedDown()
                onClicked: ab.openMenu("kde", "", ab.kdeRows(), "", logo)
            }
        }
        Repeater {
            model: ab.finderMenus
            delegate: Title {
                id: finderTitle
                required property var modelData
                required property int index
                bold: index === 0
                text: modelData.label
                visible: !ab.has && index < ab.fit
                onTapped: ab.openMenu("f-" + modelData.key, "", ab.finderRows(modelData.key), "", finderTitle)
            }
        }
        Title {
            id: appTitle
            visible: ab.has
            bold: true
            text: ab.cur ? (ab.cur.name.length > 28 ? ab.cur.name.substring(0, 27) + "…" : ab.cur.name) : ""
            onTapped: ab.openMenu("app", ab.cur.name, ab.appRows(), "", appTitle)
        }
        Repeater {
            id: rep
            model: ab.titles
            delegate: Title {
                id: menuTitle
                required property var modelData
                required property int index
                text: modelData.label
                visible: ab.has && index < ab.fit
                onTapped: ab.openMenu("m" + modelData.id, modelData.label, null, modelData.id, menuTitle)
            }
        }
        Title {
            id: moreTitle
            visible: ab.fit < ab.menus.length
            text: "»"
            onTapped: ab.openMenu("more", "", ab.moreRows(), "", moreTitle)
        }
        // apps sin menú propio (Chrome, etc.): al menos las opciones de la ventana
        Title {
            id: winTitle
            visible: ab.has && ab.titles.length === 0
            text: "Ventana"
            onTapped: ab.openMenu("win", "Ventana", ab.appRows(), "", winTitle)
        }
    }
}
