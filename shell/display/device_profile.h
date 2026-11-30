// НаомиФон — профиль устройства: что у этого телефона за железо и где оно в sysfs.
// Профиль — файл device/profile-<устройство>.env (KEY=VALUE); install-shell.sh выбирает его по getprop и кладёт в
// /usr/local/lib/naomi/device.env, службы naomi-shell и naomid читают его как EnvironmentFile, shell-prepare — из
// окружения службы. Здесь — чтение тех же переменных в коде.
//
// Переменная не задана — значение Pixel 5 (redfin), под который оболочка писалась: без профиля всё как раньше.
// Задана пустой — у этого телефона такого нет (например, NAOMI_DEV_TOUCH_CMD у spes): код эту часть пропускает.
#pragma once

#include <QByteArray>
#include <QList>
#include <QPair>
#include <QSize>
#include <QString>
#include <QStringList>
#include <QtGlobal>

namespace naomi::device {

inline QString value(const char *name, const char *pixelDefault)
{
    return qEnvironmentVariableIsSet(name) ? qEnvironmentVariable(name) : QString::fromUtf8(pixelDefault);
}

// каталог подсветки панели (brightness, max_brightness)
inline QString backlight() { return value("NAOMI_DEV_BACKLIGHT", "/sys/class/backlight/panel0-backlight"); }
// команды контроллера касаний (Samsung sec_ts: «force_touch_active,1» и т. п.); "" — нет
inline QString touchCommand() { return value("NAOMI_DEV_TOUCH_CMD", "/sys/class/sec/tsp/cmd"); }
// прерывание датчика отпечатка (sysfs_notify на каждое касание пальцем); "" — нет
inline QString fingerIrq() { return value("NAOMI_DEV_FINGER_IRQ", "/sys/devices/platform/soc/soc:fp_fpc1020/irq"); }
// зарядник с порогами charge_start_level / charge_stop_level / bd_temp_dry_run (google_charger); "" — порогов нет
inline QString charger() { return value("NAOMI_DEV_CHARGER", "/sys/devices/platform/soc/soc:google,charger"); }

// вторая ступень AOD — панель в малом питании (DOZE composer): у Pixel 5 есть, касание будит командой sec_ts
// force_touch_active. "" или "0" — нет: у spes composer режим принимает, но fts_ts в нём касаний не отдаёт (30.11.2026)
inline bool aodDeep()
{
    const QString v = value("NAOMI_DEV_AOD_DEEP", "1");
    return !v.isEmpty() && v != QLatin1String("0");
}

// dpi панели, если composer его не отдал
inline qreal dpi()
{
    bool ok = false;
    const qreal v = value("NAOMI_DEV_DPI", "432").toDouble(&ok);
    return ok && v > 1 ? v : 432;
}

// пары «через пробел»: "a:b c:d" → {(a, b), (c, d)}; пустые и кривые пропускаются
inline QList<QPair<QString, QString>> pairs(const char *name, const char *pixelDefault)
{
    QList<QPair<QString, QString>> out;
    const QStringList items = value(name, pixelDefault).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (const QString &item : items) {
        const qsizetype colon = item.indexOf(QLatin1Char(':'));
        if (colon > 0 && colon + 1 < item.size())
            out.append({item.left(colon), item.mid(colon + 1)});
    }
    return out;
}

// режимы панели «частота:id режима composer»; у Pixel 5 id 0 — 60 Гц, id 1 — 90 Гц
inline QList<QPair<QString, QString>> displayModes() { return pairs("NAOMI_DEV_MODES", "60:0 90:1"); }
// уровень kgsl «быстро» (Gpu.HoldFast): 0 — наибольшая частота; у Pixel 5 (SM7250) 1 — 500 из 625 МГц
inline int gpuFastLevel()
{
    bool ok = false;
    const int v = value("NAOMI_DEV_GPU_FAST", "1").toInt(&ok);
    return ok && v >= 0 ? v : 1;
}
// наибольший кадр, который берёт видеокодер, «ШxВ» (кадр стола — альбомный: ширина ≤ Ш, высота ≤ В). У Pixel 5 стол
// для приставки шёл кадром 2400 × 1348, предел — 2560 × 1600; у spes (Venus SM6225) — 1920 × 1088: кадр 1920 × 1122
// кодер не принял (S_FMT — ENOTSUPP, 524; 30.11.2026)
inline QSize encoderMax()
{
    const QStringList wh = value("NAOMI_DEV_ENC_MAX", "2560x1600").split(QLatin1Char('x'));
    bool okW = false, okH = false;
    const int w = wh.value(0).toInt(&okW), h = wh.value(1).toInt(&okH);
    return okW && okH && w >= 1024 && h >= 720 ? QSize(w, h) : QSize(2560, 1600);
}
// HEVC по просьбе зрителя (Want codec): «0» — только H.264, кто бы что ни просил (Hello скажет зрителю, что идёт).
// У spes HEVC 1080p60 сжимается за ~35 мс против ~16 у H.264 (Venus SM6225; 30.11.2026) — на ~19 мс дольше каждый кадр
inline bool encoderHevc() { return value("NAOMI_DEV_HEVC", "1") != QLatin1String("0"); }
// цель битрейта, пока главный зритель смотрит по Wi-Fi, кбит/с; 0 — та же, что по кабелю (у Pixel 5 так и было).
// У spes Wi-Fi до компьютера — ~50 Мбит/с TCP: окно тащат на столе 1080p — поток 38 Мбит/с при цели 60, и картинка
// по Wi-Fi отстаёт на 0,6–1,5 с; цель 20 — 22 Мбит/с, связь 23 мс (30.11.2026)
inline int wifiBitrateKbps() { return qMax(0, value("NAOMI_DEV_WIFI_KBPS", "0").toInt()); }

// пол частоты ядер в режиме стола, «policyN:кГц» (ступени scaling_available_frequencies); "" — не трогать
inline QList<QPair<QString, QString>> cpuFloors()
{
    return pairs("NAOMI_DEV_CPU_FLOORS", "policy0:1363200 policy6:1478400 policy7:1766400");
}

} // namespace naomi::device
