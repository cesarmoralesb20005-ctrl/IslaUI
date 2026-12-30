/*
    Pantalla de bloqueo estilo macOS Tahoe.
    La lógica de autenticación, despertar/ocultar la interfaz y sesiones está basada en la de Breeze
    (SPDX-License-Identifier: GPL-2.0-or-later); la parte visual vive en TahoeView.qml.
*/

pragma ComponentBehavior: Bound

import QtQml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.workspace.components as PW
import org.kde.plasma.workspace.keyboardlayout as Keyboards
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.plasma.clock as PlasmaClock
import org.kde.kirigami as Kirigami
import org.kde.kscreenlocker as ScreenLocker
import org.kde.ki18n

import org.kde.plasma.private.sessions
import org.kde.plasma.private.battery
import org.kde.breeze.components

Item {
    id: lockScreenUi

    readonly property bool softwareRendering: GraphicsInfo.api === GraphicsInfo.Software
    property bool expectingPrompt: false
    property bool showPrompt: false

    function handleMessage(msg) {
        if (!msg) {
            return;
        }
        if (!root.notification) {
            root.notification += msg;
        } else if (root.notification.includes(msg)) {
            root.notificationRepeated();
        } else {
            root.notification += "\n" + msg
        }
        lockScreenRoot.uiVisible = true
    }

    property string pendingPassword

    Kirigami.Theme.inherit: false
    Kirigami.Theme.colorSet: Kirigami.Theme.Complementary

    Connections {
        target: authenticator
        function onFailed(kind) {
            if (kind != 0) { // viene de autenticadores no interactivos
                return;
            }
            const msg = i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Unlocking failed");
            lockScreenUi.handleMessage(msg);
            root.clearPassword();
            authenticator.startAuthenticating();
            notificationRemoveTimer.restart();
            rejectPasswordAnimation.start();
        }

        function onSucceeded() {
            // Detiene todos los procesos de autenticación pendientes
            authenticator.stopAuthenticating()

            if (!lockScreenUi.expectingPrompt) {
                unlockAnimation.start()
                return
            }
            if (authenticator.hadPrompt) {
                unlockAnimation.start()
            } else {
                mainStack.replace(null, Qt.resolvedUrl("NoPasswordUnlock.qml"),
                    {
                        userListModel: users
                    },
                    StackView.Immediate,
                );
                view.visible = false
                mainStack.forceActiveFocus();
            }
        }

        function onInfoMessageChanged() {
            lockScreenUi.handleMessage(authenticator.infoMessage);
        }

        function onErrorMessageChanged() {
            lockScreenUi.handleMessage(authenticator.errorMessage);
        }

        function onPromptChanged() {
            lockScreenUi.handleMessage(authenticator.prompt);
        }
        function onPromptForSecretChanged() {
            view.passwordField.forceActiveFocus();
            if (lockScreenUi.showPrompt) {
                lockScreenUi.handleMessage(authenticator.promptForSecret);
            }
        }
    }

    SessionManagement {
        id: sessionManagement
    }

    Loader {
        id: accessibilityLoader
        source: "AccessibilityProbe.qml"
    }

    KeyboardIndicator.KeyState {
        id: capsLockState
        key: Qt.Key_CapsLock
    }

    Connections {
        target: sessionManagement
        function onAboutToSuspend() {
            root.clearPassword();
        }
    }

    RejectPasswordAnimation {
        id: rejectPasswordAnimation
        target: view.loginBlock
    }

    // Al desbloquear: la interfaz se desvanece y sube un poco antes de salir
    SequentialAnimation {
        id: unlockAnimation
        ParallelAnimation {
            NumberAnimation { target: view; property: "opacity"; to: 0; duration: 320; easing.type: Easing.InCubic }
            NumberAnimation { target: view; property: "scale"; to: 1.04; duration: 320; easing.type: Easing.InCubic }
            NumberAnimation { target: wallpaperLayer; property: "factor"; to: 0; duration: 320 }
        }
        ScriptAction { script: Qt.quit() }
    }

    MouseArea {
        id: lockScreenRoot

        property bool uiVisible: false
        property bool seenPositionChange: false
        property bool blockUI: containsMouse && (view.password.length > 0 || Keyboards.KWinVirtualKeyboard.visible)

        x: parent.x
        y: parent.y
        width: parent.width
        height: parent.height
        hoverEnabled: true
        cursorShape: uiVisible ? Qt.ArrowCursor : Qt.BlankCursor
        drag.filterChildren: true
        onPressed: uiVisible = true;
        onPositionChanged: {
            uiVisible = seenPositionChange;
            seenPositionChange = true;
        }
        onUiVisibleChanged: {
            if (uiVisible) {
                Window.window.requestActivate();
            }

            if (blockUI) {
                fadeoutTimer.running = false;
            } else if (uiVisible) {
                fadeoutTimer.restart();
            }
            if (uiVisible) {
                authenticator.startAuthenticating();
            } else {
                authenticator.stopAuthenticating();
            }
        }

        Timer { // mantiene activo el backend mientras la interfaz es visible
            interval: 1000
            running: !authenticator.unlocked && parent.uiVisible
            repeat: true
            onTriggered: authenticator.startAuthenticating()
        }

        onBlockUIChanged: {
            if (blockUI) {
                fadeoutTimer.running = false;
                uiVisible = true;
            } else {
                fadeoutTimer.restart();
            }
        }
        Loader {
            id: activeScreenMonitorLoader
            active: typeof ScreenLocker.ActiveScreenMonitor !== "undefined"
            source: "ActiveScreenProbe.qml"
            onLoaded: {
                item.targetWindow = Qt.binding(() => lockScreenRoot.Window.window);
                item.deactivated.connect(() => {
                    lockScreenRoot.uiVisible = false;
                });
            }
        }
        onExited: {
            if (!activeScreenMonitorLoader.active) {
                uiVisible = false;
            }
        }
        Keys.onEscapePressed: {
            // Con Escape kscreenlocker apaga la pantalla: no mostramos el campo en ese caso
            if (uiVisible) {
                uiVisible = false;
                if (Keyboards.KWinVirtualKeyboard.visible) {
                    Keyboards.KWinVirtualKeyboard.active = false;
                }
                root.clearPassword();
            }
        }
        Keys.onPressed: event => {
            uiVisible = true;
            event.accepted = false;
        }
        Timer {
            id: fadeoutTimer
            interval: 10000
            onTriggered: {
                if (!lockScreenRoot.blockUI) {
                    lockScreenRoot.uiVisible = false;
                }
            }
        }
        Timer {
            id: notificationRemoveTimer
            interval: 3000
            onTriggered: root.notification = ""
        }

        PropertyAnimation {
            id: launchAnimation
            target: lockScreenRoot
            property: "opacity"
            from: 0
            to: 1
            duration: Kirigami.Units.veryLongDuration * 2
        }

        Component.onCompleted: launchAnimation.start();

        // ---- fondo: el fondo de pantalla, que se desenfoca y se oscurece un poco al despertar ----
        Item {
            id: wallpaperLayer
            anchors.fill: parent
            property real factor: lockScreenRoot.uiVisible ? 1 : 0
            Behavior on factor { NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }

            // MultiEffect viene con Qt: el desenfoque de Qt5Compat no está en todas las instalaciones,
            // y si falta, Plasma enseña su bloqueo de emergencia
            MultiEffect {
                id: wallpaperBlur
                anchors.fill: parent
                autoPaddingEnabled: false
                blurEnabled: true
                blurMax: 56
                blur: wallpaperLayer.factor
                Component.onCompleted: source = wallpaper
            }
            // Degradado suave arriba y abajo para que el reloj y el campo se lean sobre cualquier fondo
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.22 + 0.10 * wallpaperLayer.factor) }
                    GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.04 + 0.10 * wallpaperLayer.factor) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.30 + 0.12 * wallpaperLayer.factor) }
                }
            }
        }

        ListModel {
            id: users

            Component.onCompleted: {
                users.append({
                    name: kscreenlocker_userName,
                    realName: kscreenlocker_userName,
                    icon: kscreenlocker_userImage !== ""
                          ? "file://" + kscreenlocker_userImage.split("/").map(encodeURIComponent).join("/")
                          : "",
                })
            }
        }

        Connections {
            target: authenticator
            ignoreUnknownSignals: true
            function onPamTimeoutChanged(): void {
                if (!authenticator.pamTimeout && lockScreenUi.pendingPassword.length > 0) {
                    authenticator.respond(lockScreenUi.pendingPassword);
                    lockScreenUi.pendingPassword = "";
                    view.busy = false;
                }
            }
        }

        BatteryControlModel {
            id: batteryControl
        }

        PlasmaClock.Clock {
            id: timeSource
            trackSeconds: false
        }

        // ---- la vista Tahoe ----
        TahoeView {
            id: view
            anchors.fill: parent
            active: lockScreenRoot.uiVisible
            showClock: config.alwaysShowClock && (!config.hideClockWhenIdle || lockScreenRoot.uiVisible)
            userName: kscreenlocker_userName
            userImage: kscreenlocker_userImage !== ""
                       ? "file://" + kscreenlocker_userImage.split("/").map(encodeURIComponent).join("/")
                       : ""
            canSuspend: sessionManagement.canSuspend
            canHibernate: sessionManagement.canHibernate
            canSwitchUser: sessionManagement.canSwitchUser
            hasFingerprint: (authenticator.authenticatorTypes & ScreenLocker.Authenticator.Fingerprint) !== 0

            timeText: Qt.locale().toString(timeSource.dateTime, "h:mm AP").split(" ")[0]
            ampmText: Qt.locale().toString(timeSource.dateTime, "AP").toLowerCase()
            dateText: es ? Qt.locale().toString(timeSource.dateTime, "dddd d 'de' MMMM")
                         : Qt.locale().toString(timeSource.dateTime, "dddd d MMMM")
            glassSource: wallpaperLayer
            batteryVisible: batteryControl.hasInternalBatteries
            batteryPercent: batteryControl.percent
            batteryCharging: batteryControl.pluggedIn && (batteryControl.state === BatteryControlModel.Charging || batteryControl.state === BatteryControlModel.FullyCharged)

            notification: {
                const parts = [];
                if (capsLockState.locked) {
                    parts.push(i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Caps Lock is on"));
                }
                if (accessibilityLoader.item && accessibilityLoader.item.slowKeysEnabled) {
                    parts.push(i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Slow Keys are enabled"));
                }
                if (root.notification) {
                    parts.push(root.notification);
                }
                return parts.join(" • ");
            }

            password: PasswordSync.password
            onSubmit: password => {
                passwordField.focus = false
                if (authenticator.pamTimeout) {
                    lockScreenUi.pendingPassword = password
                    view.busy = true
                } else {
                    authenticator.respond(password)
                }
            }
            onSuspendClicked: sessionManagement.suspend()
            onHibernateClicked: sessionManagement.hibernate()
            onSwitchUserClicked: sessionManagement.switchUser()

            // Estado arriba a la derecha: distribución de teclado, teclado en pantalla y batería
            PlasmaComponents3.ToolButton {
                id: virtualKeyboardButton
                focusPolicy: Qt.TabFocus
                icon.name: Keyboards.KWinVirtualKeyboard.visible ? "input-keyboard-virtual-hide" : "input-keyboard-virtual-show"
                Accessible.name: Keyboards.KWinVirtualKeyboard.visible
                    ? i18ndc("plasma_shell_org.kde.plasma.desktop", "@action:button", "Hide On-Screen Keyboard")
                    : i18ndc("plasma_shell_org.kde.plasma.desktop", "@action:button", "Show On-Screen Keyboard")
                onClicked: {
                    if (Keyboards.KWinVirtualKeyboard.visible) {
                        Keyboards.KWinVirtualKeyboard.active = false;
                    } else {
                        view.passwordField.forceActiveFocus();
                        if (typeof Keyboards.KWinVirtualKeyboard.forceActivate === "function") {
                            Keyboards.KWinVirtualKeyboard.forceActivate();
                        } else {
                            Keyboards.KWinVirtualKeyboard.active = true;
                        }
                    }
                }
                opacity: lockScreenRoot.uiVisible ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 300 } }
            }

            PlasmaComponents3.ToolButton {
                id: keyboardButton
                focusPolicy: Qt.TabFocus
                Accessible.description: i18ndc("plasma_shell_org.kde.plasma.desktop", "Button to change keyboard layout", "Switch layout")
                icon.name: "input-keyboard"

                PW.KeyboardLayoutSwitcher {
                    id: keyboardLayoutSwitcher
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                }

                text: keyboardLayoutSwitcher.layoutNames.longName
                onClicked: keyboardLayoutSwitcher.keyboardLayout.switchToNextLayout()
                visible: keyboardLayoutSwitcher.hasMultipleKeyboardLayouts
            }

        }

        StackView {
            // Solo se usa para la pantalla de desbloqueo sin contraseña (p. ej. huella); el resto vive en TahoeView
            id: mainStack
            anchors.fill: parent
            visible: depth > 0 && currentItem !== null
            initialItem: Item {}
        }

        Loader {
            z: 2
            active: root.viewVisible
            source: "LockOsd.qml"
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: Kirigami.Units.gridUnit
            }
        }
    }
}
