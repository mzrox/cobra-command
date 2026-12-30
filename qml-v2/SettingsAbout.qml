// Settings → About: identity, paths (click copies), hardware and system.
import QtQuick

Column {
    id: ab
    property bool active: false
    readonly property var info: JSON.parse(cfg.about)
    spacing: 0

    component PathRow: Rectangle {
        id: pr
        property string label
        property string path
        width: parent.width; height: 34; radius: t.r2
        color: pm.pressed ? Qt.alpha(t.ink, .08) : ph.hovered ? Qt.alpha(t.ink, .045) : "transparent"
        Behavior on color { ColorAnimation { duration: t.fast } }
        Text { id: pl; x: 10; width: 90; anchors.verticalCenter: parent.verticalCenter; text: pr.label; color: t.ink3; font.pixelSize: t.fsSmall }
        Text { anchors { left: pl.right; right: pc.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
               text: pr.path; color: ph.hovered ? t.ink : t.ink2; elide: Text.ElideMiddle; font.family: t.mono; font.pixelSize: t.fsSmall }
        UiIcon { id: pc; name: "copy"; size: 14; color: t.ink3; opacity: ph.hovered ? 1 : 0
                 anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                 Behavior on opacity { NumberAnimation { duration: t.fast } } }
        HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor }
        MouseArea { id: pm; anchors.fill: parent; onClicked: { sys.copy(pr.path); win.say("Copied " + pr.path) } }
    }

    SettingsHead { title: "About"; icon: "info" }
    Item {
        width: parent.width; height: 64
        Rectangle { width: parent.width; height: 1; color: t.line }
        Rectangle {                                         // the signal mark
            id: mark; width: 22; height: 22; radius: 6; rotation: 45; x: 10
            anchors.verticalCenter: parent.verticalCenter
            color: "transparent"; border.width: 1.5; border.color: t.accent
            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 2; color: t.accent }
        }
        Column {
            anchors { left: mark.right; leftMargin: 18; verticalCenter: parent.verticalCenter }
            spacing: 2
            Text { text: "COBRA Command"; color: t.ink; font.pixelSize: t.fsHeading; font.weight: Font.DemiBold }
            Text { text: "v2 Signal · " + (ab.info.host || "local") + " · everything on-device"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro }
        }
    }
    Column {
        width: parent.width; spacing: 0; bottomPadding: 10
        PathRow { label: "App"; path: ab.info.appDir || "" }
        PathRow { label: "AI data"; path: ab.info.dataDir || "" }
        PathRow { label: "Config"; path: ab.info.config || "" }
    }
    Rectangle { width: parent.width; height: 1; color: t.line }
    Column {
        width: parent.width; topPadding: 14; leftPadding: 10; spacing: 6
        Text { width: parent.width - 10; text: ab.info.hardware || ""; color: t.ink2; elide: Text.ElideRight; font.family: t.mono; font.pixelSize: t.fsSmall }
        Text { width: parent.width - 10; text: ab.info.system || ""; color: t.ink3; elide: Text.ElideRight; font.family: t.mono; font.pixelSize: t.fsSmall }
    }
}
