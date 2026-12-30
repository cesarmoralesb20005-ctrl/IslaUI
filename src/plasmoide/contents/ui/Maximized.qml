// ¿Hay alguna ventana maximizada/pantalla completa o invadiendo la zona de esquive (dodgeRect)?
// Se mete en un Loader por si este módulo falta en alguna instalación.
import QtQuick
import org.kde.taskmanager as TaskManager

Item {
    id: m
    property rect screenRect: Qt.rect(0, 0, 0, 0)
    property rect dodgeRect: Qt.rect(0, 0, 0, 0)
    readonly property bool hasDodge: dodgeRect.width > 0 && dodgeRect.height > 0
    TaskManager.VirtualDesktopInfo { id: desks }
    TaskManager.ActivityInfo { id: acts }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByVirtualDesktop: true
        virtualDesktop: desks.currentDesktop
        filterByActivity: true
        activity: acts.currentActivity
        filterByScreen: m.screenRect.width > 0
        screenGeometry: m.screenRect
    }
    Loader {
        id: dodgeLoader
        active: m.hasDodge
        onLoaded: Qt.callLater(m.refresh)
        sourceComponent: TaskManager.TasksModel {
            groupMode: TaskManager.TasksModel.GroupDisabled
            filterByVirtualDesktop: true
            virtualDesktop: desks.currentDesktop
            filterByActivity: true
            activity: acts.currentActivity
            filterByScreen: m.screenRect.width > 0
            screenGeometry: m.screenRect
            filterByRegion: TaskManager.RegionFilterMode.Intersect
            filterHidden: true
            filterMinimized: true
            regionGeometry: m.dodgeRect
            onCountChanged: Qt.callLater(m.refresh)
        }
    }
    // Se revisa cada ventana cada vez que alguna entra, sale o cambia de estado/región
    property bool any: false
    function refresh() {
        var found = dodgeLoader.item !== null && dodgeLoader.item.count > 0
        for (var i = 0; !found && i < rep.count; i++) {
            var it = rep.itemAt(i)
            if (it && it.hit) found = true
        }
        any = found
    }
    Repeater {
        id: rep
        model: tasks
        delegate: Item {
            required property var model
            readonly property bool hit: model.IsWindow === true
                && model.IsMinimized !== true
                && model.IsSkipTaskbar !== true
                && (model.IsMaximized === true || model.IsFullScreen === true)
            onHitChanged: Qt.callLater(m.refresh)
            Component.onCompleted: Qt.callLater(m.refresh)
            Component.onDestruction: Qt.callLater(m.refresh)
        }
    }
    onCountChanged: Qt.callLater(refresh)
    onHasDodgeChanged: Qt.callLater(refresh)
    property int count: rep.count
}
