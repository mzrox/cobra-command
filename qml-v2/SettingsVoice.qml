// Settings → Voice: speak replies, engine, voice picker (compact ▶ previews), mood samples, human touches.
import QtQuick

Column {
    id: vo
    property bool active: false
    property var list: []
    function reload() { const j = voice.voices(); if (j !== _j) { _j = j; list = JSON.parse(j) } }
    property string _j: ""
    onActiveChanged: if (active) reload()
    Component.onCompleted: reload()
    Connections { target: voice; function onChanged() { if (vo.active) vo.reload() } }
    spacing: 0

    component PlayBtn: Rectangle {                              // compact round preview button
        id: pb
        signal clicked()
        property string tip: "Listen"
        width: 24; height: 24; radius: 12
        color: pm.pressed ? Qt.alpha(t.accent, .34) : ph.hovered ? Qt.alpha(t.accent, .22) : Qt.alpha(t.ink, .06)
        scale: pm.pressed ? 0.9 : 1
        Behavior on color { ColorAnimation { duration: t.fast } }
        Behavior on scale { NumberAnimation { duration: t.fast; easing.type: Easing.OutQuart } }
        UiIcon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; name: "play"; size: 12; color: ph.hovered ? t.accent : t.ink2 }
        HoverHandler { id: ph; cursorShape: Qt.PointingHandCursor }
        MouseArea { id: pm; anchors.fill: parent; anchors.margins: -3; onClicked: pb.clicked() }
        UiTooltip { target: pb; text: pb.tip; shown: ph.hovered }
    }

    SettingsHead { title: "Voice"; icon: "audio-lines"; desc: "Her local voice. Everything is synthesised on this laptop." }

    SettingsRow {
        title: "Speak replies"
        desc: voice.installed ? "Reads every assistant reply aloud. Dictation: " + (voice.hotkey || "Meta+H") + "." : (voice.installHint || "Voice isn't set up yet.")
        UiToggle { on: voice.autospeak; enabled: voice.installed; onToggled: voice.setAutospeak(!voice.autospeak) }
    }
    SettingsRow {
        visible: voice.installed
        title: "Engine"
        desc: voice.kokoroReady ? (voice.engineId === "kokoro" ? "Kokoro sounds human." : "Piper is lighter and more robotic.")
                                : "Kokoro isn't installed: " + voice.kokoroHint
        UiSegmented { model: [["kokoro", "Kokoro · natural"], ["piper", "Piper · classic"]]; current: voice.engineId; onPicked: (k) => voice.setEngine(k) }
    }

    // voice list: click a row to use it, ▶ to listen
    Item {
        visible: voice.installed
        width: parent.width; height: vcol.height + 28
        Rectangle { width: parent.width; height: 1; color: t.line }
        Column {
            id: vcol
            y: 15; width: parent.width; spacing: 10
            Row {
                spacing: 8
                Text { text: "Her voice"; color: t.ink; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                Text { text: vo.list.length + " voices · play to listen, click to use"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.baseline: parent.children[0].baseline }
            }
            Grid {
                id: vg
                width: parent.width; columns: width > 780 ? 3 : 2; columnSpacing: 6; rowSpacing: 2
                readonly property real cw: (width - (columns - 1) * columnSpacing) / columns
                Repeater {
                    model: vo.list
                    UiRow {
                        id: vr
                        required property var modelData
                        width: vg.cw; dense: true
                        title: modelData.label; selected: !!modelData.current
                        lead: PlayBtn { anchors.centerIn: parent; tip: "Listen to " + vr.modelData.label.split(" ·")[0]; onClicked: voice.preview(vr.modelData.id) }
                        onClicked: if (!modelData.current) voice.setVoice(modelData.id)
                        UiIcon { visible: !!vr.modelData.current; name: "check"; size: 14; color: t.accent }
                    }
                }
            }
        }
    }
    SettingsRow {
        visible: voice.installed && voice.engineId === "kokoro"
        title: "Mood test"; desc: "The same voice delivering four moods."
        Repeater {
            model: [["work", "Work"], ["soft", "Soft"], ["playful", "Playful"], ["angry", "Angry"]]
            UiButton { required property var modelData; text: modelData[1]; icon: "play"; size: "sm"; onClicked: voice.moodPreview(modelData[0]) }
        }
    }
    SettingsRow {
        visible: voice.installed
        title: "Human touches"; desc: "Pauses, umm and hmm, sighs and laughs — delivery that fits the mood."
        UiToggle { on: voice.human; onToggled: voice.setHuman(!voice.human) }
    }
}
