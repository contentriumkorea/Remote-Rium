#pragma once
#include <stdint.h>
/* Public ABI for the two clients. Inputs are borrowed for the duration of a call.
   The caller owns rr_words() uint32_t words per session. Never share them between threads. */
enum {
  RR_LOCAL=1, RR_SHAREE=2, RR_CONNECTED=4, RR_EXPIRED=8, RR_RUNNING=16,
  RR_SELF_ALIAS=32, RR_NO_SELF=64, RR_ADDRESS=128,
  RR_SHOW=1, RR_COMPUTER=2, RR_ONLINE=4, RR_PROBE=8, RR_OPEN=16,
  RR_MOUSE=200, RR_CAPS=57, RR_NONE=255,
  RR_SENT=1, RR_REPEAT=2, RR_DOWN=4
};
uint32_t rr_version(void);
const char *rr_update_channel(void);
uint32_t rr_update_decide(const uint8_t *payload, uint32_t size, const uint8_t *current, uint32_t length);
uint32_t rr_address(const uint8_t *bytes, uint32_t length);
/* flags = 1 for enabled on this node, 8 for a verified peer */
uint32_t rr_authorize(uint64_t self_user, uint64_t peer_user, uint32_t flags);
uint32_t rr_web_request(const uint8_t *request, uint32_t length, const uint8_t *host, uint32_t host_length);
uint32_t rr_web_frame(uint32_t first, uint32_t marker, uint32_t length);
uint32_t rr_size_ok(uint32_t kind, uint32_t size);
// Output packs width in the high half and height in the low half. Zero is invalid.
uint32_t rr_capture_size(uint32_t width, uint32_t height);
uint32_t rr_jpeg(const uint8_t *bytes, uint32_t length);
uint32_t rr_hostname(const char *bytes, uint32_t length);
uint32_t rr_device(const char *os, uint32_t length, uint32_t flags);
uint32_t rr_win_key(uint32_t vk, uint32_t scan, uint32_t extended);
uint32_t rr_hotkey(uint32_t key, uint32_t modifiers);
const char *rr_code(uint32_t key);
uint32_t rr_words(void);
uint32_t rr_begin(uint32_t *state, uint32_t caps);
uint32_t rr_active(const uint32_t *state);
uint32_t rr_caps(uint32_t *state, uint32_t caps);
uint32_t rr_mods(const uint32_t *state);
uint32_t rr_mask(const uint32_t *state);
uint32_t rr_held(const uint32_t *state, uint32_t key);
uint32_t rr_event(uint32_t *state, uint32_t key, uint32_t flags, uint32_t source);
uint32_t rr_release(uint32_t *state);
