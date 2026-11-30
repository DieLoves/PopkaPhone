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
#pragma once

#include <QByteArray>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QTcpServer;
class QTcpSocket;

class MirrorPairing : public QObject
{
    Q_OBJECT
    // запрос, что ждёт ответа на телефоне: {name, code} — пусто, если нет
    Q_PROPERTY(QVariantMap request READ request NOTIFY requestChanged)
    // компьютеры с доступом «всегда»: [{name, fingerprint}]
    Q_PROPERTY(QVariantList computers READ computers NOTIFY computersChanged)
public:
    explicit MirrorPairing(QObject *parent = nullptr);

    QVariantMap request() const;
    QVariantList computers() const;

    Q_INVOKABLE void answer(const QString &access);   // "once", "always", "denied"
    Q_INVOKABLE void forget(const QString &fingerprint);

public slots:
    // окно Mirror (Lease трансляции): продлить временный доступ (renew) или забыть его сразу (окно закрыли)
    void lease(bool renew, const QString &fingerprint);

signals:
    void requestChanged();
    void computersChanged();

private:
    struct Entry {
        QString fingerprint;
        QByteArray key;       // "ssh-ed25519 BASE64"
        QString name;
        bool always = false;
        qint64 expires = 0;   // «только сейчас»: до какого времени (мс с эпохи)
    };

    void onConnection();
    void onLine(QTcpSocket *socket);
    void finish(const QString &access);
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
    QString m_code;
    QTimer m_timeout;
    QTimer m_prune;
};
