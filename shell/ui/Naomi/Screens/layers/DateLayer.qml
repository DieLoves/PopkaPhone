// Layer "date" — the date under the clock, as the shell's lock screen had it (ClockFace.qml — gone with the lock screen, 12 Nov 2026): Naomi.Ui Caps (Google Sans Medium,
// capitals, letter spacing 1.2), 12 px, Theme.muted, "dddd · d MMMM" in the Russian locale; by default centered 2 px
// under the default clock. Props (state.js KINDS.date): size, color; dx, dy. Anchor — the middle of its line.
// d.look "glance" — the home's date of the mockup design/mockup (Android's At a Glance; the user's home of 30 Nov 2026):
// "Пн, 30 нояб." in Google Sans, 22 px, not in capitals, Theme.m3SurfaceInk (size and color — as given).
import QtQuick
import Naomi.Ui

Item {
    id: root
    property var d: ({})
    property real sw: 393
    property real sh: 851
    property var now: new Date()
    property bool live: false
    signal tapped(int row)

    readonly property bool glance: d.look === "glance"
    readonly property real size: d.size ?? (glance ? 22 : 12)
    readonly property real baseX: sw / 2
    readonly property real baseY: sh * 0.17 + clockProbe.height + 2 + probe.height / 2
    width: t.width; height: t.height
    x: baseX + (d.dx ?? 0) - width / 2
    y: baseY + (d.dy ?? 0) - height / 2

    Caps {
        id: t
        text: {
            if (!root.glance) return root.now.toLocaleDateString(Qt.locale("ru_RU"), "dddd · d MMMM")
            const s = root.now.toLocaleDateString(Qt.locale("ru_RU"), "ddd, d MMM")
            return s.charAt(0).toUpperCase() + s.slice(1)
        }
        font.pixelSize: root.size
        font.letterSpacing: root.glance ? 0 : 1.2 * root.size / 12
        font.capitalization: root.glance ? Font.MixedCase : Font.AllUppercase
        font.weight: root.glance ? Font.Normal : Font.Medium
        color: root.d.color ?? (root.glance ? Theme.m3SurfaceInk : Theme.muted)
    }
    Caps { id: probe; visible: false; text: "0"; font.pixelSize: 12 }
    Text {
        id: clockProbe
        visible: false
        text: "0"
        font.family: Theme.clock
        font.pixelSize: 96
        font.variableAxes: ({ "wght": 300, "ROND": 100, "opsz": 96 })
    }
    TextMetrics { id: tm; font: t.font; text: root.glance ? t.text : t.text.toUpperCase() }
    function box() {
        const r = tm.tightBoundingRect
        return r.width > 0 ? [r.x, t.baselineOffset + r.y, Math.max(r.x + r.width, t.width - root.size * 0.1), t.baselineOffset + r.y + r.height]
                           : [0, 0, width, height]
    }
    TapHandler { enabled: root.live && !!root.d.tap; onTapped: root.tapped(-1) }
}
