#include "media_players.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDateTime>
#include <QLoggingCategory>

Q_LOGGING_CATEGORY(lcPlayers, "naomi.media")

namespace {
const QString kPrefix = QStringLiteral("org.mpris.MediaPlayer2.");
const QString kPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString kRoot = QStringLiteral("org.mpris.MediaPlayer2");
const QString kPlayer = QStringLiteral("org.mpris.MediaPlayer2.Player");
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");

QDBusConnection bus() { return QDBusConnection::sessionBus(); }

// значение a{sv} из ответа: QDBusArgument → словарь (вложенный Metadata приходит так же)
QVariantMap toMap(const QVariant &v)
{
    if (v.canConvert<QDBusArgument>()) return qdbus_cast<QVariantMap>(v.value<QDBusArgument>());
    return v.toMap();
}
QString joined(const QVariant &v)
{
    if (v.canConvert<QDBusArgument>()) return qdbus_cast<QStringList>(v.value<QDBusArgument>()).join(QStringLiteral(", "));
    if (v.typeId() == QMetaType::QStringList) return v.toStringList().join(QStringLiteral(", "));
    return v.toString();
}
}

MediaPlayers::MediaPlayers(QObject *parent) : QObject(parent)
{
    if (!bus().isConnected()) {
        qCWarning(lcPlayers) << "нет сессионной шины — музыки не будет";
        return;
    }
    bus().connect(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                  QStringLiteral("org.freedesktop.DBus"), QStringLiteral("NameOwnerChanged"), this,
                  SLOT(nameOwnerChanged(QString, QString, QString)));
    // сигналы свойств любого отправителя на пути MPRIS — отправителя различаем по уникальному имени
    bus().connect(QString(), kPath, kProps, QStringLiteral("PropertiesChanged"), this,
                  SLOT(propertiesChanged(QDBusMessage)));
    const QStringList names = bus().interface()->registeredServiceNames().value();
    for (const QString &n : names)
        if (n.startsWith(kPrefix))
            add(n, bus().interface()->serviceOwner(n).value());
}

void MediaPlayers::nameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner)
{
    if (!name.startsWith(kPrefix)) return;
    Q_UNUSED(oldOwner)
    if (newOwner.isEmpty()) {
        qCInfo(lcPlayers) << "проигрыватель ушёл:" << name;
        m_players.remove(name);
        pick();
    } else {
        add(name, newOwner);
    }
}

void MediaPlayers::add(const QString &name, const QString &owner)
{
    qCInfo(lcPlayers) << "проигрыватель:" << name;
    Player &p = m_players[name];
    p.owner = owner;
    p.touched = QDateTime::currentMSecsSinceEpoch();
    for (const QString &iface : {kRoot, kPlayer}) {
        QDBusMessage m = QDBusMessage::createMethodCall(name, kPath, kProps, QStringLiteral("GetAll"));
        m << iface;
        auto *w = new QDBusPendingCallWatcher(bus().asyncCall(m), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, name](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            QDBusPendingReply<QVariantMap> r = *w;
            if (r.isError() || !m_players.contains(name)) return;
            apply(name, r.value());
        });
    }
}

void MediaPlayers::propertiesChanged(const QDBusMessage &msg)
{
    const QList<QVariant> args = msg.arguments();
    if (args.size() < 2) return;
    const QString iface = args.at(0).toString();
    if (iface != kPlayer && iface != kRoot) return;
    for (auto it = m_players.begin(); it != m_players.end(); ++it) {
        if (it->owner == msg.service()) {
            it->touched = QDateTime::currentMSecsSinceEpoch();
            apply(it.key(), toMap(args.at(1)));
            return;
        }
    }
}

void MediaPlayers::apply(const QString &name, const QVariantMap &props)
{
    Player &p = m_players[name];
    if (props.contains(QStringLiteral("Identity"))) p.identity = props.value(QStringLiteral("Identity")).toString();
    if (props.contains(QStringLiteral("PlaybackStatus"))) p.status = props.value(QStringLiteral("PlaybackStatus")).toString();
    if (props.contains(QStringLiteral("CanGoNext"))) p.canNext = props.value(QStringLiteral("CanGoNext")).toBool();
    if (props.contains(QStringLiteral("CanGoPrevious"))) p.canPrevious = props.value(QStringLiteral("CanGoPrevious")).toBool();
    if (props.contains(QStringLiteral("Metadata"))) {
        const QVariantMap md = toMap(props.value(QStringLiteral("Metadata")));
        p.title = md.value(QStringLiteral("xesam:title")).toString();
        p.artist = joined(md.value(QStringLiteral("xesam:artist")));
        p.album = md.value(QStringLiteral("xesam:album")).toString();
    }
    pick();
}

void MediaPlayers::pick()
{
    QString best;
    qint64 bestT = -1;
    bool bestPlaying = false;
    for (auto it = m_players.cbegin(); it != m_players.cend(); ++it) {
        const bool pl = it->status == QLatin1String("Playing");
        if ((pl && !bestPlaying) || (pl == bestPlaying && it->touched > bestT)) {
            best = it.key();
            bestT = it->touched;
            bestPlaying = pl;
        }
    }
    m_current = best;
    emit changed();
}

const MediaPlayers::Player &MediaPlayers::cur() const
{
    static const Player none;
    auto it = m_players.constFind(m_current);
    return it == m_players.cend() ? none : *it;
}

void MediaPlayers::call(const QString &method)
{
    if (m_current.isEmpty()) return;
    bus().asyncCall(QDBusMessage::createMethodCall(m_current, kPath, kPlayer, method));
}

void MediaPlayers::playPause() { call(QStringLiteral("PlayPause")); }
void MediaPlayers::next() { call(QStringLiteral("Next")); }
void MediaPlayers::previous() { call(QStringLiteral("Previous")); }
