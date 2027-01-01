//! Remote Rium. Shared at an explicit FFI boundary by the AppKit and WebView2 clients.
//! No network, allocation, filesystem, global state or hooks. All input is session-local.
#![cfg_attr(not(test), no_std)]
#![deny(unsafe_op_in_unsafe_fn)]
use core::{ffi::c_char, ptr, slice};
mod update;
mod browser;
mod video;

#[cfg(not(test))]
#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    // This library has no allocator or system runtime. Abort on an internal invariant failure.
    #[cfg(target_arch = "x86_64")]
    unsafe {
        core::arch::asm!("ud2", options(noreturn, nostack))
    }
    #[cfg(target_arch = "aarch64")]
    unsafe {
        core::arch::asm!("brk #0", options(noreturn, nostack))
    }
}

const LOCAL: u32 = 1;
const SHAREE: u32 = 2;
const CONNECTED: u32 = 4;
const EXPIRED: u32 = 8;
const RUNNING: u32 = 16;
const SELF_ALIAS: u32 = 32;
const NO_SELF: u32 = 64;
const ADDRESS: u32 = 128;
const SHOW: u32 = 1;
const COMPUTER: u32 = 2;
const ONLINE: u32 = 4;
const PROBE: u32 = 8;
const OPEN: u32 = 16;
const MOUSE: usize = 200;
const SLOTS: usize = MOUSE + 5;
const NONE: u32 = 255;
const SENT: u32 = 1;
const REPEAT: u32 = 2;
const DOWN: u32 = 4;

#[unsafe(no_mangle)]
pub extern "C" fn rr_version() -> u32 {
    13
}

// Pinch magnification, in millionths. Each session owns its own remainder.
// A physical gesture provides start/end markers. Synthesized wheel pinches
// have no such phases and go idle after a short gap. No timer sends input.
#[repr(C)]
#[derive(Default)]
pub struct Pinch {
    remaining: i32,
    source: u32,
    last_time: u32,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_pinch_step(p: *mut Pinch, source: u32, delta: i32, now: u32) -> i32 {
    const STEP: i32 = 80_000;
    let Some(state) = (unsafe {p.as_mut()}) else { return 0; };
    if !matches!(source, 1 | 2) {
        *state = Pinch::default();
        return 0;
    }
    if state.source != source || (source == 2 && now.wrapping_sub(state.last_time) > 220) ||
       (delta != 0 && state.remaining.signum() != delta.signum()) {
        state.remaining = 0;
    }
    if delta == 0 { return 0; }
    let bound = if source == 1 {3 * STEP} else {STEP};
    let total = state.remaining.saturating_add(delta.clamp(-bound, bound));
    state.source = source;
    state.last_time = now;
    state.remaining = total % STEP;
    (total / STEP).clamp(-3, 3)
}

// Family codes describe individual device addresses, never advertised subnet routes.
// Validation of address membership, interface and Tailscale identity happens in the native layer.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_address(p: *const u8, n: u32) -> u32 {
    if p.is_null() || (n != 4 && n != 16) {
        return 0;
    }
    let b = unsafe { slice::from_raw_parts(p, n as usize) };
    match b {
        [100, 64..=127, _, _] if b != [100, 100, 100, 100] => 4,
        [
            0xfd,
            0x7a,
            0x11,
            0x5c,
            0xa1,
            0xe0,
            0,
            0,
            0,
            0,
            0,
            0,
            _,
            _,
            _,
            _,
        ] if b[12..] != [0, 0, 0, 0] && b[12..] != [0, 0, 0, 0x53] => 6,
        _ => 0,
    }
}

// The local switch applies to this installation's Tailscale identity.
// Source, destination and current peer identity are checked by the native layer.
// Only the enabled + verified pair is recognized. Old grant bits are invalid.
#[unsafe(no_mangle)]
pub extern "C" fn rr_authorize(owner: u64, other: u64, flags: u32) -> u32 {
    u32::from(flags == 9 && owner != 0 && other != 0)
}

// RR v2. The fixed 8 byte header precedes any allocation.
#[unsafe(no_mangle)]
pub extern "C" fn rr_size_ok(kind: u32, n: u32) -> u32 {
    u32::from(match kind {
        1 | 2 => (1..=256).contains(&n), // probe / connect, target stable ID
        3..=7 | 10 | 11 | 12 => n == 0, // ready, denied, busy, unavailable, accepted, ack, idle, close
        8 => (32..=4_194_304).contains(&n), // legacy JPEG or negotiated image rectangle
        9 => (2..=65_536).contains(&n), // bounded input batch
        13 => (4..=49_152).contains(&n) && n % 4 == 0, // 48 kHz, signed stereo PCM
        _ => false,
    })
}

// Keep the existing 4 MiB / 4,194,304-pixel protocol. Limit the longer
// edge to 2560, the shorter to 1600, preserving orientation and never upscaling.
#[unsafe(no_mangle)]
pub extern "C" fn rr_capture_size(width: u32, height: u32) -> u32 {
    let (long, short) = (width.max(height), width.min(height));
    if short < 2 || long > 65_535 {
        return 0;
    }
    let (w, h) = if long <= 2560 && short <= 1600 {
        (long, short)
    } else if long * 1600 >= short * 2560 {
        (2560, (short * 2560 + long / 2) / long)
    } else {
        ((long * 1600 + short / 2) / short, 1600)
    };
    if h < 2 {
        0
    } else if width >= height {
        (w << 16) | h
    } else {
        (h << 16) | w
    }
}

// Constrain decoded size before handing untrusted frames to the platform image decoder.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_jpeg(p: *const u8, n: u32) -> u32 {
    if p.is_null() || rr_size_ok(8, n) == 0 {
        return 0;
    }
    let a = unsafe { slice::from_raw_parts(p, n as usize) };
    u32::from(jpeg_size(a).is_some_and(|(w,h)| w <= 4096 && h <= 4096 && w * h <= 4_194_304))
}

fn jpeg_size(a: &[u8]) -> Option<(u32,u32)> {
    if a.len() < 32 { return None; }
    if a[0] != 255 || a[1] != 216 || a[a.len() - 2] != 255 || a[a.len() - 1] != 217 {
        return None;
    }
    let mut i = 2;
    while i + 10 < a.len() && i < 65_536 {
        if a[i] != 255 {
            return None;
        }
        let marker = a[i + 1];
        if marker == 255 {
            i += 1;
            continue;
        }
        let count = u16::from_be_bytes([a[i + 2], a[i + 3]]) as usize;
        if count < 2 || i + 2 + count > a.len() {
            return None;
        }
        if matches!(marker, 0xc0..=0xc2) {
            if count < 8 || a[i + 4] != 8 {
                return None;
            }
            let h = u16::from_be_bytes([a[i + 5], a[i + 6]]) as u32;
            let w = u16::from_be_bytes([a[i + 7], a[i + 8]]) as u32;
            return (w > 0 && h > 0).then_some((w,h));
        }
        if !matches!(marker, 0xe0..=0xef | 0xdb | 0xc4 | 0xdd | 0xfe) {
            return None;
        }
        i += 2 + count;
    }
    None
}

// The callers supply a pointer with n readable UTF-8 bytes, or a null pointer.
// The returned size excludes the trailing DNS root dot. Only a full *.tailnet.ts.net
// name is accepted, never user-entered URL components.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_hostname(p: *const c_char, n: u32) -> u32 {
    if p.is_null() || !(1..=254).contains(&n) {
        return 0;
    }
    let raw = unsafe { slice::from_raw_parts(p.cast::<u8>(), n as usize) };
    let b = raw.strip_suffix(b".").unwrap_or(raw);
    if b.len() > 253 || b.len() < 10 || !b[b.len() - 7..].eq_ignore_ascii_case(b".ts.net") {
        return 0;
    }
    let (mut components, mut length, mut last) = (0, 0, 0);
    for &c in b {
        if c == b'.' {
            if length == 0 || last == b'-' {
                return 0;
            }
            components += 1;
            length = 0;
        } else {
            if !(c.is_ascii_alphanumeric() || (c == b'-' && length > 0)) {
                return 0;
            }
            length += 1;
            if length > 63 {
                return 0;
            }
        }
        last = c;
    }
    if components >= 3 && length > 0 && last != b'-' {
        b.len() as u32
    } else {
        0
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_device(p: *const c_char, n: u32, f: u32) -> u32 {
    if f & SHAREE != 0 || n > 1024 || p.is_null() {
        return 0;
    }
    if f & LOCAL == 0 && (f & (SELF_ALIAS | NO_SELF) != 0 || f & RUNNING == 0) {
        return 0;
    }
    let os = unsafe { slice::from_raw_parts(p.cast::<u8>(), n as usize) };
    let pc = os.is_empty()
        || os.eq_ignore_ascii_case(b"windows")
        || os.eq_ignore_ascii_case(b"macos")
        || os.eq_ignore_ascii_case(b"mac")
        || os.eq_ignore_ascii_case(b"darwin")
        || os.eq_ignore_ascii_case(b"linux");
    let mut a = SHOW;
    if pc {
        a |= COMPUTER
    }
    if f & (CONNECTED | RUNNING | EXPIRED) == (CONNECTED | RUNNING) {
        a |= ONLINE;
        if pc && f & ADDRESS != 0 {
            a |= PROBE;
            if f & LOCAL == 0 {
                a |= OPEN
            }
        }
    }
    a
}

#[unsafe(no_mangle)]
pub extern "C" fn rr_hotkey(key: u32, mods: u32) -> u32 {
    // Shift 1 | Control 2 | Alt 4 | Meta 8 | CapsLock 16 | Fn 32.
    // CapsLock is a lock state, never an extra shortcut.
    (key == 34 && mods & !16 == 3) as u32
}

// Translate foreground Win32 virtual keys to the same physical identifiers used
// by AppKit. The extended bit and scan code disambiguate both sides and keypad Enter.
// 255 leaves unknown, unassigned and text-composition messages to the local window.
#[rustfmt::skip]
const WIN_KEYS: [u8; 256] = [
    255, 255, 255, 255, 255, 255, 255, 255,  51,  48, 255, 255, 158,  36, 255, 255, // 0x00
    255, 255, 255, 138,  57, 104, 255, 255, 255, 102, 255,  53, 143, 144, 255, 255, // 0x10
     49, 116, 121, 119, 115, 123, 126, 124, 125, 169, 255, 255, 136, 114, 117, 161, // 0x20
     29,  18,  19,  20,  21,  23,  22,  26,  28,  25, 255, 255, 255, 255, 255, 255, // 0x30
    255,   0,  11,   8,   2,  14,   3,   5,   4,  34,  38,  40,  37,  46,  45,  31, // 0x40
     35,  12,  15,   1,  17,  32,   9,  13,   7,  16,   6,  55,  54, 110, 255, 255, // 0x50
     82,  83,  84,  85,  86,  87,  88,  89,  91,  92,  67,  69,  95,  78,  65,  75, // 0x60
    122, 120,  99, 118,  96,  97,  98, 100, 101, 109, 103, 111, 105, 107, 113, 106, // 0x70
     64,  79,  80,  90, 132, 133, 134, 135, 255, 255, 255, 255, 255, 255, 255, 255, // 0x80
     71, 137,  81, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, // 0x90
     56,  60,  59,  62,  58,  61, 145, 146, 150, 147, 148, 149, 151,  74,  73,  72, // 0xA0
    129, 130, 131, 128, 154, 155, 152, 153, 255, 255,  41,  24,  43,  27,  47,  44, // 0xB0
     50, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, // 0xC0
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,  33,  42,  30,  39, 255, // 0xD0
    255, 255,  10, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, // 0xE0
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, // 0xF0
];

#[unsafe(no_mangle)]
pub extern "C" fn rr_win_key(vk: u32, scan: u32, extended: u32) -> u32 {
    if extended > 1 || vk > 255 { return NONE; }
    match vk {
        0x0d if extended != 0 => 76,
        0x10 => if scan & 0xff == 0x36 { 60 } else { 56 },
        0x11 => if extended != 0 { 62 } else { 59 },
        0x12 => if extended != 0 { 61 } else { 58 },
        // Korean 103/106-key layouts can report the language keys as scan codes.
        0xff if scan == 0xf2 => 104,
        0xff if scan == 0xf1 => 102,
        _ => u32::from(WIN_KEYS[vk as usize]),
    }
}

// Slots 0..126 follow macOS physical virtual key numbers. The remaining keyboard
// slots let Windows use the very same DOM names without assuming a text layout.
#[unsafe(no_mangle)]
pub extern "C" fn rr_code(id: u32) -> *const c_char {
    match id {
        0 => c"KeyA",
        1 => c"KeyS",
        2 => c"KeyD",
        3 => c"KeyF",
        4 => c"KeyH",
        5 => c"KeyG",
        6 => c"KeyZ",
        7 => c"KeyX",
        8 => c"KeyC",
        9 => c"KeyV",
        10 => c"IntlBackslash",
        11 => c"KeyB",
        12 => c"KeyQ",
        13 => c"KeyW",
        14 => c"KeyE",
        15 => c"KeyR",
        16 => c"KeyY",
        17 => c"KeyT",
        18 => c"Digit1",
        19 => c"Digit2",
        20 => c"Digit3",
        21 => c"Digit4",
        22 => c"Digit6",
        23 => c"Digit5",
        24 => c"Equal",
        25 => c"Digit9",
        26 => c"Digit7",
        27 => c"Minus",
        28 => c"Digit8",
        29 => c"Digit0",
        30 => c"BracketRight",
        31 => c"KeyO",
        32 => c"KeyU",
        33 => c"BracketLeft",
        34 => c"KeyI",
        35 => c"KeyP",
        36 => c"Enter",
        37 => c"KeyL",
        38 => c"KeyJ",
        39 => c"Quote",
        40 => c"KeyK",
        41 => c"Semicolon",
        42 => c"Backslash",
        43 => c"Comma",
        44 => c"Slash",
        45 => c"KeyN",
        46 => c"KeyM",
        47 => c"Period",
        48 => c"Tab",
        49 => c"Space",
        50 => c"Backquote",
        51 => c"Backspace",
        53 => c"Escape",
        54 => c"MetaRight",
        55 => c"MetaLeft",
        56 => c"ShiftLeft",
        57 => c"CapsLock",
        58 => c"AltLeft",
        59 => c"ControlLeft",
        60 => c"ShiftRight",
        61 => c"AltRight",
        62 => c"ControlRight",
        63 => c"Fn",
        64 => c"F17",
        65 => c"NumpadDecimal",
        67 => c"NumpadMultiply",
        69 => c"NumpadAdd",
        71 => c"NumLock",
        72 => c"AudioVolumeUp",
        73 => c"AudioVolumeDown",
        74 => c"AudioVolumeMute",
        75 => c"NumpadDivide",
        76 => c"NumpadEnter",
        78 => c"NumpadSubtract",
        79 => c"F18",
        80 => c"F19",
        81 => c"NumpadEqual",
        82 => c"Numpad0",
        83 => c"Numpad1",
        84 => c"Numpad2",
        85 => c"Numpad3",
        86 => c"Numpad4",
        87 => c"Numpad5",
        88 => c"Numpad6",
        89 => c"Numpad7",
        90 => c"F20",
        91 => c"Numpad8",
        92 => c"Numpad9",
        93 => c"IntlYen",
        94 => c"IntlRo",
        95 => c"NumpadComma",
        96 => c"F5",
        97 => c"F6",
        98 => c"F7",
        99 => c"F3",
        100 => c"F8",
        101 => c"F9",
        102 => c"Lang2",
        103 => c"F11",
        104 => c"Lang1",
        105 => c"F13",
        106 => c"F16",
        107 => c"F14",
        109 => c"F10",
        110 => c"ContextMenu",
        111 => c"F12",
        113 => c"F15",
        114 => c"Insert",
        115 => c"Home",
        116 => c"PageUp",
        117 => c"Delete",
        118 => c"F4",
        119 => c"End",
        120 => c"F2",
        121 => c"PageDown",
        122 => c"F1",
        123 => c"ArrowLeft",
        124 => c"ArrowRight",
        125 => c"ArrowDown",
        126 => c"ArrowUp",
        128 => c"MediaPlayPause",
        129 => c"MediaTrackNext",
        130 => c"MediaTrackPrevious",
        131 => c"MediaStop",
        132 => c"F21",
        133 => c"F22",
        134 => c"F23",
        135 => c"F24",
        136 => c"PrintScreen",
        137 => c"ScrollLock",
        138 => c"Pause",
        139 => c"Lang3",
        140 => c"Lang4",
        141 => c"Lang5",
        142 => c"KanaMode",
        143 => c"Convert",
        144 => c"NonConvert",
        145 => c"BrowserBack",
        146 => c"BrowserForward",
        147 => c"BrowserStop",
        148 => c"BrowserSearch",
        149 => c"BrowserFavorites",
        150 => c"BrowserRefresh",
        151 => c"BrowserHome",
        152 => c"LaunchApp1",
        153 => c"LaunchApp2",
        154 => c"LaunchMail",
        155 => c"MediaSelect",
        156 => c"Power",
        157 => c"Eject",
        158 => c"NumpadClear",
        159 => c"NumpadParenLeft",
        160 => c"NumpadParenRight",
        161 => c"Help",
        162 => c"Again",
        163 => c"Undo",
        164 => c"Cut",
        165 => c"Copy",
        166 => c"Paste",
        167 => c"Find",
        168 => c"Open",
        169 => c"Select",
        170 => c"Props",
        _ => return ptr::null(),
    }
    .as_ptr()
}

#[repr(C)]
struct Session {
    active: u32,
    caps: u32,
    held: [u32; SLOTS],
    order: [u32; SLOTS],
    next: u32,
}

#[unsafe(no_mangle)]
pub extern "C" fn rr_words() -> u32 {
    (core::mem::size_of::<Session>() / 4) as u32
}

// FFI contract: non-null state buffers must be aligned, contain rr_words() writable
// u32s, be zero-initialized or previously passed to rr_begin, and have one owner.
unsafe fn read<'a>(s: *const u32) -> Option<&'a Session> {
    unsafe { s.cast::<Session>().as_ref() }
}
unsafe fn write<'a>(s: *mut u32) -> Option<&'a mut Session> {
    unsafe { s.cast::<Session>().as_mut() }
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_begin(s: *mut u32, caps: u32) -> u32 {
    if let Some(a) = unsafe { write(s) } {
        // Volatile zeroing avoids a target C runtime dependency and erases old state.
        for i in 0..SLOTS {
            unsafe {
                ptr::write_volatile(&mut a.held[i], 0);
                ptr::write_volatile(&mut a.order[i], 0)
            }
        }
        a.active = 1;
        a.caps = caps & 1;
        a.next = 0;
        return 1;
    }
    0
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_active(s: *const u32) -> u32 {
    unsafe { read(s) }.map_or(0, |a| a.active)
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_caps(s: *mut u32, on: u32) -> u32 {
    if let Some(a) = unsafe { write(s) } {
        if a.active == 1 && a.caps != on & 1 {
            a.caps = on & 1;
            return 1;
        }
    }
    0
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_held(s: *const u32, key: u32) -> u32 {
    unsafe { read(s) }.map_or(0, |a| {
        (a.held.get(key as usize).copied().unwrap_or(0) != 0) as u32
    })
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_mods(s: *const u32) -> u32 {
    let Some(a) = (unsafe { read(s) }) else {
        return 0;
    };
    if a.active == 0 {
        return 0;
    }
    let mut flags = a.caps << 4;
    for (k, l, r) in [(1, 56, 60), (2, 59, 62), (4, 58, 61), (8, 55, 54)] {
        if a.held[l] | a.held[r] != 0 {
            flags |= k
        }
    }
    flags
}
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_mask(s: *const u32) -> u32 {
    let Some(a) = (unsafe { read(s) }) else {
        return 0;
    };
    let mut mask = 0;
    for (id, bit) in [1, 4, 2, 8, 16].iter().enumerate() {
        if a.held[MOUSE + id] != 0 {
            mask |= bit
        }
    }
    mask
}

// Return the edge to send, or 0 for a duplicate, a stale key-up or inactive input.
// An auxiliary mouse button mapped to F13 and the keyboard's F13 have independent owners.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_event(s: *mut u32, id: u32, flags: u32, source: u32) -> u32 {
    let Some(a) = (unsafe { write(s) }) else {
        return 0;
    };
    let i = id as usize;
    if a.active != 1 || i >= SLOTS || source >= 32 || (i < MOUSE && rr_code(id).is_null()) {
        return 0;
    }
    let owner = 1u32 << source;
    let old = a.held[i];
    if flags & DOWN != 0 {
        if old & owner != 0 {
            // Caps Lock changes state on a single physical press. A driver
            // repeating that make code must not toggle the remote lock again.
            return if i < MOUSE && id != 57 && flags & REPEAT != 0 {
                SENT | DOWN | REPEAT
            } else {
                0
            };
        }
        if flags & REPEAT != 0 {
            return 0;
        }
        a.held[i] = old | owner;
        if old != 0 {
            return 0;
        }
        a.next = a.next.wrapping_add(1);
        a.order[i] = a.next;
        SENT | DOWN
    } else {
        if old & owner == 0 {
            return 0;
        }
        a.held[i] = old & !owner;
        if a.held[i] != 0 {
            return 0;
        }
        a.order[i] = 0;
        SENT
    }
}

// One edge per call. Unwind the drag first, then keys in reverse press order.
// The first NONE completes deactivation. Further calls are idempotent.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_release(s: *mut u32) -> u32 {
    let Some(a) = (unsafe { write(s) }) else {
        return NONE;
    };
    if a.active == 0 {
        return NONE;
    }
    for range in [MOUSE..SLOTS, 0..MOUSE] {
        let mut candidate = None;
        let mut age = u32::MAX;
        for i in range {
            if a.held[i] != 0 && a.next.wrapping_sub(a.order[i]) <= age {
                candidate = Some(i);
                age = a.next.wrapping_sub(a.order[i]);
            }
        }
        if let Some(i) = candidate {
            a.held[i] = 0;
            a.order[i] = 0;
            return i as u32;
        }
    }
    a.active = 0;
    a.caps = 0;
    a.next = 0;
    NONE
}

#[cfg(test)]
#[path = "../Tests/RustCore.rs"]
mod tests;
