// Floating rounded plane (sidebar / content). tone: "surface" | "rail" | "raised"
import QtQuick

Rectangle {
    property string tone: "surface"
    radius: t.r4
    color: tone === "rail" ? t.rail : tone === "raised" ? t.raised : t.surface
}
