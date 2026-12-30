import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Cristal
import CristalBackend

// Todos los módulos de Preferencias del sistema instalados, agrupados con las
// categorías reales de Plasma. Los que ya tienen página propia en la app la
// abren; el resto se abre en una ventana propia de la app.
Column {
    id: am
    spacing: 12
    property var mods: Backend.allModules()
    property var cats: {
        var m = {}
        Backend.moduleCategories().forEach(c => m[c.id] = c)
        return m
    }
    property string q: filter.text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim()

    // Módulo de Plasma -> página propia de la app que lo cubre
    readonly property var nativeMap: ({
        "kcm_networkmanagement": "wifi", "kcm_bluetooth": "bluetooth",
        "kcm_lookandfeel": "temas", "kcm_colors": "temas", "kcm_style": "temas", "kcm_desktoptheme": "temas",
        "kcm_icons": "temas", "kcm_cursortheme": "temas", "kcm_fonts": "temas", "kcm_splashscreen": "temas",
        "kcm_kwindecoration": "temas", "kcm_wallpaper": "fondo",
        "kcm_kwin_effects": "efectos", "kcm_workspace": "comportamiento",
        "kcm_kwinoptions": "ventanas", "kcm_kwintabbox": "ventanas", "kcm_kwinrules": "ventanas", "kcm_kwin_scripts": "ventanas",
        "kcm_kwin_virtualdesktops": "escritorios", "kcm_kwinscreenedges": "bordes", "kcm_kwintouchscreen": "bordes",
        "kcm_activities": "actividades", "kcm_plasmasearch": "busqueda", "kcm_baloofile": "busqueda",
        "kcm_keys": "atajos", "kcm_notifications": "notificaciones", "kcm_pulseaudio": "sonido",
        "kcm_kscreen": "pantalla", "kcm_nightlight": "pantalla", "kcm_powerdevilprofilesconfig": "energia",
        "kcm_keyboard": "entrada", "kcm_mouse": "entrada", "kcm_touchpad": "entrada",
        "kcm_printer_manager": "impresoras", "kcm_device_automounter": "almacenamiento",
        "kcm_users": "usuarios", "kcm_screenlocker": "bloqueo", "kcm_sddm": "sesion", "kcm_smserver": "sesion",
        "kcm_autostart": "autoinicio", "kcm_componentchooser": "predeterminadas", "kcm_filetypes": "predeterminadas",
        "kcm_access": "accesibilidad", "kcm_about-distro": "acerca", "kcm_updates": "actualizaciones", "kcm_kded": "servicios"
    })
    // Categoría raíz de Plasma -> icono propio de la app
    readonly property var catIcon: ({
        "network": Theme.ethOnly ? "c-ethernet" : "c-wifi", "connectedDevices": "c-bluetooth", "appearance": "c-temas", "colors-themes": "c-temas",
        "workspace": "c-comportamiento", "applications": "c-predeterminadas", "windowmanagement": "c-ventanas",
        "inputdevices": "c-entrada", "display": "c-pantalla", "audio": "c-sonido", "multimedia": "c-sonido",
        "powermanagement": "c-energia", "security-privacy": "c-bloqueo", "regionalsettings": "c-busqueda",
        "system": "c-servicios", "hardware": "c-entrada", "personalization": "c-temas", "accessibility": "c-accesibilidad"
    })

    function root(id) {
        var seen = 0
        while (id && cats[id] && cats[id].parent && seen++ < 8) id = cats[id].parent
        return id || ""
    }
    function norm(t) { return String(t || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase() }

    property var groups: {
        var by = {}
        mods.forEach(function (m) {
            if (q && norm(m.name + " " + m.desc + " " + m.keywords + " " + m.id).indexOf(q) < 0) return
            var r = root(m.category)
            ;(by[r] = by[r] || { id: r, items: [] }).items.push(m)
        })
        return Object.keys(by).map(k => by[k])
            .sort((a, b) => ((cats[a.id] || {}).weight || 999) - ((cats[b.id] || {}).weight || 999))
            .map(g => { g.items.sort((x, y) => (x.weight - y.weight) || x.name.localeCompare(y.name)); return g })
    }
    property int nativeCount: mods.filter(m => !!nativeMap[m.id]).length

    Card {
        width: parent.width
        TextRow {
            width: parent.width; first: true
            icon: "c-todos"
            label: am.mods.length + " módulos instalados en este sistema"
            sub: am.nativeCount + " con página propia en la app · " + (am.mods.length - am.nativeCount) + " se abren en ventana propia"
        }
    }

    Rectangle {
        width: parent.width; height: 36; radius: 10
        color: Theme.card; border.color: filter.activeFocus ? Theme.accent : Theme.line
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
            Image { source: "image://icon/g-search"; sourceSize: Qt.size(16, 16); Layout.preferredWidth: 16; Layout.preferredHeight: 16; mipmap: true }
            TextField {
                id: filter
                Layout.fillWidth: true
                placeholderText: "Buscar entre todos los ajustes del sistema"
                placeholderTextColor: Theme.sub
                color: Theme.text; background: null; leftPadding: 0
            }
        }
    }

    Label {
        visible: am.mods.length === 0
        width: parent.width; wrapMode: Text.WordWrap; leftPadding: 8
        text: "No se pudo leer la lista de módulos del sistema."
        color: Theme.sub
    }

    Repeater {
        model: am.groups
        delegate: Column {
            width: am.width
            spacing: 7
            property var grp: modelData
            Label {
                text: (am.cats[grp.id] || {}).name || (grp.id ? grp.id : "Otros")
                color: Theme.text; font.weight: Font.DemiBold; leftPadding: 6; topPadding: 6
            }
            Card {
                width: parent.width
                Repeater {
                    model: grp.items
                    delegate: TextRow {
                        width: parent.width
                        first: index === 0
                        icon: am.nativeMap[modelData.id] ? "c-" + am.nativeMap[modelData.id] : (am.catIcon[grp.id] || "c-comportamiento")
                        label: modelData.name
                        sub: modelData.desc
                        clickable: true
                        chevron: true
                        onClicked: am.nativeMap[modelData.id] ? Sys.navigate(am.nativeMap[modelData.id])
                                                           : Backend.openKcm(modelData.id, modelData.name, icon)
                        Rectangle {
                            visible: !!am.nativeMap[modelData.id]
                            implicitWidth: tag.implicitWidth + 16; implicitHeight: 22; radius: 11
                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                            Label { id: tag; anchors.centerIn: parent; text: "Página propia"; color: Theme.accent
                                    font.pointSize: Qt.application.font.pointSize * 0.85 }
                        }
                    }
                }
            }
        }
    }
}
