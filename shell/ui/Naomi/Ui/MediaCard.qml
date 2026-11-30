// Карточка музыки Material 3 — как плеер шторки макета design/mockup (Android 16–17): углы 28 dp, фон — градиент от
// primaryContainer (на 120°), поля 16; сверху значок ноты и имя проигрывателя, название (16 dp) и исполнитель (13 dp),
// внизу «назад», «вперёд» и большая кнопка паузы 48 dp primaryFixed — квадрат с углами 16, пока играет, — круг
// (смена формы — с перелётом, Expressive). Данные — naomiMedia оболочки (media_players.h, MPRIS); где его нет (студия),
// или ничего не загружено — «Ничего не играет», кнопки тусклые.
// Общая для виджета главного (Naomi.Screens MediaLayer) и шторки уведомлений (QuickSettings).
import QtQuick
import Naomi.Ui

Rectangle {
    id: root
    readonly property var m: typeof naomiMedia !== "undefined" ? naomiMedia : null
    readonly property bool has: m !== null && m.available
    implicitWidth: 345; implicitHeight: 128
    radius: 28
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: Theme.m3PrimaryContainer }
        GradientStop { position: 1; color: Qt.darker(Theme.m3PrimaryContainer, 1.45) }
    }

    component Sym: Text {
        font.family: "Material Symbols Rounded"
        font.variableAxes: ({ "FILL": 1, "wght": 400, "opsz": 24 })
        renderType: Text.NativeRendering
        color: Theme.m3PrimaryContainerInk
    }

    Row {
        x: 16; y: 14
        spacing: 6
        Sym { text: root.has ? "music_note" : "music_off"; font.pixelSize: 18; anchors.verticalCenter: parent.verticalCenter }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.has ? "Музыка" + (root.m.identity && root.m.identity !== "mpris-proxy" ? " · " + root.m.identity
                                         : root.m.identity === "mpris-proxy" ? " · Bluetooth" : "")
                           : "Музыка"
            font.family: Theme.sans; font.pixelSize: 12; font.weight: Font.Medium
            color: Theme.m3PrimaryContainerInk
            opacity: 0.8
        }
    }
    Column {
        x: 16; y: 40
        width: parent.width - 32 - 140
        Text {
            width: parent.width
            elide: Text.ElideRight
            text: root.has ? root.m.title : "Ничего не играет"
            font.family: Theme.sans; font.pixelSize: 16; font.weight: Font.Medium
            color: Theme.m3PrimaryContainerInk
        }
        Text {
            width: parent.width
            elide: Text.ElideRight
            text: root.has ? root.m.artist : ""
            font.family: Theme.sans; font.pixelSize: 13
            color: Theme.m3PrimaryContainerInk
            opacity: 0.8
        }
    }
    Row {
        anchors.right: parent.right; anchors.rightMargin: 16
        anchors.bottom: parent.bottom; anchors.bottomMargin: 16
        spacing: 6
        component Btn: Item {
            id: b
            property string icon
            property bool on: true
            signal clicked()
            width: 40; height: 48
            opacity: on ? 1 : 0.38
            Sym { anchors.centerIn: parent; text: b.icon; font.pixelSize: 26 }
            TapHandler { enabled: b.on; onTapped: b.clicked() }
        }
        Btn { icon: "skip_previous"; on: root.has && root.m.canPrevious; onClicked: root.m.previous() }
        Rectangle {
            width: 48; height: 48
            radius: root.has && root.m.playing ? 24 : 16
            Behavior on radius { NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
            color: Theme.m3PrimaryFixed
            opacity: root.has ? 1 : 0.38
            Sym {
                anchors.centerIn: parent
                text: root.has && root.m.playing ? "pause" : "play_arrow"
                font.pixelSize: 26
                color: Theme.m3PrimaryFixedInk
            }
            TapHandler { enabled: root.has; onTapped: root.m.playPause() }
        }
        Btn { icon: "skip_next"; on: root.has && root.m.canNext; onClicked: root.m.next() }
    }
}
