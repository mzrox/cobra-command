// Clients block: logins. ↗ opens the page and copies the username, key copies the password; click the row for the rest.
import QtQuick

Column {
    id: lg
    property var pg
    readonly property bool roomy: width > 440
    width: parent ? parent.width : 0
    Repeater {
        model: lg.pg.loginsM
        Rectangle {
            id: lr
            required property var model
            property string shown: ""
            readonly property bool ssh: model.url.startsWith("ssh ")
            readonly property bool isOpen: lg.pg.openLogin === model.id
            onIsOpenChanged: if (!isOpen) shown = ""
            function copyIt() { const c = lg.pg.selId, i = model.id; lg.pg.withPin(() => clients.copySecret(c, i)) }
            function showIt() { const c = lg.pg.selId, i = model.id; lg.pg.withPin(() => lr.shown = clients.reveal(c, i)) }
            width: lg.width; height: 50 + (isOpen ? det.implicitHeight + 10 : 0); radius: t.r2
            color: isOpen ? Qt.alpha(t.ink, .04) : lh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
            Behavior on color { ColorAnimation { duration: t.fast } }
            HoverHandler { id: lh }
            Timer { running: lr.shown !== ""; interval: 15000; onTriggered: lr.shown = "" }
            Connections { target: win; function onVisibleChanged() { lr.shown = "" } }
            MouseArea { width: parent.width; height: 50; cursorShape: Qt.PointingHandCursor; onClicked: lg.pg.openLogin = lr.isOpen ? "" : lr.model.id }
            Column {
                x: 10; width: la.x - 18; y: (50 - height) / 2; spacing: 3
                Text { width: parent.width; text: lr.model.label; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; elide: Text.ElideRight }
                Text { width: parent.width; text: lr.model.user || lr.model.host || "Password only"; color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight; textFormat: Text.PlainText }
            }
            Row {
                id: la
                anchors { right: parent.right; rightMargin: 6 } y: 25 - height / 2; spacing: 4
                UiButton { visible: lg.roomy && lr.model.url !== ""; text: lr.ssh ? "Copy ssh" : "Open"; icon: lr.ssh ? "terminal" : "arrow-up-right"; size: "sm"; onClicked: clients.openLogin(lg.pg.selId, lr.model.id) }
                UiButton { visible: lg.roomy && lr.model.has; text: "Password"; icon: "copy"; size: "sm"; onClicked: lr.copyIt() }
                UiIconButton { visible: !lg.roomy && lr.model.url !== ""; icon: lr.ssh ? "terminal" : "arrow-up-right"; tip: lr.ssh ? "Copy ssh command" : "Open, copies username"; onClicked: clients.openLogin(lg.pg.selId, lr.model.id) }
                UiIconButton { visible: !lg.roomy && lr.model.has; icon: "key-round"; tip: "Copy password"; onClicked: lr.copyIt() }
            }
            Loader {
                id: det; active: lr.isOpen; x: 10; y: 50; width: parent.width - 20
                sourceComponent: Column {
                    width: det.width; spacing: 8
                    Item {
                        visible: lr.model.has; width: parent.width; height: Math.max(28, pwt.implicitHeight)
                        TextEdit { id: pwt; anchors { left: parent.left; right: ey.left; rightMargin: 6; verticalCenter: parent.verticalCenter } text: lr.shown !== "" ? lr.shown : "••••••••••"; readOnly: true
                                   selectByMouse: lr.shown !== ""; textFormat: TextEdit.PlainText; wrapMode: TextEdit.WrapAnywhere; color: lr.shown !== "" ? t.ink : t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall
                                   selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink }
                        UiIconButton { id: ey; box: 28; anchors.right: parent.right; icon: lr.shown !== "" ? "eye-off" : "eye"; tip: lr.shown !== "" ? "Hide" : "Show for 15 s"
                                       onClicked: { if (lr.shown !== "") lr.shown = ""; else lr.showIt() } }
                    }
                    Text { visible: text !== ""; width: parent.width; text: lr.model.host && lr.model.host !== lr.model.label ? lr.model.host : ""; color: t.ink3; font.pixelSize: t.fsSmall; elide: Text.ElideRight }
                    Text { visible: text !== ""; width: parent.width; text: lr.model.note; color: t.ink2; font.pixelSize: t.fsSmall; wrapMode: Text.Wrap; textFormat: Text.PlainText }
                    Item {
                        width: parent.width; height: 28
                        Row { x: -6; spacing: 2
                              UiButton { visible: lr.model.user !== ""; text: "Username"; icon: "copy"; size: "sm"; variant: "ghost"; onClicked: clients.copyText(lr.model.user, "username") }
                              UiButton { text: "Edit"; icon: "pencil"; size: "sm"; variant: "ghost"; onClicked: lg.pg.editLogin(lr.model) } }
                        WorkConfirmIcon { anchors.right: parent.right; label: "Delete login"; box: 28; onConfirmed: clients.deleteLogin(lg.pg.selId, lr.model.id) }
                    }
                }
            }
        }
    }
}
