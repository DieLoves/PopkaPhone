// Ползунок Material 3 Expressive (размер M) — как в шторке макета design/mockup и Android 16 QPR1+: дорожка 40 dp,
// слева от ручки — primary (углы 12 снаружи, 3 у ручки), справа — secondaryContainer; ручка — полоска 4 × 44 dp
// primary с зазором 6 dp по бокам; нажали — ручка тоньше (2 dp). Значок — внутри дорожки слева: на заливке —
// цвет «на primary», когда заливка короче значка — «на secondaryContainer».
// value 0…1 — снаружи; пока палец на ползунке, ручка идёт за пальцем (live), потом снова показывает value (как
// NSlider). Касание по дорожке — сразу туда. Вертикальный смах, начатый на ползунке, достаётся шторке: ползунок
// берёт касание только после горизонтального порога (grabPermissions — как у NSlider, spes, 30 ноября 2026).
import QtQuick
import Naomi.Ui

Item {
    id: root
    property real value: 0.5
    property string icon: "light_mode"
    signal moved(real value)
    implicitHeight: 44
    property real live: -1
    readonly property real shown: Math.max(0, Math.min(1, live >= 0 ? live : value))
    readonly property real span: width - 16            // ход ручки: дорожка минус зазоры и сама ручка
    readonly property real hx: 6 + shown * span          // левый край ручки

    Rectangle {   // заливка слева: углы 12 снаружи, 3 у ручки — два прямоугольника
        x: 0; y: (root.height - 40) / 2
        width: Math.max(0, root.hx - 6); height: 40
        radius: 12
        color: Theme.m3Primary
        visible: width > 0
        Rectangle { anchors.right: parent.right; width: Math.min(parent.width, 12); height: parent.height; radius: 3; color: parent.color }
    }
    Rectangle {   // справа от ручки
        x: root.hx + 4 + 6; y: (root.height - 40) / 2
        width: Math.max(0, root.width - x); height: 40
        radius: 12
        color: Theme.m3SecondaryContainer
        visible: width > 0
        Rectangle { width: Math.min(parent.width, 12); height: parent.height; radius: 3; color: parent.color }
    }
    Rectangle {   // ручка
        x: root.hx + (drag.active ? 1 : 0)
        anchors.verticalCenter: parent.verticalCenter
        width: drag.active ? 2 : 4; height: 44; radius: 2
        color: Theme.m3Primary
        Behavior on width { NumberAnimation { duration: 160 } }
    }
    Text {
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        font.family: "Material Symbols Rounded"; font.pixelSize: 22
        font.variableAxes: ({ "FILL": 1, "wght": 400, "opsz": 24 })
        renderType: Text.NativeRendering
        color: root.hx - 6 > 36 ? Theme.m3PrimaryInk : Theme.m3SecondaryContainerInk
    }

    function at(x) { return Math.max(0, Math.min(1, (x - 8) / span)) }
    DragHandler {
        id: drag
        target: null
        xAxis.enabled: true; yAxis.enabled: false
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
                         | PointerHandler.ApprovesCancellation
        onActiveChanged: if (!active) root.live = -1
        onCentroidChanged: if (active) { root.live = root.at(centroid.position.x); root.moved(root.live) }
    }
    TapHandler {
        onTapped: (point) => { const v = root.at(point.position.x); root.moved(v) }
    }
}
