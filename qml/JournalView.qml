// Journal: one markdown entry per day (autosave 700 ms) · mood · tags · 30-day strip · search · weekly AI review.
// Private: the text only goes to disk (and to the local model when you ask for a review).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import "ModelSync.js" as MS

RowLayout {
    id: jv
    property bool active: false
    property string date: journal.today()
    property var cur: ({date: "", text: "", mood: 0, tags: [], label: "", isToday: true})
    property var stats: ({entries: 0, streak: 0})
    readonly property var moodNames: ["", "awful", "low", "okay", "good", "great"]
    function moodColor(m) { return [c.faint, c.red, c.amber, c.soft, c.cyan, c.green][m] || c.faint }
    spacing: 14

    ListModel { id: dayModel }
    ListModel { id: hitModel }

    function flush() { ed.flush() }
    function refreshStrip() {
        MS.sync(dayModel, JSON.parse(journal.strip(30)), "date")
        stats = JSON.parse(journal.stats())
    }
    function loadDay(d) {
        ed.flush()
        date = d
        cur = JSON.parse(journal.day(d))
        ed.loaded = cur.date
        ed.text = cur.text
        ed.cursorPosition = ed.text.length
        tagsIn.text = cur.tags.join(", ")
    }
    function shift(n) {
        const t = new Date(date + "T12:00:00"); t.setDate(t.getDate() + n)
        const iso = Qt.formatDate(t, "yyyy-MM-dd")
        if (iso <= journal.today()) loadDay(iso)
    }
    function search() { journal.searchAsync(searchIn.text) }

    onActiveChanged: {
        if (active) {
            if (journal.today() !== cur.date && !ed.dirty && cur.isToday) loadDay(journal.today())   // a new day since last time
            refreshStrip(); search(); journal.aiCheckAsync()
        } else ed.flush()
    }
    Component.onCompleted: { loadDay(date); refreshStrip() }
    Connections {
        target: journal
        function onChanged() {
            if (!jv.active) return
            jv.refreshStrip(); jv.search()
            if (!ed.dirty && !ed.activeFocus) {                        // written elsewhere (j <text>, week review)
                const d = JSON.parse(journal.day(jv.date))
                if (d.text !== ed.text) { ed.text = d.text; jv.cur = d }
            }
        }
        function onSearchReady(json) {
            MS.sync(hitModel, JSON.parse(json).map(h => ({hdate: h.date, label: h.label, snippet: h.snippet, mood: h.mood, tags: h.tags})), "hdate")
        }
        function onAiState(ok, hint) { review.aiOk = ok; review.aiHint = hint }
        function onReviewText(t) { review.text = t; review.busy = true }
        function onReviewDone(t) { review.text = t; review.busy = false }
    }

    // ════ ENTRY ════
    Panel {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 15

        Item {                                                    // header: date · nav
            id: jhead
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 8; rightMargin: 2 }
            height: 30
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 9
                Text { text: "✎"; color: c.cyan; font.family: c.mono; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                Text { text: jv.cur.isToday ? "TODAY" : "ENTRY"; color: c.soft; font.family: c.sans; font.pixelSize: 11; font.weight: Font.DemiBold
                       font.letterSpacing: 2.5; anchors.verticalCenter: parent.verticalCenter }
                Text { text: jv.cur.label; color: c.muted; font.family: c.mono; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 6
                ShotIconBtn { size: 26; cp: 0xF0141; tip: "Previous day"; onClicked: jv.shift(-1) }
                ShotIconBtn { size: 26; cp: 0xF0142; tip: "Next day"; opacity: jv.cur.isToday ? 0.35 : 1; onClicked: jv.shift(1) }
                Btn { text: "Today"; fontSize: 11; height: 26; active: jv.cur.isToday; onClicked: jv.loadDay(journal.today()) }
            }
        }

        Row {                                                     // 30-day strip
            id: strip
            anchors { left: parent.left; right: parent.right; top: jhead.bottom; topMargin: 12 }
            readonly property real cw: width / 30
            Repeater {
                model: dayModel
                Item {
                    id: dc
                    required property string date
                    required property int d
                    required property string dow
                    required property bool has
                    required property int mood
                    required property string month
                    readonly property bool sel: dc.date === jv.date
                    width: strip.cw; height: 52
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 1.5
                        radius: 8
                        color: dc.sel ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.16) : dMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                        border.width: 1; border.color: dc.sel ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : "transparent"
                        scale: dMa.pressed ? 0.92 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }
                        Text { anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 5 }
                               text: dc.month !== "" ? dc.month : dc.dow; color: dc.month !== "" ? c.cyan : c.faint; font.family: c.mono; font.pixelSize: 9 }
                        Text { anchors.centerIn: parent; anchors.verticalCenterOffset: 1
                               text: dc.d; color: dc.sel ? c.ice : dc.has ? c.soft : c.muted; font.family: c.mono; font.pixelSize: 11; font.bold: dc.has }
                        Rectangle { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 }
                                    width: 6; height: 6; radius: 3
                                    visible: dc.has || dc.mood > 0
                                    color: dc.mood > 0 ? jv.moodColor(dc.mood) : Qt.rgba(1, 1, 1, 0.35) }
                    }
                    HoverHandler { id: dMa_hh }
                    MouseArea { id: dMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: jv.loadDay(dc.date) }
                    ToolTip.visible: dMa_hh.hovered; ToolTip.delay: 500
                    ToolTip.text: dc.date + (dc.mood ? "  ·  " + jv.moodNames[dc.mood] : "") + (dc.has ? "" : "  ·  no entry")
                }
            }
        }

        Item {                                                    // mood · tags
            id: moodRow
            anchors { left: parent.left; right: parent.right; top: strip.bottom; topMargin: 10; leftMargin: 4 }
            height: 32
            Text { id: ml; anchors { left: parent.left; verticalCenter: parent.verticalCenter } text: "MOOD"; color: c.muted
                   font.family: c.sans; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 2 }
            Row {
                id: moods
                anchors { left: ml.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 6
                Repeater {
                    model: 5
                    Rectangle {
                        id: mb
                        required property int index
                        readonly property int level: index + 1
                        readonly property bool on: jv.cur.mood === level
                        width: 26; height: 26; radius: 13
                        color: on ? Qt.rgba(jv.moodColor(level).r, jv.moodColor(level).g, jv.moodColor(level).b, 0.22) : mMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                        border.width: 1; border.color: on ? jv.moodColor(level) : mMa_hh.hovered ? Qt.rgba(1, 1, 1, 0.14) : c.line
                        scale: mMa.pressed ? 0.88 : 1
                        Behavior on color { ColorAnimation { duration: 70 } }
                        Behavior on border.color { ColorAnimation { duration: 70 } }
                        Behavior on scale { NumberAnimation { duration: 90 } }
                        Rectangle { anchors.centerIn: parent; width: 6 + mb.level * 1.6; height: width; radius: width / 2
                                    color: jv.moodColor(mb.level); opacity: mb.on || mMa_hh.hovered ? 1 : 0.55
                                    Behavior on opacity { NumberAnimation { duration: 110 } } }
                        HoverHandler { id: mMa_hh }
                        MouseArea { id: mMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { const m = mb.on ? 0 : mb.level; journal.setMood(jv.date, m); jv.cur = Object.assign({}, jv.cur, {mood: m}) } }
                        ToolTip.visible: mMa_hh.hovered; ToolTip.delay: 400; ToolTip.text: jv.moodNames[mb.level]
                    }
                }
            }
            Text { id: mname; anchors { left: moods.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                   text: jv.moodNames[jv.cur.mood] || ""; color: jv.moodColor(jv.cur.mood); font.family: c.mono; font.pixelSize: 11; width: 46 }
            TextField {
                id: tagsIn
                anchors { left: mname.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
                height: 30
                leftPadding: 30; rightPadding: 10
                color: c.ice; font.family: c.mono; font.pixelSize: 12
                placeholderText: "tags — work, gym, family"; placeholderTextColor: c.faint
                selectionColor: c.cyan; selectedTextColor: "#03141a"
                background: Rectangle { radius: 15; color: c.base; border.width: 1
                                        border.color: tagsIn.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                        Behavior on border.color { ColorAnimation { duration: 140 } } }
                Text { anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter } text: "#"; color: c.cyan; font.family: c.mono; font.pixelSize: 13 }
                onEditingFinished: if (text !== jv.cur.tags.join(", ")) { journal.setTags(jv.date, text); jv.cur = JSON.parse(journal.day(jv.date)); text = jv.cur.tags.join(", ") }
            }
        }

        Rectangle {                                               // editor
            id: edBox
            anchors { left: parent.left; right: parent.right; top: moodRow.bottom; topMargin: 10; bottom: foot.top; bottomMargin: 6 }
            radius: 10; color: c.base; border.width: 1
            border.color: ed.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.5) : c.line
            Behavior on border.color { ColorAnimation { duration: 140 } }
            ScrollView {
                anchors.fill: parent; anchors.margins: 1
                clip: true
                ScrollBar.vertical: ThinBar {}
                Component.onCompleted: { contentItem.boundsBehavior = Flickable.StopAtBounds; contentItem.flickDeceleration = 2600 }
                TextArea {
                    id: ed
                    property string loaded: ""
                    property bool dirty: false
                    function flush() { if (dirty && loaded !== "") { journal.write(loaded, text); dirty = false } }
                    background: null
                    wrapMode: TextArea.Wrap
                    textFormat: TextEdit.PlainText
                    color: c.ice; font.family: c.mono; font.pixelSize: 14
                    placeholderText: jv.cur.isToday ? "how was today?\n\nwhat happened · what you're grateful for · what's on your mind\n(markdown works — saved as you type, private)"
                                                    : "nothing written on this day"
                    placeholderTextColor: c.faint
                    selectionColor: c.cyan; selectedTextColor: "#03141a"
                    leftPadding: 14; rightPadding: 14; topPadding: 12; bottomPadding: 12
                    onTextChanged: if (activeFocus) { dirty = true; jsave.restart() }
                    Timer { id: jsave; interval: 700; onTriggered: ed.flush() }
                    Component.onCompleted: pim.highlight(ed.textDocument)
                }
            }
        }
        Item {
            id: foot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 4; rightMargin: 4 }
            height: 18
            Text { anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                   text: ed.dirty ? "saving…" : (ed.text.trim() === "" ? "empty" : "saved") + "  ·  " + (ed.text.trim() === "" ? 0 : ed.text.trim().split(/\s+/).length) + " words"
                   color: ed.dirty ? c.amber : c.faint; font.family: c.mono; font.pixelSize: 11 }
            Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                   text: jv.stats.entries + " entries  ·  " + jv.stats.streak + " day streak"; color: c.faint; font.family: c.mono; font.pixelSize: 11 }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 9
        spacing: 14

        // ════ SEARCH / RECENT ════
        Panel {
            Layout.fillWidth: true; Layout.fillHeight: true
            label: searchIn.text.trim() === "" ? "RECENT" : "SEARCH"; glyph: "⌕"; count: hitModel.count
            Layout.preferredHeight: 7
            TextField {
                id: searchIn
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 32
                leftPadding: 12; rightPadding: 12
                color: c.ice; font.family: c.mono; font.pixelSize: 12
                placeholderText: "search entries or #tag"; placeholderTextColor: c.faint
                selectionColor: c.cyan; selectedTextColor: "#03141a"
                background: Rectangle { radius: 16; color: c.base; border.width: 1
                                        border.color: searchIn.activeFocus ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.6) : c.line
                                        Behavior on border.color { ColorAnimation { duration: 140 } } }
                onTextChanged: sdeb.restart()
                Timer { id: sdeb; interval: 220; onTriggered: jv.search() }
            }
            ListView {
                id: hits
                anchors { left: parent.left; right: parent.right; top: searchIn.bottom; topMargin: 8; bottom: parent.bottom }
                clip: true; spacing: 3
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                model: hitModel
                ScrollBar.vertical: ThinBar {}
                delegate: Rectangle {
                    id: hr
                    required property string hdate
                    required property string label
                    required property string snippet
                    required property int mood
                    required property string tags
                    width: hits.width - (hits.ScrollBar.vertical.visible ? 12 : 0); height: 50; radius: 10
                    color: hMa.pressed ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.10) : hr.hdate === jv.date ? Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], 0.06) : hMa_hh.hovered ? c.raised : "transparent"
                    Behavior on color { ColorAnimation { duration: 70 } }
                    HoverHandler { id: hMa_hh }
                    MouseArea { id: hMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: jv.loadDay(hr.hdate) }
                    Rectangle { anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter } width: 6; height: 6; radius: 3
                                color: hr.mood > 0 ? jv.moodColor(hr.mood) : Qt.rgba(1, 1, 1, 0.25) }
                    Column {
                        anchors { left: parent.left; leftMargin: 24; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 3
                        Row {
                            spacing: 8; width: parent.width
                            Text { text: hr.label; color: c.ice; font.family: c.sans; font.pixelSize: 13; font.weight: Font.Medium }
                            Text { text: hr.tags; color: c.cyan; font.family: c.mono; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter
                                   elide: Text.ElideRight; width: Math.max(0, parent.width - x) }
                        }
                        Text { width: parent.width; text: hr.snippet || "—"; color: c.muted; elide: Text.ElideRight; textFormat: Text.PlainText
                               font.family: c.sans; font.pixelSize: 12 }
                    }
                }
                Empty { visible: hits.count === 0; text: searchIn.text.trim() === "" ? "no entries yet\nwrite your first one on the left\nor  j <text>  from the bar" : "nothing found" }
            }
        }

        // ════ WEEK REVIEW ════
        Panel {
            id: review
            property string text: ""
            property bool busy: false
            property bool aiOk: true
            property string aiHint: ""
            readonly property bool good: text !== "" && !text.startsWith("!") && !busy
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 6
            label: "WEEK REVIEW"; glyph: "✦"
            Row {
                id: rvBtns
                anchors { left: parent.left; top: parent.top }
                spacing: 6
                Btn { active: true; glyph: review.busy ? "…" : "✦"; text: review.busy ? "Writing…" : "Summarize my week"; fontSize: 11
                      opacity: review.aiOk ? 1 : 0.5
                      onClicked: { if (review.busy) return; jv.flush(); review.text = ""; review.busy = true; journal.reviewAsync() } }
                Btn { visible: review.good; glyph: "↧"; text: "Save to journal"; fontSize: 11
                      onClicked: {
                          jv.flush(); journal.saveReview(review.text)
                          if (jv.date === journal.today()) { const d = JSON.parse(journal.day(jv.date)); ed.text = d.text; jv.cur = d }
                      } }
                Btn { visible: review.good; glyph: "⧉"; fontSize: 11; onClicked: { sys.copy(review.text); win.say("⧉  copied") } }
            }
            ScrollView {
                anchors { left: parent.left; right: parent.right; top: rvBtns.bottom; topMargin: 10; bottom: parent.bottom }
                clip: true
                ScrollBar.vertical: ThinBar {}
                Component.onCompleted: { contentItem.boundsBehavior = Flickable.StopAtBounds; contentItem.flickDeceleration = 2600 }
                Text {
                    width: parent.parent.width - 14
                    leftPadding: 6; rightPadding: 6
                    text: review.text !== "" ? review.text
                        : !review.aiOk ? review.aiHint
                        : "the fast local model reads your last 7 entries, moods, habit stats and finished tasks\nand writes a short review — nothing leaves this machine"
                    textFormat: review.text !== "" && !review.text.startsWith("!") ? Text.MarkdownText : Text.PlainText
                    wrapMode: Text.Wrap
                    color: review.text.startsWith("!") || (!review.aiOk && review.text === "") ? c.amber : review.text !== "" ? c.soft : c.faint
                    font.family: review.text !== "" ? c.sans : c.mono; font.pixelSize: review.text !== "" ? 13 : 12
                    lineHeight: 1.25
                }
            }
        }
    }
}
