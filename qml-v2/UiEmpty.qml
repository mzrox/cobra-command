// Empty state that teaches: icon in a hairline ring, one line, optional hint and action.
import QtQuick

Column {
    id: em
    property string icon: "sparkles"
    property string text: ""
    property string hint: ""
    property string actionText: ""
    signal action()
    spacing: 10
    width: Math.min(parent ? parent.width - 32 : 320, 360)
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 44; height: 44; radius: 22; color: "transparent"; border.width: 1; border.color: t.lineStrong
        UiIcon { anchors.centerIn: parent; name: em.icon; size: 18; color: t.ink3 }
    }
    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: em.text
           color: t.ink2; font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.Medium }
    Text { visible: em.hint !== ""; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: em.hint
           color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; lineHeight: 1.3 }
    UiButton { visible: em.actionText !== ""; anchors.horizontalCenter: parent.horizontalCenter; text: em.actionText; size: "sm"; variant: "secondary"
               onClicked: em.action() }
}
