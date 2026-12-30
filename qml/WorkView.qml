// WORK tab: project cockpit · time tracking · workspaces · client sites.
import QtQuick
import QtQuick.Layouts

Item {
    id: wv
    property bool active: false
    RowLayout {
        anchors.fill: parent
        spacing: 14
        ProjectsPanel { active: wv.active; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 13 }
        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 10
            spacing: 14
            TimePanel { active: wv.active; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 11 }
            WorkspacesPanel { active: wv.active; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: 9 }
        }
        SitesPanel { active: wv.active; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 9 }
    }
}
