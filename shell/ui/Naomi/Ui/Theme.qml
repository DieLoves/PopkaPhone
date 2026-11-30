// НаомиФон — дизайн: палитра и типографика НаомиОС (docs/DESIGN.md там) на телефоне.
// Фон — чистый чёрный (экран AMOLED: чёрная точка не светится), янтарь, подписи капсом с разрядкой.
// Шрифты — Google (мягкие, скруглённые; SIL OFL, ставит tools/naomi fonts, docs/UI.md «Шрифты»).
// Размеры — в dp (логические точки Qt, 393 × 851).
pragma Singleton
import QtQuick

QtObject {
    readonly property color canvas: "#000000"     // фон всех экранов и панелей
    readonly property color surface: "#161614"
    readonly property color surfaceHigh: "#1b1b18"
    readonly property color text: "#ece9e3"
    readonly property color muted: "#a9a49a"
    readonly property color dim: "#7d786e"
    readonly property color amber: "#d8b25a"
    readonly property color amberEdge: Qt.rgba(216 / 255, 178 / 255, 90 / 255, 0.36)
    readonly property color amberFaint: Qt.rgba(216 / 255, 178 / 255, 90 / 255, 0.12)
    readonly property color teal: "#63b6b0"
    readonly property color bad: "#d9705f"
    readonly property color good: "#7fc98f"

    // Material 3, тёмная схема TonalSpot («Спокойная») от цвета-источника #3d4a86 (обои «Ночь» макета) — выбор
    // пользователя в макете design/mockup, 30 ноября 2026. Роли посчитаны настоящей Material Color Utilities 0.3.0
    // (Apache 2.0; та же, что грузит макет: Theme.compute('#3d4a86', true, 'tonalSpot')). Фон экранов остаётся
    // чистым чёрным (canvas): AMOLED. Имена ролей — m3 + роль; «on…» Material здесь — …Ink (свойство «onPrimary» QML
    // принял бы за обработчик сигнала, docs/UI.md «Грабли Qt»). Блокировка, шторка, виджеты главного — на этих ролях;
    // другая палитра — поменять только этот список (утилита настройки — потом)
    readonly property color m3Primary: "#b9c3ff"
    readonly property color m3PrimaryInk: "#202c61"            // onPrimary
    readonly property color m3PrimaryContainer: "#384379"
    readonly property color m3PrimaryContainerInk: "#dde1ff"   // onPrimaryContainer
    readonly property color m3PrimaryFixed: "#dde1ff"
    readonly property color m3PrimaryFixedInk: "#08164b"       // onPrimaryFixed
    readonly property color m3Secondary: "#c3c5dd"
    readonly property color m3SecondaryContainer: "#424659"
    readonly property color m3SecondaryContainerInk: "#dfe1f9"
    readonly property color m3Tertiary: "#e5bad9"
    readonly property color m3TertiaryContainer: "#5c3c56"
    readonly property color m3TertiaryContainerInk: "#ffd7f3"
    readonly property color m3Error: "#ffb4ab"
    readonly property color m3ErrorContainer: "#93000a"
    readonly property color m3Surface: "#121318"
    readonly property color m3SurfaceInk: "#e3e1e9"            // onSurface
    readonly property color m3SurfaceVariantInk: "#c6c5d0"     // onSurfaceVariant
    readonly property color m3ContainerLowest: "#0d0e13"
    readonly property color m3ContainerLow: "#1b1b21"
    readonly property color m3Container: "#1f1f25"
    readonly property color m3ContainerHigh: "#292a2f"
    readonly property color m3ContainerHighest: "#34343a"
    readonly property color m3Outline: "#90909a"
    readonly property color m3OutlineVariant: "#45464f"
    // пружины Material 3 Expressive (выбор в макете): затухание ζ и жёсткость k, масса 1 (docs/UI.md «Движение»)
    readonly property var springSpatialFast: [0.6, 800]
    readonly property var springSpatial: [0.8, 380]
    readonly property var springEffects: [1, 1600]

    readonly property string sans: "Google Sans"        // текст и подписи: с кириллицей, насыщенность 400–700
    readonly property string clock: "Google Sans Flex"   // цифры часов: скругление (ROND) и любая насыщенность; кириллицы нет
    readonly property string mono: "Ubuntu Sans Mono"    // цифры столбиком: HUD

    readonly property int margin: 22          // поля экрана
    // полоса выреза камеры сверху (136 пикселей = 49,5 точки): строки состояния в ней нет — пустая; окна
    // программ, «Настройки» и шторка начинаются под ней (окно чата — от края: лента идёт под полосу)
    readonly property int statusBarHeight: 50

    // состояние сотовой сети (naomiPhone.cell.state, служба naomid) — словом
    function cellLabel(state) {
        return ({ nosim: "нет sim", searching: "поиск", unregistered: "нет сети", denied: "отказ сети",
                  off: "модем выкл", unknown: "неизвестно" })[state] ?? state
    }

    // столбики силы сигнала (Bars.level) по 0…100: 0 — ни одного, дальше по четверти
    function signalLevel(strength) { return strength <= 0 ? 0 : Math.min(4, 1 + Math.floor(strength / 25)) }
    // Wi-Fi одним словом (naomiPhone.wifi)
    function wifiLabel(wifi) {
        return !wifi.enabled ? "выкл" : wifi.state === "connected" ? "подключено"
             : wifi.state === "connecting" ? "подключаюсь" : "нет сети"
    }

    // куда идёт звук (naomiPhone.audio.output) — словом
    function outputLabel(output) {
        return ({ speaker: "динамик", earpiece: "разговорный", headphones: "наушники", bluetooth: "bluetooth",
                  usb: "usb", desk: "монитор" })[output] ?? "звук"
    }
    // вид устройства Bluetooth по значку BlueZ
    function deviceKind(icon) {
        return ({ "audio-headset": "гарнитура", "audio-headphones": "наушники", "audio-card": "колонка",
                  phone: "телефон", computer: "компьютер", "input-keyboard": "клавиатура", "input-mouse": "мышь",
                  "input-gaming": "геймпад", "input-tablet": "планшет", printer: "принтер",
                  "camera-video": "камера", "camera-photo": "камера" })[icon] ?? ""
    }

    // движение: открыть быстрее, чем закрыть; кривые без «пружинного» отскока
    readonly property int openMs: 240
    readonly property int closeMs: 200
    readonly property int easing: Easing.OutCubic
}
