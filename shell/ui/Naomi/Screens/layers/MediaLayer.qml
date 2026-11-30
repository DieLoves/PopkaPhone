// Layer "media" — the music widget: Naomi.Ui MediaCard (the shade's player of the mockup design/mockup, Android 16–17:
// a 28 dp rounded card on primaryContainer, the title and the artist, previous / play-pause / next), what plays over
// MPRIS on the phone (naomiMedia — the shell's media_players.h; Bluetooth's mpris-proxy too); nothing — "Ничего не
// играет". The user's choice for the home screen, 30 Nov 2026. Props: scale (1 — 345 × 128 dp); dx, dy. By default
// centered at 55 % of the height. Anchor — its middle.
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

    readonly property real k: d.scale ?? 1
    readonly property real baseX: sw / 2
    readonly property real baseY: sh * 0.55
    width: card.width * k; height: card.height * k
    x: baseX + (d.dx ?? 0) - width / 2
    y: baseY + (d.dy ?? 0) - height / 2

    MediaCard {
        id: card
        width: Math.min(345, root.sw - 48)
        scale: root.k
        transformOrigin: Item.TopLeft
        enabled: root.live
    }
    function box() { return [0, 0, width, height] }
}
