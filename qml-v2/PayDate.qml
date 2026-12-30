// Payments: pick a day. Click one, or type it ("12 dec", "yesterday"). picked(iso) fires and the popover closes.
import QtQuick

UiPop {
    id: dp
    property string day: ""
    property string today: ""
    property int yy: 2026
    property int mm: 0
    property bool allowFuture: true
    signal picked(string iso)
    width: 296
    function iso(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function openFor(d, item) {
        today = iso(new Date()); day = d || today
        yy = Number(day.slice(0, 4)); mm = Number(day.slice(5, 7)) - 1; qi.text = ""
        openAt(item); Qt.callLater(() => qi.focusInput())
    }
    function put(d) { day = d; picked(d); close() }
    function typed() {
        const s = qi.text.trim(); if (s === "") { close(); return }
        const d = pay.day(s)
        if (d) put(d); else win.say("try 12 dec, yesterday or 2026-12-01")
    }
    function turn(k) { const d = new Date(yy, mm + k, 1); yy = d.getFullYear(); mm = d.getMonth() }
    contentItem: Column {
        spacing: 10
        UiInput { id: qi; width: parent.width; h: 34; icon: "calendar"; placeholder: "Type it: 12 dec, yesterday"; onAccepted: dp.typed() }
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
                           color: cell.cur ? t.onAccent : cell.now ? t.accent : cell.d.getMonth() !== dp.mm ? t.ink4 : t.ink }
                    HoverHandler { id: dh; cursorShape: Qt.PointingHandCursor }
                    MouseArea { objectName: "day " + cell.key; anchors.fill: parent; onClicked: dp.put(cell.key) }
                }
            }
        }
        UiButton { text: "Today"; size: "sm"; variant: "ghost"; onClicked: dp.put(dp.today) }
    }
}
