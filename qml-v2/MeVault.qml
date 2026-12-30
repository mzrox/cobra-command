// Me → locked state: a secure vault screen. Lock glyph in a bracketed instrument panel, PIN field, auto-lock readouts.
import QtQuick
import QtQuick.Controls.Basic as C

Item {
    id: vt
    property bool pinBad: false
    property bool pinBusy: false
    property int total: -1
    signal submit(string pin)
    signal typed()
    function focusPin() { pin.forceActiveFocus() }
    function clear() { pin.text = "" }
    function selectAll() { pin.selectAll() }

    Rectangle {
        id: panel
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -12
        width: Math.min(460, parent.width - 40); height: col.implicitHeight + 64
        radius: t.r3; color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
        UiBrackets { tone: vt.pinBad ? Qt.alpha(t.danger, .75) : Qt.alpha(t.accent, .6); inset: 7; len: 14 }
        Column {
            id: col
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 36 }
            width: parent.width - 72
            spacing: 14

            Item {                                                     // the lock glyph: concentric rings with a tick crown
                anchors.horizontalCenter: parent.horizontalCenter
                width: 84; height: 84
                Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.width: 1; border.color: t.lineStrong }
                Repeater {
                    model: 24
                    Rectangle {
                        required property int index
                        width: 1; height: index % 6 === 0 ? 6 : 3; color: index % 6 === 0 ? Qt.alpha(t.ink, .35) : Qt.alpha(t.ink, .16)
                        x: 41.5; y: 4
                        transform: Rotation { origin.x: 0.5; origin.y: 38; angle: index * 15 }
                    }
                }
                Rectangle {
                    anchors.centerIn: parent; width: 52; height: 52; radius: 26
                    color: vt.pinBad ? Qt.alpha(t.danger, .10) : Qt.alpha(t.accent, .08)
                    border.width: 1; border.color: vt.pinBad ? Qt.alpha(t.danger, .5) : Qt.alpha(t.accent, .38)
                    Behavior on color { ColorAnimation { duration: t.med } }
                    UiIcon { anchors.centerIn: parent; name: "lock-keyhole"; size: 22; color: vt.pinBad ? t.danger : t.accent }
                }
            }
            Item { width: 1; height: 2 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Locker sealed"; color: t.ink; font.pixelSize: t.fsTitle + 2; font.weight: Font.DemiBold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.3
                   text: "Enter your Brain PIN to open your documents and CV. Portfolio stays available."
                   color: t.ink3; font.pixelSize: t.fsBody }
            Item { width: 1; height: 4 }
            C.TextField {
                id: pin
                anchors.horizontalCenter: parent.horizontalCenter
                width: 232; height: 46
                echoMode: TextInput.Password; passwordCharacter: "•"
                horizontalAlignment: TextInput.AlignHCenter
                color: t.ink; font.family: t.mono; font.pixelSize: 20; font.letterSpacing: 6
                placeholderText: "PIN"; placeholderTextColor: t.ink4
                selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                enabled: !vt.pinBusy
                background: Rectangle {
                    radius: t.r3; color: pin.activeFocus ? Qt.lighter(t.raised, 1.06) : t.raised
                    border.width: 1; border.color: vt.pinBad ? Qt.alpha(t.danger, .7) : pin.activeFocus ? Qt.alpha(t.accent, .55) : t.line
                    Behavior on border.color { ColorAnimation { duration: t.fast } }
                    Rectangle {                                         // signal line under the focused input
                        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                        width: parent.width - 24; height: 1; visible: pin.activeFocus && !vt.pinBad
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "transparent" } GradientStop { position: 0.5; color: t.accent } GradientStop { position: 1; color: "transparent" } }
                    }
                }
                onTextChanged: vt.typed()
                onAccepted: if (text !== "" && !vt.pinBusy) vt.submit(text)
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 6; height: 18
                UiIcon { visible: vt.pinBad; name: "circle-alert"; size: 13; color: t.danger; anchors.verticalCenter: parent.verticalCenter }
                Text { text: vt.pinBad ? "Wrong PIN — try again" : vt.pinBusy ? "Checking…" : "↵  unlock"
                       color: vt.pinBad ? t.danger : t.ink3; font.family: vt.pinBad ? t.sans : t.mono; font.pixelSize: vt.pinBad ? t.fsSmall : t.fsMicro
                       anchors.verticalCenter: parent.verticalCenter }
            }
            Item { width: 1; height: 6 }
            Rectangle { width: parent.width; height: 1; color: t.line }
            Row {
                width: parent.width
                Repeater {
                    model: [["Cipher", "AES-256-GCM"], ["Auto-lock", "10:00 idle"], ["Also locks", "on hide"]]
                    Column {
                        required property var modelData
                        width: parent.width / 3; spacing: 3
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; color: t.ink3; font.pixelSize: t.fsMicro }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[1]; color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall
                               font.features: { "tnum": 1 } }
                    }
                }
            }
        }
    }
}
