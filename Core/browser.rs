//! Browser access is limited to a numeric address actually bound by this host.
//! Keep the same HTTP/1.1 admission checks on both native platforms. TLS is not
//! terminated here; these sockets only exist inside a verified Tailscale path.
use core::slice;

fn same(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).all(|(x, y)| x == y)
}
fn trim(mut b: &[u8]) -> &[u8] {
    while matches!(b.first(), Some(b' ' | b'\t')) { b = &b[1..]; }
    while matches!(b.last(), Some(b' ' | b'\t')) { b = &b[..b.len()-1]; }
    b
}

fn inspect(request: &[u8], host: &[u8]) -> Option<u32> {
    if !(16..=8192).contains(&request.len()) || !request.ends_with(b"\r\n\r\n")
        || !(8..=70).contains(&host.len())
        || !host.iter().all(|b| b.is_ascii_hexdigit() || matches!(b, b'.'|b':'|b'['|b']')) {
        return None;
    }
    let mut lines = request[..request.len()-3].split(|b| *b == b'\n');
    let upgrade = match lines.next()? {
        b"GET / HTTP/1.1\r" => false,
        b"GET /session HTTP/1.1\r" => true,
        _ => return None,
    };
    let mut seen = 0u16;
    let mut offset = 0u32;
    for line in lines {
        let line = line.strip_suffix(b"\r")?;
        if line.is_empty() || line.iter().any(|&c| c != b'\t' && !(32..=126).contains(&c)) { return None; }
        let colon = line.iter().position(|c| *c == b':')?;
        let name = &line[..colon];
        if name.is_empty() || !name.iter().all(|b| b.is_ascii_alphanumeric() || *b == b'-') { return None; }
        let value = trim(&line[colon+1..]);
        let field = if name.eq_ignore_ascii_case(b"Host") {
            if !same(value,host) { return None; }
            1
        } else if name.eq_ignore_ascii_case(b"Origin") {
            if !same(value.strip_prefix(b"http://")?,host) { return None; }
            2
        } else if name.eq_ignore_ascii_case(b"Upgrade") {
            if !upgrade || !value.eq_ignore_ascii_case(b"websocket") { return None; }
            4
        } else if name.eq_ignore_ascii_case(b"Connection") {
            if upgrade && !value.split(|c| *c == b',').any(|p| trim(p).eq_ignore_ascii_case(b"upgrade")) { return None; }
            8
        } else if name.eq_ignore_ascii_case(b"Sec-WebSocket-Version") {
            if !upgrade || value != b"13" { return None; }
            16
        } else if name.eq_ignore_ascii_case(b"Sec-WebSocket-Key") {
            if !upgrade || value.len()!=24 || !value.ends_with(b"==")
                || !value[..22].iter().all(|c| c.is_ascii_alphanumeric() || matches!(c,b'+'|b'/'))
                || !matches!(value[21],b'A'|b'Q'|b'g'|b'w') { return None; }
            offset=(value.as_ptr() as usize - request.as_ptr() as usize) as u32;
            32
        } else if name.eq_ignore_ascii_case(b"Sec-WebSocket-Protocol") {
            if !upgrade || value != b"remote-rium.v1" { return None; }
            64
        } else if name.eq_ignore_ascii_case(b"Sec-Fetch-Site") {
            if upgrade && value != b"same-origin" && value != b"same-site" { return None; }
            128
        } else if name.eq_ignore_ascii_case(b"Content-Length") || name.eq_ignore_ascii_case(b"Transfer-Encoding")
               || name.eq_ignore_ascii_case(b"Expect") || name.eq_ignore_ascii_case(b"Forwarded")
               || name.eq_ignore_ascii_case(b"X-Forwarded-For") || name.eq_ignore_ascii_case(b"X-Forwarded-Host") {
            return None;
        } else { continue; };
        if seen & field != 0 { return None; }
        seen |= field;
    }
    if !upgrade && seen & 1 == 1 { Some(1) }
    else if upgrade && seen & 127 == 127 { Some(2+offset) }
    else { None }
}

/// Return 1 for the static landing page, 2 + the validated 24-byte WebSocket key
/// offset for the browser transport, or 0 for any other request.
/// # Safety
/// The two byte arrays must remain valid for the supplied lengths during this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_web_request(p:*const u8, n:u32, h:*const u8, hn:u32) -> u32 {
    if p.is_null() || h.is_null() || n>8192 || hn>70 { return 0; }
    let request=unsafe {slice::from_raw_parts(p,n as usize)};
    let host=unsafe {slice::from_raw_parts(h,hn as usize)};
    inspect(request,host).unwrap_or(0)
}

/// Only small, final, client-masked binary messages and RFC 6455 control frames.
/// The first binary payload byte is the RR packet kind, followed by its original body.
#[unsafe(no_mangle)]
pub extern "C" fn rr_web_frame(first:u32, marker:u32, length:u32) -> u32 {
    if !(128..=254).contains(&marker) || length>65535 { return 0; }
    if (length<126 && marker!=128+length) || (length>=126 && marker!=254) { return 0; }
    match first {
        0x82 if length != 0 => 2,
        0x88 if length != 1 && length <= 125 => 8,
        0x89 if length <= 125 => 9,
        0x8a if length <= 125 => 10,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const HOST:&[u8]=b"100.80.32.10:47831";
    const WS:&str="GET /session HTTP/1.1\r\nHost: 100.80.32.10:47831\r\nConnection: keep-alive, Upgrade\r\nUPGRADE: WebSocket\r\nOrigin: http://100.80.32.10:47831\r\nSec-WebSocket-Protocol: remote-rium.v1\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n";
    #[test]
    fn browser_page_and_upgrade_are_distinct() {
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: 100.80.32.10:47831\r\n\r\n", HOST), Some(1));
        let offset=(inspect(WS.as_bytes(),HOST).unwrap()-2) as usize;
        assert_eq!(&WS.as_bytes()[offset..offset+24], b"dGhlIHNhbXBsZSBub25jZQ==");
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: [fd7a:115c:a1e0::42]:47831\r\n\r\n",b"[fd7a:115c:a1e0::42]:47831"),Some(1));
    }
    #[test]
    fn browser_requires_the_exact_socket_origin_and_subprotocol() {
        for (a,b) in [("Host:", "Other:"), ("Origin:", "Other:"), ("http://","https://"),
            ("100.80.32.10:47831","example.invalid:47831"), ("Host:", "Host: 100.80.32.10:47831\r\nHost:"),
            ("Connection:","Content-Length: 0\r\nConnection:"),("Connection:"," Transfer: x\r\nConnection:"),
            ("GET /session ","GET /session?x=1 "), ("remote-rium.v1","unknown"),
            ("Sec-WebSocket-Key:", "Sec-Fetch-Site: cross-site\r\nSec-WebSocket-Key:"),
            ("dGhlIHNhbXBsZSBub25jZQ==","broken"),("\r\n","\n")] {
            assert_eq!(inspect(WS.replace(a,b).as_bytes(),HOST),None);
        }
        assert_eq!(inspect(&[0;8193],HOST),None);
    }
    #[test]
    fn mobile_binary_and_control_envelopes_are_bounded() {
        for n in [1, 2, 125, 126, 4096, 65535] {
            assert_eq!(rr_web_frame(130, 128+n.min(126), n),2);
        }
        for (f,m,n) in [(2,129,1),(129,129,1),(130,1,1),(130,254,2),(130,255,65536),
                         (137,254,126),(194,129,1),(136,129,1)] {
            assert_eq!(rr_web_frame(f,m,n),0);
        }
        assert_eq!(rr_web_frame(137,128,0),9);
    }
}
