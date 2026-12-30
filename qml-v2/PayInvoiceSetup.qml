// Payments: your invoice details (asked once, before the first invoice; More → Invoice details to change them).
import QtQuick

ClientDialog {
    id: is
    property string then: ""                             // payment id to invoice right after saving
    title: "Your invoice details"
    icon: "file-text"
    okText: then !== "" ? "Save and make invoice" : "Save"
    okEnabled: nm.text.trim() !== ""
    hint: "Kept encrypted with your payments · Esc cancels"
    boxW: 560
    function start(pid) {
        then = pid || ""
        const p = JSON.parse(pay.invoiceProfile())
        nm.text = p.name; ct.load(p.contact); hw.load(p.pay); ty.text = p.thanks
        open = true
        Qt.callLater(() => nm.focusInput())
    }
    signal saved(string pid)
    onAccepted: {
        if (!okEnabled) return
        ct.flush(); hw.flush()
        pay.setInvoiceProfile(JSON.stringify({name: nm.text, contact: ct.text, pay: hw.text, thanks: ty.text}))
        open = false
        if (then !== "") saved(then)
    }
    component Label: Text { color: t.ink3; font.pixelSize: t.fsSmall; font.weight: Font.Medium }

    Column {
        width: parent.width; spacing: 6
        Label { text: "Your name or business" }
        UiInput { id: nm; width: parent.width; placeholder: "Name shown at the top of the invoice" }
    }
    ClientText { id: ct; width: parent.width; label: "Contact (optional)"; minH: 52; placeholder: "Email, phone, address, one per line" }
    ClientText { id: hw; width: parent.width; label: "How to pay (optional)"; minH: 52; placeholder: "Bank, account title, IBAN, or a payment link" }
    Column {
        width: parent.width; spacing: 6
        Label { text: "Closing line (optional)" }
        UiInput { id: ty; width: parent.width; placeholder: "Thank you for your business." }
    }
}
