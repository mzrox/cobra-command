// Home card: phone link (phone.py via ctx phone / KDE Connect) — battery, ring, send file/clipboard, SMS.
import QtQuick
import QtQuick.Controls.Basic

Panel {
    id: card
    property Item home
    property var st: JSON.parse(phone.state())
    property string _raw: ""
    property bool sms: false
    readonly property var dev: {
        const ds = (st.devices || []).filter(d => d.paired)
        return ds.find(d => d.reachable) || ds[0] || null
    }
    readonly property int nearby: (st.devices || []).filter(d => !d.paired && d.reachable).length
    function load() { const j = phone.state(); if (j === _raw) return; _raw = j; st = JSON.parse(j) }
    function g(cp) { return String.fromCodePoint(cp) }
    Connections { target: phone; function onChanged() { card.load() } }
    Timer { interval: 30000; repeat: true; triggeredOnStart: true; running: card.visible && !!card.home && card.home.shown
            onTriggered: phone.refreshAsync() }                      // polls only while the card is on screen

    label: "PHONE"; glyph: g(0xF011C)
    action: st.installed ? "⟳" : ""
    actionTip: "look for devices again"
    onActionClicked: phone.refreshAsync()

    Text { visible: !card.st.checked; anchors.centerIn: parent; text: "looking for KDE Connect…"; color: c.faint; font.family: c.mono; font.pixelSize: 12 }

    Column {                                                         // not installed / daemon trouble
        visible: card.st.checked && (!card.st.installed || (card.st.error !== "" && (card.st.devices || []).length === 0))
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
        spacing: 8
        Text { width: parent.width; elide: Text.ElideRight; color: c.soft; font.family: c.sans; font.pixelSize: 13
               text: card.st.installed ? card.st.error : "Install KDE Connect to link your phone" }
        Row {
            visible: !card.st.installed
            spacing: 8
            Rectangle {
                width: cmd.implicitWidth + 18; height: 28; radius: 8; color: c.base; border.width: 1; border.color: c.line
                Text { id: cmd; anchors.centerIn: parent; text: phone.installCommand(); color: c.cyan; font.family: c.mono; font.pixelSize: 12 }
            }
            Btn { height: 28; fontSize: 11; text: "copy"; onClicked: phone.copyInstall("") }
        }
        Text { width: parent.width; elide: Text.ElideRight; color: c.muted; font.family: c.sans; font.pixelSize: 11
               text: "then pair your phone · KDE Connect app on Android / iOS" }
    }

    Column {                                                         // installed, nothing paired yet
        visible: card.st.checked && card.st.installed && !card.dev && !(card.st.error !== "" && (card.st.devices || []).length === 0)
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
        spacing: 8
        Text { width: parent.width; elide: Text.ElideRight; color: c.soft; font.family: c.sans; font.pixelSize: 13
               text: card.nearby > 0 ? card.nearby + (card.nearby === 1 ? " device" : " devices") + " nearby · pair it to link" : "Pair your phone" }
        Text { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; color: c.muted; font.family: c.sans; font.pixelSize: 11
               text: "install the KDE Connect app on your phone (Android / iOS), join the same Wi-Fi, then pair" }
        Btn { height: 28; fontSize: 11; glyph: card.g(0xF0337); text: "Pair…"; onClicked: phone.openSettings() }
    }

    Column {                                                         // a paired phone
        visible: !!card.dev
        anchors { fill: parent; leftMargin: 6; rightMargin: 6; topMargin: 2 }
        spacing: 9
        Item {
            width: parent.width; height: 22
            Rectangle { id: dot; width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter
                        color: card.dev && card.dev.reachable ? c.green : c.faint }
            Text { anchors { left: dot.right; leftMargin: 9; right: bat.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                   text: card.dev ? card.dev.name + (card.dev.reachable ? "" : "  · offline") : ""; elide: Text.ElideRight
                   color: c.ice; font.family: c.sans; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { id: bat; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                   visible: !!card.dev && card.dev.battery >= 0
                   text: card.dev ? (card.dev.charging ? "⚡ " : "") + card.dev.battery + "%" : ""
                   color: card.dev && card.dev.battery < 20 && !card.dev.charging ? c.red : c.soft; font.family: c.mono; font.pixelSize: 12 }
        }
        Row {
            id: acts
            visible: !card.sms
            width: parent.width; spacing: 6
            readonly property real bw: (width - spacing * 3) / 4
            Btn { width: acts.bw; fontSize: 11; glyph: card.g(0xF009A); text: "Ring"; onClicked: phone.ring() }
            Btn { width: acts.bw; fontSize: 11; glyph: card.g(0xF0552); text: "File"; onClicked: phone.pickAndSend() }
            Btn { width: acts.bw; fontSize: 11; glyph: card.g(0xF014C); text: "Clip"; onClicked: phone.sendClipboard() }
            Btn { width: acts.bw; fontSize: 11; glyph: card.g(0xF0361); text: "SMS"; onClicked: { card.sms = true; num.forceActiveFocus() } }
        }
        Row {                                                        // SMS composer: number · text · send
            visible: card.sms
            width: parent.width; spacing: 6
            component Field: TextField {
                height: 30; leftPadding: 10; rightPadding: 10
                color: c.ice; font.family: c.sans; font.pixelSize: 12
                placeholderTextColor: c.faint; selectionColor: c.cyan; selectedTextColor: "#03141a"
                background: Rectangle { radius: 8; color: c.base; border.width: 1
                                        border.color: parent.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line }
                Keys.onEscapePressed: card.sms = false
                Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape) e.accepted = true }
            }
            Field { id: num; width: 104; placeholderText: "number"; inputMethodHints: Qt.ImhDialableCharactersOnly; KeyNavigation.tab: msg }
            Field { id: msg; width: parent.width - 104 - 30 - 30 - 18; placeholderText: "message"
                    onAccepted: send.clicked() }
            Btn { id: send; width: 30; height: 30; glyph: card.g(0xF048A); confirm: true
                  onClicked: if (phone.sendSms(num.text, msg.text)) { msg.text = ""; card.sms = false } }
            Btn { width: 30; height: 30; glyph: "✕"; fontSize: 10; onClicked: card.sms = false }
        }
        Text {                                                       // latest phone notifications
            visible: (card.st.notifs || []).length > 0
            width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
            text: (card.st.notifs || []).length ? card.g(0xF009A) + " " + card.st.notifs.length + "   " + card.st.notifs[0].app + ": " + card.st.notifs[0].text : ""
            color: c.muted; font.family: c.sans; font.pixelSize: 11
        }
    }
}
