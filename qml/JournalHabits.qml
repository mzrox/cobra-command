// Habits: user-defined, target days per week · tap the ring to check today · streak · last 7 days (tap a dot to fix a day) · month %.
import QtQuick
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

Panel {
    id: hv
    property bool active: false
    property string raw: ""
    property int newTarget: 7
    readonly property int doneToday: { let n = 0; for (let i = 0; i < habitModel.count; i++) if (habitModel.get(i).today) n++; return n }
    ListModel { id: habitModel }
    function reload() {
        const j = journal.habits()
        if (j === raw) return
        raw = j
        MS.sync(habitModel, JSON.parse(j).map(h => ({hid: h.id, name: h.name, target: h.target, today: h.today, streak: h.streak,
                month: h.month, week: h.week, days: h.last7.map(x => x.on ? "1" : "0").join(""),
                dows: h.last7.map(x => x.dow).join(","), dates: h.last7.map(x => x.date).join(",")})), "hid")
    }
    function add() {
        const n = newName.text.trim()
        if (n === "") { newName.forceActiveFocus(); return }
        journal.addHabit(n, newTarget); newName.text = ""; win.say("✓  habit added")
    }
    onActiveChanged: if (active) { raw = ""; reload() }               // re-derive: the day may have changed
    Component.onCompleted: reload()
    Connections { target: journal; function onChanged() { if (hv.active) hv.reload() } }

    label: "HABITS"; glyph: "◎"; count: habitModel.count

    Item {                                                         // add bar
        id: addBar
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4 }
        height: 34
        TextField {
            id: newName
            anchors { left: parent.left; right: tgt.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            height: 32
            leftPadding: 14; rightPadding: 12
            color: c.ice; font.family: c.sans; font.pixelSize: 13
            placeholderText: "new habit — gym, read 20 min, no sugar…"; placeholderTextColor: c.faint
            selectionColor: c.cyan; selectedTextColor: "#03141a"
            background: Rectangle { radius: 16; color: c.base; border.width: 1
                                    border.color: newName.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                    Behavior on border.color { ColorAnimation { duration: 140 } } }
            Keys.onReturnPressed: hv.add()
            Keys.onEnterPressed: hv.add()
        }
        Row {
            id: tgt
            anchors { right: addBtn.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 6
            ShotIconBtn { size: 26; cp: 0xF0374; tip: "fewer days"; anchors.verticalCenter: parent.verticalCenter; onClicked: hv.newTarget = Math.max(1, hv.newTarget - 1) }
            Text { width: 74; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
                   text: hv.newTarget === 7 ? "daily" : hv.newTarget + "× / week"; color: c.soft; font.family: c.mono; font.pixelSize: 12 }
            ShotIconBtn { size: 26; cp: 0xF0415; tip: "more days"; anchors.verticalCenter: parent.verticalCenter; onClicked: hv.newTarget = Math.min(7, hv.newTarget + 1) }
        }
        Btn { id: addBtn; anchors { right: parent.right; verticalCenter: parent.verticalCenter } active: true; glyph: "+"; text: "Add habit"; fontSize: 11; onClicked: hv.add() }
    }
    Text {
        anchors { right: parent.right; rightMargin: 6; bottom: addBar.top; bottomMargin: 22 }
        visible: habitModel.count > 0
        text: hv.doneToday + " / " + habitModel.count + " done today"
        color: hv.doneToday === habitModel.count ? c.green : c.muted; font.family: c.mono; font.pixelSize: 11
    }

    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: addBar.bottom; topMargin: 12; bottom: parent.bottom }
        clip: true
        readonly property int cols: Math.max(1, Math.floor(width / 340))
        cellWidth: Math.floor((width - 8) / cols); cellHeight: 140
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
        model: habitModel
        ScrollBar.vertical: ThinBar {}
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
        delegate: Item {
            id: hc
            required property string hid
            required property string name
            required property int target
            required property bool today
            required property int streak
            required property int month
            required property int week
            required property string days
            required property string dows
            required property string dates
            width: grid.cellWidth; height: grid.cellHeight
            Rectangle {
                anchors.fill: parent; anchors.margins: 5
                radius: 12
                color: hh.hovered ? Qt.lighter(c.raised, 1.15) : c.raised
                border.width: 1
                border.color: hc.today ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.45) : hh.hovered ? Qt.rgba(1, 1, 1, 0.12) : c.line
                Behavior on color { ColorAnimation { duration: 70 } }
                Behavior on border.color { ColorAnimation { duration: 70 } }
                HoverHandler { id: hh }

                Rectangle {                                        // check today
                    id: ring
                    anchors { left: parent.left; leftMargin: 16; top: parent.top; topMargin: 18 }
                    width: 42; height: 42; radius: 21
                    color: hc.today ? c.cyan : rMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.35) : rMa_hh.hovered ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.12) : "transparent"
                    border.width: 2; border.color: hc.today || rMa_hh.hovered ? c.cyan : c.faint
                    scale: rMa.pressed ? 0.88 : 1
                    Behavior on color { ColorAnimation { duration: 80 } }
                    Behavior on border.color { ColorAnimation { duration: 80 } }
                    Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                    Text { anchors.centerIn: parent; text: "✓"; color: hc.today ? "#03141a" : rMa_hh.hovered ? c.cyan : c.faint; font.pixelSize: 18; font.bold: true }
                    HoverHandler { id: rMa_hh }
                    MouseArea { id: rMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: journal.toggleHabit(hc.hid, "") }
                    ToolTip.visible: rMa_hh.hovered; ToolTip.delay: 500; ToolTip.text: hc.today ? "done today — click to undo" : "check for today"
                }
                Column {
                    anchors { left: ring.right; leftMargin: 14; right: del.left; rightMargin: 8; top: parent.top; topMargin: 18 }
                    spacing: 5
                    Row {
                        width: parent.width
                        spacing: 10
                        Text { id: hname; width: Math.min(implicitWidth, parent.width - streakRow.width - 10); text: hc.name; elide: Text.ElideRight; textFormat: Text.PlainText
                               color: c.ice; font.family: c.sans; font.pixelSize: 15; font.weight: Font.Medium }
                        Row {                                      // streak
                            id: streakRow
                            anchors.verticalCenter: hname.verticalCenter
                            spacing: 4
                            Text { text: String.fromCodePoint(0xF0238); color: hc.streak > 0 ? c.amber : c.faint; font.family: c.mono; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: hc.streak; color: hc.streak > 0 ? c.amber : c.faint; font.family: c.mono; font.pixelSize: 12; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    Row {
                        spacing: 10
                        Text { text: (hc.target === 7 ? "daily" : hc.target + "× / week") + "  ·  " + hc.week + "/" + hc.target + " this week"
                               color: hc.week >= hc.target ? c.green : c.muted; font.family: c.mono; font.pixelSize: 11 }
                    }
                }
                ShotIconBtn {
                    id: del
                    anchors { right: parent.right; rightMargin: 10; top: parent.top; topMargin: 10 }
                    size: 24; cp: 0xF0156; danger: true; confirm: true; tip: "Delete habit"
                    opacity: hh.hovered || armed ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    onClicked: { journal.deleteHabit(hc.hid); win.say("habit deleted") }
                }

                Row {                                              // last 7 days
                    id: week
                    anchors { left: parent.left; leftMargin: 16; bottom: parent.bottom; bottomMargin: 16 }
                    spacing: 6
                    Repeater {
                        model: 7
                        Column {
                            id: dcol
                            required property int index
                            readonly property bool on: hc.days.charAt(index) === "1"
                            spacing: 3
                            Rectangle {
                                width: 22; height: 22; radius: 11
                                color: dcol.on ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], dMa_hh.hovered ? 0.75 : 0.55) : dMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.03)
                                border.width: 1; border.color: dcol.on ? c.cyan : dcol.index === 6 ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.4) : c.line
                                scale: dMa.pressed ? 0.85 : 1
                                Behavior on color { ColorAnimation { duration: 70 } }
                                Behavior on scale { NumberAnimation { duration: 90 } }
                                HoverHandler { id: dMa_hh }
                                MouseArea { id: dMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: journal.toggleHabit(hc.hid, hc.dates.split(",")[dcol.index]) }
                                ToolTip.visible: dMa_hh.hovered; ToolTip.delay: 500; ToolTip.text: hc.dates.split(",")[dcol.index] + (dcol.on ? "  ·  done" : "")
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: hc.dows.split(",")[dcol.index] || ""
                                   color: dcol.index === 6 ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 9 }
                        }
                    }
                }
                Item {                                             // month %
                    anchors { left: week.right; leftMargin: 18; right: parent.right; rightMargin: 16; verticalCenter: week.verticalCenter; verticalCenterOffset: -6 }
                    height: 30
                    Text { anchors { left: parent.left; top: parent.top } text: "THIS MONTH"; color: c.faint; font.family: c.sans; font.pixelSize: 10; font.letterSpacing: 1.5; font.weight: Font.DemiBold }
                    Text { anchors { right: parent.right; top: parent.top } text: hc.month + "%"; color: hc.month >= 80 ? c.green : hc.month >= 50 ? c.cyan : c.soft
                           font.family: c.mono; font.pixelSize: 11; font.bold: true }
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 5; radius: 2.5; color: Qt.rgba(1, 1, 1, 0.06)
                        Rectangle { width: parent.width * hc.month / 100; height: parent.height; radius: 2.5
                                    color: hc.month >= 80 ? c.green : c.cyan
                                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
                    }
                }
            }
        }
        Empty { visible: grid.count === 0; text: "no habits yet\nadd one above — e.g. gym · 3× / week\nthen tap the ring each day (or  habit gym  from the bar)" }
    }
}
