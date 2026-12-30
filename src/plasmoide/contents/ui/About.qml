// Ventana "Acerca de este equipo", al estilo de macOS: el equipo arriba y sus especificaciones en tarjetas.
import QtQuick
import "turno.js" as Turno
import QtQuick.Window
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support

Window {
    id: win
    property string scriptDir: ""
    property var targetScreen: null
    property var pinFn: null
    property var info: ({})
    Component.onCompleted: if (pinFn) pinFn(win, targetScreen)
    onTargetScreenChanged: if (pinFn && targetScreen) pinFn(win, targetScreen)
    signal moreInfo()
    title: "Acerca de este equipo"
    width: 640
    height: page.implicitHeight + 66
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint
    transientParent: null

    function v(k) { return info[k] !== undefined && info[k] !== "" ? info[k] : "—" }
    function open() {
        if (pinFn && targetScreen) pinFn(win, targetScreen)
        src.connectSource("python3 '" + (scriptDir + "/sysinfo.py").replace(/'/g, "'\\''") + "' # " + Turno.s("about:22"))
        visible = true
        requestActivate()
        // abrir y cerrar los anima KWin, igual que las demás ventanas
    }
    function dismiss() { close() }
    P5Support.DataSource {
        id: src
        engine: "executable"
        onNewData: (source, data) => {
            try { win.info = JSON.parse(data["stdout"]) } catch (e) {}
            disconnectSource(source)
        }
    }
    Shortcut { sequence: "Escape"; onActivated: win.dismiss() }

    readonly property bool esPortatil: info.form ? info.form === "laptop" : (info.laptop !== false)

    // dibujos de línea en una cuadrícula de 24 × 24
    readonly property var glyphs: ({
        laptop: "M5 5.5h14a1 1 0 0 1 1 1V16H4V6.5a1 1 0 0 1 1-1z M2 18.5h20",
        tower: "M7 3.5h10a1.5 1.5 0 0 1 1.5 1.5v14a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 19V5A1.5 1.5 0 0 1 7 3.5z M9 7.5h6 M9 10.5h6 M12 16.5h.1",
        system: "M4 4.5h16a1.5 1.5 0 0 1 1.5 1.5v12a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 18V6A1.5 1.5 0 0 1 4 4.5z M2.5 9h19 M5.5 6.8h.1 M8 6.8h.1",
        desktop: "M4 3.5h16a1.5 1.5 0 0 1 1.5 1.5v10a1.5 1.5 0 0 1-1.5 1.5H4A1.5 1.5 0 0 1 2.5 15V5A1.5 1.5 0 0 1 4 3.5z M9 20.5h6 M12 16.5v4 M6 13.5h12",
        gpu: "M2.5 4v16 M2.5 6.5h18a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1h-18 M14.5 8.5a3 3 0 1 0 .01 0z M5.5 9.5h4 M5.5 13h4 M6 16.5v3 M9 16.5v3 M12 16.5v3",
        battery: "M4 7h13.5A1.5 1.5 0 0 1 19 8.500v7a1.5 1.5 0 0 1-1.5 1.5H4a1.5 1.5 0 0 1-1.500-1.500v-7A1.5 1.5 0 0 1 4 7z M21.5 10.500v3 M11.500 8.800l-3 3.700h4l-3 3.300",
        kernel: "M7 6h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1z M10 10h4v4h-4z M9 2.500V6 M15 2.500V6 M9 18v3.500 M15 18v3.500 M2.500 9H6 M2.500 15H6 M18 9h3.500 M18 15h3.500"
    })

    readonly property color ink: Kirigami.Theme.textColor
    readonly property color soft: Qt.alpha(Kirigami.Theme.textColor, 0.58)

    // mismo cristal que la barra y los menús: desenfoque detrás, tinte ligero y filo de luz
    Frost { id: frost; target: win.contentItem; running: win.visible; interval: 16 }

    Rectangle {
        id: card
        property bool isGlass: true
        anchors.fill: parent
        radius: 26
        color: Qt.alpha(Kirigami.Theme.backgroundColor, frost.ok ? 0.45 : 0.94)
        border.width: 1
        border.color: Qt.alpha(win.ink, 0.12)
        LiquidRim { radius: parent.radius }
        MouseArea { anchors.fill: parent; onPressed: win.startSystemMove() }

        // botón de cerrar, como el semáforo de macOS
        Rectangle {
            x: win.info.botones === "derecha" ? parent.width - 31 : 18; y: 18; width: 13; height: 13; radius: 7
            color: "#ff5f57"
            Text { anchors.centerIn: parent; text: "×"; font.pixelSize: 12; font.bold: true; color: "#7a1712"; visible: closeMa.containsMouse }
            MouseArea { id: closeMa; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; onClicked: win.dismiss() }
        }

        Column {
            id: page
            x: 24; y: 42
            width: parent.width - 48
            spacing: 16

            // la marca
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 12
                Image { width: 46; height: 46; sourceSize: Qt.size(92, 92); source: Qt.resolvedUrl("../icons/islaui.svg") }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text { text: "IslaUI"; color: win.ink; font.pixelSize: 24; font.weight: Font.Bold }
                    Text { text: "Basada en " + win.v("os") + " y KDE Plasma"; color: win.soft; font.pixelSize: 12 }
                }
            }

            Item {
                width: parent.width; height: 250
                // tu foto del equipo, si la pusiste; si no, un portátil dibujado
                Text {
                    y: 205; width: 250
                    horizontalAlignment: Text.AlignHCenter
                    text: win.v("model"); color: win.ink; font.pixelSize: 17; font.weight: Font.Bold; wrapMode: Text.WordWrap
                }
                Image {
                    id: photo
                    width: 250; height: 195
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    source: win.info.photo ? "file://" + encodeURI(win.info.photo) : ""
                }
                // PC de escritorio: monitor minimalista + mini torre de aluminio (Opción 2)
                Item {
                    width: 250; height: 195
                    visible: photo.status !== Image.Ready && !win.esPortatil && win.info.form !== "aio"
                    Rectangle {
                        x: 84; y: 134; width: 28; height: 30; radius: 3
                        gradient: Gradient {
                            GradientStop { position: 0; color: "#767a83" }
                            GradientStop { position: 0.45; color: "#c9ccd2" }
                            GradientStop { position: 1; color: "#8d9199" }
                        }
                    }
                    Rectangle {
                        x: 56; y: 162; width: 84; height: 6; topLeftRadius: 3; topRightRadius: 3; bottomLeftRadius: 5; bottomRightRadius: 5
                        gradient: Gradient { GradientStop { position: 0; color: "#d5d8de" } GradientStop { position: 1; color: "#72767e" } }
                    }
                    Rectangle {
                        x: 6; y: 18; width: 184; height: 118; radius: 9
                        color: "#15161a"; border.width: 1.2; border.color: "#8d9097"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 5.5; radius: 4.5
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "#1d3f8f" }
                                GradientStop { position: 0.55; color: "#7b4fc9" }
                                GradientStop { position: 1; color: "#e9896a" }
                            }
                            Image { anchors.centerIn: parent; width: 54; height: 54; sourceSize: Qt.size(108, 108); source: Qt.resolvedUrl("../icons/islaui.svg") }
                        }
                    }
                    Rectangle {
                        x: 200; y: 66; width: 44; height: 102; radius: 8
                        border.width: 1; border.color: "#8d9097"
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "#c9ccd2" }
                            GradientStop { position: 0.7; color: "#9da1aa" }
                            GradientStop { position: 1; color: "#72767e" }
                        }
                        Rectangle { x: 10; y: 12; width: 24; height: 3; radius: 1.5; color: "#555963"; opacity: 0.55 }
                        Rectangle { x: 10; y: 19; width: 24; height: 3; radius: 1.5; color: "#555963"; opacity: 0.4 }
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 84; width: 5; height: 5; radius: 2.5; color: "#6ec6ff" }
                    }
                }
                // All-in-One: estilo iMac con mentón de aluminio
                Item {
                    width: 250; height: 195
                    visible: photo.status !== Image.Ready && !win.esPortatil && win.info.form === "aio"
                    Rectangle {
                        x: 107; y: 144; width: 36; height: 30
                        gradient: Gradient { GradientStop { position: 0; color: "#757982" } GradientStop { position: 0.5; color: "#c9ccd2" } GradientStop { position: 1; color: "#8c9099" } }
                    }
                    Rectangle {
                        x: 78; y: 171; width: 94; height: 7; topLeftRadius: 3; topRightRadius: 3; bottomLeftRadius: 6; bottomRightRadius: 6
                        gradient: Gradient { GradientStop { position: 0; color: "#d5d8de" } GradientStop { position: 1; color: "#6f737b" } }
                    }
                    Rectangle {
                        x: 20; y: 12; width: 210; height: 135; radius: 10
                        color: "#15161a"; border.width: 1.2; border.color: "#8d9097"
                        Rectangle {
                            x: 1; y: 114; width: parent.width - 2; height: 20; bottomLeftRadius: 9; bottomRightRadius: 9
                            gradient: Gradient { GradientStop { position: 0; color: "#d0d3d9" } GradientStop { position: 1; color: "#9da1aa" } }
                            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: "#7d828c"; opacity: 0.7 }
                        }
                        Rectangle {
                            x: 6; y: 6; width: parent.width - 12; height: 106; radius: 5
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "#1d3f8f" }
                                GradientStop { position: 0.55; color: "#7b4fc9" }
                                GradientStop { position: 1; color: "#e9896a" }
                            }
                            Image { anchors.centerIn: parent; width: 56; height: 56; sourceSize: Qt.size(112, 112); source: Qt.resolvedUrl("../icons/islaui.svg") }
                        }
                    }
                }
                Item {
                    width: 250; height: 150
                    y: 40
                    visible: photo.status !== Image.Ready && win.esPortatil
                    Rectangle {
                        x: 25; y: 4; width: 200; height: 130; radius: 9
                        color: "#15161a"; border.width: 1; border.color: "#8d9097"
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 6; radius: 4
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "#1d3f8f" }
                                GradientStop { position: 0.55; color: "#7b4fc9" }
                                GradientStop { position: 1; color: "#e9896a" }
                            }
                            Image {
                                anchors.centerIn: parent
                                width: 62; height: 62; sourceSize: Qt.size(124, 124)
                                source: Qt.resolvedUrl("../icons/islaui.svg")
                            }
                        }
                    }
                    Rectangle {
                        x: 2; y: 134; width: 246; height: 10
                        bottomLeftRadius: 9; bottomRightRadius: 9; topLeftRadius: 2; topRightRadius: 2
                        gradient: Gradient {
                            GradientStop { position: 0; color: "#c9ccd2" }
                            GradientStop { position: 1; color: "#6f737b" }
                        }
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 4; bottomLeftRadius: 4; bottomRightRadius: 4; color: "#80848c" }
                    }
                }
                Column {
                    x: 272
                    width: parent.width - x
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 11
                    Repeater {
                        model: [
                            { l: "Procesador", v: win.v("cpu"),
                              d: [win.info.cores ? win.info.cores + " núcleos" : "", win.info.threads ? win.info.threads + " hilos" : "", win.info.ghz || ""] },
                            { l: "Memoria", v: [win.info.ram, win.info.ramtype].filter(Boolean).join(" ") || "—", d: [win.info.ramspeed || ""] },
                            { l: "Almacenamiento", v: win.v("disk"), d: [win.info.free || ""] },
                            { l: "Pantalla", v: [win.info.panel].filter(Boolean).join(" ") || (win.esPortatil ? "Integrada" : "Monitor externo"), d: [win.info.screen || ""] }
                        ]
                        delegate: Column {
                            required property var modelData
                            width: parent.width
                            Text { text: modelData.l; color: win.soft; font.pixelSize: 12 }
                            Text { width: parent.width; text: modelData.v; color: win.ink; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                            Text { width: parent.width; visible: text !== ""; text: modelData.d.filter(Boolean).join(" · "); color: win.ink; opacity: 0.8; font.pixelSize: 12; wrapMode: Text.WordWrap }
                        }
                    }
                }
            }

            Grid {
                columns: 3
                spacing: 12
                Repeater {
                    model: [
                        { i: win.esPortatil ? "laptop" : "tower", v: win.v("host"), l: "Nombre del equipo" },
                        { i: "system", v: win.v("os"), l: "Sistema" },
                        { i: "desktop", v: "Plasma " + win.v("plasma"), l: "Escritorio" },
                        { i: "gpu", v: win.v("gpu"), l: "Gráficos" },
                        { i: "battery", v: !win.info.battery && !win.esPortatil ? "Sin batería" : win.v("battery"), l: "Batería" + (win.info.health ? " · " + win.info.health : "") },
                        { i: "kernel", v: win.v("kernel"), l: "Kernel" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: (page.width - 24) / 3; height: 100; radius: 18
                        color: Qt.alpha(win.ink, 0.08)
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - 16
                            spacing: 5
                            Shape {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 28; height: 28
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    scale: Qt.size(28 / 24, 28 / 24)
                                    strokeColor: win.ink; strokeWidth: 1.6; fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                                    PathSvg { path: win.glyphs[modelData.i] }
                                }
                            }
                            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: modelData.v; color: win.ink; font.pixelSize: 12; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: modelData.l; color: win.soft; font.pixelSize: 11; elide: Text.ElideRight }
                        }
                    }
                }
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: moreText.implicitWidth + 36; height: 30; radius: 15
                color: Qt.alpha(win.ink, moreMa.containsMouse ? 0.18 : 0.11)
                Text { id: moreText; anchors.centerIn: parent; text: "Más información…"; color: win.ink; font.pixelSize: 13 }
                MouseArea { id: moreMa; anchors.fill: parent; hoverEnabled: true; onClicked: { win.moreInfo(); win.dismiss() } }
            }
        }
    }
}
