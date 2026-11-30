// PIN-код блокировки (решение пользователя, 30 ноября 2026: блокировка — свайп вверх и PIN). Один на оболочку
// (ShellView: lockConf) — его спрашивает экран блокировки и меняет «Настройки» → Блокировка. Хранится в
// ~/.config/naomi/lock.ini: соль, MD5(соль + PIN) и длина (по длине экран сверяет сам, без кнопки «ОК» — как
// автоподтверждение PIN Android). Это защита от чужого пальца, а не от того, у кого есть ssh: MD5 и четыре цифры
// перебираются мгновенно, а sudo на телефоне без пароля.
// Ошибки: после 5 неверных подряд — ждать 30 с (каждые следующие 5 — снова 30 с); верный — счёт заново.
import QtQuick
import QtCore

QtObject {
    id: root
    readonly property bool hasPin: conf.pinHash !== ""
    readonly property int pinLength: conf.pinLength
    property int failures: 0
    property double waitUntil: 0            // мс эпохи; до тех пор PIN не принимается
    property double nowMs: Date.now()
    readonly property int waitLeft: Math.max(0, Math.ceil((waitUntil - nowMs) / 1000))

    property Settings conf: Settings {
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/naomi/lock.ini"
        category: "lock"
        property string pinHash: ""
        property string pinSalt: ""
        property int pinLength: 0
    }
    property Timer tick: Timer {
        interval: 500; repeat: true
        running: root.waitUntil > root.nowMs
        onTriggered: root.nowMs = Date.now()
    }

    function hash(salt, pin) { return Qt.md5("naomi-lock:" + salt + ":" + pin) }

    // true — верный; ждёт (waitLeft > 0) — false, не считая попыткой
    function check(pin) {
        nowMs = Date.now()
        if (!hasPin) return true
        if (waitLeft > 0) return false
        if (hash(conf.pinSalt, pin) === conf.pinHash) { failures = 0; return true }
        failures++
        if (failures % 5 === 0) { waitUntil = Date.now() + 30000; nowMs = Date.now() }
        return false
    }
    function setPin(pin) {
        const salt = Qt.md5(String(Math.random()) + Date.now()).slice(0, 16)
        conf.pinSalt = salt
        conf.pinHash = hash(salt, pin)
        conf.pinLength = pin.length
        conf.sync()
        failures = 0
    }
    function clearPin() {
        conf.pinHash = ""
        conf.pinSalt = ""
        conf.pinLength = 0
        conf.sync()
    }
}
