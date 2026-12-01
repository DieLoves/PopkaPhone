// Кнопка-значок окна НаомиОС (button.naomi-winbtn): 30 × 30, скругление 3, значок приглушённо; под мышью — янтарь .16
// и светлый значок, нажата — .22; danger (крестик) — красный .18 и красный значок; armed — так же и без мыши (крестик
// «Терминала» ждёт второго нажатия: во вкладке работает программа).
import QtQuick

Item {
    id: b
    property string glyph
    property bool danger: false
    property bool armed: false
    property bool enabled_: true
    property real unit: 1                 // размер значка (у браузера крестик ±5,25 и «в панель» — свои)
    property real line: 1.4
    signal clicked(int modifiers)
    width: 30; height: 30
    opacity: enabled_ ? 1 : 0.45

    Rectangle {
        anchors.fill: parent
        radius: 3
        visible: (area.containsMouse || b.armed) && b.enabled_
        color: b.danger ? Qt.rgba(217 / 255, 112 / 255, 95 / 255, area.pressed ? 0.26 : 0.18)
                        : DeskStyle.amberA(area.pressed ? 0.22 : 0.16)
    }
    Glyph {
        x: b.width / 2; y: b.height / 2
        kind: b.glyph
        unit: b.unit
        line: b.line
        color: !b.enabled_ ? DeskStyle.dim : b.armed ? DeskStyle.bad
             : area.containsMouse ? (b.danger ? DeskStyle.bad : DeskStyle.text) : DeskStyle.muted
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: (m) => { if (b.enabled_) b.clicked(m.modifiers) }
    }
}
