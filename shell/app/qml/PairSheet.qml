// «Пустить компьютер?» — запрос окна Mirror на доступ к столу (сопряжение, shell/app/mirror_pairing.h; спека B6).
// Лист снизу, как код спаривания Bluetooth: имя компьютера, код сверки крупно (такой же — в окне на компьютере),
// «только сейчас» (пока окно открыто), «всегда» (до «забыть» в настройках), «нет». Телефон заблокирован — листа нет,
// вверху плашка: пустить можно только с разблокированного. Ответа нет 2 мин — служба отказывает сама.
// Тот же лист — «Разблокировать окно?» (спека C9): запертое окно Mirror просит отпереть его с телефона — без кода,
// «разблокировать» / «нет».
import QtQuick
import Naomi.Ui

Item {
    id: root
    property bool locked: false
    readonly property var req: naomiPairing.request
    readonly property bool asking: req.code !== undefined
    readonly property bool unlock: req.kind === "unlock"
    visible: asking

    // заблокирован: плашка вверху, без кнопок
    Rectangle {
        visible: root.locked
        x: Theme.margin
        y: Theme.statusBarHeight + 8
        width: parent.width - 2 * Theme.margin
        height: lockText.height + 24
        radius: 14
        color: Theme.canvas
        border.width: 1
        border.color: Theme.amberEdge
        Caps {
            id: lockText
            x: 16; y: 12
            width: parent.width - 32
            wrapMode: Text.WordWrap
            text: "компьютер «" + (root.req.name || "") + "» "
                  + (root.unlock ? "просит разблокировать окно" : "просит доступ к столу") + " · разблокируйте"
            color: Theme.amber
            font.pixelSize: 10
        }
    }

    // разблокирован: лист снизу, касания под ним не проходят
    MouseArea {
        anchors.fill: parent
        visible: !root.locked
    }
    Rectangle {
        visible: !root.locked
        width: parent.width
        height: body.height + 20 + 40 + 20
        y: parent.height - height + 20
        color: Theme.canvas
        radius: 18
        border.width: 1
        border.color: Theme.amberEdge

        Column {
            id: body
            x: Theme.margin
            y: 20
            width: parent.width - 2 * Theme.margin
            spacing: 14
            Caps {
                width: parent.width
                elide: Text.ElideRight
                text: (root.unlock ? "разблокировать окно · " : "пустить компьютер · ") + (root.req.name || "")
                color: Theme.amber
                font.pixelSize: 10
            }
            Text {   // код сверки крупно: 123 456
                visible: !root.unlock
                text: root.req.code || ""
                font.family: Theme.mono
                font.pixelSize: 34
                font.letterSpacing: 4
                color: Theme.text
            }
            Caps {
                width: parent.width
                wrapMode: Text.WordWrap
                text: root.unlock
                      ? "окно Mirror на этом компьютере заперто. отпереть — стол снова виден там и слушается его мыши и клавиш"
                      : "такой же код на компьютере? «только сейчас» — пока там открыто окно, «всегда» — до «забыть» в настройках"
                font.pixelSize: 10
            }
            Row {
                visible: !root.unlock
                spacing: 8
                NButton { text: "нет"; onClicked: naomiPairing.answer("denied") }
                NButton { text: "только сейчас"; accent: true; onClicked: naomiPairing.answer("once") }
                NButton { text: "всегда"; onClicked: naomiPairing.answer("always") }
            }
            Row {
                visible: root.unlock
                spacing: 8
                NButton { text: "нет"; onClicked: naomiPairing.answer("denied") }
                NButton { text: "разблокировать"; accent: true; onClicked: naomiPairing.answer("unlock") }
            }
        }
    }
}
