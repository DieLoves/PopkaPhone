// «Настройки» → Блокировка: PIN-код экрана блокировки (LockConfig). Задать — дважды новый; сменить и убрать —
// сначала нынешний. Набор — та же клавиатура, что на блокировке (PinPad), листом поверх раздела; «назад» (back())
// закрывает лист. Длина PIN — 4…16 цифр, подтверждение — «ОК» (длину нового экран ещё не знает).
import QtQuick
import Naomi.Ui

Item {
    id: root
    property bool active
    property bool inUse
    property var lock: null                  // LockConfig
    signal backRequested()

    // лист набора: "" — нет; old — нынешний (дальше then: change, remove); new; repeat
    property string flow: ""
    property string then: ""
    property string first: ""
    property string wrongNote: ""
    property string done: ""                 // строка после успеха

    function start(what) {
        done = ""; wrongNote = ""; first = ""
        then = what
        flow = lock.hasPin ? "old" : "new"
        pad.clear()
    }
    function back() {
        if (flow === "") return false
        flow = ""
        pad.clear()
        return true
    }
    onActiveChanged: if (!active) back()

    function entered(pin) {
        if (flow === "old") {
            if (!lock.check(pin)) {
                wrongNote = lock.waitLeft > 0 ? "" : "Неверный PIN-код"
                pad.shake()
                return
            }
            wrongNote = ""
            if (then === "remove") { lock.clearPin(); flow = ""; done = "PIN-код убран"; return }
            flow = "new"
        } else if (flow === "new") {
            first = pin
            wrongNote = ""
            flow = "repeat"
        } else if (flow === "repeat") {
            if (pin !== first) {
                wrongNote = "Не совпадает — ещё раз"
                first = ""
                flow = "new"
                pad.shake()
                return
            }
            lock.setPin(pin)
            flow = ""
            done = "PIN-код задан"
        }
        pad.clear()
    }

    Rectangle { anchors.fill: parent; color: Theme.canvas }

    Column {
        x: Theme.margin
        y: Theme.statusBarHeight + 34
        width: root.width - 2 * Theme.margin
        spacing: 16
        visible: root.flow === ""
        Caps {
            text: "‹ настройки"
            font.pixelSize: 10
            TapHandler { margin: 12; onTapped: root.backRequested() }
        }
        Caps { text: "блокировка"; color: Theme.amber; font.pixelSize: 12 }
        Caps {
            width: parent.width
            wrapMode: Text.WordWrap
            text: root.lock && root.lock.hasPin
                  ? "экран блокировки: свайп вверх и pin-код (" + root.lock.pinLength + " цифр)"
                  : "экран блокировки: свайп вверх, pin-кода нет"
            color: Theme.text
            font.pixelSize: 10
        }
        Grid {
            width: parent.width
            columns: 2
            columnSpacing: 8; rowSpacing: 8
            NToggle {
                width: (parent.width - 8) / 2
                label: root.lock && root.lock.hasPin ? "сменить pin" : "задать pin"
                value: ""
                on: root.lock !== null && root.lock.hasPin
                onClicked: root.start("change")
            }
            NToggle {
                width: (parent.width - 8) / 2
                visible: root.lock !== null && root.lock.hasPin
                label: "убрать pin"
                value: ""
                onClicked: root.start("remove")
            }
        }
        Caps { text: root.done; color: Theme.good; font.pixelSize: 10; visible: text !== "" }
    }

    // лист набора
    Item {
        anchors.fill: parent
        visible: root.flow !== ""
        Caps {
            x: Theme.margin; y: Theme.statusBarHeight + 34
            text: "‹ отмена"
            font.pixelSize: 10
            TapHandler { margin: 12; onTapped: root.back() }
        }
        PinPad {
            id: pad
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - height - 64
            width: implicitWidth + 40
            title: root.flow === "old" ? "Нынешний PIN-код" : root.flow === "new" ? "Новый PIN-код" : "Повторите PIN-код"
            length: root.flow === "old" && root.lock ? root.lock.pinLength : 0
            accepting: root.lock === null || root.flow !== "old" || root.lock.waitLeft === 0
            note: root.lock && root.flow === "old" && root.lock.waitLeft > 0 ? "Подождите " + root.lock.waitLeft + " с"
                  : root.wrongNote !== "" ? root.wrongNote : root.flow === "new" ? "От 4 до 16 цифр, затем ↵" : ""
            noteColor: root.wrongNote !== "" || (root.lock && root.lock.waitLeft > 0) ? Theme.m3Error : Theme.m3SurfaceVariantInk
            onEntered: (pin) => root.entered(pin)
        }
    }
}
