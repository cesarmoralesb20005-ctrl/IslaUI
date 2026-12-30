import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import Cristal
import CristalBackend
import "Pages.js" as Pages

Window {
    id: win
    // en pantallas pequeñas (1366×768) cabe entre la barra y el dock
    width: Math.min(1060, Math.round(Screen.width * 0.76))
    height: Math.min(720, Screen.height - 140)
    minimumWidth: Math.min(800, width); minimumHeight: Math.min(500, height)
    visible: true
    title: "Configuración de Isla"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    property string current: ""
    property var hist: []
    property int pos: -1
    readonly property bool maxed: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property int r: maxed ? 0 : 26

    // ---------- entrada y salida ----------
    property real reveal: 0
    NumberAnimation { id: appear; target: win; property: "reveal"; from: 0; to: 1; duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.04, 0, 0.08, 0.137, 0.12, 0.274, 0.173, 0.456, 0.227, 0.639, 0.28, 0.759, 0.347, 0.909, 0.413, 0.974, 0.48, 1.002, 0.56, 1.037, 0.64, 1.026, 0.72, 1.019, 0.813, 1.012, 0.907, 1, 1, 1]; onFinished: win.refreshBlur() }
    // el cierre lo anima KWin, con el cristal puesto: aquí no se encoge ni se quita el desenfoque
    function dismiss() { appear.stop(); win.close() }

    function go(id, push) {
        if (!Pages.pages[id]) id = "temas"
        if (push !== false) { hist = hist.slice(0, pos + 1).concat([id]); pos = hist.length - 1 }
        current = id
        Theme.page = id
        Theme.pageStart = Date.now()
        var it = Pages.titleOf(id)
        var title = (id === "wifi" && Theme.ethOnly) ? "Ethernet y red" : it[1]
        var icon = (id === "wifi" && Theme.ethOnly) ? "c-ethernet" : it[2]
        page.setSource("GenericPage.qml", { pageId: id, spec: Pages.pages[id], title: title, icon: icon })
        scroller.contentY = 0
    }

    // se enciende con la ventana ya casi a su tamaño, sin esperar a que termine la animación
    readonly property bool casiEntera: reveal > 0.85
    function refreshBlur() { if (casiEntera) Backend.setBlur(win, win.r, true) }
    onCasiEnteraChanged: refreshBlur()
    Timer { id: blurTimer; interval: 40; onTriggered: win.refreshBlur() }
    onWidthChanged: blurTimer.restart()
    onHeightChanged: blurTimer.restart()
    onRChanged: blurTimer.restart()
    onVisibleChanged: if (visible) blurTimer.restart()

    Component.onCompleted: {
        var devTypes = Backend.run("nmcli", ["-t", "-f", "TYPE", "device"]).split("\n").map(t => t.trim())
        Theme.hasWifi = devTypes.indexOf("wifi") >= 0
        Theme.hasEthernet = devTypes.indexOf("ethernet") >= 0
        Theme.glass = Backend.readConfig("cristalsettingsrc", ["General"], "glass", 62) / 100
        Theme.derecha = Backend.run("cat", [Backend.homePath() + "/.config/islaui/botones"]).indexOf("derecha") === 0
        go(typeof startPage === "string" ? startPage : "temas")
        appear.start()
        buscarNovedades()
    }

    // ---------- novedades tras actualizar ----------
    readonly property string ajustesIsla: Backend.homePath() + "/.local/share/plasma/plasmoids/org.local.dynamicisland/contents/scripts/ajustes.py"
    property var novedades: ({})
    function buscarNovedades() {
        var l = Backend.run("python3", [ajustesIsla, "novedades"]).split("\n").filter(t => t.charAt(0) === "{")
        try { novedades = JSON.parse(l[l.length - 1]) } catch (e) { novedades = ({}) }
    }

    Connections { target: Sys; function onNavigate(id) { win.go(id) } }
    Shortcut { sequences: [StandardKey.Find]; onActivated: sidebar.focusSearch() }
    Shortcut { sequences: [StandardKey.Back]; onActivated: backBtn.clicked() }
    Shortcut { sequences: [StandardKey.Close, StandardKey.Quit]; onActivated: win.dismiss() }

    // ---------- Marco de vidrio ----------
    Rectangle {
        id: frame
        anchors.fill: parent
        radius: win.r
        color: Theme.bg
        opacity: Math.min(1, win.reveal * 1.5)
        scale: 0.9 + 0.1 * win.reveal
        border.width: win.maxed ? 0 : 1
        border.color: Theme.dark ? Qt.rgba(1, 1, 1, 0.13) : Qt.rgba(0, 0, 0, 0.16)

        LiquidRim { radius: win.r; visible: !win.maxed }

        RowLayout {
            anchors.fill: parent
            spacing: 0
            visible: !win.novedades.novedades     // la bienvenida va sobre el mismo cristal

            Sidebar {
                id: sidebar
                Layout.fillHeight: true
                Layout.preferredWidth: 278
                Layout.margins: 8
                Layout.rightMargin: 0
                current: win.current
                onPicked: id => win.go(id)
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Barra superior: navegación, título y botones de ventana
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50

                    DragHandler {
                        target: null
                        onActiveChanged: if (active) win.startSystemMove()
                    }
                    TapHandler {
                        onDoubleTapped: win.maxed ? win.showNormal() : win.showMaximized()
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 10

                        Rectangle {
                            implicitWidth: navRow.implicitWidth + 4
                            implicitHeight: 30
                            radius: 15
                            color: Theme.ctl
                            border.color: Theme.line
                            Row {
                                id: navRow
                                anchors.centerIn: parent
                                NavButton {
                                    id: backBtn; enabled: win.pos > 0
                                    onClicked: { win.pos--; win.go(win.hist[win.pos], false) }
                                }
                                NavButton {
                                    forward: true; enabled: win.pos < win.hist.length - 1
                                    onClicked: { win.pos++; win.go(win.hist[win.pos], false) }
                                }
                            }
                        }
                        Label {
                            text: page.item ? page.item.title : ""
                            font.pointSize: Qt.application.font.pointSize * 1.05
                            font.weight: Font.Bold
                            color: Theme.text
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                        TrafficLights { visible: Theme.derecha; Layout.rightMargin: 8 }
                    }
                }

                Flickable {
                    id: scroller
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: page.height + 40
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        visible: size < 1                 // si todo cabe, no hay barra
                        // metida hacia dentro: la ventana tiene las esquinas redondeadas
                        topPadding: 4; bottomPadding: win.r; rightPadding: 6
                        contentItem: Rectangle { implicitWidth: 6; radius: 3; color: Theme.sub; opacity: 0.5 }
                    }
                    Loader {
                        id: page
                        width: Math.min(scroller.width - 40, 760)
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 4
                    }
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: !!win.novedades.novedades
        opacity: frame.opacity
        sourceComponent: Welcome {
            radius: win.r
            version: win.novedades.version || ""
            cosas: win.novedades.novedades || []
            beta: !!win.novedades.beta
            onCerrar: {
                Backend.run("python3", [win.ajustesIsla, "novedades-vistas"])
                win.novedades = ({})
            }
        }
    }

    // ---------- Bordes para redimensionar (ventana sin decoración) ----------
    Repeater {
        model: [
            { e: Qt.LeftEdge, x: 0, y: 8, w: 5, h: -16, c: Qt.SizeHorCursor },
            { e: Qt.RightEdge, x: -5, y: 8, w: 5, h: -16, c: Qt.SizeHorCursor },
            { e: Qt.TopEdge, x: 8, y: 0, w: -16, h: 5, c: Qt.SizeVerCursor },
            { e: Qt.BottomEdge, x: 8, y: -5, w: -16, h: 5, c: Qt.SizeVerCursor },
            { e: Qt.TopEdge | Qt.LeftEdge, x: 0, y: 0, w: 10, h: 10, c: Qt.SizeFDiagCursor },
            { e: Qt.BottomEdge | Qt.RightEdge, x: -10, y: -10, w: 10, h: 10, c: Qt.SizeFDiagCursor },
            { e: Qt.TopEdge | Qt.RightEdge, x: -10, y: 0, w: 10, h: 10, c: Qt.SizeBDiagCursor },
            { e: Qt.BottomEdge | Qt.LeftEdge, x: 0, y: -10, w: 10, h: 10, c: Qt.SizeBDiagCursor }
        ]
        delegate: MouseArea {
            visible: !win.maxed
            x: modelData.x < 0 ? win.width + modelData.x : modelData.x
            y: modelData.y < 0 ? win.height + modelData.y : modelData.y
            width: modelData.w < 0 ? win.width + modelData.w : modelData.w
            height: modelData.h < 0 ? win.height + modelData.h : modelData.h
            cursorShape: modelData.c
            onPressed: win.startSystemResize(modelData.e)
        }
    }
}
