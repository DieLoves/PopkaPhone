#include "gpu.h"
#include "device_profile.h"

#include <QFile>
#include <QLoggingCategory>

#include <algorithm>

Q_LOGGING_CATEGORY(lcGpu, "naomid.gpu")

namespace {

const char kDir[] = "/sys/class/kgsl/kgsl-3d0/";
// уровни kgsl (gpu_available_frequencies): у SM7250 0 — 625 МГц, 1 — 500, 2 — 400, 3 — 275; у spes (Adreno 610) 0 — 1114,8,
// 1 — 1025, 2 — 785, 3 — 600, 4 — 465, 5 — 320. Уровень «быстро» — из профиля устройства (NAOMI_DEV_GPU_FAST)

// частота уровня, МГц — для журнала; не прочесть — номер уровня
QString levelName(int level)
{
    QFile f(QStringLiteral("/sys/class/kgsl/kgsl-3d0/gpu_available_frequencies"));
    const QList<QByteArray> hz = f.open(QIODevice::ReadOnly) ? f.readAll().simplified().split(' ') : QList<QByteArray>();
    bool ok = false;
    const qint64 v = level >= 0 && level < hz.size() ? hz.at(level).toLongLong(&ok) : 0;
    return ok ? QStringLiteral("%1 МГц").arg(v / 1000000) : QStringLiteral("уровня %1").arg(level);
}

int readInt(const char *name)
{
    QFile f(QString::fromLatin1(kDir) + QLatin1String(name));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    bool ok = false;
    const int v = f.readAll().trimmed().toInt(&ok);
    return ok ? v : -1;
}

} // namespace

Gpu::Gpu(QObject *parent)
    : BusObject("/org/naomi/Phone/Gpu", "org.naomi.Phone.Gpu", parent)
{
    set("Fast", false);
    // «свой» уровень — не то, что стоит сейчас (служба могла упасть, держа границу), а самый низкий
    const int levels = readInt("num_pwrlevels");
    m_lowest = levels > 0 ? levels - 1 : -1;
    m_watch.setConnection(bus());
    m_watch.setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(&m_watch, &QDBusServiceWatcher::serviceUnregistered, this, [this](const QString &who) {
        m_watch.removeWatchedService(who);
        if (m_holders.remove(who)) {
            qCInfo(lcGpu, "видеочип: %s ушёл с шины — отпускаю", qPrintable(who));
            apply();
        }
    });
    apply();
}

void Gpu::HoldFast(bool on)
{
    const QString who = calledFromDBus() ? message().service() : QStringLiteral("naomid");
    if (on) {
        m_holders.insert(who);
        if (calledFromDBus() && !m_watch.watchedServices().contains(who))
            m_watch.addWatchedService(who);
    } else {
        m_holders.remove(who);
        m_watch.removeWatchedService(who);
    }
    apply();
}

void Gpu::holdTop(bool on)
{
    if (on == m_top)
        return;
    m_top = on;
    apply();
}

void Gpu::apply()
{
    const bool fast = m_top || !m_holders.isEmpty();
    if (m_lowest < 0)
        return;
    const int level = m_top ? 0 : fast ? std::min(naomi::device::gpuFastLevel(), m_lowest) : m_lowest;
    QFile f(QString::fromLatin1(kDir) + QLatin1String("min_pwrlevel"));
    if (!f.open(QIODevice::WriteOnly) || f.write(QByteArray::number(level)) < 0) {
        qCWarning(lcGpu, "видеочип: min_pwrlevel %d не записан: %s", level, qPrintable(f.errorString()));
        return;
    }
    if (fast != prop("Fast").toBool() || m_top != m_topSet)
        qCInfo(lcGpu, "видеочип: не ниже %s%s", qPrintable(levelName(level)), m_top || fast ? "" : " (свой наименьший)");
    m_topSet = m_top;
    set("Fast", fast);
}
