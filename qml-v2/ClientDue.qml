// Clients: a job's deadline. Click a day, click a time if it has one, or type it ("fri 3pm"). Every pick is saved at once.
import QtQuick

ClientPop {
    id: dp
    property string day: ""                              // 2026-12-11
    property string time: ""                             // 15:00, "" = any time that day
    property int yy: 2026
    property int mm: 0
    property string today: ""
    width: 296
    function iso(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function read() {
        const d = JSON.parse(clients.job(cid, jid)).due || ""
        day = d.slice(0, 10); time = d.slice(11, 16)
        const v = day ? day : today; yy = Number(v.slice(0, 4)); mm = Number(v.slice(5, 7)) - 1
    }
    function openFor(c, j, item) { cid = c; jid = j; today = iso(new Date()); read(); qi.text = ""; openAt(item); Qt.callLater(() => qi.focusInput()) }
    function put(d, h) { if (clients.updateJob(cid, jid, JSON.stringify({due: d === "" ? "" : d + (h ? "T" + h : "")}))) read() }
    function setTime(h) { if (day) put(day, h); else if (h && clients.updateJob(cid, jid, JSON.stringify({due: h}))) read() }      // no day yet: the next time it is that late
    function typed() {
        const s = qi.text.trim(); if (s === "") { close(); return }
        const h = clients.clock(s)
        if (h && day) { put(day, h); close() } else if (clients.updateJob(cid, jid, JSON.stringify({due: s}))) close()
    }
    function turn(k) { const d = new Date(yy, mm + k, 1); yy = d.getFullYear(); mm = d.getMonth() }
    contentItem: Column {
        spacing: 10
        UiInput { id: qi; width: parent.width; h: 34; icon: "calendar"; placeholder: "Type it: fri 3pm, 20 jan"; onAccepted: dp.typed() }
        Item {
            width: parent.width; height: 28
            Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: Qt.locale("en_US").standaloneMonthName(dp.mm) + " " + dp.yy; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
            Row { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                  UiIconButton { icon: "chevron-left"; tip: "Previous month"; box: 28; onClicked: dp.turn(-1) }
                  UiIconButton { icon: "chevron-right"; tip: "Next month"; box: 28; onClicked: dp.turn(1) } }
        }
        Grid {
            id: gr; columns: 7
            readonly property real cw: parent.width / 7
            Repeater { model: ["M", "T", "W", "T", "F", "S", "S"]
                       Text { required property string modelData; width: gr.cw; height: 20; text: modelData; color: t.ink3; font.pixelSize: t.fsMicro; horizontalAlignment: Text.AlignHCenter } }
            Repeater {
                model: 42
                Item {
                    id: cell
                    required property int index
                    readonly property date d: new Date(dp.yy, dp.mm, 1 + index - (new Date(dp.yy, dp.mm, 1).getDay() + 6) % 7)
                    readonly property string key: dp.iso(d)
                    readonly property bool cur: key === dp.day
                    readonly property bool now: key === dp.today
                    width: gr.cw; height: 32
                    Rectangle { anchors.centerIn: parent; width: 32; height: 30; radius: t.r2; color: cell.cur ? t.accent : dh.hovered ? Qt.alpha(t.ink, .08) : "transparent"
                                border.width: cell.now && !cell.cur ? 1 : 0; border.color: Qt.alpha(t.accent, .6) }
                    Text { anchors.centerIn: parent; text: cell.d.getDate(); font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; font.weight: cell.cur || cell.now ? Font.DemiBold : Font.Normal
                           color: cell.cur ? t.onAccent : cell.now ? t.accent : cell.d.getMonth() !== dp.mm || cell.key < dp.today ? t.ink3 : t.ink }
                    HoverHandler { id: dh; cursorShape: Qt.PointingHandCursor }
                    MouseArea { objectName: "day " + cell.key; anchors.fill: parent; onClicked: dp.put(cell.key, dp.time) }
                }
            }
        }
        Row {
            spacing: 4
            Repeater {
                model: {
                    const l = ["", "09:00", "12:00", "15:00", "18:00"]
                    if (dp.time !== "" && l.indexOf(dp.time) < 0) l[l.filter(x => x !== "" && x < dp.time).length || 1] = dp.time       // an odd time takes the place of its neighbour
                    return l
                }
                Rectangle {
                    id: tc
                    required property string modelData
                    readonly property bool cur: modelData === dp.time && (modelData !== "" || dp.day !== "")
                    width: tt.implicitWidth + (modelData === "" ? 18 : 14); height: 28; radius: t.r2
                    color: cur ? Qt.alpha(t.accent, .16) : th.hovered ? Qt.alpha(t.ink, .08) : Qt.alpha(t.ink, .04)
                    Text { id: tt; anchors.centerIn: parent; text: tc.modelData || "Any time"; color: tc.cur ? t.accent : t.ink2; font.pixelSize: t.fsSmall; font.weight: tc.cur ? Font.Medium : Font.Normal; font.features: { "tnum": 1 } }
                    HoverHandler { id: th; cursorShape: Qt.PointingHandCursor }
                    MouseArea { anchors.fill: parent; onClicked: dp.setTime(tc.modelData) }
                }
            }
        }
        Item {
            width: parent.width; height: 28
            UiButton { x: -4; visible: dp.day !== ""; text: "No deadline"; icon: "calendar-x"; size: "sm"; variant: "ghost"; onClicked: { dp.put("", ""); dp.close() } }
            UiButton { anchors.right: parent.right; text: "Done"; size: "sm"; variant: "primary"; onClicked: dp.typed() }
        }
    }
}
