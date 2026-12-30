// Planner › Habits: instrument table — check today, name (double-click to rename) + weekly target, streak readout,
// last 7 days (tap a day to fix it), month % meter, delete (two clicks). Add inline with a days-per-week target.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "PlannerSync.js" as S

Item {
    id: hb
    property var page: null
    property bool active: false
    property string raw: ""
    property int newTarget: 7
    property int doneToday: 0
    property var dows: []                                  // last-7 day labels (oldest → today)

    function focusMain() { newName.focusInput() }
    function newItem() { newName.focusInput() }

    ListModel { id: habitModel }
    function reload() {
        const j = journal.habits()
        if (j === raw) return
        raw = j
        const arr = JSON.parse(j)
        if (arr.length) dows = arr[0].last7.map(x => x.dow)
        doneToday = arr.filter(h => h.today).length
        S.sync(habitModel, arr.map(h => ({hid: h.id, name: h.name, target: h.target, today: h.today, streak: h.streak, month: h.month,
                                           week: h.week, days: h.last7.map(x => x.on ? "1" : "0").join(""), dates: h.last7.map(x => x.date).join(",")})), "hid")
    }
    function add() {
        const n = newName.text.trim()
        if (n === "") { newName.focusInput(); return }
        journal.addHabit(n, newTarget); newName.text = ""; win.say("Habit added")
    }
    function targetLabel(n) { return n === 7 ? "daily" : n + "× / week" }
    onActiveChanged: if (active) { raw = ""; reload() }   // re-derive: the day may have changed
    Component.onCompleted: reload()
    Connections { target: journal; function onChanged() { if (hb.active) hb.reload() } }

    // column geometry (shared by header + rows)
    readonly property int cCheck: 52
    readonly property int cStreak: narrow ? 64 : 76
    readonly property int cCell: 24
    readonly property int cDays: cCell * 7 + 4 * 6
    readonly property bool narrow: width < 760
    readonly property int cMonth: narrow ? 104 : 128
    readonly property int cAct: 40

    // ── add bar ──
    Item {
        id: addBar
        width: parent.width; height: 40
        UiInput {
            id: newName
            anchors { left: parent.left; right: tgt.left; rightMargin: 12 }
            h: 40; icon: "plus"; placeholder: "New habit — gym, read 20 min, no sugar…"
            onAccepted: hb.add()
        }
        Rectangle {
            id: tgt
            anchors { right: addBtn.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            width: tr.implicitWidth + 8; height: 36; radius: t.r3; color: Qt.alpha(t.ink, .04)
            Row {
                id: tr; anchors.centerIn: parent; spacing: 2
                UiIconButton { icon: "minus"; box: 28; iconSize: 14; tip: "Fewer days"; enabled: hb.newTarget > 1; onClicked: hb.newTarget--; anchors.verticalCenter: parent.verticalCenter }
                Text { width: 84; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
                       text: hb.targetLabel(hb.newTarget); color: t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                UiIconButton { icon: "plus"; box: 28; iconSize: 14; tip: "More days"; enabled: hb.newTarget < 7; onClicked: hb.newTarget++; anchors.verticalCenter: parent.verticalCenter }
            }
        }
        UiButton { id: addBtn; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: "Add habit"; icon: "plus"; size: "lg"
                   onClicked: hb.add() }
    }

    // ── instrument table ──
    Rectangle {
        id: panel
        anchors { left: parent.left; right: parent.right; top: addBar.bottom; topMargin: 18; bottom: parent.bottom }
        radius: t.r3; color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
        UiBrackets { inset: 6 }

        Item {                                             // title + today summary
            id: ph
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 18; rightMargin: 18; topMargin: 12 }
            height: 32
            UiSection { anchors.fill: parent; title: "Today"; count: habitModel.count ? hb.doneToday + " / " + habitModel.count : "" }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 10
                visible: habitModel.count > 0
                UiSegMeter { width: Math.min(160, habitModel.count * 22); cells: Math.max(1, habitModel.count); cellH: 8
                             pct: habitModel.count ? 100 * hb.doneToday / habitModel.count : 0
                             tone: hb.doneToday === habitModel.count ? t.success : t.ink2; anchors.verticalCenter: parent.verticalCenter }
                UiIcon { visible: hb.doneToday === habitModel.count; name: "check-check"; size: 14; color: t.success; anchors.verticalCenter: parent.verticalCenter }
                Text { text: hb.doneToday === habitModel.count ? "all done" : (habitModel.count - hb.doneToday) + " to go"
                       color: hb.doneToday === habitModel.count ? t.success : t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
            }
        }

        Item {                                             // column header (mono micro labels)
            id: colHead
            visible: habitModel.count > 0
            anchors { left: parent.left; right: parent.right; top: ph.bottom; topMargin: 10; leftMargin: 12; rightMargin: 12 }
            height: 22
            Text { x: hb.cCheck; anchors.verticalCenter: parent.verticalCenter; text: "habit"; color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro }
            Row {
                id: hcols
                anchors { right: parent.right; rightMargin: hb.cAct; verticalCenter: parent.verticalCenter }
                Text { width: hb.cStreak; text: "streak"; color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro }
                Row {
                    width: hb.cDays + (hb.narrow ? 10 : 20); spacing: 4
                    Repeater {
                        model: hb.dows
                        Text { required property string modelData; required property int index
                               width: hb.cCell; horizontalAlignment: Text.AlignHCenter; text: index === 6 ? "today" : modelData.toLowerCase()
                               color: index === 6 ? t.ink3 : t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro
                               font.letterSpacing: index === 6 ? -0.6 : 0 }
                    }
                }
                Text { width: hb.cMonth; text: "this month"; color: t.ink4; font.family: t.mono; font.pixelSize: t.fsMicro }
            }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: t.line }
        }

        ListView {
            id: lv
            anchors { left: parent.left; right: parent.right; top: colHead.bottom; bottom: parent.bottom; leftMargin: 12; rightMargin: 12; bottomMargin: 10 }
            clip: true
            model: habitModel
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
            C.ScrollBar.vertical: UiScrollBar {}
            delegate: Item {
                id: hr
                required property int index
                required property string hid
                required property string name
                required property int target
                required property bool today
                required property int streak
                required property int month
                required property int week
                required property string days
                required property string dates
                property bool armed: false
                property bool editing: false
                width: lv.width; height: 60
                HoverHandler { id: rh }
                Rectangle { anchors.fill: parent; anchors.topMargin: 2; anchors.bottomMargin: 2; radius: t.r2
                            color: rh.hovered ? Qt.alpha(t.ink, .035) : "transparent"; Behavior on color { ColorAnimation { duration: t.fast } } }
                Rectangle { visible: hr.index < habitModel.count - 1; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: t.line }

                PlannerCheck {
                    x: (hb.cCheck - size) / 2 - 2; anchors.verticalCenter: parent.verticalCenter
                    size: 24; checked: hr.today
                    tip: hr.today ? "Done today — click to undo" : "Check for today"
                    onToggled: journal.toggleHabit(hr.hid, "")
                }
                Column {
                    anchors { left: parent.left; leftMargin: hb.cCheck; right: cols.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 3
                    Item {
                        width: parent.width; height: 20
                        Text { id: hn; visible: !hr.editing; width: parent.width; anchors.verticalCenter: parent.verticalCenter
                               text: hr.name; textFormat: Text.PlainText; elide: Text.ElideRight
                               color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.Medium
                               MouseArea { anchors.fill: parent; onDoubleClicked: { ne.text = hr.name; hr.editing = true; ne.forceActiveFocus(); ne.selectAll() } } }
                        TextInput {
                            id: ne; visible: hr.editing; anchors.fill: parent; verticalAlignment: TextInput.AlignVCenter
                            color: t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.Medium; clip: true
                            selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                            function commit() { if (!hr.editing) return; hr.editing = false; if (text.trim() !== "" && text.trim() !== hr.name) journal.renameHabit(hr.hid, text) }
                            Keys.onReturnPressed: commit()
                            Keys.onEnterPressed: commit()
                            Keys.onEscapePressed: hr.editing = false
                            Keys.onShortcutOverride: (e) => { if (e.key === Qt.Key_Escape && hr.editing) e.accepted = true }
                            onActiveFocusChanged: if (!activeFocus) commit()
                        }
                        Rectangle { visible: hr.editing; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Qt.alpha(t.accent, .6) }
                    }
                    Row {
                        spacing: 6; width: parent.width; clip: true
                        Text { text: hb.targetLabel(hr.target); color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall }
                        Text { text: "·"; color: t.ink4; font.pixelSize: t.fsSmall }
                        UiIcon { visible: hr.week >= hr.target; name: "check"; size: 12; color: t.success; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: hr.week + "/" + hr.target + (hb.narrow ? " wk" : " this week"); color: hr.week >= hr.target ? t.success : t.ink3
                               font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                    }
                }
                Row {
                    id: cols
                    anchors { right: parent.right; rightMargin: hb.cAct; verticalCenter: parent.verticalCenter }
                    Row {                                  // streak readout
                        width: hb.cStreak; spacing: 5
                        UiIcon { name: "flame"; size: 15; color: hr.streak > 0 ? t.warning : t.ink4; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: hr.streak; color: hr.streak > 0 ? t.ink : t.ink4; font.family: t.mono; font.pixelSize: t.fsTitle + 2; font.weight: Font.Medium
                               font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "d"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 2 }
                    }
                    Row {                                  // last 7 days
                        width: hb.cDays + (hb.narrow ? 10 : 20); spacing: 4
                        Repeater {
                            model: 7
                            Rectangle {
                                id: dcell
                                required property int index
                                readonly property bool on: hr.days.charAt(index) === "1"
                                readonly property string dte: hr.dates.split(",")[index] || ""
                                width: hb.cCell; height: hb.cCell; radius: 3
                                color: on ? Qt.alpha(t.success, dh.hovered ? .85 : .65) : dh.hovered ? Qt.alpha(t.ink, .12) : Qt.alpha(t.ink, .06)
                                border.width: index === 6 && !on ? 1 : 0; border.color: t.lineStrong
                                scale: dm.pressed ? 0.88 : 1
                                Behavior on color { ColorAnimation { duration: t.fast } }
                                Behavior on scale { NumberAnimation { duration: t.fast } }
                                UiIcon { anchors.centerIn: parent; visible: dcell.on; name: "check"; size: 13; color: t.onAccent }
                                HoverHandler { id: dh; cursorShape: Qt.PointingHandCursor }
                                MouseArea { id: dm; anchors.fill: parent; onClicked: journal.toggleHabit(hr.hid, dcell.dte) }
                                UiTooltip { target: dcell; text: Qt.formatDate(new Date(dcell.dte + "T12:00:00"), "ddd d MMM") + (dcell.on ? " · done" : " · not done"); shown: dh.hovered }
                            }
                        }
                    }
                    Row {                                  // month %
                        width: hb.cMonth; spacing: 10
                        UiSegMeter { width: hb.narrow ? 52 : 72; cells: 10; cellH: 8; pct: hr.month; anchors.verticalCenter: parent.verticalCenter
                                     tone: hr.month >= 80 ? t.success : t.ink2 }
                        Text { text: hr.month + "%"; color: hr.month >= 80 ? t.success : t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall
                               font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                    }
                }
                UiIconButton {
                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    icon: hr.armed ? "trash-2" : "trash-2"; box: 28; iconSize: 14
                    tip: hr.armed ? "Click again to delete" : "Delete habit"
                    active: false
                    color: hr.armed ? Qt.alpha(t.danger, .18) : down ? Qt.alpha(t.ink, .10) : hovered ? Qt.alpha(t.ink, .07) : "transparent"
                    tint: hr.armed || hovered ? t.danger : t.ink3
                    opacity: rh.hovered || hr.armed ? 1 : 0; enabled: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: t.fast } }
                    onClicked: { if (!hr.armed) { hr.armed = true; disarm.restart() } else { disarm.stop(); journal.deleteHabit(hr.hid); win.say("Habit deleted") } }
                    Timer { id: disarm; interval: 3000; onTriggered: hr.armed = false }
                }
            }
            UiEmpty {
                visible: lv.count === 0
                anchors.centerIn: parent
                icon: "repeat"; text: "No habits yet"
                hint: "Add one above — e.g. “gym” at 3× / week — then check it each day here, or type “habit gym” in the command bar."
            }
        }
    }
}
