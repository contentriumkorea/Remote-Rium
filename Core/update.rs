//! Canonical, signed stable metadata. Signature verification belongs to the platform
//! security frameworks. No URLs or commands come from the network.
use core::{ffi::c_char, slice};

const CHANNEL: &str = include_str!("UpdateChannel.txt");
#[unsafe(no_mangle)]
pub extern "C" fn rr_update_channel() -> *const c_char {
    concat!(include_str!("UpdateChannel.txt"), "\0").as_ptr().cast()
}

fn decimal(s: &[u8], max: u32) -> Option<u32> {
    if s.is_empty() || (s.len() > 1 && s[0] == b'0') || s.len() > 9 {
        return None;
    }
    let mut value = 0;
    for c in s {
        if !c.is_ascii_digit() { return None; }
        value = value * 10 + u32::from(*c - b'0');
    }
    (value <= max).then_some(value)
}

fn version(s: &[u8]) -> Option<[u32; 3]> {
    let mut parts = s.split(|&c| c == b'.');
    let result = [decimal(parts.next()?, 65534)?, decimal(parts.next()?, 65534)?,
                  decimal(parts.next()?, 65534)?];
    parts.next().is_none().then_some(result)
}

fn inspect(data: &[u8], current: &[u8]) -> Option<u32> {
    let mut lines = data.split(|&c| c == b'\n');
    if lines.next()? != b"RemoteRium-stable-1" { return None; }
    // The freestanding Windows DLL is linked without the C runtime.
    let origin = lines.next()?;
    let repo = CHANNEL.as_bytes().split(|&c| c == b'\n').next()?;
    if origin.len() != repo.len() || !origin.iter().zip(repo).all(|(a,b)| a == b) { return None; }
    let new = version(lines.next()?)?;
    let local = version(current)?;
    for limit in [128 * 1024 * 1024, 256 * 1024 * 1024] {
        if decimal(lines.next()?, limit)? == 0 { return None; }
        let digest = lines.next()?;
        if digest.len() != 64 || !digest.iter().all(|x| matches!(*x,b'0'..=b'9'|b'a'..=b'f')) {
            return None;
        }
    }
    if !lines.next()?.is_empty() || lines.next().is_some() { return None; }
    Some(if new > local { 2 } else if new == local { 1 } else { 3 })
}

/// 0 invalid, 1 current, 2 newer, 3 older. Never allow rollback.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_update_decide(p: *const u8, len: u32, v: *const u8, vn: u32) -> u32 {
    if p.is_null() || v.is_null() || !(1..=512).contains(&len) || !(1..=17).contains(&vn) { return 0; }
    unsafe { inspect(slice::from_raw_parts(p,len as usize),slice::from_raw_parts(v,vn as usize)) }
        .unwrap_or(0)
}

/// Seconds to wait until the next idle automatic check. Retry short network
/// outages with bounded backoff. Invalid signatures never take the fast path.
#[unsafe(no_mangle)]
pub extern "C" fn rr_update_delay(attempt: u32) -> u32 {
    match attempt {
        0 => 6 * 3600,
        1 => 120,
        2 => 600,
        _ => 3600,
    }
}

/// Report transfer progress in 5% increments. The signed size, never a remote
/// Content-Length alone, is the reference. 101 signals inconsistent bounds.
#[unsafe(no_mangle)]
pub extern "C" fn rr_update_percent(done: u32, expected: u32) -> u32 {
    if expected == 0 || expected > 256 * 1024 * 1024 || done > expected {
        return 101;
    }
    ((done as u64 * 20 / expected as u64) * 5) as u32
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn idle_checks_back_off_after_transient_failures() {
        assert_eq!([0, 1, 2, 3, 4, u32::MAX].map(rr_wait), [21600, 120, 600, 3600, 3600, 3600]);
        fn rr_wait(n: u32) -> u32 { rr_update_delay(n) }
    }
    #[test] fn progress_uses_signed_size_and_never_finishes_early() {
        for size in [1, 3, 19, 20, 101, 268435456] {
            assert_eq!(rr_update_percent(0, size), 0);
            assert_eq!(rr_update_percent(size, size), 100);
            assert!(rr_update_percent(size - 1, size) < 100);
            assert_eq!(rr_update_percent(size + 1, size), 101);
        }
        assert_eq!(rr_update_percent(0, 0), 101);
        assert_eq!(rr_update_percent(50, 100), 50);
        assert_eq!(rr_update_percent(268435456, 268435457), 101);
    }
    fn feed(v:&str)->String {
        format!("RemoteRium-stable-1\n{}\n{}\n1500000\n{}\n51000000\n{}\n",
            CHANNEL.lines().next().unwrap(),v,"a".repeat(64),"0".repeat(64))
    }
    #[test] fn only_strictly_newer_is_eligible() {
        for (a,b,want) in [("0.4.0","0.4.0",1),("0.10.0","0.9.9",2),("1.0.0","0.10.1",2),
            ("1.0.11","1.0.9",2),("0.3.1","0.4.0",3)] {
            assert_eq!(inspect(feed(a).as_bytes(),b.as_bytes()),Some(want));
        }
    }
    #[test] fn reject_unsupported_tags_and_paths() {
        for s in ["","1.0.0-rc1","v1.0.0","1.0.00","1.0","1.0.1+1","1.0.1/..",
                  "1.2.3.4","65535.0.0","1.0.0\0","1.0.\n0","1.0.-1","１.0.1"] {
            assert_eq!(inspect(feed(s).as_bytes(),b"0.4.0"),None);
        }
    }
    #[test] fn validate_both_assets_and_origin() {
        let m=feed("0.4.1");
        for f in [m.replace("stable-1","beta-1"),m.replace(CHANNEL.lines().next().unwrap(),"fake/repo"),
            m.replace("1500000","134217729"),m.replace("51000000","268435457"),
            m.replace("1500000","0"),m.replace("51000000","-1"),m.replace(&"a".repeat(64),"bad"),
            m.replace(&"0".repeat(64),&"g".repeat(64)),m.trim().to_string(),m+"\n"] {
            assert!(inspect(f.as_bytes(),b"0.4.0").is_none());
        }
    }
}
