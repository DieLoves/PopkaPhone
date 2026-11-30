// Шторка — перенос шторки макета design/mockup (Android 17, Material 3 Expressive) по выбору пользователя 30 ноября
// 2026: «Две шторки» (Dual Shade Android 17): вниз от правой половины верха — плитки (qs), от левой — уведомления
// (notif). Поверх всего — затемнение surfaceContainerLowest на 96 % (без размытия: размытие на телефоне дорогое,
// docs/UI.md); под шторкой ничего не двигается.
//   qs: сверху время, дата, значки (Wi-Fi, Bluetooth, батарея «% внутри»); ползунки яркости и громкости M3E (M3Slider);
//   плитки 4 колонки × 4 ряда (QsTile: 72 dp, зазор 8; большие — на две колонки); снизу кнопки: HUD, «Настройки»,
//   питание (меню: перезагрузить, выключить). Числа макета: ползунки на 80 и 128 dp, плитки с 184 dp, низ — на
//   18 dp ниже плиток.
//   notif: уведомлений в системе нет — «Нет уведомлений»; над ним — карточка музыки (MediaCard), когда что-то загружено.
// Движение — как в макете: ход p (0 — закрыта, 1 — открыта) ведёт палец (300 dp пути — весь ход; дальше 1 — тянется
// вшестеро туже) и пружина M3E spatial (0,8 / 380) со скоростью пальца; бросок быстрее 1,2 пути в секунду — куда
// бросили, иначе — к ближнему. Содержимое приезжает сверху: −120 dp × (1 − p), проявляется рядами; затемнение — p.
// Касание ниже органов — закрыть; вертикальный жест по шторке — её ход.
// Плитки: касание — включить/выключить; долгое нажатие на Wi-Fi, Bluetooth, трансляцию — их разделы «Настроек»
// (wifiRequested …, оболочка снимает блокировку, если надо).
import QtQuick
import Naomi.Ui

Item {
    id: root
    property bool hudOn
    property date now: new Date()
    signal hudToggled()
    signal wifiRequested()      // долгое нажатие на Wi-Fi — открыть экран Wi-Fi
    signal bluetoothRequested() // то же для Bluetooth
    signal screensRequested()   // долгое нажатие на «трансляцию» — «Экраны»
    signal settingsRequested()  // кнопка «Настройки»
    property string kind: "qs"  // qs — плитки, notif — уведомления
    readonly property bool shown: sp.value > 0.002 || sp.running

    // для ShellView (старый переход «всё уходит из-под шторки») — теперь под шторкой всё стоит
    readonly property real contentDy: 0
    readonly property real contentAlpha: 1
    readonly property real progress: sp.value

    Spring {
        id: sp
        response: 2 * Math.PI / Math.sqrt(Theme.springSpatial[1])
        damping: Theme.springSpatial[0]
        onSettled: if (value <= 0) root.powerMenu = false
    }
    function open() { sp.to(1) }
    function close() { sp.to(0) }
    function hideNow() { sp.jump(0); powerMenu = false }

    readonly property real path: 300
    property real y0: 0
    property real s0: 0
    // жест — и от верха экрана (ShellView: tx — где палец, по нему — какая шторка), и по самой шторке
    function dragBegin(ty, tx) {
        if (sp.value < 0.01 && tx !== undefined) kind = tx < width / 2 ? "notif" : "qs"
        sp.jump(sp.value)
        y0 = ty; s0 = sp.value
    }
    function dragMove(ty) {
        let v = s0 + (ty - y0) / path
        if (v > 1) v = 1 + (v - 1) * 0.15
        sp.value = Math.max(0, v)
    }
    function dragEnd(vy) {
        const vv = vy / path, v = sp.value
        const t = vv > 1.2 ? 1 : vv < -1.2 ? 0 : v >= 0.5 ? 1 : 0
        sp.velocity = vv
        sp.to(t)
    }

    function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1) }
    function clamp(x) { return Math.max(0, Math.min(1, x)) }
    function prog(x, a, b) { return clamp((x - a) / (b - a)) }
    readonly property real s1: clamp(sp.value)
    readonly property real drop: -(1 - sp.value) * 120          // за 1 (перетянули) — ниже места
    readonly property real m: 16                                 // поля
    readonly property real tilesTop: 184
    readonly property real tilesBottom: tilesTop + 4 * 80 - 8
    readonly property real footTop: tilesBottom + 18
    property bool powerMenu: false

    visible: shown

    // затемнение; касание ниже органов — закрыть
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(Theme.m3ContainerLowest.r, Theme.m3ContainerLowest.g, Theme.m3ContainerLowest.b, 0.96)
        opacity: root.s1
        TapHandler {
            onTapped: (point) => {
                const bottom = root.kind === "qs" ? root.footTop + 48 : notif.y + notif.height
                if (point.position.y > bottom + 8) root.close()
            }
        }
    }

    // время, дата, значки
    Item {
        id: head
        width: parent.width; height: 64
        y: -(1 - root.s1) * 24
        opacity: root.prog(root.s1, 0.2, 1)
        Text {
            id: hm
            x: root.m
            anchors.bottom: parent.bottom; anchors.bottomMargin: 8
            text: Qt.formatTime(root.now, "hh:mm")
            font.family: Theme.sans; font.pixelSize: 26
            font.features: { "tnum": 1 }
            color: Theme.m3SurfaceInk
        }
        Text {
            anchors.left: hm.right; anchors.leftMargin: 10
            anchors.baseline: hm.baseline
            text: {
                const s = root.now.toLocaleDateString(Qt.locale("ru_RU"), "ddd, d MMM")
                return s.charAt(0).toUpperCase() + s.slice(1)
            }
            font.family: Theme.sans; font.pixelSize: 14; font.weight: Font.Medium
            color: Theme.m3SurfaceVariantInk
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: root.m
            anchors.bottom: parent.bottom; anchors.bottomMargin: 14
            spacing: 5
            component Sym: Text {
                font.family: "Material Symbols Rounded"; font.pixelSize: 17
                font.variableAxes: ({ "FILL": 1, "wght": 500, "opsz": 20 })
                renderType: Text.NativeRendering
                color: Theme.m3SurfaceInk
                anchors.verticalCenter: parent.verticalCenter
            }
            Sym { visible: naomiPhone.bluetooth.powered; text: "bluetooth" }
            Sym {
                visible: naomiPhone.cell.state === "registered" || naomiPhone.cell.state === "roaming"
                text: ["signal_cellular_0_bar", "signal_cellular_1_bar", "signal_cellular_2_bar", "signal_cellular_3_bar",
                       "signal_cellular_4_bar"][Theme.signalLevel(naomiPhone.cell.strength)]
            }
            Sym {
                visible: naomiPhone.wifi.state === "connected"
                text: ["signal_wifi_0_bar", "network_wifi_1_bar", "network_wifi_2_bar", "network_wifi_3_bar",
                       "signal_wifi_4_bar"][Theme.signalLevel(naomiPhone.wifi.strength)]
            }
            BatteryPill {
                anchors.verticalCenter: parent.verticalCenter
                percent: naomiPhone.battery.percent
                charging: naomiPhone.battery.charging
            }
        }
    }

    // ---------- плитки ----------
    Item {
        id: qs
        anchors.fill: parent
        visible: root.kind === "qs"

        M3Slider {
            x: root.m; width: root.width - 2 * root.m
            y: 80 - 2 + root.drop
            opacity: root.prog(root.s1, 0.1, 0.7)
            icon: naomiPower.autoBrightness ? "brightness_auto" : "light_mode"
            value: naomiPower.brightness
            onMoved: (v) => naomiPower.brightness = v
        }
        M3Slider {
            x: root.m; width: root.width - 2 * root.m
            y: 128 - 2 + root.drop
            opacity: root.prog(root.s1, 0.1, 0.7)
            icon: naomiPhone.audio.muted || naomiPhone.audio.volume === 0 ? "volume_off" : "volume_up"
            value: naomiPhone.audio.volume / 100
            onMoved: (v) => naomiPhone.audio.call("SetVolume", [v * 100])
        }

        Column {
            id: tiles
            x: root.m
            y: root.tilesTop + root.drop
            width: root.width - 2 * root.m
            spacing: 8
            readonly property real cw: (width - 3 * 8) / 4        // колонка
            readonly property real lw: 2 * cw + 8                  // большая плитка
            readonly property var btConnected: naomiPhone.bluetooth.devices.find(d => d.connected)
            readonly property var timeouts: [10, 60, 180, 300, 600, 0]
            function timeoutLabel(s) { return s === 0 ? "Никогда" : s < 60 ? s + " с" : s / 60 + " мин" }

            Row {   // ряд 1: сети
                spacing: 8
                opacity: root.prog(root.s1, 0.2, 1)
                QsTile {
                    large: true; width: tiles.lw
                    icon: "wifi"; iconOff: "wifi_off"; title: "Wi-Fi"
                    sub: naomiPhone.wifi.state === "connected" ? naomiPhone.wifi.ssid : root.cap(Theme.wifiLabel(naomiPhone.wifi))
                    on: naomiPhone.wifi.enabled
                    onClicked: naomiPhone.wifi.call("SetEnabled", [!naomiPhone.wifi.enabled])
                    onHeld: root.wifiRequested()
                }
                QsTile {   // модем: выключен — не ищет сеть и не мешает Wi-Fi
                    large: true; width: tiles.lw
                    icon: "signal_cellular_alt"; iconOff: "signal_cellular_off"; title: "Мобильная сеть"
                    sub: !naomiPhone.cell.enabled ? "Выкл."
                         : naomiPhone.cell.state === "registered" || naomiPhone.cell.state === "roaming"
                           ? naomiPhone.cell.operator || "В сети" : root.cap(Theme.cellLabel(naomiPhone.cell.state))
                    on: naomiPhone.cell.enabled
                    onClicked: naomiPhone.cell.call("SetEnabled", [!naomiPhone.cell.enabled])
                }
            }
            Row {   // ряд 2: Bluetooth, звук, трансляция
                spacing: 8
                opacity: root.prog(root.s1, 0.25, 1)
                QsTile {
                    large: true; width: tiles.lw
                    icon: "bluetooth"; iconOff: "bluetooth_disabled"; title: "Bluetooth"
                    sub: !naomiPhone.bluetooth.powered ? "Выкл." : tiles.btConnected ? tiles.btConnected.name : "Вкл."
                    on: naomiPhone.bluetooth.powered
                    onClicked: naomiPhone.bluetooth.call("SetPowered", [!naomiPhone.bluetooth.powered])
                    onHeld: root.bluetoothRequested()
                }
                QsTile {   // звук: касание — «без звука»
                    width: tiles.cw
                    icon: "volume_up"; iconOff: "volume_off"
                    on: !naomiPhone.audio.muted
                    onClicked: naomiPhone.audio.call("SetMuted", [!naomiPhone.audio.muted])
                }
                QsTile {   // выключатель рабочего стола (docs/STREAM.md); долгое — «Экраны» (docs/SCREENS.md)
                    width: tiles.cw
                    icon: "cast"; iconOff: "cast"
                    on: naomiStream.enabled
                    onClicked: naomiStream.enabled = !naomiStream.enabled
                    onHeld: root.screensRequested()
                }
            }
            Row {   // ряд 3: экран
                spacing: 8
                opacity: root.prog(root.s1, 0.3, 1)
                QsTile {
                    large: true; width: tiles.lw
                    icon: "speed"; title: "Плавность"
                    sub: naomiDisplay.refreshHz.toFixed(0) + " Гц"
                    on: naomiDisplay.refreshHz > 75
                    onClicked: naomiDisplay.setRefresh(on ? 60 : 90)
                }
                QsTile {
                    width: tiles.cw
                    icon: "brightness_auto"; iconOff: "brightness_auto"
                    on: naomiPower.autoBrightness
                    onClicked: naomiPower.autoBrightness = !naomiPower.autoBrightness
                }
                QsTile {   // ширина кадра: 720 — дисплей растягивает на панель; смена — перезапуск оболочки (≈ 2 с)
                    width: tiles.cw
                    icon: "high_quality"; iconOff: "sd"
                    on: naomiDisplay.renderSize.width >= naomiDisplay.panelSize.width
                    onClicked: naomiDisplay.setRenderWidth(on ? 720 : 1080)
                }
            }
            Row {   // ряд 4: гашение, AOD, сон
                spacing: 8
                opacity: root.prog(root.s1, 0.35, 1)
                QsTile {   // шаги 10 с → 1 → 3 → 5 → 10 мин → никогда (как SettingsControls); с AOD — «AOD через»
                    large: true; width: tiles.lw
                    icon: "timer"; iconOff: "timer_off"
                    title: naomiPower.aod ? "AOD через" : "Гасить экран"
                    sub: tiles.timeoutLabel(naomiPower.screenTimeout)
                    on: naomiPower.screenTimeout > 0
                    onClicked: {
                        const t = naomiPower.screenTimeout, steps = tiles.timeouts.filter(s => s > 0)
                        naomiPower.screenTimeout = t === 0 ? steps[0] : steps.find(s => s > t) ?? 0
                    }
                }
                QsTile {   // AOD по кругу: выкл → вкл (с экономией) → без экономии → выкл
                    width: tiles.cw
                    icon: naomiPower.aodDeep ? "mobile_screensaver" : "smartphone"; iconOff: "mobile_off"
                    on: naomiPower.aod
                    onClicked: {
                        if (!naomiPower.aod) { naomiPower.aodDeep = true; naomiPower.aod = true }
                        else if (naomiPower.aodDeep) naomiPower.aodDeep = false
                        else naomiPower.aod = false
                    }
                }
                QsTile {   // сон с погасшим экраном (naomid Awake; только у телефона с автосном — spes)
                    width: tiles.cw
                    visible: naomiPhone.awake.autosuspend
                    icon: "bedtime"; iconOff: "bedtime_off"
                    on: naomiPhone.awake.sleepWhenOff
                    onClicked: naomiPhone.awake.call("SetSleepWhenOff", [!naomiPhone.awake.sleepWhenOff])
                }
            }
        }

        // низ: HUD, «Настройки», питание (меню — перезагрузить, выключить)
        Item {
            x: root.m; width: root.width - 2 * root.m
            y: root.footTop + root.drop
            height: 48
            opacity: root.prog(root.s1, 0.4, 1)
            component RoundBtn: Rectangle {
                id: rb
                property string icon
                property bool primary: false
                signal clicked()
                width: 40; height: 40
                radius: rbTap.pressed ? 12 : 20
                Behavior on radius { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                color: primary ? Theme.m3Primary : Theme.m3ContainerHighest
                Text {
                    anchors.centerIn: parent
                    text: rb.icon
                    font.family: "Material Symbols Rounded"; font.pixelSize: 20
                    font.variableAxes: ({ "FILL": rb.primary ? 1 : 0, "wght": 400, "opsz": 20 })
                    renderType: Text.NativeRendering
                    color: rb.primary ? Theme.m3PrimaryInk : Theme.m3SurfaceInk
                }
                TapHandler { id: rbTap; onTapped: rb.clicked() }
            }
            component Pill: Rectangle {
                id: pl
                property string text
                property bool danger: false
                signal clicked()
                height: 36; width: plText.implicitWidth + 32
                radius: plTap.pressed ? 10 : 18
                Behavior on radius { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                color: danger ? Theme.m3ErrorContainer : Theme.m3ContainerHigh
                Text {
                    id: plText
                    anchors.centerIn: parent
                    text: pl.text
                    font.family: Theme.sans; font.pixelSize: 14; font.weight: Font.Medium
                    color: pl.danger ? "#ffdad6" : Theme.m3SurfaceInk
                }
                TapHandler { id: plTap; onTapped: pl.clicked() }
            }
            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                visible: root.powerMenu
                Pill { text: "Перезагрузить"; onClicked: naomiPhone.system.call("Reboot") }
                Pill { text: "Выключить"; danger: true; onClicked: naomiPhone.system.call("PowerOff") }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                RoundBtn { visible: !root.powerMenu; icon: "developer_mode"; primary: root.hudOn; onClicked: root.hudToggled() }
                RoundBtn { visible: !root.powerMenu; icon: "settings"; onClicked: root.settingsRequested() }
                RoundBtn {
                    icon: root.powerMenu ? "close" : "power_settings_new"
                    primary: !root.powerMenu
                    onClicked: root.powerMenu = !root.powerMenu
                }
            }
        }
        Rectangle {   // ручка шторки
            x: (root.width - 36) / 2
            y: root.footTop + 60 + root.drop
            width: 36; height: 4; radius: 2
            color: Theme.m3SurfaceVariantInk
            opacity: 0.5 * root.prog(root.s1, 0.5, 1)
        }
    }

    // ---------- уведомления ----------
    Item {
        id: notif
        visible: root.kind === "notif"
        x: root.m; width: root.width - 2 * root.m
        y: 72 + root.drop * 1.0
        height: empty.y + empty.height + 24
        opacity: root.prog(root.s1, 0.15, 1)
        MediaCard {   // что играет (naomiMedia, MPRIS) — как плеер шторки Android
            id: player
            width: parent.width
            visible: naomiMedia.available
        }
        Text {
            id: empty
            width: parent.width
            y: player.visible ? player.height + 34 : 24
            horizontalAlignment: Text.AlignHCenter
            text: "Нет уведомлений"
            font.family: Theme.sans; font.pixelSize: 16; font.weight: Font.Medium
            color: Theme.m3SurfaceVariantInk
        }
    }

    // вертикальный жест по всей шторке — её ход (ползунки берут только горизонтальный)
    // (скорость — последняя на ходу: к onActiveChanged(false) Qt её уже обнуляет; путь — по положению пальца)
    DragHandler {
        target: null
        xAxis.enabled: false
        property real vy: 0
        // не отдавать касание тому, что под шторкой (DragHandler блокировки — для Qt «другого типа»)
        grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
        onActiveChanged: active ? root.dragBegin(centroid.scenePosition.y) : root.dragEnd(vy)
        onTranslationChanged: if (active) { vy = centroid.velocity.y; root.dragMove(centroid.scenePosition.y) }
    }
}
