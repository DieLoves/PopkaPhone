#include "server_decoration.h"

#include <QWaylandCompositor>

#include <wayland-server-core.h>

// Описание протокола (server-decoration.xml KDE, версия 1) — вручную, без wayland-scanner: два интерфейса, по
// три сообщения. Режимы: 0 — без рамки, 1 — рамка программы, 2 — рамка сервера.
//   менеджер: create(id: new_id org_kde_kwin_server_decoration, surface: wl_surface); событие default_mode(uint)
//   рамка: release() — деструктор, request_mode(uint); событие mode(uint)
extern "C" {
extern const struct wl_interface wl_surface_interface;
}

namespace {

constexpr uint32_t ModeServer = 2;

extern const wl_interface decorationInterface;

const wl_interface *createTypes[] = {&decorationInterface, &wl_surface_interface};
const wl_interface *noTypes[] = {nullptr};

const wl_message managerRequests[] = {{"create", "no", createTypes}};
const wl_message managerEvents[] = {{"default_mode", "u", noTypes}};
const wl_interface managerInterface = {"org_kde_kwin_server_decoration_manager", 1, 1, managerRequests, 1,
                                       managerEvents};

const wl_message decorationRequests[] = {{"release", "", noTypes}, {"request_mode", "u", noTypes}};
const wl_message decorationEvents[] = {{"mode", "u", noTypes}};
const wl_interface decorationInterface = {"org_kde_kwin_server_decoration", 1, 2, decorationRequests, 1,
                                          decorationEvents};

// события — номерами по порядку в описании
constexpr uint32_t ManagerDefaultMode = 0;
constexpr uint32_t DecorationMode = 0;

struct DecorationImpl {
    void (*release)(wl_client *, wl_resource *);
    void (*requestMode)(wl_client *, wl_resource *, uint32_t);
};
const DecorationImpl decorationImpl = {
    [](wl_client *, wl_resource *resource) { wl_resource_destroy(resource); },
    // программа просит свой режим — рамка всё равно стола: отвечаем, какой он (GTK по ответу и решает)
    [](wl_client *, wl_resource *resource, uint32_t) { wl_resource_post_event(resource, DecorationMode, ModeServer); },
};

struct ManagerImpl {
    void (*create)(wl_client *, wl_resource *, uint32_t, wl_resource *);
};
const ManagerImpl managerImpl = {
    [](wl_client *client, wl_resource *manager, uint32_t id, wl_resource *) {
        wl_resource *decoration = wl_resource_create(client, &decorationInterface, wl_resource_get_version(manager), id);
        if (!decoration) {
            wl_client_post_no_memory(client);
            return;
        }
        wl_resource_set_implementation(decoration, &decorationImpl, nullptr, nullptr);
        wl_resource_post_event(decoration, DecorationMode, ModeServer);
    },
};

void bind(wl_client *client, void *, uint32_t version, uint32_t id)
{
    wl_resource *manager = wl_resource_create(client, &managerInterface, int(version), id);
    if (!manager) {
        wl_client_post_no_memory(client);
        return;
    }
    wl_resource_set_implementation(manager, &managerImpl, nullptr, nullptr);
    wl_resource_post_event(manager, ManagerDefaultMode, ModeServer);
}

} // namespace

void ServerDecoration::install(QWaylandCompositor *compositor)
{
    if (compositor && compositor->display())
        wl_global_create(compositor->display(), &managerInterface, 1, nullptr, &bind);
}
