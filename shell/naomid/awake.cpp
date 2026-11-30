#include "awake.h"

#include <QDBusConnectionInterface>
#include <QDBusError>
#include <QFile>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSettings>

#include <algorithm>

Q_LOGGING_CATEGORY(lcAwake, "naomid.awake")

namespace {

// wakelock ядра (CONFIG_PM_WAKELOCKS): имя в wake_lock — источник пробуждения держится, в wake_unlock — отпущен.
// Пока он держится, system_suspend Android не может усыпить ядро (запись wakeup_count не проходит) — проверено на
// spes 29 ноября 2026 (docs/local/spes-stage-3-checks.md: wakelock-и spes-mic-test, spes-usbtest — suspend_stats 0 → 0)
const char kLock[] = "/sys/power/wake_lock";
const char kUnlock[] = "/sys/power/wake_unlock";
const char kName[] = "naomid";
const char kStore[] = "/userdata/naomi/state/awake.conf";
const int kBootMs = 120000;

bool writeSys(const char *path, const char *value)
{
    QFile f(QString::fromLatin1(path));
    if (f.open(QIODevice::WriteOnly) && f.write(value) == qint64(qstrlen(value)))
        return true;
    return false;
}

} // namespace

Awake::Awake(QObject *parent)
    : BusObject("/org/naomi/Phone/Awake", "org.naomi.Phone.Awake", parent)
{
    const bool available = QFile::exists(QLatin1String(kLock));
    set("Available", available);
    // без автосна (Pixel 5) телефон не засыпает и без wakelock — выключатель «сон» стола там ни к чему
    set("Autosuspend", qEnvironmentVariable("NAOMI_DEV_AUTOSUSPEND") == QLatin1String("1"));
    set("Held", false);
    set("Reasons", QStringList());
    set("SleepWhenOff", QSettings(QLatin1String(kStore), QSettings::IniFormat).value("sleepWhenOff", false).toBool());
    if (!available)
        qCWarning(lcAwake, "в ядре нет %s — держать телефон бодрым нечем", kLock);
    else
        writeSys(kUnlock, kName);   // служба могла упасть, держа (ядро само не снимает); нет такого — ошибка, не важно

    m_watch.setConnection(bus());
    m_watch.setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(&m_watch, &QDBusServiceWatcher::serviceUnregistered, this, [this](const QString &who) {
        m_watch.removeWatchedService(who);
        if (m_holders.remove(who)) {
            qCInfo(lcAwake, "%s ушёл с шины — его причины отпущены", qPrintable(who));
            apply();
        }
    });
    m_bootTimer.setSingleShot(true);
    m_bootTimer.setInterval(kBootMs);
    connect(&m_bootTimer, &QTimer::timeout, this, [this] { endBoot("за 120 с никто не доложил"); });
    m_bootTimer.start();
    apply();
}

void Awake::Hold(const QString &reason, bool on)
{
    if (!calledFromDBus())
        return;
    static const QRegularExpression valid(QStringLiteral("^[a-z][a-z0-9_-]{0,31}$"));
    if (!valid.match(reason).hasMatch()) {
        sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("причина — латиница, цифры, «-» и «_», до 32 знаков"));
        return;
    }
    const QString who = message().service();
    QSet<QString> &mine = m_holders[who];
    if (on) {
        mine.insert(reason);
        if (!m_watch.watchedServices().contains(who))
            m_watch.addWatchedService(who);
    } else {
        mine.remove(reason);
        if (mine.isEmpty()) {
            m_holders.remove(who);
            m_watch.removeWatchedService(who);
        }
    }
    if (m_boot)
        endBoot("клиент доложил своё");
    apply();
}

void Awake::SetSleepWhenOff(bool on)
{
    QSettings(QLatin1String(kStore), QSettings::IniFormat).setValue("sleepWhenOff", on);
    set("SleepWhenOff", on);
    qCInfo(lcAwake, "с погасшим экраном: %s", on ? "можно спать" : "не спать");
    apply();
}

void Awake::endBoot(const char *why)
{
    if (!m_boot)
        return;
    m_boot = false;
    m_bootTimer.stop();
    qCInfo(lcAwake, "загрузка: отпускаю (%s)", why);
    apply();
}

void Awake::apply()
{
    QSet<QString> all;
    for (const QSet<QString> &r : std::as_const(m_holders))
        all.unite(r);
    if (m_boot)
        all.insert(QStringLiteral("boot"));
    if (!sleepWhenOff())
        all.insert(QStringLiteral("always"));
    QStringList list(all.cbegin(), all.cend());
    std::sort(list.begin(), list.end());
    set("Reasons", list);

    const bool want = !list.isEmpty() && available();
    if (want == held())
        return;
    if (!writeSys(want ? kLock : kUnlock, kName)) {
        qCWarning(lcAwake, "%s ← %s не записать", want ? kLock : kUnlock, kName);
        return;
    }
    set("Held", want);
    qCInfo(lcAwake, "%s", want ? qPrintable(QStringLiteral("держу: ") + list.join(QStringLiteral(", ")))
                               : "отпустила: телефон может спать");
}
