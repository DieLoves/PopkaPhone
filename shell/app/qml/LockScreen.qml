// Экран блокировки — перенос блокировки макета design/mockup (Android 17, Material 3 Expressive) по выбору
// пользователя 30 ноября 2026: часы «Крупные» (две строки цифр 150 dp, Google Sans Flex, primaryFixed), дата,
// значок замка и «Проведите вверх, чтобы разблокировать»; фон — чистый чёрный (AMOLED: обоев нет, выбор
// пользователя), цвета — роли M3 из Theme. Фонарика, камеры, погоды и уведомлений нет: камера под Ubuntu Touch на
// spes не работает, погоду пользователь не взял, уведомлений в системе нет.
// Числа макета (393 × 851 dp) — по высоте экрана: часы сверху на 124 dp, дата — 404 dp, замок — 92 dp от низа.
//
// Разблокировка «Android» (Android 17): палец вверх ведёт ход p (путь — 42 % высоты экрана). Часы и дата уезжают
// вверх на 22 % высоты и гаснут за первую половину хода. Без PIN под ними проявляется оболочка: reveal = p, её
// ShellView растит 0,95 → 1 и поднимает на 5 % высоты (опора — 66 % высоты). Отпустили дальше 40 % или бросили
// быстрее одного пути в секунду — до конца по кривой emphasized decelerate (0.05, 0.7, 0.1, 1) за
// 300 × оставшееся + 120 мс; иначе — назад пружиной M3E spatial (0,8 / 380).
// С PIN (lock.hasPin) оболочка под блокировкой не видна: тот же жест приводит клавиатуру PIN (PinPad) — она
// поднимается на 10 % высоты и проявляется во второй половине хода, доезжает пружиной. Верный PIN — reveal 0 → 1 тем
// же «Android»-переходом за 420 мс, клавиатура гаснет и чуть растёт. Вниз по экрану PIN — обратно к часам.
// Сдвиг против выгорания в AOD (shiftX, shiftY) — у содержимого, как у слоёв главного.
import QtQuick
import Naomi.Ui

Item {
    id: root
    property date now: new Date()
    property var lock: null                  // LockConfig
    property real shiftX: 0
    property real shiftY: 0
    signal unlocked()                        // разблокировали: оболочка снимает блокировку

    // 0 — часы, 1 — увели вверх (без PIN — снято; с PIN — на экране PIN)
    property alias p: sw.value
    property real revealPin: 0               // с PIN: переход к оболочке после верного кода
    property string wrongNote: ""
    readonly property bool pinMode: lock !== null && lock.hasPin
    readonly property real reveal: pinMode ? revealPin : Math.min(1, Math.max(0, p))
    readonly property bool busy: sw.running || tween.running || revealAnim.running || drag.active

    // в начальное положение (блокировка снова включилась)
    function reset() {
        tween.stop(); revealAnim.stop()
        sw.jump(0)
        revealPin = 0
        pad.clear()
        wrongNote = ""
    }
    // показать PIN (или снять блокировку без PIN) — как жест вверх до конца (касание «Настроек» в шторке)
    function ask() { commit(0) }

    function clamp(x) { return Math.max(0, Math.min(1, x)) }
    function prog(x, a, b) { return clamp((x - a) / (b - a)) }

    Spring {
        id: sw
        // M3E spatial: ζ 0,8, k 380 → response 2π/√k
        response: 2 * Math.PI / Math.sqrt(Theme.springSpatial[1])
        damping: Theme.springSpatial[0]
        onSettled: if (!root.pinMode && value >= 1) root.unlocked()
    }
    NumberAnimation {
        id: tween
        target: sw; property: "value"; to: 1
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1]      // emphasized decelerate
        onFinished: root.unlocked()
    }
    NumberAnimation {
        id: revealAnim
        target: root; property: "revealPin"; to: 1; duration: 420
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1]
        onFinished: root.unlocked()
    }
    // жест отпущен: v — путей в секунду вверх
    function commit(v) {
        if (pinMode) {
            sw.velocity = v
            sw.to(1)
        } else {
            sw.jump(sw.value)
            tween.from = sw.value
            tween.duration = 300 * (1 - clamp(sw.value)) + 120
            tween.start()
        }
    }
    function back(v) {
        sw.velocity = v
        sw.to(0)
        pad.clear()
    }

    // чёрный под всем: без PIN гаснет за ходом; с PIN — после верного кода
    Rectangle {
        anchors.fill: parent
        color: Theme.canvas
        opacity: root.pinMode ? 1 - root.revealPin : 1 - root.reveal
    }

    Item {   // часы, дата, подсказка
        id: face
        width: root.width; height: root.height
        y: -root.p * root.height * 0.22
        opacity: 1 - root.prog(root.p, 0, 0.5)
        visible: opacity > 0
        transform: Translate { x: root.shiftX; y: root.shiftY }
        readonly property real k: root.height / 851

        Text {
            id: clock
            width: parent.width
            y: 124 * face.k - 12
            horizontalAlignment: Text.AlignHCenter
            text: Qt.formatTime(root.now, "hh") + "\n" + Qt.formatTime(root.now, "mm")
            font.family: Theme.clock
            font.pixelSize: 150
            font.letterSpacing: -3
            font.variableAxes: ({ "wght": 420, "ROND": 100, "wdth": 100, "opsz": 144 })
            font.features: { "tnum": 1 }
            lineHeightMode: Text.FixedHeight
            lineHeight: 129
            color: Theme.m3PrimaryFixed
        }
        Text {
            width: parent.width
            y: 404 * face.k
            horizontalAlignment: Text.AlignHCenter
            text: {
                const s = root.now.toLocaleDateString(Qt.locale("ru_RU"), "dddd, d MMMM")
                return s.charAt(0).toUpperCase() + s.slice(1)
            }
            font.family: Theme.sans; font.pixelSize: 17; font.weight: Font.Medium
            color: Theme.m3SurfaceInk
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - 92 - height
            text: "lock"
            font.family: "Material Symbols Rounded"; font.pixelSize: 24
            font.variableAxes: ({ "FILL": 1, "wght": 400, "opsz": 24 })
            renderType: Text.NativeRendering
            color: Theme.m3SurfaceInk
        }
        Text {
            x: 84; width: parent.width - 168
            y: parent.height - 52 - height
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "Проведите вверх, чтобы разблокировать"
            font.family: Theme.sans; font.pixelSize: 13
            lineHeightMode: Text.FixedHeight; lineHeight: 18
            color: Theme.m3SurfaceInk
            opacity: 0.9
        }
    }

    // жест по часам: вверх — разблокировать
    DragHandler {
        id: drag
        target: null
        enabled: root.p < 0.5 && !tween.running && !revealAnim.running
        xAxis.enabled: false
        property real y0: 0
        property real s0: 0
        property real vy: 0       // последняя на ходу: к концу жеста Qt её обнуляет
        readonly property real path: root.height * 0.42
        onActiveChanged: {
            if (active) {
                sw.jump(sw.value)
                y0 = centroid.scenePosition.y; s0 = sw.value; vy = 0
                return
            }
            const v = -vy / path
            if (sw.value > 0.4 || v > 1.0) root.commit(Math.max(v, 0))
            else root.back(v)
        }
        onTranslationChanged: if (active) {
            vy = centroid.velocity.y
            sw.value = root.clamp(s0 + (y0 - centroid.scenePosition.y) / path)
        }
    }

    // PIN: поднимается во второй половине хода
    Item {
        id: bouncer
        visible: root.pinMode && opacity > 0
        width: root.width; height: root.height
        y: (1 - root.clamp(root.p)) * root.height * 0.10
        opacity: root.prog(root.p, 0.5, 1) * (1 - root.revealPin)
        scale: 1 + 0.06 * root.revealPin

        PinPad {
            id: pad
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - height - 64
            width: implicitWidth + 40
            length: root.lock ? root.lock.pinLength : 0
            accepting: root.lock === null || root.lock.waitLeft === 0
            note: root.lock && root.lock.waitLeft > 0 ? "Подождите " + root.lock.waitLeft + " с" : root.wrongNote
            onEntered: (pin) => {
                if (root.lock.check(pin)) {
                    root.wrongNote = ""
                    revealAnim.from = root.revealPin
                    revealAnim.start()
                } else {
                    root.wrongNote = root.lock.waitLeft > 0 ? "" : "Неверный PIN-код"
                    pad.shake()
                }
            }
        }
        // вниз по экрану PIN — обратно к часам (касания клавиш остаются клавишам: жест — после порога)
        DragHandler {
            target: null
            enabled: root.pinMode && root.p >= 0.5 && !revealAnim.running
            xAxis.enabled: false
            property real y0: 0
            property real vy: 0
            readonly property real path: root.height * 0.42
            onActiveChanged: {
                if (active) { sw.jump(sw.value); y0 = centroid.scenePosition.y; vy = 0; return }
                const v = -vy / path
                if (sw.value < 0.6 || v < -1.0) root.back(Math.min(v, 0))
                else { sw.velocity = v; sw.to(1) }
            }
            onTranslationChanged: if (active) {
                vy = centroid.velocity.y
                sw.value = root.clamp(1 - (centroid.scenePosition.y - y0) / path)
            }
        }
    }
}
