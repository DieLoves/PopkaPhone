#include "usb_disc.h"

#include <QFile>
#include <QLoggingCategory>

Q_LOGGING_CATEGORY(lcDisc, "naomi.usbdisc")

namespace {
const QString kDir = QStringLiteral("/run/spes-usb");
}

UsbDisc::UsbDisc(QObject *parent)
    : QObject(parent)
{
    // раз в секунду: файл крошечный, служба обновляет его тоже раз в секунду (только когда сменилось)
    m_timer.setInterval(1000);
    connect(&m_timer, &QTimer::timeout, this, &UsbDisc::poll);
    m_timer.start();
    poll();
}

void UsbDisc::poll()
{
    QFile f(kDir + QStringLiteral("/state"));
    const bool available = f.open(QIODevice::ReadOnly);
    bool cable = false;
    QString disc = QStringLiteral("off");
    if (available) {
        for (const QByteArray &line : f.readAll().split('\n')) {
            if (line.startsWith("disc="))
                disc = QString::fromLatin1(line.mid(5)).trimmed();
            else if (line.startsWith("cable="))
                cable = line.mid(6).trimmed() == "configured";
        }
    }
    QFile req(kDir + QStringLiteral("/disc"));
    const bool wanted = req.open(QIODevice::ReadOnly) && req.readAll().trimmed() == "1" && disc != QLatin1String("on");
    const bool pluggedNow = cable && !m_cable && m_available;
    if (available == m_available && cable == m_cable && disc == m_disc && wanted == m_wanted)
        return;
    if (disc != m_disc)
        qCInfo(lcDisc, "диск с Mirror: %s", qPrintable(disc));
    m_available = available;
    m_cable = cable;
    m_disc = disc;
    m_wanted = wanted;
    emit changed();
    if (pluggedNow)
        emit plugged();
}

void UsbDisc::set(bool on)
{
    QFile f(kDir + QStringLiteral("/disc"));
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate) || f.write(on ? "1\n" : "0\n") != 2) {
        qCWarning(lcDisc, "%s: не записать — %s", qPrintable(f.fileName()), qPrintable(f.errorString()));
        return;
    }
    qCInfo(lcDisc, "диск с Mirror: просьба %s", on ? "включить" : "выключить");
    f.close();
    poll();
}
