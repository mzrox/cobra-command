// Clients: who is doing this job. Me, someone who did one before, or type a new name. ↵ takes the first match.
import QtQuick

ClientPop {
    id: wp
    property string who: ""
    property var people: []
    readonly property string q: wi.text.trim()
    readonly property var hits: people.filter(p => p.toLowerCase().indexOf(q.toLowerCase()) >= 0)
    readonly property bool fresh: q !== "" && !people.some(p => p.toLowerCase() === q.toLowerCase()) && q.toLowerCase() !== "me"
    width: 244
    function openFor(c, j, item) { cid = c; jid = j; who = JSON.parse(clients.job(c, j)).who; people = JSON.parse(clients.people()); wi.text = ""; openAt(item); Qt.callLater(() => wi.focusInput()) }
    function pick(n) { clients.updateJob(cid, jid, JSON.stringify({who: n})); close() }
    contentItem: Column {
        spacing: 2
        UiInput { id: wi; width: parent.width; h: 34; icon: "user-round"; placeholder: wp.people.length ? "Find or add a name" : "Type their name"
                  onAccepted: { if (wp.q === "") wp.close(); else wp.pick(wp.q.toLowerCase() !== "me" && wp.hits.length ? wp.hits[0] : wp.q) } }
        Item { width: 1; height: 6 }
        UiRow { visible: wp.q === "" || wp.q.toLowerCase() === "me"; width: parent.width; dense: true; title: "Me"; icon: "user-round"; iconColor: t.ink3
                meta: wp.who === "" ? "✓" : ""; onClicked: wp.pick("") }
        Repeater {
            model: wp.hits.slice(0, 7)
            UiRow { required property string modelData; width: wp.availableWidth; dense: true; title: modelData; meta: wp.who === modelData ? "✓" : ""; onClicked: wp.pick(modelData)
                    lead: ClientFace { name: modelData; anchors.centerIn: parent } }
        }
        UiRow { visible: wp.fresh; width: parent.width; dense: true; title: "Add “" + wp.q + "”"; icon: "user-round-plus"; iconColor: t.accent; onClicked: wp.pick(wp.q) }
    }
}
