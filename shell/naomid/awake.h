// naomid — телефон не спит, пока нужен (docs/NAOMID.md, Awake): держит wakelock ядра /sys/power/wake_lock
// с именем «naomid», пока есть хоть одна причина.
//
// Зачем: на spes порт включает автосон Android с загрузки (spes-autosuspend: system_suspend усыпляет ядро, как только
// никто не держит wakelock), а в штатной системе при включённом экране wakelock держит repowerd. Оболочка его
// выключает (install-shell.sh), и без этой службы телефон уснул бы под пальцем — вместе с ssh, сетью по кабелю
// и трансляцией. На Pixel 5 автосна нет: wakelock ядра там ничему не мешает и ничего не меняет.
//
// Причины:
// - от клиентов — Hold(причина, on), пока зовущий на шине; ушёл или упал — служба отпускает сама. Оболочка держит
//   «screen», пока экран включён или AOD (часам AOD нужен живой процессор), и «stream», пока трансляцию смотрят;
// - «boot» — с запуска службы до первого Hold от кого угодно (оболочка доложила состояние экрана) или 120 с:
//   телефон не засыпает посреди загрузки, пока оболочки ещё нет;
// - «always» — пока SleepWhenOff выключен (так по умолчанию): с погасшим экраном телефон тоже не спит, как на Pixel 5
//   (docs/POWER.md, «Решение: сна пока нет»: чат, SSH, таймеры живут всё время). Включить сон — SetSleepWhenOff(true),
//   хранится в /userdata/naomi/state/awake.conf.
// Служба упала — ядро wakelock само не снимает: снимает ExecStopPost службы (install-shell.sh) и сама служба
// при запуске (wake_unlock, потом заново по причинам).
#pragma once

#include "bus_object.h"

#include <QDBusContext>
#include <QDBusServiceWatcher>
#include <QHash>
#include <QSet>
#include <QStringList>
#include <QTimer>

class Awake : public BusObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.naomi.Phone.Awake")
    Q_PROPERTY(bool Held READ held)                  // wakelock держится сейчас
    Q_PROPERTY(QStringList Reasons READ reasons)     // почему: boot, always, screen, stream… (по одной на причину)
    Q_PROPERTY(bool SleepWhenOff READ sleepWhenOff)  // настройка: с погасшим экраном можно спать
    Q_PROPERTY(bool Available READ available)        // в ядре есть /sys/power/wake_lock
    Q_PROPERTY(bool Autosuspend READ autosuspend)    // телефон сам засыпает (профиль: NAOMI_DEV_AUTOSUSPEND=1, spes)

public:
    explicit Awake(QObject *parent = nullptr);
    bool held() const { return prop("Held").toBool(); }
    QStringList reasons() const { return prop("Reasons").toStringList(); }
    bool sleepWhenOff() const { return prop("SleepWhenOff").toBool(); }
    bool available() const { return prop("Available").toBool(); }
    bool autosuspend() const { return prop("Autosuspend").toBool(); }

public slots:
    // держать телефон бодрым по причине reason (on) или отпустить её; держит, пока зовущий на шине
    Q_SCRIPTABLE void Hold(const QString &reason, bool on);
    Q_SCRIPTABLE void SetSleepWhenOff(bool on);

private:
    void apply();
    void endBoot(const char *why);

    QHash<QString, QSet<QString>> m_holders;   // имя на шине → его причины
    QDBusServiceWatcher m_watch;
    QTimer m_bootTimer;
    bool m_boot = true;
};
