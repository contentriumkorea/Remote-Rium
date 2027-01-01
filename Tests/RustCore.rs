use super::*;
use std::{collections::HashSet, ffi::CStr};

fn host(s: &str) -> u32 {
    unsafe { rr_hostname(s.as_ptr().cast(), s.len() as u32) }
}
fn policy(os: &str, f: u32) -> u32 {
    unsafe { rr_device(os.as_ptr().cast(), os.len() as u32, f) }
}
fn state() -> Vec<u32> {
    vec![0; rr_words() as usize]
}

#[test]
fn display_native_or_bounded() {
    for (w,h,ww,hh) in [
        (1280,720,1280,720), (1920,1080,1920,1080), (3840,2160,2560,1440),
        (2160,3840,1440,2560), (3456,2234,2475,1600), (2880,1800,2560,1600),
        (2560,1600,2560,1600), (5120,1440,2560,720), (3840,3840,1600,1600),
    ] {
        assert_eq!(rr_capture_size(w,h), ww << 16 | hh);
    }
    for (w,h) in [(0,1), (0,0), (1920,1), (u32::MAX,1440), (2,65535)] {
        assert_eq!(rr_capture_size(w,h), 0);
    }
    for w in (32..=16384).step_by(59) {
        for h in (32..=16384).step_by(67) {
            let size = rr_capture_size(w,h);
            let (x,y) = (size >> 16, size & 65535);
            assert!(x >= 2 && y >= 2 && x <= w && y <= h && x*y <= 4_194_304);
            assert!((x*h).abs_diff(y*w) <= w.max(h)/2);
        }
    }
}

#[test]
fn valid_dns_name_only() {
    for h in [
        "a.b.ts.net",
        "Office-03.CLOUD.TS.NET.",
        "a.dev.example.ts.net",
        "127.0.example.ts.net.",
    ] {
        assert_eq!(host(h) as usize, h.trim_end_matches('.').len());
    }
    for h in [
        "",
        "a.ts.net",
        "a.b.ts.net..",
        ".a.b.ts.net",
        "a..ts.net",
        "a..b.ts.net",
        "..ts.net",
        "-m.x.ts.net",
        "m-.x.ts.net",
        "u:m@x.y.ts.net",
        "192.168.1.1",
        "a.b.ts.net:443",
        "https://a.b.ts.net",
        "a.b.ts.net/?",
        "x/y.b.ts.net",
        "a.b.ts.net#",
        "a.b.ts.net.evil.com",
        "abc\0a.b.ts.net",
        " a.b.ts.net",
        "x.y.\u{200B}ts.net",
        "테스트.b.ts.net",
        "a_b.x.ts.net",
        "a\\b.x.ts.net",
    ] {
        assert_eq!(host(h), 0, "{h:?}");
    }
    assert!(host(&format!("{}.x.ts.net", "x".repeat(63))) > 0);
    assert_eq!(host(&format!("{}.x.ts.net", "x".repeat(64))), 0);
    assert_eq!(host(&format!("{}ts.net", "x.".repeat(125))), 0);
}

#[test]
fn tailnet_addresses_are_device_scoped() {
    fn family(b: &[u8]) -> u32 {
        unsafe { rr_address(b.as_ptr(), b.len() as u32) }
    }
    assert_eq!(family(&[100, 64, 0, 1]), 4);
    assert_eq!(family(&[100, 127, 254, 255]), 4);
    for ip in [
        [100, 63, 1, 1],
        [100, 128, 0, 0],
        [100, 100, 100, 100],
        [127, 0, 0, 1],
        [0, 0, 0, 0],
        [192, 168, 3, 1],
    ] {
        assert_eq!(family(&ip), 0);
    }
    for s in [
        "fd7a:115c:a1e0::ab12:12cd",
        "fd7a:115c:a1e0::53",
        "fd7a:115c:a1e0:b1a::101",
        "::1",
    ] {
        let a = s.parse::<std::net::Ipv6Addr>().unwrap().octets();
        assert_eq!(family(&a), if s.ends_with("12cd") { 6 } else { 0 });
    }
}
#[test]
fn direct_access_requires_enabled_host_and_verified_identity() {
    for bits in 0..32 {
        for owner in [0, 1, 2] {
            for guest in [0, 1, 2] {
                assert_eq!(rr_authorize(owner, guest, bits) != 0, bits == 9 && owner > 0 && guest > 0);
            }
        }
    }
}
#[test]
fn bounded_wire_lengths() {
    for opcode in [3, 4, 5, 6, 7, 10, 11, 12] {
        assert_eq!(rr_size_ok(opcode, 0), 1);
        assert_eq!(rr_size_ok(opcode, 1), 0)
    }
    for (kind, min, max) in [(1, 1, 256), (2, 1, 256), (8, 32, 4194304), (9, 2, 65536)] {
        assert_eq!(rr_size_ok(kind, min - 1), 0);
        assert_eq!(rr_size_ok(kind, min), 1);
        assert_eq!(rr_size_ok(kind, max), 1);
        assert_eq!(rr_size_ok(kind, max + 1), 0);
    }
    assert_eq!(rr_size_ok(13, 0), 0);
    assert_eq!(rr_size_ok(13, 3840), 1);
    assert_eq!(rr_size_ok(13, 3841), 0);
    assert_eq!(rr_size_ok(13, 49156), 0);
    assert_eq!(rr_size_ok(9, u32::MAX), 0);
    let mut frame = [0u8; 64];
    frame[..11].copy_from_slice(&[255, 216, 255, 192, 0, 8, 8, 4, 0, 6, 0]);
    frame[62..].copy_from_slice(&[255, 217]);
    assert_eq!(unsafe { rr_jpeg(frame.as_ptr(), 64) }, 1);
    frame[7] = 0xff;
    assert_eq!(unsafe { rr_jpeg(frame.as_ptr(), 64) }, 0);
}
#[test]
fn device_matrix() {
    for os in [
        "windows", "MacOS", "LINUX", "Darwin", "", "mac", "iOS", "tvOS", "Android", "router",
    ] {
        for f in 0..256 {
            let result = policy(os, f);
            let local = f & LOCAL != 0;
            let show = f & SHAREE == 0
                && (local || (f & RUNNING != 0 && f & NO_SELF == 0 && f & SELF_ALIAS == 0));
            let online = show && f & CONNECTED != 0 && f & RUNNING != 0 && f & EXPIRED == 0;
            let pc = show && !["iOS", "tvOS", "Android", "router"].contains(&os);
            assert_eq!(result & SHOW != 0, show);
            assert_eq!(result & ONLINE != 0, online);
            assert_eq!(result & COMPUTER != 0, pc);
            assert_eq!(result & PROBE != 0, pc && online && f & ADDRESS != 0);
            assert_eq!(
                result & OPEN != 0,
                pc && online && f & ADDRESS != 0 && !local
            );
        }
    }
}

#[test]
fn only_ctrl_shift_i() {
    let mut toggles = Vec::new();
    for id in 0..256 {
        for flags in 0..64 {
            if rr_hotkey(id, flags) != 0 {
                toggles.push((id, flags))
            }
        }
    }
    assert_eq!(toggles, vec![(34, 3), (34, 19)]);
}

#[test]
fn code_names_and_all_key_lifetimes() {
    let mut raw = state();
    let s = raw.as_mut_ptr();
    let mut names = HashSet::new();
    unsafe {
        rr_begin(s, 0);
        for i in 0..200 {
            let p = rr_code(i);
            if p.is_null() {
                assert_eq!(rr_event(s, i, DOWN, 0), 0);
                continue;
            }
            let name = CStr::from_ptr(p).to_str().unwrap();
            assert!(names.insert(name));
            assert_eq!(rr_event(s, i, DOWN | REPEAT, 0), 0);
            assert_eq!(rr_event(s, i, DOWN, 0), SENT | DOWN);
            assert_eq!(rr_event(s, i, DOWN, 0), 0);
            let repeated=if name=="CapsLock" {0} else {SENT|DOWN|REPEAT};
            assert_eq!(rr_event(s,i,DOWN|REPEAT,0),repeated);
            assert_eq!(rr_held(s, i), 1);
            assert_eq!(rr_event(s, i, 0, 0), SENT);
            assert_eq!(rr_event(s, i, 0, 0), 0);
        }
        assert_eq!(rr_release(s), NONE);
        assert_eq!(rr_active(s), 0);
    }
    for key in [
        "Fn",
        "AltRight",
        "AltLeft",
        "CapsLock",
        "MetaLeft",
        "MetaRight",
        "Lang1",
        "Lang2",
        "ControlRight",
        "ControlLeft",
        "ShiftLeft",
        "ShiftRight",
        "KeyI",
        "AudioVolumeUp",
        "NumpadEnter",
    ] {
        assert!(names.contains(key))
    }
    for i in 1..=24 {
        assert!(names.contains(format!("F{i}").as_str()))
    }
}

#[test]
fn lock_repeats_cannot_resurrect_a_key_after_release_or_disconnect() {
    let mut raw=state();
    let s=raw.as_mut_ptr();
    unsafe {
        for initial in [0,1] {
            rr_begin(s,initial);
            assert_eq!(rr_event(s,57,DOWN|REPEAT,0),0);
            assert_eq!(rr_event(s,57,DOWN,0),SENT|DOWN);
            assert_eq!(rr_caps(s,1-initial),1);
            assert_eq!(rr_event(s,57,DOWN,5),0);
            for _ in 0..48 {
                assert_eq!(rr_event(s,57,DOWN|REPEAT,0)|rr_event(s,57,DOWN|REPEAT,5),0);
            }
            assert_eq!(rr_mods(s),(1-initial)<<4);
            assert_eq!(rr_event(s,57,0,0),0);
            assert_eq!(rr_event(s,0,DOWN,0),SENT|DOWN);
            assert_eq!(rr_event(s,0,DOWN|REPEAT,0),SENT|DOWN|REPEAT);
            assert_eq!(rr_release(s),0);
            assert_eq!(rr_release(s),57);
            assert_eq!(rr_release(s),NONE);
            assert_eq!(rr_held(s,57)|rr_mods(s)|rr_event(s,57,0,5),0);
        }
    }
}

#[test]
fn two_scroll_buttons_and_drag_release() {
    let mut raw = state();
    let s = raw.as_mut_ptr();
    unsafe {
        for id in 0..205 {
            assert_eq!(rr_event(s, id, DOWN, 0), 0)
        }
        rr_begin(s, 0);
        for (i, mask) in [(200, 1), (201, 5), (202, 7), (203, 15), (204, 31)] {
            assert_eq!(rr_event(s, i, DOWN, 0), SENT | DOWN);
            assert_eq!(rr_mask(s), mask);
        }
        for id in [59, 62, 58, 61, 55, 54, 56, 60, 63, 34] {
            rr_event(s, id, DOWN, 0);
        }
        assert_eq!(rr_mods(s), 15);
        assert_eq!(rr_caps(s, 1), 1);
        assert_eq!(rr_caps(s, 1), 0);
        assert_eq!(rr_mods(s), 31);
        for id in [59, 58, 55, 56] {
            rr_event(s, id, 0, 0);
        }
        assert_eq!(rr_mods(s), 31);
        for id in [204, 203, 202, 201, 200, 34, 63, 60, 54, 61, 62] {
            assert_eq!(rr_release(s), id)
        }
        assert_eq!(rr_release(s), NONE);
        assert_eq!(rr_mask(s) | rr_mods(s) | rr_active(s), 0);
        assert_eq!(rr_release(s), NONE)
    }
}
#[test]
fn f13_and_mouse_can_overlap() {
    let mut raw = state();
    let s = raw.as_mut_ptr();
    unsafe {
        rr_begin(s, 0);
        for (first, second) in [(0, 5), (5, 0)] {
            assert_eq!(rr_event(s, 105, DOWN, first), SENT | DOWN);
            assert_eq!(rr_event(s, 105, DOWN, second), 0);
            assert_eq!(rr_event(s, 105, 0, first), 0);
            assert_eq!(rr_held(s, 105), 1);
            assert_eq!(rr_event(s, 105, 0, second), SENT);
        }
        assert_eq!(rr_held(s, 105), 0)
    }
}

#[test]
fn invalid_values_and_nulls() {
    let mut raw = state();
    let s = raw.as_mut_ptr();
    unsafe {
        assert_eq!(rr_hostname(ptr::null(), 50), 0);
        assert_eq!(rr_device(ptr::null(), 0, 0), 0);
        assert_eq!(rr_begin(ptr::null_mut(), 0), 0);
        assert_eq!(rr_mods(ptr::null()), 0);
        assert_eq!(rr_release(ptr::null_mut()), NONE);
        assert_eq!(rr_event(ptr::null_mut(), 1, DOWN, 0), 0);
        rr_begin(s, 1);
        assert_eq!(rr_event(s, 200, DOWN, 32), 0);
        for code in [127, 205, 255, u32::MAX] {
            assert_eq!(rr_event(s, code, DOWN, 0), 0);
            assert_eq!(rr_held(s, code), 0)
        }
    }
}

#[test]
fn thousands_of_interruptions() {
    let mut raw = state();
    let s = raw.as_mut_ptr();
    let mut n = 177u32;
    unsafe {
        for cycle in 0..2048 {
            rr_begin(s, cycle & 1);
            let mut own = [0u32; SLOTS];
            for _ in 0..128 {
                n = n.wrapping_mul(1664525).wrapping_add(1013904223);
                let key = n % 205;
                let source = if n & 0x4000 == 0 { 0 } else { 5 };
                let f = if n & 0x1000 == 0 { 0 } else { DOWN };
                let seen = rr_event(s, key, f, source) != 0;
                let old = own[key as usize];
                if key >= 200 || !rr_code(key).is_null() {
                    if f != 0 {
                        own[key as usize] |= 1 << source
                    } else {
                        own[key as usize] &= !(1 << source)
                    }
                }
                assert_eq!(seen, (old == 0) != (own[key as usize] == 0));
            }
            for _ in 0..=SLOTS {
                let code = rr_release(s);
                if code == NONE {
                    break;
                }
                assert_ne!(own[code as usize], 0);
                own[code as usize] = 0;
            }
            assert_eq!(own, [0u32; SLOTS]);
            assert_eq!(rr_mask(s) | rr_mods(s) | rr_active(s), 0);
        }
    }
}

#[test]
fn native_windows_keys_are_bounded_and_round_trip_to_known_codes() {
    for vk in 0..=255 {
        for sc in [0, 0x36, 0xf1, 0xf2] {
            for ext in [0, 1] {
                let id = rr_win_key(vk, sc, ext);
                assert!(id == NONE || !rr_code(id).is_null());
            }
        }
    }
    assert_eq!(rr_win_key(256, 0, 0), NONE);
    assert_eq!(rr_win_key(u32::MAX, 0, 0), NONE);
    assert_eq!(rr_win_key(65, 0, 2), NONE);
}
#[test]
fn native_keyboard_sides_korean_and_system_shortcuts() {
    for (vk, scan, ext, name) in [
        (0x10,42,0,"ShiftLeft"), (0x10,54,0,"ShiftRight"),
        (0x11,29,0,"ControlLeft"), (0x11,29,1,"ControlRight"),
        (0x12,56,0,"AltLeft"), (0x12,56,1,"AltRight"),
        (91,91,1,"MetaLeft"), (92,92,1,"MetaRight"), (9,15,0,"Tab"),
        (0x15,0,0,"Lang1"), (0x19,0,0,"Lang2"), (255,0xf2,0,"Lang1"),
        (255,0xf1,0,"Lang2"), (13,28,0,"Enter"), (13,28,1,"NumpadEnter"),
        (0x14,58,0,"CapsLock"), (0x81,0,0,"F18"), (0x87,0,0,"F24"),
        (0x49,0x17,0,"KeyI"), (0x20,57,0,"Space"),
    ] {
        let value=rr_code(rr_win_key(vk,scan,ext));
        assert!(!value.is_null());
        assert_eq!(unsafe {CStr::from_ptr(value)}.to_str().unwrap(),name);
    }
}

#[test]
fn pinch_threshold_is_local_to_one_contact_sequence() {
    let mut state=Pinch::default();
    let mut feed=|source,delta,time| unsafe {rr_pinch_step(&mut state,source,delta,time)};
    assert_eq!(feed(1,50_000,0),0);
    assert_eq!(feed(0,0,50),0);
    assert_eq!(feed(1,50_000,60),0);
    assert_eq!(feed(1,30_000,70),1);
    assert_eq!(feed(1,175_000,80),2);
    assert_eq!(feed(1,65_000,90),1);
    assert_eq!(feed(1,79_000,91),0);
    assert_eq!(feed(1,-80_000,93),-1);
    assert_eq!(feed(1,i32::MAX,100),3);
    assert_eq!(feed(1,i32::MIN,110),-3);
    assert_eq!(feed(255,90_000,120),0);
}

#[test]
fn wheel_pinches_expire_and_do_not_merge_with_trackpad_samples() {
    let mut state=Pinch::default();
    let mut feed=|source,delta,time| unsafe {rr_pinch_step(&mut state,source,delta,time)};
    assert_eq!(feed(1,60_000,0),0);
    assert_eq!(feed(2,60_000,100),0);
    assert_eq!(feed(2,60_000,321),0);
    assert_eq!(feed(2,20_000,350),1);
    assert_eq!(feed(2,60_000,u32::MAX-12),0);
    assert_eq!(feed(2,20_000,15),1);
    assert_eq!(feed(2,i32::MIN,125),-1);
    assert_eq!(unsafe{rr_pinch_step(core::ptr::null_mut(),1,100_000,0)},0);
}
