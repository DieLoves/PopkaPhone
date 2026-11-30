// Батарея «Новая (% внутри)» Android 16 QPR1 — как в макете design/mockup (выбор пользователя 30 ноября 2026):
// таблетка 25 × 13 dp (углы 4,5), подложка — цвет на 38 %, заливка по заряду — цвет целиком, число заряда
// внутри (9,5 dp, жирное, цветом фона — ink); справа — «пупочка» 2 × 5. Заряжается — молния справа от батареи.
import QtQuick
import Naomi.Ui

Item {
    id: root
    property int percent: 0
    property bool charging: false
    property color color: Theme.m3SurfaceInk
    property color ink: Theme.m3Surface
    property real k: 1                       // масштаб (виджет главного — крупнее)
    implicitWidth: (charging ? 40 : 28) * k; implicitHeight: 13 * k

    Rectangle {
        id: body
        width: 25 * root.k; height: 13 * root.k; radius: 4.5 * root.k
        color: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.38)
        Rectangle {
            width: parent.width * Math.max(0, Math.min(100, root.percent)) / 100
            height: parent.height
            radius: parent.radius
            color: root.color
        }
        Text {
            anchors.centerIn: parent
            text: root.percent
            font.family: Theme.sans; font.pixelSize: Math.round(9.5 * root.k); font.weight: Font.Bold
            font.features: { "tnum": 1 }
            color: root.ink
        }
    }
    Rectangle {
        x: body.width + 1 * root.k
        y: 4 * root.k
        width: 2 * root.k; height: 5 * root.k; radius: 1 * root.k
        color: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.38)
    }
    Text {
        visible: root.charging
        x: 28 * root.k
        anchors.verticalCenter: body.verticalCenter
        text: "bolt"
        font.family: "Material Symbols Rounded"; font.pixelSize: Math.round(13 * root.k)
        font.variableAxes: ({ "FILL": 1, "wght": 500, "opsz": 20 })
        renderType: Text.NativeRendering
        color: root.color
    }
}
