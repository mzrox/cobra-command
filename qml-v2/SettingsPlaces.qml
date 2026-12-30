// Settings → Places: Office / Home modes picked by the Wi-Fi you join (backend places.py). Each place: its Wi-Fi names,
// a workspace to open, Do Not Disturb on/off, and apps / browser profiles to open on a given desktop + screen.
// Runs once per login and day when you arrive.
import QtQuick

Column {
    id: pl
    property bool active: false
    property var d: ({places: [], ssid: "", cur: ""})
    property var wss: []
    property var ch: ({items: [], desks: 4})
    function reload() { d = JSON.parse(places.list()); wss = JSON.parse(wsp.list()) }
    function add(name) {
        const id = places.save(JSON.stringify({name: name, ssids: d.ssid ? [d.ssid] : [], workspace: "", dnd: name === "Office" ? "on" : name === "Home" ? "off" : ""}))
        reload()
    }
    onActiveChanged: if (active) { places.check(); reload(); ch = JSON.parse(places.choices()) }
    PlacePick { id: pick; objectName: "placePick" }
    Connections { target: places; function onChanged() { pl.reload() } }
    spacing: 0

    SettingsHead { title: "Places"; icon: "map-pin"
                   desc: "When the laptop joins a Wi-Fi you name here (or you log in on it), COBRA switches to that place's mode: sets Do Not Disturb, opens a workspace and puts your apps on their desktop and screen. Once per login and day; nothing checks in the background." }
    SettingsRow {
        title: "Right now"; rule: true
        desc: pl.d.ssid ? "On Wi-Fi “" + pl.d.ssid + "”" + (pl.d.cur ? "  ·  " + places.currentName() + " mode" : "  ·  not one of your places") : "Not on Wi-Fi"
        Row {
            spacing: 6
            UiButton { visible: !pl.d.places.some(p => p.name === "Office"); text: "Add Office"; icon: "briefcase"; size: "sm"; onClicked: pl.add("Office") }
            UiButton { visible: !pl.d.places.some(p => p.name === "Home"); text: "Add Home"; icon: "house"; size: "sm"; onClicked: pl.add("Home") }
            UiButton { text: "Add place"; icon: "plus"; size: "sm"; variant: "ghost"; onClicked: pl.add("Place " + (pl.d.places.length + 1)) }
        }
    }
    Repeater {
        model: pl.d.places
        Rectangle {
            id: card
            required property var modelData
            readonly property bool here: pl.d.cur === modelData.id
            width: pl.width; height: cc.implicitHeight + 32; radius: t.r3
            color: Qt.alpha(t.ink, .025); border.width: 1; border.color: here ? Qt.alpha(t.accent, .5) : t.line
            function put(f) { places.save(JSON.stringify(Object.assign({}, card.modelData, f))); pl.reload() }
            readonly property var opens: modelData.opens || []
            function putOpen(i, f) { const o = opens.slice(); o[i] = Object.assign({}, o[i], f); put({opens: o}) }
            function fromPick(c) { return {kind: c.kind, name: c.name, b: c.b || "", profile: c.profile || "", app: c.app || ""} }
            Column {
                id: cc; x: 16; y: 16; width: parent.width - 32; spacing: 12
                Item {
                    width: parent.width; height: 34
                    UiInput { id: nm; width: 220; h: 34; text: card.modelData.name; clearable: false; onAccepted: card.put({name: text}); input.onEditingFinished: if (text.trim() && text !== card.modelData.name) card.put({name: text}) }
                    UiBadge { visible: card.here; text: "You're here"; tone: "info"; anchors { left: nm.right; leftMargin: 10; verticalCenter: parent.verticalCenter } }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter } spacing: 4
                        UiButton { text: "Run now"; icon: "play"; size: "sm"; variant: "ghost"; onClicked: places.apply(card.modelData.id) }
                        WorkConfirmIcon { label: "Remove this place"; onConfirmed: { places.remove(card.modelData.id); pl.reload() } }
                    }
                }
                Row {
                    spacing: 8
                    Text { width: 110; text: "Wi-Fi"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    UiInput { id: ss; width: 300; h: 32; placeholder: "Wi-Fi names, comma between"; text: (card.modelData.ssids || []).join(", ")
                              onAccepted: card.put({ssids: text.split(",")}); input.onEditingFinished: card.put({ssids: text.split(",")}) }
                    UiButton { visible: !!pl.d.ssid && (card.modelData.ssids || []).indexOf(pl.d.ssid) < 0; size: "sm"; variant: "ghost"; icon: "wifi"
                               text: "Add “" + pl.d.ssid + "”"; anchors.verticalCenter: parent.verticalCenter
                               onClicked: card.put({ssids: (card.modelData.ssids || []).concat([pl.d.ssid])}) }
                }
                Row {
                    spacing: 8
                    Text { width: 110; text: "Open workspace"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    UiButton { id: wb; size: "sm"; icon: "layout-grid"
                               text: (pl.wss.find(w => w.id === card.modelData.workspace) || {name: "None"}).name
                               onClicked: { wm.items = [{text: "None", icon: "", action: ""}].concat(pl.wss.map(w => ({text: w.name, icon: "layout-grid", action: w.id}))); wm.openAt(wb) } }
                    Text { visible: pl.wss.length === 0; text: "Make one in Work › Workspaces"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    UiMenu { id: wm; width: 240; onTriggered: (k) => card.put({workspace: k}) }
                }
                Row {
                    spacing: 8
                    Text { width: 110; text: "Do Not Disturb"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    UiSegmented { model: [["", "Leave it"], ["on", "On"], ["off", "Off"]]; current: card.modelData.dnd || ""; onPicked: (k) => card.put({dnd: k}) }
                }
                Item {
                    width: parent.width; height: 32
                    Text { width: 110; text: "Open apps"; color: t.ink3; font.pixelSize: t.fsSmall; anchors.verticalCenter: parent.verticalCenter }
                    Text { x: 118; width: parent.width - 118 - addApp.width - 8; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                           text: card.opens.length ? "In this order, each maximised on its desktop and screen" : "Nothing yet. Add WhatsApp, a Chrome profile with its page…"
                           color: t.ink3; font.pixelSize: t.fsSmall }
                    UiButton { id: addApp; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: "Add app"; icon: "plus"; size: "sm"; variant: "ghost"
                               onClicked: pick.pickFor(pl.ch.items, addApp, c => card.put({opens: card.opens.concat([Object.assign(card.fromPick(c), {desk: 1, screen: "laptop", urls: []})])})) }
                }
                Repeater {
                    model: card.opens
                    Rectangle {
                        id: orow
                        required property var modelData
                        required property int index
                        width: cc.width; height: orow.modelData.kind === "browser" ? 46 + pages.height + 8 : 46; radius: t.r2; color: Qt.alpha(t.ink, .03); border.width: 1; border.color: t.line
                        Text { id: on; x: 8; y: 8; height: 30; width: 16; text: orow.index + 1; color: t.ink3; font.pixelSize: t.fsSmall; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                        UiButton { id: ob; anchors { left: on.right; leftMargin: 6; verticalCenter: on.verticalCenter } width: 230; size: "sm"
                                   icon: orow.modelData.kind === "browser" ? "globe" : "app-window"; text: orow.modelData.name || "Pick…"
                                   onClicked: pick.pickFor(pl.ch.items, ob, c => card.putOpen(orow.index, card.fromPick(c))) }
                        Column {
                            id: pages; visible: orow.modelData.kind === "browser"; spacing: 6
                            anchors { left: ob.left; right: parent.right; rightMargin: 8; top: ob.bottom; topMargin: 8 }
                            readonly property var list: orow.modelData.urls || (orow.modelData.url ? [orow.modelData.url] : [])
                            property bool extra: false                    // an empty box for the next page, until something is typed in it
                            readonly property var shown: list.length ? (extra ? list.concat([""]) : list) : [""]
                            function setAt(i, v) { const u = shown.slice(); u[i] = v; extra = false; card.putOpen(orow.index, {urls: u.filter(x => x.trim())}) }
                            Repeater {
                                model: pages.shown
                                Item {
                                    id: pg
                                    required property var modelData
                                    required property int index
                                    width: pages.width; height: 30
                                    UiInput { anchors { left: parent.left; right: rm.left; rightMargin: 4 } h: 30; icon: "link"; clearable: false
                                              placeholder: pg.index ? "Another page (opens as a tab)" : "Page to open (optional)"; text: pg.modelData
                                              Component.onCompleted: if (pg.index && !pg.modelData) input.forceActiveFocus()
                                              onAccepted: pages.setAt(pg.index, text); input.onEditingFinished: if (text !== pg.modelData) pages.setAt(pg.index, text) }
                                    UiIconButton { id: rm; anchors { right: parent.right; verticalCenter: parent.verticalCenter } icon: "x"; tip: "Remove this page"; box: 26; iconSize: 14
                                                   visible: !!pg.modelData; onClicked: { const u = pages.list.slice(); u.splice(pg.index, 1); card.putOpen(orow.index, {urls: u}) } }
                                }
                            }
                            UiButton { visible: pages.list.length > 0 && pages.list.length < 12 && !pages.extra; text: "Add another page"; icon: "plus"; size: "sm"; variant: "ghost"
                                       onClicked: pages.extra = true }
                        }
                        Row {
                            id: rr; anchors { right: parent.right; rightMargin: 6; verticalCenter: on.verticalCenter } spacing: 6
                            UiButton { id: db; size: "sm"; variant: "ghost"; icon: "layers"; text: "Desktop " + (orow.modelData.desk || 1); anchors.verticalCenter: parent.verticalCenter
                                       onClicked: { dm.items = Array.from({length: Math.max(pl.ch.desks, orow.modelData.desk || 1)}, (_, i) => ({text: "Desktop " + (i + 1), icon: "layers", action: String(i + 1)})); dm.openAt(db) } }
                            UiMenu { id: dm; width: 160; onTriggered: (k) => card.putOpen(orow.index, {desk: parseInt(k)}) }
                            UiSegmented { model: [["laptop", "Laptop"], ["external", "External"]]; current: orow.modelData.screen || "laptop"; anchors.verticalCenter: parent.verticalCenter
                                          onPicked: (k) => card.putOpen(orow.index, {screen: k}) }
                            Item {
                                width: 52; height: 26; anchors.verticalCenter: parent.verticalCenter
                                UiIconButton { icon: "chevron-up"; tip: "Open earlier"; box: 26; iconSize: 14; visible: orow.index > 0
                                               onClicked: { const o = card.opens.slice(); o.splice(orow.index - 1, 0, o.splice(orow.index, 1)[0]); card.put({opens: o}) } }
                                UiIconButton { x: 26; icon: "x"; tip: "Remove"; box: 26; iconSize: 14
                                               onClicked: { const o = card.opens.slice(); o.splice(orow.index, 1); card.put({opens: o}) } }
                            }
                        }
                    }
                }
            }
        }
    }
    Item { width: 1; height: 14 }
}
