// PIN gate for the Brain: a secure-entry card. Typed characters show as filled cells (never the characters);
// a wrong PIN locks entry for 1.5 s. First use sets a PIN in two steps (new → repeat).
import QtQuick
import QtQuick.Effects

FocusScope {
    id: pg
    property bool open: false
    property bool setting: false
    property int stage: 1                                  // setting: 1 = new, 2 = repeat
    property string first: ""
    property string err: ""
    signal unlocked()
    signal cancelled()

    function start() {
        setting = !ai.hasPin(); stage = 1; first = ""; err = ""; pin.text = ""
        Qt.callLater(() => pin.forceActiveFocus())
    }
    function submit() {
        if (wait.running) return
        if (setting) {
            if (stage === 1) {
                if (pin.text.length < 4) { err = "Use at least 4 characters"; return }
                first = pin.text; pin.text = ""; stage = 2; err = ""; return
            }
            if (pin.text !== first) { err = "PINs don't match — try the second one again"; pin.text = ""; return }
            if (ai.setPin("", first)) { win.say("PIN set — Ctrl+B opens the brain"); pg.unlocked() }
            else err = "Couldn't set that PIN"
            return
        }
        if (ai.checkPin(pin.text)) pg.unlocked()
        else { err = "Wrong PIN"; pin.text = ""; wait.start() }
    }
    onOpenChanged: if (open) start(); else { pin.text = ""; first = "" }
    Component.onCompleted: if (open) start()

    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
    Timer { id: wait; interval: 1500 }

    Rectangle {
        anchors.fill: parent; radius: t.r4; color: Qt.alpha(t.bg, .82)
        MouseArea { anchors.fill: parent; enabled: pg.open; onClicked: pg.cancelled() }
    }

    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: pg.open ? 0 : 6
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: t.slow; easing.type: Easing.OutQuart } }
        width: 360; height: col.height + 48
        RectangularShadow { anchors.fill: bg; radius: bg.radius; blur: 32; offset.y: 12; color: Qt.alpha("black", .45) }
        Rectangle { id: bg; anchors.fill: parent; radius: t.r4; color: t.overlay; border.width: 1; border.color: t.lineStrong }
        UiBrackets { inset: 8; len: 10; tone: pg.err !== "" ? Qt.alpha(t.danger, .7) : Qt.alpha(t.accent, .7) }
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: 28; y: 26; width: parent.width - 56
            spacing: 14

            Rectangle {
                width: 48; height: 48; radius: 24; color: "transparent"; border.width: 1; border.color: t.lineStrong
                UiIcon { anchors.centerIn: parent; name: pg.setting ? "key-round" : "lock-keyhole"; size: 20; color: t.accent }
            }
            Column {
                width: parent.width; spacing: 6
                Text { text: pg.setting ? (pg.stage === 1 ? "Set a brain PIN" : "Repeat the PIN") : "Brain is locked"
                       color: t.ink; font.family: t.sans; font.pixelSize: t.fsTitle + 2; font.weight: Font.DemiBold }
                Text { width: parent.width; wrapMode: Text.Wrap; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsBody; lineHeight: 1.25
                       text: pg.setting ? (pg.stage === 1 ? "Only someone with this PIN can open its name, personality, memories, skills and files."
                                                          : "Type the same PIN once more to confirm.")
                                        : "Enter your PIN to open its name, personality, memories, skills and files." }
            }

            // secure field: cells, never characters
            Rectangle {
                id: field
                width: parent.width; height: 48; radius: t.r3
                color: pin.activeFocus ? Qt.lighter(t.raised, 1.06) : t.raised
                border.width: 1
                border.color: pg.err !== "" ? Qt.alpha(t.danger, .6) : pin.activeFocus ? Qt.alpha(t.accent, .55) : t.line
                Behavior on border.color { ColorAnimation { duration: t.fast } }
                TextInput {
                    id: pin
                    anchors.fill: parent; opacity: 0                 // receives keys; the cells below show progress
                    echoMode: TextInput.Password; enabled: !wait.running && pg.open
                    maximumLength: 32
                    onTextChanged: if (text !== "") pg.err = ""
                    onAccepted: pg.submit()
                    Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
                    Keys.onEscapePressed: pg.cancelled()
                }
                Row {
                    anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Repeater {
                        model: Math.max(6, pin.text.length + (pin.text.length < 32 ? 1 : 0))
                        Rectangle {
                            required property int index
                            readonly property bool on: index < pin.text.length
                            width: 12; height: 12; radius: 3
                            color: on ? (pg.err === "Wrong PIN" ? t.danger : t.accent) : "transparent"
                            border.width: 1; border.color: on ? "transparent" : index === pin.text.length && pin.activeFocus ? Qt.alpha(t.accent, .7) : t.lineStrong
                        }
                    }
                }
                Text {
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: wait.running ? "locked 1.5 s" : pin.text.length ? String(pin.text.length).padStart(2, "0") : (pg.setting ? "min 4" : "")
                    color: wait.running ? t.danger : t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onClicked: pin.forceActiveFocus() }
            }

            Row {
                visible: pg.err !== ""
                spacing: 6
                UiIcon { name: "circle-alert"; size: 13; color: t.danger; anchors.verticalCenter: parent.verticalCenter }
                Text { text: pg.err; color: t.danger; font.family: t.sans; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }

            Item {
                width: parent.width; height: 32
                Text {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: pg.setting ? "step " + pg.stage + " of 2" : "pbkdf2 · on this laptop"
                    color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    UiButton { text: "Cancel"; variant: "ghost"; size: "sm"; onClicked: pg.cancelled() }
                    UiButton { text: pg.setting ? (pg.stage === 1 ? "Next" : "Set PIN") : "Unlock"; icon: pg.setting && pg.stage === 1 ? "" : "lock-open"
                               variant: "primary"; size: "sm"; enabled: pin.text.length > 0 && !wait.running; onClicked: pg.submit() }
                }
            }
        }
    }
}
