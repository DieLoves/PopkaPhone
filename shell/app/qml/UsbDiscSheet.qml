// «Компьютер · диск с NaomiPhone Mirror» — выбор режима USB при подключении кабеля (спека C10; usb_disc.h), как
// «Передача файлов» в Android. Кабель вставили в компьютер, а окно Mirror с него за 4 с не подключилось, — лист снизу:
// «только сеть» или «диск с Mirror» (компьютер увидит CD-привод с окном и предложит его запустить). Телефон заблокирован
// — плашка вверху: выбрать — после разблокировки. Кабель вынули, диск вставлен или минута прошла — листа нет.
import QtQuick
import Naomi.Ui

Item {
    id: root
    property bool locked: false
    property bool offer: false
    visible: offer && naomiUsbDisc.cable && naomiUsbDisc.disc !== "on"

    Connections {
        target: naomiUsbDisc
        function onPlugged() { ask.restart() }
    }
    Timer {   // окно Mirror подключается само — тогда и спрашивать не о чем
        id: ask
        interval: 4000
        onTriggered: {
            const mirror = naomiStream.viewers.some(v => v === "windows" || v === "linux" || v === "mac")
            if (naomiUsbDisc.cable && naomiUsbDisc.disc !== "on" && !mirror) {
                root.offer = true
                giveUp.restart()
            }
        }
    }
    Timer { id: giveUp; interval: 60000; onTriggered: root.offer = false }

    Rectangle {   // заблокирован: плашка вверху, без кнопок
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
            text: "подключено к компьютеру · разблокируйте — диск с naomiphone mirror"
            color: Theme.amber
            font.pixelSize: 10
        }
    }

    MouseArea {   // разблокирован: лист снизу, касания под ним не проходят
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
                text: "подключено к компьютеру · usb"
                color: Theme.amber
                font.pixelSize: 10
            }
            Caps {
                width: parent.width
                wrapMode: Text.WordWrap
                text: naomiUsbDisc.disc === "noiso"
                      ? "образа диска на телефоне нет — tools/naomi mirror-disc"
                      : naomiUsbDisc.wanted
                        ? "вставляю диск… сеть кабеля моргнёт на пару секунд"
                        : "на компьютере появится диск naomiphone mirror — окно трансляции стола, запустить с него, без установки. кабель вынут — диска нет"
                font.pixelSize: 10
            }
            Row {
                spacing: 8
                NButton { text: "только сеть"; onClicked: root.offer = false }
                NButton {
                    text: "диск с mirror"
                    accent: true
                    enabled: !naomiUsbDisc.wanted
                    onClicked: naomiUsbDisc.set(true)
                }
            }
        }
    }
}
