// Плитка шторки Android 16 QPR1+ / Material 3 Expressive — как в макете design/mockup: высота 72 dp; большая (large) —
// на две колонки: значок в круге 44 dp (цвет текста на 10 %), название 14 dp и состояние 12 dp; малая — только значок.
// Выключенная — «таблетка» (углы 36) surfaceContainerHighest; включённая — primary, углы 24, значок залит. Смена
// формы — с перелётом (Expressive), цвет — плавно; нажатие расширяет плитку по ширине (большую на 4,5 %, малую на
// 10 %). Долгое нажатие — held() (подробные настройки того, что переключается). warn — красная: ждёт второго касания.
import QtQuick
import Naomi.Ui

Item {
    id: root
    property bool large: false
    property string icon: ""
    property string iconOff: icon
    property string title: ""
    property string sub: ""
    property bool on: false
    property bool warn: false
    signal clicked()
    signal held()
    implicitHeight: 72

    Rectangle {
        id: body
        anchors.fill: parent
        radius: root.on || root.warn ? 24 : 36
        Behavior on radius { NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 1.4 } }
        color: root.warn ? Theme.m3ErrorContainer : root.on ? Theme.m3Primary : Theme.m3ContainerHighest
        Behavior on color { ColorAnimation { duration: 180 } }
        transform: Scale {
            origin.x: body.width / 2
            xScale: tap.pressed ? (root.large ? 1.045 : 1.1) : 1
            Behavior on xScale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        }
        readonly property color ink: root.warn ? "#ffdad6" : root.on ? Theme.m3PrimaryInk : Theme.m3SurfaceInk

        Rectangle {
            id: ic
            x: root.large ? 14 : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 44; height: 44; radius: 22
            color: root.large ? Qt.rgba(body.ink.r, body.ink.g, body.ink.b, 0.10) : "transparent"
            Text {
                anchors.centerIn: parent
                text: root.on || root.warn ? root.icon : root.iconOff
                font.family: "Material Symbols Rounded"; font.pixelSize: 22
                font.variableAxes: ({ "FILL": root.on ? 1 : 0, "wght": 400, "opsz": 24 })
                renderType: Text.NativeRendering
                color: body.ink
            }
        }
        Column {
            visible: root.large
            x: ic.x + ic.width + 10
            width: parent.width - x - 12
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: root.title
                font.family: Theme.sans; font.pixelSize: 14; font.weight: Font.Medium
                color: body.ink
            }
            Text {
                width: parent.width
                visible: text !== ""
                elide: Text.ElideRight
                text: root.sub
                font.family: Theme.sans; font.pixelSize: 12
                color: body.ink
                opacity: 0.78
            }
        }
    }
    TapHandler {
        id: tap
        onTapped: root.clicked()
        onLongPressed: root.held()
    }
}
