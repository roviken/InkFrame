#include "display_manager.h"
#include <stdio.h>
#include <string.h>

static bool valid_id(const char *s) {
    if (!s || !*s || strlen(s) > 80) return false;
    return strspn(s, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-") == strlen(s);
}

bool display_bind(display_manager_t *manager, const panel_binding_t *catalog,
                  size_t count, const char *board_profile) {
    if (!manager) return false;
    manager->active = NULL;
    if (!catalog || !valid_id(board_profile)) return false;
    const panel_binding_t *p = NULL;
    for (size_t i = 0; i < count; ++i) {
        if (!valid_id(catalog[i].profile_id)) return false;
        if (strcmp(catalog[i].profile_id, board_profile)) continue;
        if (p) return false;
        p = &catalog[i];
    }
    if (!p || !p->width || !p->height || !valid_id(p->color_id) ||
        p->color_count < 2 || !valid_id(p->encoding) || !p->encoding_version ||
        !p->max_frame || p->max_frame > INT32_MAX) return false;
    const panel_adapter_t *d = p->adapter;
    if (!d || !valid_id(d->id) || !d->ic || !*d->ic || !d->init ||
        !d->write || !d->refresh || !d->init(p->context)) return false;
    manager->active = p;
    return true;
}

size_t display_capabilities(const display_manager_t *manager, unsigned max_chunk,
                            char *out, size_t capacity) {
    if (!manager || !manager->active || !out || !capacity) return 0;
    const panel_binding_t *p = manager->active;
    if (!max_chunk || max_chunk > 65535 || max_chunk > p->max_frame) return 0;
    int n = snprintf(out, capacity,
        "{\"protocol\":1,\"profile_id\":\"%s\",\"width\":%u,\"height\":%u,"
        "\"color_id\":\"%s\",\"color_count\":%u,\"encoding\":\"%s\","
        "\"encoding_version\":%u,\"adapter_id\":\"%s\",\"max_chunk\":%u,"
        "\"max_frame\":%lu,\"print\":true}",
        p->profile_id, p->width, p->height, p->color_id, p->color_count,
        p->encoding, p->encoding_version, p->adapter->id, max_chunk,
        (unsigned long)p->max_frame);
    return n > 0 && (size_t)n < capacity ? (size_t)n : 0;
}

bool display_present(const display_manager_t *manager, const char *profile_id,
                     const char *encoding, unsigned version,
                     const uint8_t *payload, size_t length) {
    if (!manager || !manager->active || !profile_id || !encoding || !payload || !length)
        return false;
    const panel_binding_t *p = manager->active;
    return !strcmp(p->profile_id, profile_id) && !strcmp(p->encoding, encoding) &&
           p->encoding_version == version && length <= p->max_frame &&
           p->adapter->write(p->context, payload, length) &&
           p->adapter->refresh(p->context);
}
