// Музыка для виджета главного экрана и шторки (в QML — naomiMedia; docs/SHELL.md, «Музыка»): проигрыватели MPRIS
// на сессионной шине пользователя (org.mpris.MediaPlayer2.*). Среди них — mpris-proxy BlueZ: он показывает как
// проигрыватель то, что играет на телефоне или плеере, подключённом по Bluetooth (AVRCP), — виджет управляет и им.
// Текущий проигрыватель — тот, что играет; никто не играет — тот, что последним что-то менял; ушёл с шины — следующий.
// Свойства и метаданные — по сигналу PropertiesChanged (без опроса).
#pragma once

#include <QDBusMessage>
#include <QHash>
#include <QObject>
#include <QVariantMap>

class MediaPlayers : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)      // есть проигрыватель с чем-то загруженным
    Q_PROPERTY(bool playing READ playing NOTIFY changed)
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(QString artist READ artist NOTIFY changed)
    Q_PROPERTY(QString album READ album NOTIFY changed)
    Q_PROPERTY(QString identity READ identity NOTIFY changed)     // имя проигрывателя («Music», «mpris-proxy»…)
    Q_PROPERTY(bool canNext READ canNext NOTIFY changed)
    Q_PROPERTY(bool canPrevious READ canPrevious NOTIFY changed)

public:
    explicit MediaPlayers(QObject *parent = nullptr);

    bool available() const { return !m_current.isEmpty() && !cur().title.isEmpty(); }
    bool playing() const { return cur().status == QLatin1String("Playing"); }
    QString title() const { return cur().title; }
    QString artist() const { return cur().artist; }
    QString album() const { return cur().album; }
    QString identity() const { return cur().identity; }
    bool canNext() const { return cur().canNext; }
    bool canPrevious() const { return cur().canPrevious; }

    Q_INVOKABLE void playPause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();

signals:
    void changed();

private slots:
    void nameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner);
    void propertiesChanged(const QDBusMessage &msg);

private:
    struct Player {
        QString owner;          // уникальное имя на шине (:1.42) — от него приходят сигналы
        QString identity, status, title, artist, album;
        bool canNext = false, canPrevious = false;
        qint64 touched = 0;     // мс: когда последний раз что-то менял
    };
    void add(const QString &name, const QString &owner);
    void apply(const QString &name, const QVariantMap &props);
    void pick();
    void call(const QString &method);
    const Player &cur() const;

    QHash<QString, Player> m_players;   // по имени org.mpris.MediaPlayer2.*
    QString m_current;
};
