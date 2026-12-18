#pragma once
#include "panel_driver.h"

typedef struct {
    const panel_binding_t *active;
} display_manager_t;

// The board selects its local binding. Never bind on a remote command.
bool display_bind(display_manager_t *manager, const panel_binding_t *catalog,
                  size_t count, const char *board_profile);
// Returns the message length, or 0 on failure. Only transmit a nonzero result.
size_t display_capabilities(const display_manager_t *manager, unsigned max_chunk,
                            char *out, size_t capacity);
// Called only after the transport verifies packet completeness and checksum.
bool display_present(const display_manager_t *manager, const char *profile_id,
                     const char *encoding, unsigned version,
                     const uint8_t *payload, size_t length);
