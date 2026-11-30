// НаомиФон — «диск с NaomiPhone Mirror» на кабеле (спека C10): как режим USB «Передача файлов» в Android, только
// компьютер видит CD-привод только для чтения с portable .exe окна и autorun.inf — Windows предлагает «Запустить
// NaomiPhone Mirror». Привод в гаджет добавляет служба кабеля (root, port/xiaomi-spes/.../spes-usbnet) по просьбе:
// оболочка пишет 1 или 0 в /run/spes-usb/disc, служба отвечает в /run/spes-usb/state (disc=on|off|noiso,
// cable=<состояние USB>). Кабель вынули — служба сама сбрасывает просьбу. Нет /run/spes-usb (другой телефон) —
// available = false.
#pragma once

#include <QObject>
#include <QString>
#include <QTimer>

class UsbDisc : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)   // служба кабеля это умеет
    Q_PROPERTY(bool cable READ cable NOTIFY changed)           // кабель в компьютере (USB configured)
    Q_PROPERTY(QString disc READ disc NOTIFY changed)          // "on", "off", "noiso" (образа на телефоне нет)
    Q_PROPERTY(bool wanted READ wanted NOTIFY changed)         // просьба включить ещё выполняется
public:
    explicit UsbDisc(QObject *parent = nullptr);

    bool available() const { return m_available; }
    bool cable() const { return m_cable; }
    QString disc() const { return m_disc; }
    bool wanted() const { return m_wanted; }

    Q_INVOKABLE void set(bool on);

signals:
    void changed();
    void plugged();   // кабель только что вставили в компьютер

private:
    void poll();

    QTimer m_timer;
    bool m_available = false;
    bool m_cable = false;
    bool m_wanted = false;
    QString m_disc = QStringLiteral("off");
};
