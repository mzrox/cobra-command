// Floating navigation rail: wordmark, command trigger, nav, settings, live system pulse.
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

UiPlane {
    id: sb
    tone: "rail"
    readonly property bool slim: width < 120

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 2

        // wordmark
        Item {
            Layout.fillWidth: true; Layout.preferredHeight: 44
            Rectangle {                                    // the signal mark: a small vermilion diamond with a live core
                id: mark
                width: 22; height: 22; radius: 6; rotation: 45
                anchors { left: parent.left; leftMargin: sb.slim ? (parent.width - 22) / 2 : 8; verticalCenter: parent.verticalCenter }
                color: "transparent"; border.width: 1.5; border.color: t.accent
                Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 2; color: t.accent }
            }
            Text {
                visible: !sb.slim
                anchors { left: mark.right; leftMargin: 14; verticalCenter: parent.verticalCenter }
                text: "COBRA"; color: t.ink; font.family: t.sans; font.pixelSize: 15; font.weight: Font.DemiBold; font.letterSpacing: 0.6
            }
            UiIconButton {
                visible: !sb.slim
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                icon: "panel-left-close"; tip: "Collapse  Ctrl+\\"; box: 28; iconSize: 15
                onClicked: win.railCollapsed = true
            }
        }

        // command trigger
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 36; Layout.bottomMargin: 10
            radius: t.r3
            color: ch.hovered ? Qt.lighter(t.raised, 1.08) : t.raised
            border.width: 1; border.color: t.line
            Behavior on color { ColorAnimation { duration: t.fast } }
            UiIcon { name: "search"; size: 15; color: t.ink3
                     anchors { left: parent.left; leftMargin: sb.slim ? (parent.width - 15) / 2 : 12; verticalCenter: parent.verticalCenter } }
            Text { visible: !sb.slim; text: "Search or run…"; color: t.ink3; font.pixelSize: t.fsBody
                   anchors { left: parent.left; leftMargin: 36; verticalCenter: parent.verticalCenter } }
            UiKbd { visible: !sb.slim; keys: "Ctrl K"; anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } }
            HoverHandler { id: ch; cursorShape: Qt.PointingHandCursor }
            MouseArea { anchors.fill: parent; onClicked: win.openPalette("") }
        }

        Repeater {
            model: win.nav
            NavItem { required property var modelData; Layout.fillWidth: true; item: modelData }
        }

        Item { Layout.fillHeight: true; Layout.fillWidth: true }

        // live pulse: CPU / memory readouts (instrument strip)
        Column {
            visible: !sb.slim
            Layout.fillWidth: true; Layout.bottomMargin: 10; Layout.leftMargin: 8; Layout.rightMargin: 8
            spacing: 10
            Repeater {
                model: [["CPU", (win.stats.cpu ?? 0), (win.stats.cpu ?? 0) + "%"],
                        ["Memory", (win.stats.mem ?? 0), win.stats.memUsed ? win.stats.memUsed : "—"]]
                Column {
                    required property var modelData
                    width: parent.width; spacing: 5
                    Item {
                        width: parent.width; height: 14
                        Text { text: modelData[0]; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                        Text { anchors.right: parent.right; text: modelData[2]; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall
                               font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                    }
                    UiMeter { width: parent.width; pct: modelData[1]; tone: modelData[1] > 85 ? t.danger : modelData[1] > 65 ? t.warning : t.ink3 }
                }
            }
        }

        UiDivider { Layout.fillWidth: true; Layout.bottomMargin: 6; opacity: 0.8 }
        NavItem { Layout.fillWidth: true; item: ({key: "settings", label: "Settings", icon: "settings", sc: 7}) }
        UiIconButton {
            visible: sb.slim; Layout.alignment: Qt.AlignHCenter
            icon: "panel-left-open"; tip: "Expand  Ctrl+\\"; onClicked: win.railCollapsed = false
        }
    }

    component NavItem: Rectangle {
        id: ni
        property var item: ({})
        readonly property bool cur: win.view === item.key && !win.searching
        readonly property int badge: item.key === "system" ? (care.updateCount || 0) : 0
        implicitHeight: 36
        radius: t.r2
        color: cur ? Qt.alpha(t.ink, .07) : nh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
        Behavior on color { ColorAnimation { duration: t.fast } }
        RectangularShadow { visible: ni.cur; anchors.fill: mk; radius: 2; blur: 10; spread: 1; color: Qt.alpha(t.accent, .8) }
        Rectangle {                                       // current marker: glowing accent bar inside the pill (not a side stripe)
            id: mk; visible: ni.cur; width: 3; height: 14; radius: 1.5; color: t.accent
            anchors { left: parent.left; leftMargin: 3; verticalCenter: parent.verticalCenter }
        }
        UiIcon {
            id: nic
            name: ni.item.icon || "circle"; size: 17
            color: ni.cur ? t.ink : nh.hovered ? t.ink2 : t.ink3
            anchors { left: parent.left; leftMargin: sb.slim ? (parent.width - 17) / 2 : 12; verticalCenter: parent.verticalCenter }
        }
        Text {
            visible: !sb.slim
            anchors { left: nic.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
            text: ni.item.label || ""; color: ni.cur ? t.ink : nh.hovered ? t.ink2 : t.ink3
            font.pixelSize: t.fsBody; font.weight: ni.cur ? Font.Medium : Font.Normal
        }
        UiBadge {
            visible: ni.badge > 0 && !sb.slim
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: ni.badge > 99 ? "99+" : String(ni.badge); tone: "warning"
        }
        Rectangle { visible: ni.badge > 0 && sb.slim; width: 7; height: 7; radius: 3.5; color: t.warning
                    anchors { right: parent.right; rightMargin: 10; top: parent.top; topMargin: 8 } }
        HoverHandler { id: nh; cursorShape: Qt.PointingHandCursor }
        MouseArea { anchors.fill: parent; onClicked: win.go(ni.item.key) }
        UiTooltip { target: ni; text: (ni.item.label || "") + "  ·  Ctrl+" + ni.item.sc; shown: nh.hovered && sb.slim }
    }
}
