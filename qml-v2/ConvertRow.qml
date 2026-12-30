// Convert: one file. What it is → what it becomes, then how far it is, then the result.
import QtQuick

Rectangle {
    id: r
    property var pg
    property var f: null
    readonly property string st: f ? f.state : ""
    readonly property bool busy: st === "working" || st === "queued"
    height: 64; radius: t.r3; z: hh.hovered ? 1 : 0       // its tooltips go over the next row
    color: st === "done" && hh.hovered ? Qt.alpha(t.ink, .05) : Qt.alpha(t.ink, .028); border.width: 1; border.color: hh.hovered ? t.lineStrong : t.line
    Behavior on color { ColorAnimation { duration: t.fast } }
    HoverHandler { id: hh; cursorShape: r.st === "done" ? Qt.PointingHandCursor : Qt.ArrowCursor }
    MouseArea { anchors.fill: parent; enabled: r.st === "done"; onClicked: conv.open(r.f.id) }

    Rectangle {
        id: th; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: t.r2; color: Qt.alpha(t.ink, .05); clip: true
        property bool bad: false
        readonly property bool pic: !bad && !!r.f && r.f.thumb.startsWith("file:")
        Image { anchors { fill: parent; margins: th.pic && status === Image.Ready ? 0 : 6 } asynchronous: true; sourceSize: Qt.size(80, 80); fillMode: th.pic ? Image.PreserveAspectCrop : Image.PreserveAspectFit; source: !r.f ? "" : th.bad ? "image://icon/image-x-generic" : r.f.thumb
                onStatusChanged: if (status === Image.Error) th.bad = true }
    }
    Column {
        anchors { left: th.right; leftMargin: 14; right: mid.left; rightMargin: 16; verticalCenter: parent.verticalCenter } spacing: 4
        Text { width: parent.width; text: r.f ? r.f.name : ""; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium; elide: Text.ElideMiddle; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; font.pixelSize: t.fsSmall; textFormat: Text.PlainText; font.features: { "tnum": 1 }
               color: r.st === "failed" ? t.danger : t.ink3
               text: !r.f ? "" : r.st === "failed" || r.st === "no" ? r.f.msg : r.f.size + "  ·  " + r.f.where }
    }
    Row {
        id: mid
        anchors { right: end.left; rightMargin: 12; verticalCenter: parent.verticalCenter } spacing: 10
        Text { visible: r.st !== "no"; text: r.f ? r.f.ext.toUpperCase() : ""; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
        UiIcon { visible: r.st !== "no"; name: "arrow-right"; size: 14; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
        UiButton { id: fb; visible: r.st === "ready" || r.st === "failed"; text: r.f ? r.f.to.toUpperCase() : ""; icon: "chevron-down"; size: "sm"; onClicked: r.pg.pickFormat(r.f.id, fb) }
        Text { visible: r.busy || r.st === "done"; text: r.f ? r.f.to.toUpperCase() : ""; color: r.st === "done" ? t.ink : t.ink2; font.family: t.mono; font.pixelSize: t.fsSmall; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: text !== ""; anchors.verticalCenter: parent.verticalCenter; color: r.st === "done" && r.f.saved ? t.success : t.ink3; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }
               text: !r.f ? "" : r.st === "queued" ? "waiting" : r.st === "working" ? (r.f.pct > 0 ? Math.round(r.f.pct * 100) + "%" + (r.f.left ? "  ·  " + r.f.left : "") : "working…") : r.st === "done" ? r.f.outSize + (r.f.saved ? "  ·  " + r.f.saved : "") : "" }
    }
    Row {
        id: end
        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
        UiIcon { visible: r.st === "done"; name: "circle-check"; size: 16; color: t.success; anchors.verticalCenter: parent.verticalCenter; rightPadding: 6 }
        UiIconButton { visible: r.st === "done"; icon: "folder-open"; tip: "Show in folder"; onClicked: conv.show(r.f.id) }
        UiIconButton { visible: r.st !== ""; icon: "x"; tip: r.busy ? "Stop" : "Remove"; onClicked: if (r.busy) conv.cancel(r.f.id); else conv.remove(r.f.id) }
    }
    Rectangle {                                          // how far
        visible: r.st === "working"; x: t.r3; anchors.bottom: parent.bottom; height: 2; radius: 1; color: t.accent
        width: (parent.width - 2 * t.r3) * (r.f && r.f.pct > 0 ? r.f.pct : 1); opacity: r.f && r.f.pct > 0 ? 1 : .35
        Behavior on width { enabled: !cfg.reduceMotion; NumberAnimation { duration: 250; easing.type: Easing.OutQuart } }
    }
}
