// НаомиФон — сопряжение окна Mirror с телефоном (спека B6, docs/STREAM.md, «Сопряжение»). Компьютер без ключа просит
// доступ по кабелю (10.77.0.1) или ADB (127.0.0.1), порт 8479, строки JSON:
//   окно → {"pair": 1, "name": имя компьютера, "key": "ssh-ed25519 …"} — свой ключ SSH;
//   телефон → {"host": "ssh-ed25519 …"} — ключ хоста SSH телефона (окно кладёт его в свой known_hosts);
//   телефон → {"access": "once" | "always" | "denied" | "timeout" | "busy"} — что решили на телефоне.
// Код сверки — 6 цифр из SHA-256 (ключ окна ‖ ключ хоста): телефон и окно считают его сами, подмена ключа посередине
// даёт разные коды. На телефоне — лист «Пустить компьютер?» (PairSheet.qml): «Только сейчас», «Всегда», «Нет».
// Ключ — строкой в ~/.ssh/authorized_keys (его sshd уже читает), с пометкой naomi-mirror; чужие строки не трогаются.
// Ключ даёт только трансляцию: restrict,port-forwarding,permitopen="127.0.0.1:8478",command="/bin/false" (restrict
// команды не запрещает — их заменяет command). «Только сейчас» — ещё
// expiry-time на 10 мин: окно продлевает его, пока открыто (Lease трансляции раз в 2 мин), закрыли — «забыть», и ключ
// удалён; окно пропало — sshd перестанет пускать сам. «Всегда» — список в настройках (computers), там же «забыть».
// Блокировка окна (спека C9): окно заперли (Lock трансляции → lockKey) — строка ключа только к этому порту
// (permitopen="127.0.0.1:8479", пометка naomi-mirror:<вид>-locked:имя): sshd к трансляции его не пустит, даже если
// окно убили и открыли снова. Отпереть — по тому же ключу через ssh -W 127.0.0.1:8479:
//   окно → {"unlock": 1, "key", "pin"} — PIN телефона, проверяет LockConfig (то же ожидание после ошибок);
//   окно → {"unlock": 1, "key", "name", "ask": 1} — лист на телефоне «Разблокировать окно?» (PairSheet);
//   телефон → {"unlock": "ok" | "wrong" | "wait" | "nopin" | "denied" | "timeout" | "busy", "left": секунд ожидания}.
// «Только сейчас», пока заперто, окно продлевает здесь же: {"lease": 1 | 0, "key"}.
#pragma once

#include <QByteArray>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QJsonObject;

class QTcpServer;
class QTcpSocket;

class MirrorPairing : public QObject
{
    Q_OBJECT
    // запрос, что ждёт ответа на телефоне: {kind: "pair" | "unlock", name, code} — пусто, если нет
    Q_PROPERTY(QVariantMap request READ request NOTIFY requestChanged)
    // компьютеры с доступом «всегда» и запертые: [{name, fingerprint, always, locked}]
    Q_PROPERTY(QVariantList computers READ computers NOTIFY computersChanged)
    // PIN телефона (LockConfig оболочки): им отпирают окно
    Q_PROPERTY(QObject *lock READ lock WRITE setLock)
public:
    explicit MirrorPairing(QObject *parent = nullptr);

    QVariantMap request() const;
    QVariantList computers() const;
    QObject *lock() const { return m_lock; }
    void setLock(QObject *lock) { m_lock = lock; }
    bool anyLocked() const;

    Q_INVOKABLE void answer(const QString &access);   // "once", "always", "denied"; на «Разблокировать?» — "unlock"
    Q_INVOKABLE void forget(const QString &fingerprint);

public slots:
    // окно Mirror (Lease трансляции): продлить временный доступ (renew) или забыть его сразу (окно закрыли)
    void lease(bool renew, const QString &fingerprint);
    // окно заперли (Lock трансляции): ключ — только к разблокировке. Ключа нет среди наших (ключ разработчика) —
    // заперто только окно
    void lockKey(const QString &fingerprint);

signals:
    void requestChanged();
    void computersChanged();
    void lockedChanged(bool any);   // заперто ли хоть одно окно (трансляция не пускает путь ADB)

private:
    struct Entry {
        QString fingerprint;
        QByteArray key;       // "ssh-ed25519 BASE64"
        QString name;
        bool always = false;
        qint64 expires = 0;   // «только сейчас»: до какого времени (мс с эпохи)
        bool locked = false;  // окно заперли: ключ — только к разблокировке
    };

    void onConnection();
    void onLine(QTcpSocket *socket);
    void onUnlock(QTcpSocket *socket, const QJsonObject &m, const QByteArray &key, const QByteArray &blob);
    void finish(const QString &access);
    void unlockKey(const QString &fingerprint);
    void changedLocks();
    void load();
    bool save();
    void prune();
    static QString fingerprintOf(const QByteArray &blob);

    QTcpServer *m_server;
    QByteArray m_hostKey;              // "ssh-ed25519 BASE64" — ключ хоста SSH телефона
    QList<Entry> m_entries;            // наши строки authorized_keys
    QStringList m_foreign;             // чужие строки — как были
    QPointer<QTcpSocket> m_pending;    // окно, что ждёт ответа
    Entry m_asking;
    bool m_askUnlock = false;          // что спрашивают: «пустить?» или «разблокировать окно?»
    QString m_code;
    QObject *m_lock = nullptr;         // LockConfig (QML)
    QTimer m_timeout;
    QTimer m_prune;
};
