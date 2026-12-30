// Planner › Journal: one markdown entry per day (autosave 700 ms) · 30-day mood strip instrument · mood (5 levels) · tags ·
// search / recent entries · weekly review / day wrap-up streamed from the local model (save to today's entry, copy).
// Private: entry text only goes to disk, and to the local model when you ask for a review.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "PlannerSync.js" as S

Item {
    id: jr
    property var page: null
    property bool active: false
    property string date: journal.today()
    property var cur: ({date: "", text: "", mood: 0, tags: [], label: "", isToday: true})
    property var stats: ({entries: 0, streak: 0})
    readonly property var moodNames: ["", "awful", "low", "okay", "good", "great"]
    function moodColor(m) { return [t.ink4, t.danger, t.warning, t.ink2, t.info, t.success][m] || t.ink4 }

    function flush() { ed.flush() }
    function focusMain() { ed.focusEnd() }
    function newItem() { if (date !== journal.today()) loadDay(journal.today()); ed.focusEnd() }

    ListModel { id: dayModel }
    ListModel { id: hitModel }
    function refreshStrip() {
        S.sync(dayModel, JSON.parse(journal.strip(30)), "date")
        stats = JSON.parse(journal.stats())
    }
    function loadDay(d) {
        ed.flush()
        date = d
        cur = JSON.parse(journal.day(d))
        ed.setText(cur.text)
    }
    function shift(n) {
        const x = new Date(date + "T12:00:00"); x.setDate(x.getDate() + n)
        const iso = Qt.formatDate(x, "yyyy-MM-dd")
        if (iso <= journal.today()) loadDay(iso)
    }
    function runSearch() { journal.searchAsync(q.text) }
    function setTags(list) { journal.setTags(date, list.join(", ")); cur = JSON.parse(journal.day(date)) }

    onActiveChanged: {
        if (active) {
            if (journal.today() !== cur.date && !ed.dirty && cur.isToday) loadDay(journal.today())   // a new day since last time
            refreshStrip(); runSearch(); journal.aiCheckAsync()
            if (journal.reviewing()) review.busy = true
        } else ed.flush()
    }
    Component.onCompleted: { loadDay(date); refreshStrip() }
    Connections {
        target: journal
        function onChanged() {
            if (!jr.active) return
            jr.refreshStrip(); jr.runSearch()
            if (!ed.dirty && !ed.area.activeFocus) {                       // written elsewhere (j <text>, week review)
                const d = JSON.parse(journal.day(jr.date))
                if (d.text !== ed.text) ed.setText(d.text)
                jr.cur = d
            }
        }
        function onSearchReady(json) {
            S.sync(hitModel, JSON.parse(json).map(h => ({hdate: h.date, label: h.label, snippet: S.plain(h.snippet), mood: h.mood, tags: h.tags})), "hdate")
        }
        function onAiState(ok, hint) { review.aiOk = ok; review.aiHint = hint }
        function onReviewText(s) { review.text = s; review.busy = true }
        function onReviewDone(s) { review.text = s; review.busy = false }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 28

        // ════ entry ════
        Item {
            Layout.fillWidth: true; Layout.fillHeight: true

            Item {                                         // date header
                id: dhead
                width: parent.width; height: 34
                Row {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    spacing: 10
                    Text { text: Qt.formatDate(new Date(jr.date + "T12:00:00"), dhead.width < 470 ? "ddd d MMM" : jr.date.slice(0, 4) === journal.today().slice(0, 4) ? "dddd d MMMM" : "dddd d MMMM yyyy"); color: t.ink
                           font.family: t.sans; font.pixelSize: t.fsTitle + 2; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                    UiBadge { visible: jr.cur.isToday; icon: "sun"; text: "Today"; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    UiIconButton { icon: "chevron-left"; tip: "Previous day"; onClicked: jr.shift(-1) }
                    UiIconButton { icon: "chevron-right"; tip: "Next day"; enabled: !jr.cur.isToday; onClicked: jr.shift(1) }
                    UiButton { text: "Today"; size: "sm"; variant: "ghost"; enabled: !jr.cur.isToday; anchors.verticalCenter: parent.verticalCenter
                               onClicked: jr.loadDay(journal.today()) }
                }
            }

            // mood strip instrument
            Rectangle {
                id: strip
                anchors { left: parent.left; right: parent.right; top: dhead.bottom; topMargin: 14 }
                height: 94; radius: t.r3
                color: Qt.alpha(t.ink, .025); border.width: 1; border.color: t.line
                UiBrackets { inset: 6 }
                Text { x: 16; y: 12; text: strip.width < 440 ? "30 days" : "Mood · last 30 days"; color: t.ink2; font.family: t.sans; font.pixelSize: t.fsSmall; font.weight: Font.Medium }
                Row {
                    anchors { right: parent.right; rightMargin: 16; top: parent.top; topMargin: 13 }
                    spacing: 10
                    Repeater {
                        model: [1, 2, 3, 4, 5]
                        Row {
                            required property int modelData
                            spacing: 4
                            Rectangle { width: 7; height: 7; radius: 1; color: jr.moodColor(modelData); anchors.verticalCenter: parent.verticalCenter }
                            Text { text: jr.moodNames[modelData]; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
                Row {
                    id: cells
                    x: 16; y: 36; width: parent.width - 32
                    spacing: 3
                    readonly property real cw: (width - spacing * 29) / 30
                    Repeater {
                        model: dayModel
                        Item {
                            id: dc
                            required property int index
                            required property string date
                            required property int d
                            required property bool has
                            required property int mood
                            readonly property bool sel: dc.date === jr.date
                            width: cells.cw; height: 44
                            Rectangle {
                                id: cell
                                width: parent.width; height: 24; radius: 2
                                color: dc.mood > 0 ? Qt.alpha(jr.moodColor(dc.mood), dch.hovered ? .95 : .75)
                                     : dc.has ? Qt.alpha(t.ink, dch.hovered ? .30 : .20) : Qt.alpha(t.ink, dch.hovered ? .12 : .06)
                                Behavior on color { ColorAnimation { duration: t.fast } }
                            }
                            Rectangle { visible: dc.sel; x: -2; y: -2; width: cell.width + 4; height: cell.height + 4; radius: 3
                                        color: "transparent"; border.width: 1.5; border.color: t.accent }
                            Text {
                                anchors { horizontalCenter: parent.horizontalCenter; top: cell.bottom; topMargin: 4 }
                                visible: dc.sel || cells.cw >= 15 || (29 - dc.index) % 5 === 0
                                text: dc.d; color: dc.sel ? t.ink : t.ink4
                                font.family: t.mono; font.pixelSize: t.fsMicro; font.features: { "tnum": 1 }
                            }
                            HoverHandler { id: dch; cursorShape: Qt.PointingHandCursor }
                            MouseArea { anchors.fill: parent; onClicked: jr.loadDay(dc.date) }
                            UiTooltip { target: cell; text: Qt.formatDate(new Date(dc.date + "T12:00:00"), "ddd d MMM") + (dc.mood ? " · " + jr.moodNames[dc.mood] : "")
                                                              + (dc.has ? "" : " · no entry"); shown: dch.hovered }
                        }
                    }
                }
            }

            // mood · tags
            Item {
                id: mrow
                anchors { left: parent.left; right: parent.right; top: strip.bottom; topMargin: 14 }
                height: 32
                Text { id: ml; anchors { left: parent.left; verticalCenter: parent.verticalCenter } text: "Mood"; color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall }
                Row {
                    id: moods
                    anchors { left: ml.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    Repeater {
                        model: 5
                        Rectangle {
                            id: mb
                            required property int index
                            readonly property int level: index + 1
                            readonly property bool on: jr.cur.mood === level
                            readonly property color mc: jr.moodColor(level)
                            width: 26; height: 26; radius: 13
                            color: on ? Qt.alpha(mc, .20) : mbh.hovered ? Qt.alpha(t.ink, .06) : "transparent"
                            border.width: 1; border.color: on ? mc : mbh.hovered ? t.lineStrong : t.line
                            scale: mbm.pressed ? 0.9 : 1
                            Behavior on color { ColorAnimation { duration: t.fast } }
                            Behavior on scale { NumberAnimation { duration: t.fast } }
                            Rectangle { anchors.centerIn: parent; width: 5 + mb.level * 1.5; height: width; radius: width / 2
                                        color: mb.mc; opacity: mb.on || mbh.hovered ? 1 : 0.45 }
                            HoverHandler { id: mbh; cursorShape: Qt.PointingHandCursor }
                            MouseArea { id: mbm; anchors.fill: parent
                                        onClicked: { const m = mb.on ? 0 : mb.level; journal.setMood(jr.date, m); jr.cur = Object.assign({}, jr.cur, {mood: m}) } }
                            UiTooltip { target: mb; text: jr.moodNames[mb.level] + (mb.on ? " · click to clear" : ""); shown: mbh.hovered }
                        }
                    }
                }
                Text { id: mname; anchors { left: moods.right; leftMargin: 10; verticalCenter: parent.verticalCenter } width: mrow.width < 440 ? 0 : 48; visible: width > 0
                       text: jr.moodNames[jr.cur.mood] || "—"; color: jr.cur.mood ? t.ink2 : t.ink4; font.family: t.mono; font.pixelSize: t.fsSmall }
                Rectangle { id: vsep; anchors { left: mname.right; leftMargin: 8; verticalCenter: parent.verticalCenter } width: 1; height: 18; color: t.line }
                UiIcon { id: hashIc; anchors { left: vsep.right; leftMargin: 14; verticalCenter: parent.verticalCenter } name: "hash"; size: 14; color: t.ink3 }
                ListView {                                 // tag chips (scrolls sideways when they don't fit)
                    anchors { left: hashIc.right; leftMargin: 8; right: tagIn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    height: 24; clip: true
                    orientation: ListView.Horizontal; spacing: 4
                    onCountChanged: Qt.callLater(positionViewAtEnd)
                    boundsBehavior: Flickable.StopAtBounds
                    model: jr.cur.tags || []
                    delegate: Rectangle {
                                id: tg
                                required property string modelData
                                height: 22; radius: 11; width: tl.implicitWidth + 30
                                color: tgh.hovered ? Qt.alpha(t.ink, .10) : Qt.alpha(t.ink, .07)
                                HoverHandler { id: tgh }
                                Text { id: tl; x: 10; anchors.verticalCenter: parent.verticalCenter; text: tg.modelData; color: t.ink2
                                       font.family: t.sans; font.pixelSize: t.fsSmall }
                                UiIcon { id: tx; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } name: "x"; size: 11
                                         color: txh.hovered ? t.danger : t.ink3; opacity: tgh.hovered ? 1 : 0.35
                                         HoverHandler { id: txh; cursorShape: Qt.PointingHandCursor }
                                         MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: jr.setTags(jr.cur.tags.filter(x => x !== tg.modelData)) } }
                            }
                }
                Rectangle {
                    id: tagIn
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    width: mrow.width < 440 ? 84 : 120; height: 26; radius: t.r2
                    color: ti.activeFocus ? t.raised : tih.hovered ? Qt.alpha(t.ink, .05) : "transparent"
                    border.width: ti.activeFocus ? 1 : 0; border.color: Qt.alpha(t.accent, .55)
                    HoverHandler { id: tih; cursorShape: Qt.IBeamCursor }
                    TextInput {
                        id: ti
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: t.ink; font.family: t.sans; font.pixelSize: t.fsSmall; clip: true
                        selectionColor: Qt.alpha(t.accent, .45); selectedTextColor: t.ink
                        function commit() {
                            const add = text.split(/[,\s]+/).map(x => x.replace(/^#/, "").trim().toLowerCase()).filter(x => x !== "")
                            if (add.length) jr.setTags((jr.cur.tags || []).concat(add.filter(x => !(jr.cur.tags || []).includes(x))))
                            text = ""
                        }
                        onAccepted: commit()
                        onTextEdited: if (/[,\s]$/.test(text) && text.trim() !== "") commit()
                        Text { visible: !ti.text && !ti.activeFocus; anchors.verticalCenter: parent.verticalCenter; text: "Add tag"; color: t.ink4
                               font.family: t.sans; font.pixelSize: t.fsSmall }
                    }
                }
            }

            // writing surface
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: mrow.bottom; topMargin: 14; bottom: parent.bottom }
                radius: t.r3; color: Qt.alpha(t.ink, .018)
                PlannerEditor {
                    id: ed
                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 14; bottom: jfoot.top; bottomMargin: 4 }
                    placeholder: jr.cur.isToday ? "How was today?\n\nWhat happened · what you're grateful for · what's on your mind.\nMarkdown works. Saved as you type, private."
                                                : "Nothing written on this day."
                    onSave: (s) => journal.write(jr.cur.date || jr.date, s)
                }
                Item {
                    id: jfoot
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 20; rightMargin: 16 }
                    height: 36
                    Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: t.line }
                    Row {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        UiIcon { name: ed.dirty ? "loader-circle" : "check"; size: 13; color: ed.dirty ? t.ink3 : t.success; anchors.verticalCenter: parent.verticalCenter
                                 visible: ed.text !== "" || ed.dirty }
                        Text { readonly property int w: S.words(ed.text)
                               text: (ed.dirty ? "Saving…" : ed.text.trim() === "" ? "Empty" : "Saved") + "  ·  " + w + (w === 1 ? " word" : " words")
                               color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 }; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                           visible: jfoot.width > 430
                           text: jr.stats.entries + " entries  ·  " + jr.stats.streak + " day streak"
                           color: t.ink3; font.family: t.mono; font.pixelSize: t.fsSmall; font.features: { "tnum": 1 } }
                }
            }
        }

        // ════ search + weekly review ════
        Item {
            id: side
            Layout.preferredWidth: Math.max(250, Math.min(320, jr.width * 0.32)); Layout.fillHeight: true

            UiInput {
                id: q
                width: parent.width; icon: "search"; placeholder: "Search entries or #tag"
                onTextChanged: sdeb.restart()
                Timer { id: sdeb; interval: 220; onTriggered: jr.runSearch() }
                Keys.onDownPressed: { if (hits.count) { hits.currentIndex = 0; hits.forceActiveFocus() } }
                onAccepted: { if (hitModel.count) jr.loadDay(hitModel.get(0).hdate) }
            }
            Text {
                id: hitsLabel
                anchors { left: parent.left; leftMargin: 2; top: q.bottom; topMargin: 14 }
                text: (q.text.trim() === "" ? "Recent entries" : "Results") + "  " + hitModel.count
                color: t.ink3; font.family: t.sans; font.pixelSize: t.fsSmall; font.weight: Font.Medium
            }
            ListView {
                id: hits
                anchors { left: parent.left; right: parent.right; top: hitsLabel.bottom; topMargin: 6; bottom: review.top; bottomMargin: 16 }
                clip: true; spacing: 1
                model: hitModel
                currentIndex: -1
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600; maximumFlickVelocity: 3800; pixelAligned: true
                C.ScrollBar.vertical: UiScrollBar {}
                Keys.onReturnPressed: { if (currentItem) jr.loadDay(currentItem.hdate) }
                Keys.onUpPressed: (e) => { if (currentIndex <= 0) q.focusInput(); else e.accepted = false }
                delegate: Rectangle {
                    id: hr
                    required property int index
                    required property string hdate
                    required property string label
                    required property string snippet
                    required property int mood
                    required property string tags
                    readonly property bool sel: hdate === jr.date
                    width: hits.width - 8; height: 52; radius: t.r2
                    color: sel ? Qt.alpha(t.accent, .12) : (hits.activeFocus && ListView.isCurrentItem) || hh.hovered ? Qt.alpha(t.ink, .045) : "transparent"
                    Behavior on color { ColorAnimation { duration: t.fast } }
                    HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
                    MouseArea { anchors.fill: parent; onClicked: jr.loadDay(hr.hdate) }
                    Rectangle { x: 12; y: 15; width: 8; height: 8; radius: 4
                                color: hr.mood > 0 ? jr.moodColor(hr.mood) : "transparent"; border.width: hr.mood > 0 ? 0 : 1; border.color: t.ink4 }
                    Column {
                        anchors { left: parent.left; leftMargin: 30; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 3
                        Row {
                            width: parent.width; spacing: 8
                            Text { id: hl; text: hr.label; color: t.ink; font.family: t.sans; font.pixelSize: t.fsBody; font.weight: Font.Medium }
                            Text { text: hr.tags; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro; anchors.verticalCenter: hl.verticalCenter
                                   elide: Text.ElideRight; width: Math.max(0, parent.width - x) }
                        }
                        Text { width: parent.width; text: hr.snippet || "—"; color: t.ink3; elide: Text.ElideRight; textFormat: Text.PlainText
                               font.family: t.sans; font.pixelSize: t.fsSmall }
                    }
                }
                UiEmpty {
                    visible: hits.count === 0
                    anchors.centerIn: parent
                    icon: q.text.trim() === "" ? "book-open" : "search"
                    text: q.text.trim() === "" ? "No entries yet" : "Nothing found"
                    hint: q.text.trim() === "" ? "Write your first one on the left, or “j text” from the command bar." : ""
                }
            }

            // weekly review instrument
            Rectangle {
                id: review
                property string kind: "week"                       // week | day (end-of-day wrap-up)
                property string text: ""
                property bool busy: false
                property bool aiOk: true
                property string aiHint: ""
                readonly property bool bad: text.startsWith("!")
                readonly property bool good: text !== "" && !bad && !busy
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Math.max(230, side.height * 0.48)
                radius: t.r3
                color: busy ? Qt.alpha(t.accent, .05) : Qt.alpha(t.ink, .025)
                border.width: 1; border.color: busy ? Qt.alpha(t.accent, .30) : t.line
                Behavior on color { ColorAnimation { duration: t.med } }
                UiBrackets { inset: 6; tone: review.busy ? Qt.alpha(t.accent, .7) : Qt.alpha(t.ink, .18) }

                Row {
                    id: rvh
                    x: 16; y: 12; height: 28
                    spacing: 8
                    Item {
                        width: 10; height: 10; anchors.verticalCenter: parent.verticalCenter
                        visible: review.busy
                        Rectangle { anchors.centerIn: parent; width: 18; height: 18; radius: 9; color: Qt.alpha(t.accent, .22) }
                        Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: t.accent }
                    }
                    UiIcon { visible: !review.busy; name: "sparkles"; size: 15; color: t.ink3; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: review.text === "" && !review.busy ? "Look back" : review.kind === "day" ? "Today's wrap-up" : "Week review"; color: review.busy ? t.accent : t.ink; font.family: t.sans; font.pixelSize: t.fsHeading; font.weight: Font.DemiBold
                           anchors.verticalCenter: parent.verticalCenter }
                    Text { text: review.busy ? "writing…" : review.kind === "day" && review.text !== "" ? "from your data" : "local model"; color: t.ink3; font.family: t.mono; font.pixelSize: t.fsMicro
                           anchors.verticalCenter: parent.verticalCenter }
                }
                Flickable {
                    id: rvf
                    anchors { left: parent.left; right: parent.right; top: rvh.bottom; topMargin: 8; bottom: rvb.top; bottomMargin: 10; leftMargin: 16; rightMargin: 10 }
                    clip: true; contentHeight: rvt.height
                    boundsBehavior: Flickable.StopAtBounds
                    C.ScrollBar.vertical: UiScrollBar {}
                    onContentHeightChanged: if (review.busy && contentHeight > height) contentY = contentHeight - height
                    Row {
                        id: rvt
                        width: rvf.width - 10
                        spacing: 8
                        UiIcon { id: rvIc; visible: review.bad || (!review.aiOk && review.text === ""); name: "circle-alert"; size: 14; color: t.warning }
                        Text {
                            width: parent.width - (rvIc.visible ? rvIc.width + 8 : 0)
                            text: review.text !== "" ? review.text.replace(/^!\s*/, "")
                                : !review.aiOk ? review.aiHint
                                : "Wrap up today: lists what you finished today (tasks, client jobs, git commits, tracked time, calls), straight from your data. Summarize my week: a short review of your last 7 entries, moods and habits by the local model. Nothing leaves this machine."
                            textFormat: review.text !== "" && !review.bad ? Text.MarkdownText : Text.PlainText
                            wrapMode: Text.Wrap
                            color: review.bad || (!review.aiOk && review.text === "") ? t.warning : review.text !== "" ? t.ink2 : t.ink3
                            font.family: t.sans; font.pixelSize: review.text !== "" ? t.fsBody : t.fsSmall
                            lineHeight: 1.3
                        }
                    }
                }
                Flow {                                           // wraps onto a second line when the panel is narrow
                    id: rvb
                    anchors { left: parent.left; leftMargin: 16; right: parent.right; rightMargin: 12; bottom: parent.bottom; bottomMargin: 14 }
                    spacing: 6
                    UiButton { variant: "secondary"; size: "sm"; icon: "sunset"; text: review.busy && review.kind === "day" ? "Writing…" : review.good && review.kind === "day" ? "Again" : "Wrap up today"
                               busy: review.busy && review.kind === "day"; enabled: !review.busy
                               onClicked: { jr.flush(); review.kind = "day"; review.text = ""; review.busy = true; journal.wrapupAsync() } }
                    UiButton { variant: "ghost"; size: "sm"; icon: "sparkles"; text: review.busy && review.kind === "week" ? "Writing…" : "My week"
                               busy: review.busy && review.kind === "week"; enabled: (review.aiOk || review.busy) && !review.busy
                               onClicked: { jr.flush(); review.kind = "week"; review.text = ""; review.busy = true; journal.reviewAsync() } }
                    UiButton { visible: review.good; size: "sm"; icon: "save"; text: "Save"
                               onClicked: {
                                   jr.flush(); journal.saveReview(review.text)
                                   if (jr.date === journal.today()) { const d = JSON.parse(journal.day(jr.date)); ed.setText(d.text); jr.cur = d }
                               } }
                    UiIconButton { visible: review.good; icon: "copy"; tip: "Copy"; box: 28; iconSize: 14
                                   onClicked: { sys.copy(review.text); win.say("Copied") } }
                }
            }
        }
    }
}
