// НаомиФон — «рамку окна рисует сервер» для программ GTK3 (docs/APPS.md, «Окна на столе»): протокол KDE
// org_kde_kwin_server_decoration_manager. GTK3 на Wayland рисует себе заголовок и тень (client-side decorations), если
// сервер не сказал, что рамка — его; xdg-decoration (zxdg_decoration_manager_v1) GTK3 не знает — только этот протокол.
// У LibreOffice над его меню был свой заголовок GTK под полосой окна стола — два заголовка. Стол объявляет «рамка —
// сервера» по умолчанию и на каждую просьбу отвечает тем же: полосу окну рисует стол (GameWindow), GTK — нет.
// Chromium (VS Code, Claude) этого протокола не знает — их окон это не касается.
#pragma once

class QWaylandCompositor;

namespace ServerDecoration {
void install(QWaylandCompositor *compositor);
}
