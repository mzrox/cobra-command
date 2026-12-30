// Settings → Appearance: accent (v2 accents), glass window, interface version, reduce motion. Restart-to-apply strip.
import QtQuick

Column {
    id: ap
    property bool active: false
    readonly property var swatches: JSON.parse(cfg.accentSwatches)
    readonly property bool accentPending: cfg.accent2 !== t.accentName
    readonly property bool glassPending: cfg.glass !== t.glass
    readonly property bool uiPending: cfg.uiVersion !== "v2"
    readonly property int pendingCount: (accentPending ? 1 : 0) + (glassPending ? 1 : 0) + (uiPending ? 1 : 0)
    spacing: 0

    component Swatch: Item {
        id: sw
        required property var modelData
        readonly property bool on: cfg.accent2 === modelData.key
        width: 32; height: 32
        activeFocusOnTab: true
        Rectangle {                                            // precise outer ring: hairline on hover, accent-coloured when chosen
            anchors.fill: parent; radius: width / 2; color: "transparent"
            border.width: sw.on ? 1.5 : 1
            border.color: sw.on ? sw.modelData.hex : swh.hovered ? t.lineStrong : t.line
            Behavior on border.color { ColorAnimation { duration: t.fast } }
        }
        Repeater {                                             // four inward instrument ticks on the chosen ring
            model: sw.on ? 4 : 0
            Rectangle {
                required property int index
                width: 1.5; height: 3; color: sw.modelData.hex; antialiasing: true
                x: sw.width / 2 - width / 2; y: 2
                transform: Rotation { origin.x: 0.75; origin.y: sw.height / 2 - 2; angle: index * 90 + 45 }
            }
        }
        Rectangle {
            anchors.centerIn: parent; width: 18; height: 18; radius: 9; color: sw.modelData.hex
            scale: swm.pressed ? 0.86 : swh.hovered ? 1.08 : 1
            Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
        }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: width / 2; color: "transparent"; border.width: 2
                    border.color: Qt.alpha(t.accent, .55); visible: sw.activeFocus }
        HoverHandler { id: swh; cursorShape: Qt.PointingHandCursor }
        MouseArea { id: swm; anchors.fill: parent; onClicked: cfg.setAccent2(sw.modelData.key) }
        Keys.onPressed: (e) => { if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { cfg.setAccent2(sw.modelData.key); e.accepted = true } }
        UiTooltip { target: sw; text: sw.modelData.label; shown: swh.hovered }
    }

    SettingsHead { title: "Appearance"; icon: "palette"; desc: "How COBRA looks. Colour, material and interface changes apply after a restart." }

    SettingsRow {
        title: "Accent"; pending: ap.accentPending
        desc: "The one signal colour: primary actions, selection and live state. Now " + (ap.swatches.find(s => s.key === cfg.accent2) || {label: "Vermilion"}).label.toLowerCase() + "."
        Row { spacing: 8; Repeater { model: ap.swatches; Swatch {} } }
    }
    SettingsRow {
        title: "Glass window"; pending: ap.glassPending
        desc: "A slightly translucent window with KWin blur behind it. Costs some GPU — leave off on battery."
        UiToggle { on: cfg.glass; onToggled: cfg.setGlass(!cfg.glass) }
    }
    SettingsRow {
        title: "Interface"; pending: ap.uiPending
        desc: "v2 is this design. v1 brings back the previous look — switch any time."
        UiSegmented { model: [["v2", "v2 · new"], ["v1", "v1 · previous"]]; current: cfg.uiVersion; onPicked: (k) => cfg.setUiVersion(k) }
    }
    SettingsRow {
        title: "Reduce motion"
        desc: "Stops the assistant pulse, typing dots and sliding transitions."
        UiToggle { on: cfg.reduceMotion; onToggled: cfg.setReduceMotion(!cfg.reduceMotion) }
    }

    // restart strip: only while something waits for a restart
    Item {
        width: parent.width; height: ap.pendingCount > 0 ? 64 : 0
        visible: ap.pendingCount > 0
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 52; radius: t.r3
            color: Qt.alpha(t.accent, .06); border.width: 1; border.color: Qt.alpha(t.accent, .28)
            UiBrackets { tone: Qt.alpha(t.accent, .6); inset: 4; len: 8 }
            Row {
                anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                width: parent.width - restartBtn.width - 44
                spacing: 10
                Item { width: 10; height: 10; anchors.verticalCenter: parent.verticalCenter
                       Rectangle { anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: Qt.alpha(t.accent, .22) }
                       Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: t.accent } }
                Text { text: ap.pendingCount === 1 ? "1 change waits for a restart" : ap.pendingCount + " changes wait for a restart"
                       color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                Text { text: "open drafts are saved first"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter
                       width: Math.max(0, parent.width - x); elide: Text.ElideRight }
            }
            UiButton {
                id: restartBtn
                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                text: "Restart now"; icon: "rotate-cw"; variant: "primary"; size: "sm"
                onClicked: { win.flushRequested(); win.say("Restarting COBRA…"); ai.restartSoon() }
            }
        }
    }
}
