// ME tab: the personal hub — Documents (encrypted locker) · CV · Portfolio.  Backend: docs.py (ctx `docs`).
// Locks (Brain PIN) when the window hides and after 10 min idle; nothing runs while it isn't on screen.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic

Item {
    id: me
    objectName: "meView"
    property bool active: false
    property string sub: docs.startSub()
    readonly property var subs: [["documents", "DOCUMENTS", 0xF099D], ["cv", "CV", 0xF073B], ["portfolio", "PORTFOLIO", 0xF03D8]]
    property var meta: ({cats: {}, cv: [], pfDocs: [], categories: [], locked: false, pin: false, loaded: false, total: 0})
    property bool pinBad: false
    property bool pinBusy: false
    readonly property bool gated: meta.locked && sub !== "portfolio"
    function g(cp) { return String.fromCodePoint(cp) }
    function reload() { meta = JSON.parse(docs.meta()) }
    function editDoc(row) { editor.cats = meta.categories; editor.openFor(row) }
    function focusPin() { if (me.active && me.gated) Qt.callLater(() => pin.forceActiveFocus()) }

    onActiveChanged: if (active) { docs.activate(); reload(); focusPin() }
    Component.onCompleted: if (active) { docs.activate(); reload() }
    onGatedChanged: focusPin()
    Connections {
        target: docs
        function onChanged() { me.reload() }
        function onUnlockResult(ok) { me.pinBusy = false; me.pinBad = !ok; if (ok) pin.text = ""; else pin.selectAll() }
    }
    Connections { target: win; function onVisibleChanged() { if (!win.visible) { docs.lock(); editor.close() } } }

    // ── sub-tab bar + lock state ──
    Segmented {
        id: segs
        anchors { left: parent.left; top: parent.top }
        model: me.subs
        current: me.sub
        counts: ({documents: me.meta.loaded ? me.meta.total : -1})
        badges: ({documents: me.meta.expiring || 0})
        tips: ({documents: "encrypted document locker", cv: "your CV + about-me", portfolio: "projects + portfolio documents"})
        onPicked: (k) => me.sub = k
    }
    Row {
        anchors { right: parent.right; verticalCenter: segs.verticalCenter }
        spacing: 12
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !me.meta.pin
            text: me.g(0xF0028) + "  no PIN set — anyone at this desk can open these. Set one: AI tab → Ctrl+B"
            color: c.amber; font.family: c.mono; font.pixelSize: 11
            HoverHandler { id: nopin_hh }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.go("ai") }
            opacity: nopin_hh.hovered ? 1 : 0.8
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: me.g(0xF033E) + "  AES-256 encrypted at rest"
            color: c.faint; font.family: c.mono; font.pixelSize: 11
        }
        Btn {
            anchors.verticalCenter: parent.verticalCenter
            visible: me.meta.pin && !me.meta.locked
            text: "Lock"; glyph: me.g(0xF033E)
            onClicked: { docs.lock(); win.say("documents locked") }
        }
    }

    StackLayout {
        id: stack
        anchors { left: parent.left; right: parent.right; top: segs.bottom; bottom: parent.bottom; topMargin: 12 }
        currentIndex: ["documents", "cv", "portfolio"].indexOf(me.sub)
        opacity: me.gated ? 0 : 1
        enabled: !me.gated
        MeDocuments { active: me.active && me.sub === "documents" && !me.gated; meta: me.meta; onEdit: (row) => me.editDoc(row) }
        MeCV { active: me.active && me.sub === "cv" && !me.gated; meta: me.meta; onEdit: (row) => me.editDoc(row) }
        MePortfolio { active: me.active && me.sub === "portfolio"; meta: me.meta; onEdit: (row) => me.editDoc(row) }
    }

    // ── PIN gate ──
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: segs.bottom; bottom: parent.bottom; topMargin: 12 }
        visible: me.gated
        radius: 14; color: c.panel; border.width: 1; border.color: c.line
        Column {
            anchors.centerIn: parent
            spacing: 14
            width: 320
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 72; height: 72; radius: 36
                color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10)
                border.width: 1; border.color: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35)
                Text { anchors.centerIn: parent; text: me.g(0xF099D); color: c.cyan; font.family: c.mono; font.pixelSize: 32 }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Your documents are locked"; color: c.ice; font.family: c.sans; font.pixelSize: 17; font.weight: Font.DemiBold }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                   text: "Enter your Brain PIN. The locker locks again when COBRA hides or after 10 minutes idle."
                   color: c.muted; font.family: c.sans; font.pixelSize: 12; lineHeight: 1.3 }
            TextField {
                id: pin
                anchors.horizontalCenter: parent.horizontalCenter
                width: 220; height: 40
                echoMode: TextInput.Password; passwordCharacter: "•"
                horizontalAlignment: TextInput.AlignHCenter
                color: c.ice; font.family: c.mono; font.pixelSize: 18; font.letterSpacing: 4
                placeholderText: "PIN"; placeholderTextColor: c.faint
                selectionColor: c.cyan; selectedTextColor: "#03141a"
                background: Rectangle { radius: 12; color: c.base; border.width: 1
                                        border.color: me.pinBad ? Qt.rgba(1, 0.3, 0.43, 0.7) : pin.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.7) : c.line
                                        Behavior on border.color { ColorAnimation { duration: 120 } } }
                onTextChanged: me.pinBad = false
                onAccepted: if (text !== "" && !me.pinBusy) { me.pinBusy = true; docs.unlock(text) }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter
                   text: me.pinBad ? "wrong PIN" : me.pinBusy ? "checking…" : "↵ unlock"
                   color: me.pinBad ? c.red : c.faint; font.family: c.mono; font.pixelSize: 11 }
        }
    }

    MeEdit { id: editor; anchors.fill: parent }
}
