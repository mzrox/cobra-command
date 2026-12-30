// Payments → ⋯ → Monthly payments: every rule, its next day, Stop (payments already added stay).
import QtQuick

ClientDialog {
    id: rd
    property var rows: []
    title: "Monthly payments"
    icon: "repeat"
    okText: "Done"
    hint: "Each one is added by itself on its day · Esc closes"
    boxW: 620
    function start() { rows = JSON.parse(pay.recurring()); open = true }
    onAccepted: open = false
    Connections { target: pay; enabled: rd.open; function onChanged() { rd.rows = JSON.parse(pay.recurring()) } }
    Column {
        width: parent.width; spacing: 2
        Repeater {
            model: rd.rows
            UiRow {
                id: rr
                required property var modelData
                width: parent.width; dense: true; alwaysShowActions: true
                icon: modelData.dir === "in" ? "arrow-down-left" : "arrow-up-right"; iconColor: modelData.dir === "in" ? t.success : t.warning
                title: modelData.money + (modelData.cause ? "  ·  " + modelData.cause : "")
                meta: modelData.who + "  ·  next " + modelData.next
                WorkConfirmIcon { label: "Stop repeating"; box: 28; onConfirmed: pay.stopRecurring(rr.modelData.id) }
            }
        }
        UiEmpty { visible: rd.rows.length === 0; anchors.horizontalCenter: parent.horizontalCenter
                  icon: "repeat"; text: "No monthly payments"; hint: "Add a payment and switch on “Repeats every month”." }
    }
}
