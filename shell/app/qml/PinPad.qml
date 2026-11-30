// Цифровая клавиатура PIN-кода в духе Android 17 / Material 3 Expressive (макет design/mockup, выбор пользователя
// 30 ноября 2026): заголовок, точки введённых цифр, клавиши 3 × 4 — круги контейнера surfaceContainerHigh; нажатая
// клавиша становится скруглённым квадратом (форма — пружина M3E spatial fast, как кнопки макета). Внизу — «стереть»
// и «ОК» (primary). Знаем длину (length > 0) — сверяем сами, как набрали столько цифр (автоподтверждение Android);
// иначе — по «ОК». Неверно — точки трясутся и стираются (shake()).
// Общая для экрана блокировки (LockScreen) и «Настроек» → Блокировка (LockPage).
import QtQuick
import Naomi.Ui

Item {
    id: root
    property string title: "Введите PIN-код"
    property string note: ""                 // строка под заголовком (ошибка, «подождите 30 с»)
    property color noteColor: Theme.m3Error
    property int length: 0                   // 0 — длина неизвестна, ждём «ОК»
    property bool accepting: true             // false — клавиши не принимают (ожидание после ошибок)
    property string entry: ""
    signal entered(string pin)

    implicitWidth: 3 * key + 2 * gap
    implicitHeight: head.height + 28 + grid.height
    readonly property real key: 76
    readonly property real gap: 20

    function clear() { entry = "" }
    function shake() { shaker.restart() }
    function press(k) {
        if (!accepting) return
        if (k === "del") entry = entry.slice(0, -1)
        else if (k === "ok") { if (entry.length >= 4) root.entered(entry) }
        else if (entry.length < 16) {
            entry += k
            if (length > 0 && entry.length === length) root.entered(entry)
        }
    }

    Column {
        id: head
        width: parent.width
        spacing: 12
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.title
            font.family: Theme.sans; font.pixelSize: 22
            color: Theme.m3SurfaceInk
        }
        Item {   // точки введённых цифр
            width: parent.width; height: 16
            Row {
                id: dots
                anchors.centerIn: parent
                spacing: 10
                Repeater {
                    model: root.entry.length
                    Rectangle { width: 12; height: 12; radius: 6; color: Theme.m3Primary }
                }
            }
            SequentialAnimation {
                id: shaker
                NumberAnimation { target: dots; property: "anchors.horizontalCenterOffset"; to: -14; duration: 50 }
                NumberAnimation { target: dots; property: "anchors.horizontalCenterOffset"; to: 12; duration: 70 }
                NumberAnimation { target: dots; property: "anchors.horizontalCenterOffset"; to: -8; duration: 60 }
                NumberAnimation { target: dots; property: "anchors.horizontalCenterOffset"; to: 4; duration: 50 }
                NumberAnimation { target: dots; property: "anchors.horizontalCenterOffset"; to: 0; duration: 40 }
                ScriptAction { script: root.clear() }
            }
        }
        Text {
            width: parent.width
            height: 20
            horizontalAlignment: Text.AlignHCenter
            text: root.note
            font.family: Theme.sans; font.pixelSize: 14
            color: root.noteColor
        }
    }

    Grid {
        id: grid
        anchors.horizontalCenter: parent.horizontalCenter
        y: head.height + 28
        columns: 3
        columnSpacing: root.gap; rowSpacing: 14
        Repeater {
            model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "del", "0", "ok"]
            Rectangle {
                id: k
                required property string modelData
                readonly property bool action: modelData === "del" || modelData === "ok"
                width: root.key; height: root.key
                radius: tap.pressed ? 22 : root.key / 2
                Behavior on radius { SpringAnimation { spring: 4.5; damping: 0.3; epsilon: 0.2 } }
                color: modelData === "ok" ? Theme.m3Primary
                     : modelData === "del" ? "transparent"
                     : tap.pressed ? Theme.m3ContainerHighest : Theme.m3ContainerHigh
                opacity: root.accepting ? 1 : 0.38
                Text {
                    anchors.centerIn: parent
                    visible: !k.action
                    text: k.modelData
                    font.family: Theme.sans; font.pixelSize: 32
                    color: Theme.m3SurfaceInk
                }
                Text {
                    anchors.centerIn: parent
                    visible: k.action
                    text: k.modelData === "ok" ? "keyboard_return" : "backspace"
                    font.family: "Material Symbols Rounded"; font.pixelSize: 28
                    font.variableAxes: ({ "FILL": 0, "wght": 400, "opsz": 24 })
                    renderType: Text.NativeRendering
                    color: k.modelData === "ok" ? Theme.m3PrimaryInk : Theme.m3SurfaceInk
                }
                TapHandler { id: tap; onTapped: root.press(k.modelData) }
            }
        }
    }
}
