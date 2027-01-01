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
typedef struct { int32_t remaining; uint32_t source, last_time; } RRPinch;
/* source 0 resets, 1 native pinch, 2 wheel pinch. Delta is a fraction times 1,000,000. */
int32_t rr_pinch_step(RRPinch *pinch, uint32_t source, int32_t delta, uint32_t now_ms);
const char *rr_update_channel(void);
uint32_t rr_update_delay(uint32_t consecutive_failures);
uint32_t rr_update_percent(uint32_t received, uint32_t expected);
uint32_t rr_update_decide(const uint8_t *payload, uint32_t size, const uint8_t *current, uint32_t length);
uint32_t rr_address(const uint8_t *bytes, uint32_t length);
/* flags = 1 for enabled on this node, 8 for a verified peer */
uint32_t rr_authorize(uint64_t self_user, uint64_t peer_user, uint32_t flags);
/* 0 reject, 1 page, 2 canonical redirect. 3 and 4 request manual start.
   Values >4 are 2 + the validated WebSocket key offset. */
uint32_t rr_web_request(const uint8_t *request, uint32_t length, const uint8_t *host, uint32_t host_length,
                        const uint8_t *dns, uint32_t dns_length);
uint32_t rr_web_shortcut(const uint8_t *request, uint32_t length, const uint8_t *address, uint32_t size,
                         const uint8_t *dns, uint32_t dns_length);
uint32_t rr_web_serve(const uint8_t *request, uint32_t length, const uint8_t *dns, uint32_t dns_length,
                      const uint8_t prefix[32], uint8_t source[46]);
uint32_t rr_web_frame(uint32_t first, uint32_t marker, uint32_t length);
uint32_t rr_size_ok(uint32_t kind, uint32_t size);
// Output packs width in the high half and height in the low half. Zero is invalid.
uint32_t rr_capture_size(uint32_t width, uint32_t height);
uint32_t rr_jpeg(const uint8_t *bytes, uint32_t length);
uint32_t rr_picture(const uint8_t *bytes, uint32_t length);
uint32_t rr_detail_size(uint32_t width, uint32_t height);
typedef struct {
    uint32_t width, height, movement, refined_at, next_row, preview, throttled, slow_at;
    uint32_t codec, burst; /* 3 AVC, 4 HEVC, OR 0x100 when clip support was signalled */
    uint32_t part; /* zero or the next subdivision of an oversized idle band */
    uint32_t followup_at; /* ephemeral opportunity after a small patch */
    uint64_t pending, pending2, pending3; /* oldest first, coordinates only */
    uint64_t clip; /* stable motion rectangle, zero for full frames */
    uint64_t probe; /* possible next movie bounds, local only */
    uint32_t probe_at, samples, last_return, tile, granted;
} RRVideoState;
/* Returns x:y:w:h as four 16-bit fields. Zero means unchanged, UINT64_MAX invalid.
   Pass this result to rr_video_step on the same state before scanning again.
   Without a fresh surface, call rr_video_step with dirty=0 to drain any pending region. */
uint64_t rr_regions(const uint8_t *source, uint32_t bytes, uint32_t pitch, uint32_t w, uint32_t h, uint8_t *shadow, uint32_t capacity, RRVideoState *state);
typedef struct {
    /* mode = 0 idle, 1 JPEG, 2 prefer PNG, 3 idle PNG, 4 preview, 5 video */
    uint32_t x, y, width, height, mode;
} RRVideoPlan;
uint32_t rr_video_step(RRVideoState *state, uint32_t w, uint32_t h, uint64_t dirty, uint32_t now, uint32_t delay, RRVideoPlan *plan);
/* On the next credit, before replacing a retained surface. If 1, call
   rr_video_step with dirty=0 and encode from that surface, without a new capture. */
uint32_t rr_video_followup(RRVideoState *state, uint32_t now, uint32_t delay);
/* Report the encoded length of mode 3 immediately after encoding. Return 1 to send. */
uint32_t rr_video_polish(RRVideoState *state, const RRVideoPlan *plan, uint32_t size);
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
