#include "mirror_pairing.h"

#include <algorithm>

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QHostAddress>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QMetaObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTcpServer>
#include <QTcpSocket>

Q_LOGGING_CATEGORY(lcPair, "naomi.pairing")

namespace {
constexpr quint16 kPort = 8479;
constexpr qint64 kLeaseMs = 10 * 60 * 1000;   // «только сейчас»: окно продлевает раз в 2 мин, пропало — 10 мин
constexpr int kAskMs = 2 * 60 * 1000;          // ответа на телефоне нет 2 мин — отказ
constexpr qint64 kMaxLine = 16 * 1024;
// только проброс к трансляции: restrict — без pty, пробросов и прочего, но команды он не запрещает (проверено: `ssh
// … id` по такому ключу выполнялся) — command="/bin/false" вместо любой команды; -W окна (проброс) идёт мимо команды
const QByteArray kOptions = R"(restrict,port-forwarding,permitopen="127.0.0.1:8478",command="/bin/false")";
// окно заперто (спека C9): только к разблокировке — этот же порт сопряжения
const QByteArray kOptionsLocked = R"(restrict,port-forwarding,permitopen="127.0.0.1:8479",command="/bin/false")";
const QString kMark = QStringLiteral("naomi-mirror:");

QString keysPath() { return QDir::homePath() + QStringLiteral("/.ssh/authorized_keys"); }

// "ssh-ed25519 BASE64 …" → двоичный ключ (строка "ssh-ed25519" и 32 байта); не он — пусто
QByteArray ed25519Blob(const QByteArray &line)
{
    const QList<QByteArray> parts = line.trimmed().split(' ');
    if (parts.size() < 2 || parts[0] != "ssh-ed25519")
        return {};
    const QByteArray blob = QByteArray::fromBase64(parts[1], QByteArray::AbortOnBase64DecodingErrors);
    static const QByteArray head = QByteArray::fromHex("0000000b") + "ssh-ed25519" + QByteArray::fromHex("00000020");
    return blob.size() == head.size() + 32 && blob.startsWith(head) ? blob : QByteArray();
}

// имя компьютера — для листа и списка: буквы, цифры, пробел и - _ . (не больше 40)
QString cleanName(const QString &name)
{
    QString out;
    for (const QChar c : name) {
        if (c.isLetterOrNumber() || c == u' ' || c == u'-' || c == u'_' || c == u'.')
            out += c;
        if (out.size() >= 40)
            break;
    }
    out = out.simplified();
    return out.isEmpty() ? QStringLiteral("компьютер") : out;
}

bool localOnly(const QHostAddress &address)   // кабель (сеть телефона на usb0) или ADB (проброс на 127.0.0.1)
{
    bool ok = false;
    const quint32 v4 = address.toIPv4Address(&ok);
    return ok && (v4 == QHostAddress(QStringLiteral("10.77.0.1")).toIPv4Address() || v4 == 0x7f000001);
}
}

MirrorPairing::MirrorPairing(QObject *parent)
    : QObject(parent)
    , m_server(new QTcpServer(this))
{
    QFile host(QStringLiteral("/etc/ssh/ssh_host_ed25519_key.pub"));
    if (host.open(QIODevice::ReadOnly)) {
        const QList<QByteArray> parts = host.readAll().trimmed().split(' ');
        if (parts.size() >= 2 && !ed25519Blob(parts[0] + ' ' + parts[1]).isEmpty())
            m_hostKey = parts[0] + ' ' + parts[1];
    }
    if (m_hostKey.isEmpty())
        qCWarning(lcPair, "ключа хоста SSH ed25519 нет — сопряжение выключено");

    load();
    prune();
    if (!m_entries.isEmpty())
        save();   // свои строки — с нынешними ограничениями (записанные раньше могли быть без command=)

    m_timeout.setSingleShot(true);
    m_timeout.setInterval(kAskMs);
    connect(&m_timeout, &QTimer::timeout, this, [this] { finish(QStringLiteral("timeout")); });
    m_prune.setInterval(30 * 1000);
    connect(&m_prune, &QTimer::timeout, this, &MirrorPairing::prune);
    m_prune.start();

    if (m_hostKey.isEmpty())
        return;
    connect(m_server, &QTcpServer::newConnection, this, &MirrorPairing::onConnection);
    if (!m_server->listen(QHostAddress::Any, kPort))
        qCWarning(lcPair, "порт %u: %s — сопряжение выключено", kPort, qPrintable(m_server->errorString()));
}

QVariantMap MirrorPairing::request() const
{
    if (!m_pending)
        return {};
    return {{QStringLiteral("kind"), m_askUnlock ? QStringLiteral("unlock") : QStringLiteral("pair")},
            {QStringLiteral("name"), m_asking.name}, {QStringLiteral("code"), m_code}};
}

QVariantList MirrorPairing::computers() const
{
    QVariantList list;
    for (const Entry &e : m_entries)
        if (e.always || e.locked)
            list.append(QVariantMap{{QStringLiteral("name"), e.name}, {QStringLiteral("fingerprint"), e.fingerprint},
                                    {QStringLiteral("always"), e.always}, {QStringLiteral("locked"), e.locked}});
    return list;
}

bool MirrorPairing::anyLocked() const
{
    return std::any_of(m_entries.begin(), m_entries.end(), [](const Entry &e) { return e.locked; });
}

void MirrorPairing::changedLocks()
{
    emit computersChanged();
    emit lockedChanged(anyLocked());
}

QString MirrorPairing::fingerprintOf(const QByteArray &blob)
{
    // как у ssh-keygen -l: SHA256: и base64 без «=»
    QByteArray b64 = QCryptographicHash::hash(blob, QCryptographicHash::Sha256).toBase64();
    while (b64.endsWith('='))
        b64.chop(1);
    return QStringLiteral("SHA256:") + QString::fromLatin1(b64);
}

void MirrorPairing::onConnection()
{
    while (QTcpSocket *socket = m_server->nextPendingConnection()) {
        if (!localOnly(socket->localAddress())) {   // по Wi-Fi не сопрягаемся: нужен провод
            qCInfo(lcPair, "сопряжение не по кабелю (%s) — закрыто", qPrintable(socket->peerAddress().toString()));
            socket->abort();
            socket->deleteLater();
            continue;
        }
        connect(socket, &QTcpSocket::readyRead, this, [this, socket] { onLine(socket); });
        connect(socket, &QTcpSocket::disconnected, this, [this, socket] {
            if (socket == m_pending) {   // окно ушло, не дождавшись, — лист убрать
                qCInfo(lcPair, "компьютер «%s» отключился, не дождавшись ответа", qPrintable(m_asking.name));
                m_pending = nullptr;
                m_timeout.stop();
                emit requestChanged();
            }
            socket->deleteLater();
        });
        QTimer::singleShot(10 * 1000, socket, [this, socket] {   // молчит — закрыть
            if (socket != m_pending)
                socket->abort();
        });
    }
}

void MirrorPairing::onLine(QTcpSocket *socket)
{
    if (!socket->canReadLine()) {
        if (socket->bytesAvailable() > kMaxLine)
            socket->abort();
        return;
    }
    const QJsonObject m = QJsonDocument::fromJson(socket->readLine(kMaxLine)).object();
    const QByteArray key = m.value(QStringLiteral("key")).toString().toLatin1();
    const QByteArray blob = ed25519Blob(key);
    if (blob.isEmpty()) {
        socket->abort();
        return;
    }
    if (m.value(QStringLiteral("unlock")).toInt() == 1) {
        onUnlock(socket, m, key, blob);
        return;
    }
    if (m.contains(QStringLiteral("lease"))) {   // запертое окно продлевает «только сейчас» (или его закрыли)
        lease(m.value(QStringLiteral("lease")).toInt() == 1, fingerprintOf(blob));
        socket->disconnectFromHost();
        return;
    }
    if (m.value(QStringLiteral("pair")).toInt() != 1) {
        socket->abort();
        return;
    }
    auto reply = [socket](const QJsonObject &o) {
        socket->write(QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n');
    };
    if (m_pending) {   // на телефоне уже спрашивают про другой компьютер
        reply({{QStringLiteral("access"), QStringLiteral("busy")}});
        socket->disconnectFromHost();
        return;
    }
    m_asking = Entry{fingerprintOf(blob), key.split(' ').mid(0, 2).join(' '),
                     cleanName(m.value(QStringLiteral("name")).toString()), false, 0, false};
    m_askUnlock = false;
    const QByteArray hash = QCryptographicHash::hash(blob + ed25519Blob(m_hostKey), QCryptographicHash::Sha256);
    const quint32 v = (quint32(quint8(hash[0])) << 24 | quint32(quint8(hash[1])) << 16 | quint32(quint8(hash[2])) << 8
                       | quint32(quint8(hash[3]))) % 1000000;
    m_code = QStringLiteral("%1 %2").arg(v / 1000, 3, 10, QLatin1Char('0')).arg(v % 1000, 3, 10, QLatin1Char('0'));
    m_pending = socket;
    reply({{QStringLiteral("host"), QString::fromLatin1(m_hostKey)}});
    m_timeout.start();
    qCInfo(lcPair, "компьютер «%s» просит доступ (%s), код %s", qPrintable(m_asking.name),
           qPrintable(m_asking.fingerprint), qPrintable(m_code));
    emit requestChanged();
}

// Отпереть окно (спека C9): PIN телефона — сразу ответ; «спросить на телефоне» — лист, ответ — когда решат
void MirrorPairing::onUnlock(QTcpSocket *socket, const QJsonObject &m, const QByteArray &key, const QByteArray &blob)
{
    const QString fingerprint = fingerprintOf(blob);
    auto reply = [socket](const QString &result, int left = 0) {
        QJsonObject o{{QStringLiteral("unlock"), result}};
        if (left > 0)
            o.insert(QStringLiteral("left"), left);
        socket->write(QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n');
        socket->disconnectFromHost();
    };
    const auto it = std::find_if(m_entries.cbegin(), m_entries.cend(),
                                 [&](const Entry &e) { return e.fingerprint == fingerprint; });
    if (m.value(QStringLiteral("ask")).toInt() == 1) {
        if (m_pending) {
            reply(QStringLiteral("busy"));
            return;
        }
        m_asking = it != m_entries.cend() ? *it
                                          : Entry{fingerprint, key.split(' ').mid(0, 2).join(' '),
                                                  cleanName(m.value(QStringLiteral("name")).toString()), false, 0, false};
        m_askUnlock = true;
        m_code.clear();
        m_pending = socket;
        m_timeout.start();
        qCInfo(lcPair, "компьютер «%s» просит разблокировать окно", qPrintable(m_asking.name));
        emit requestChanged();
        return;
    }
    if (!m_lock || !m_lock->property("hasPin").toBool()) {
        reply(QStringLiteral("nopin"));
        return;
    }
    m_lock->setProperty("nowMs", double(QDateTime::currentMSecsSinceEpoch()));
    int left = m_lock->property("waitLeft").toInt();
    if (left > 0) {
        reply(QStringLiteral("wait"), left);
        return;
    }
    QVariant ok;
    QMetaObject::invokeMethod(m_lock, "check", Q_RETURN_ARG(QVariant, ok),
                              Q_ARG(QVariant, m.value(QStringLiteral("pin")).toString().left(16)));
    if (ok.toBool()) {
        qCInfo(lcPair, "окно %s отперто PIN-кодом", qPrintable(fingerprint));
        unlockKey(fingerprint);
        reply(QStringLiteral("ok"));
        return;
    }
    left = m_lock->property("waitLeft").toInt();
    qCInfo(lcPair, "окно %s: неверный PIN%s", qPrintable(fingerprint), left > 0 ? " — ждать" : "");
    reply(left > 0 ? QStringLiteral("wait") : QStringLiteral("wrong"), left);
}

void MirrorPairing::answer(const QString &access)
{
    if (!m_pending)
        return;
    if (m_askUnlock)
        finish(access == QLatin1String("unlock") ? access : QStringLiteral("denied"));
    else
        finish(access == QLatin1String("once") || access == QLatin1String("always") ? access : QStringLiteral("denied"));
}

void MirrorPairing::finish(const QString &access)
{
    QTcpSocket *socket = m_pending;
    m_pending = nullptr;
    m_timeout.stop();
    if (!socket)
        return;
    if (m_askUnlock) {   // «Разблокировать окно?»: unlock, denied, timeout
        const QString result = access == QLatin1String("unlock") ? QStringLiteral("ok") : access;
        if (result == QLatin1String("ok"))
            unlockKey(m_asking.fingerprint);
        qCInfo(lcPair, "окно компьютера «%s»: разблокировать — %s", qPrintable(m_asking.name), qPrintable(result));
        socket->write(QJsonDocument(QJsonObject{{QStringLiteral("unlock"), result}}).toJson(QJsonDocument::Compact) + '\n');
        socket->disconnectFromHost();
        emit requestChanged();
        return;
    }
    QString result = access;
    if (access == QLatin1String("once") || access == QLatin1String("always")) {
        Entry e = m_asking;
        e.always = access == QLatin1String("always");
        e.expires = e.always ? 0 : QDateTime::currentMSecsSinceEpoch() + kLeaseMs;
        m_entries.removeIf([&](const Entry &o) { return o.fingerprint == e.fingerprint; });
        m_entries.append(e);
        if (!save())
            result = QStringLiteral("denied");   // не записалось — пускать нечем
        emit computersChanged();
    }
    qCInfo(lcPair, "компьютер «%s»: %s", qPrintable(m_asking.name), qPrintable(result));
    socket->write(QJsonDocument(QJsonObject{{QStringLiteral("access"), result}}).toJson(QJsonDocument::Compact) + '\n');
    socket->disconnectFromHost();
    emit requestChanged();
}

void MirrorPairing::forget(const QString &fingerprint)
{
    const qsizetype before = m_entries.size();
    m_entries.removeIf([&](const Entry &e) { return e.fingerprint == fingerprint; });
    if (m_entries.size() == before)
        return;
    qCInfo(lcPair, "компьютер %s забыт", qPrintable(fingerprint));
    save();
    changedLocks();
}

void MirrorPairing::lockKey(const QString &fingerprint)
{
    for (Entry &e : m_entries) {
        if (e.fingerprint != fingerprint)
            continue;
        if (!e.locked) {
            e.locked = true;
            save();
            qCInfo(lcPair, "окно компьютера «%s» заперто — ключ только к разблокировке", qPrintable(e.name));
            changedLocks();
        }
        return;
    }
    qCInfo(lcPair, "окно заперто, ключ %s не наш (разработчика?) — запирается только окно",
           qPrintable(fingerprint.isEmpty() ? QStringLiteral("—") : fingerprint));
}

void MirrorPairing::unlockKey(const QString &fingerprint)
{
    for (Entry &e : m_entries) {
        if (e.fingerprint != fingerprint || !e.locked)
            continue;
        e.locked = false;
        if (!e.always)
            e.expires = QDateTime::currentMSecsSinceEpoch() + kLeaseMs;
        save();
        changedLocks();
        return;
    }
}

void MirrorPairing::lease(bool renew, const QString &fingerprint)
{
    for (qsizetype i = 0; i < m_entries.size(); ++i) {
        Entry &e = m_entries[i];
        if (e.fingerprint != fingerprint || e.always)
            continue;
        if (renew) {
            e.expires = QDateTime::currentMSecsSinceEpoch() + kLeaseMs;
        } else {
            qCInfo(lcPair, "компьютер «%s» закрыл окно — временный доступ удалён", qPrintable(e.name));
            m_entries.removeAt(i);
            save();
            changedLocks();
            return;
        }
        save();
        return;
    }
}

void MirrorPairing::prune()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const qsizetype before = m_entries.size();
    m_entries.removeIf([now](const Entry &e) { return !e.always && e.expires <= now; });
    if (m_entries.size() != before) {
        qCInfo(lcPair, "временный доступ истёк: убрано %lld", static_cast<long long>(before - m_entries.size()));
        save();
        changedLocks();
    }
}

// authorized_keys: наши строки — с пометкой naomi-mirror:once:имя / naomi-mirror:always:имя (окно заперто —
// once-locked / always-locked), прочие — как есть
void MirrorPairing::load()
{
    QFile f(keysPath());
    if (!f.open(QIODevice::ReadOnly))
        return;
    static const QRegularExpression expiry(QStringLiteral(R"re(expiry-time="(\d{12,14})")re"));
    for (const QByteArray &raw : f.readAll().split('\n')) {
        const QString line = QString::fromUtf8(raw).trimmed();
        if (line.isEmpty())
            continue;
        const qsizetype at = line.indexOf(QStringLiteral("ssh-ed25519 "));
        const qsizetype mark = line.indexOf(kMark);
        if (at < 0 || mark < 0 || mark < at) {
            m_foreign.append(line);
            continue;
        }
        const QByteArray key = line.mid(at, mark - at).trimmed().toLatin1();
        const QByteArray blob = ed25519Blob(key);
        const QStringList tag = line.mid(mark + kMark.size()).split(u':');
        if (blob.isEmpty() || tag.size() < 2) {
            m_foreign.append(line);
            continue;
        }
        // вид: once, always; окно заперто — once-locked, always-locked
        Entry e{fingerprintOf(blob), key, cleanName(tag.mid(1).join(u':')), tag[0].startsWith(QLatin1String("always")), 0,
                tag[0].endsWith(QLatin1String("-locked"))};
        if (!e.always) {
            const auto m = expiry.match(line.left(at));
            QString stamp = m.hasMatch() ? m.captured(1) : QString();
            if (stamp.size() == 12)
                stamp += QStringLiteral("00");
            const QDateTime t = QDateTime::fromString(stamp, QStringLiteral("yyyyMMddHHmmss"));
            e.expires = t.isValid() ? t.toMSecsSinceEpoch() : 0;
        }
        m_entries.append(e);
    }
}

bool MirrorPairing::save()
{
    const QString dir = QDir::homePath() + QStringLiteral("/.ssh");
    if (!QDir().mkpath(dir) || !QFile::setPermissions(dir, QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                                              | QFileDevice::ExeOwner)) {
        qCWarning(lcPair, "%s: не создать", qPrintable(dir));
        return false;
    }
    QByteArray out;
    for (const QString &line : m_foreign)
        out += line.toUtf8() + '\n';
    for (const Entry &e : m_entries) {
        QByteArray options = e.locked ? kOptionsLocked : kOptions;
        if (!e.always)   // местное время телефона — так sshd читает expiry-time
            options += ",expiry-time=\"" + QDateTime::fromMSecsSinceEpoch(e.expires).toString(
                                                  QStringLiteral("yyyyMMddHHmmss")).toLatin1() + '"';
        out += options + ' ' + e.key + ' '
             + (kMark + (e.always ? QStringLiteral("always") : QStringLiteral("once"))
                + (e.locked ? QStringLiteral("-locked:") : QStringLiteral(":")) + e.name).toUtf8() + '\n';
    }
    QSaveFile f(keysPath());
    if (!f.open(QIODevice::WriteOnly) || f.write(out) != out.size() || !f.commit()) {
        qCWarning(lcPair, "%s: не записать — %s", qPrintable(keysPath()), qPrintable(f.errorString()));
        return false;
    }
    QFile::setPermissions(keysPath(), QFileDevice::ReadOwner | QFileDevice::WriteOwner);   // sshd: StrictModes
    return true;
}
