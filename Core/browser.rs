//! Direct traffic and the private Serve backend have separate trust boundaries.
//! Only a confirmed, loopback-only foreground proxy supplies an HTTPS origin.
//! The short address is strictly a redirect. It cannot carry a session.
use core::slice;

fn same(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).all(|(x, y)| x == y)
}
fn trim(mut b: &[u8]) -> &[u8] {
    while matches!(b.first(), Some(b' ' | b'\t')) { b = &b[1..]; }
    while matches!(b.last(), Some(b' ' | b'\t')) { b = &b[..b.len()-1]; }
    b
}

// Only the OS's verified Tailscale inventory supplies this name. No lookup or
// guessing from an incoming Host header. The port must still be our assigned one.
fn alias(value: &[u8], host: &[u8], dns: &[u8]) -> bool {
    if dns.is_empty() || dns.len()>253 ||
        unsafe { super::rr_hostname(dns.as_ptr().cast(),dns.len() as u32) } as usize != dns.len() {
        return false;
    }
    let raw=if host.is_empty() { value } else {
        let Some(colon) = host.iter().rposition(|&c| c == b':') else { return false; };
        let Some(n)=value.len().checked_sub(host.len()-colon) else {return false;};
        if !same(&value[n..],&host[colon..]) {return false;}
        &value[..n]
    };
    let name=raw.strip_suffix(b".").unwrap_or(raw);
    name.eq_ignore_ascii_case(dns) ||
        (name.iter().any(u8::is_ascii_alphabetic) && !name.eq_ignore_ascii_case(b"localhost")
         && dns.split(|c| *c==b'.').next().is_some_and(|label| label.eq_ignore_ascii_case(name)))
}

fn inspect(request: &[u8], host: &[u8], dns: &[u8]) -> Option<u32> {
    route(request,host,dns,None,&mut [])
}

// None: numeric IP and port. Some(empty): redirect-only. Some(prefix):
// Serve must have rewritten the path using this instance's random routing prefix.
fn route(request:&[u8], host:&[u8], dns:&[u8], prefix:Option<&[u8]>, peer:&mut [u8]) -> Option<u32> {
    let shortcut=prefix==Some(&[][..]);
    let secure=prefix.is_some() && !shortcut;
    if secure && (dns.len()>253 || dns.is_empty() || peer.len()!=46 ||
        unsafe{super::rr_hostname(dns.as_ptr().cast(),dns.len() as u32)} as usize!=dns.len()) {
        return None;
    }
    if !(16..=8192).contains(&request.len()) || !request.ends_with(b"\r\n\r\n")
        || (!secure && !(4..=70).contains(&host.len()))
        || !host.iter().all(|b| b.is_ascii_hexdigit() || matches!(b, b'.'|b':'|b'['|b']')) {
        return None;
    }
    let mut lines = request[..request.len()-3].split(|b| *b == b'\n');
    let path=lines.next()?.strip_prefix(b"GET /")?.strip_suffix(b" HTTP/1.1\r")?;
    let path=if secure {
        let key=prefix?;
        if key.len()!=32 || !key.iter().all(u8::is_ascii_hexdigit) { return None; }
        if !same(path.get(..32)?,key) {return None;}
        path[32..].strip_prefix(b"/")?
    } else { path };
    let upgrade = match path {
        b"" => false,
        b"session" if !shortcut => true,
        _ => return None,
    };
    let mut seen = 0u16;
    let mut offset = 0u32;
    let mut redirect = shortcut;
    let mut manual = false;
    for line in lines {
        let line = line.strip_suffix(b"\r")?;
        if line.is_empty() || line.iter().any(|&c| c != b'\t' && !(32..=126).contains(&c)) { return None; }
        let colon = line.iter().position(|c| *c == b':')?;
        let name = &line[..colon];
        if name.is_empty() || !name.iter().all(|b| b.is_ascii_alphanumeric() || *b == b'-') { return None; }
        let value = trim(&line[colon+1..]);
        let field = if name.eq_ignore_ascii_case(b"Host") {
            if secure {
                if !value.strip_suffix(b":443").unwrap_or(value).eq_ignore_ascii_case(dns) {return None;}
            } else if shortcut {
                let h=value.strip_suffix(b":80").unwrap_or(value);
                if !h.eq_ignore_ascii_case(host) && !alias(h,b"",dns) {return None;}
            } else if !same(value,host) {
                if upgrade || !alias(value,host,dns) { return None; }
                redirect=true;
            }
            1
        } else if name.eq_ignore_ascii_case(b"Origin") {
            if secure {
                if !same(value.strip_prefix(b"https://")?,dns) {return None;}
            } else if !same(value.strip_prefix(b"http://")?,host) { return None; }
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
            if !upgrade && value != b"none" && value != b"same-origin" { manual=true; }
            128
        } else if !upgrade && name.eq_ignore_ascii_case(b"Sec-Fetch-Dest") {
            if value!=b"document" { manual=true; }
            256
        } else if !upgrade && (name.eq_ignore_ascii_case(b"Purpose") ||
            name.eq_ignore_ascii_case(b"Sec-Purpose") || name.eq_ignore_ascii_case(b"X-Purpose") ||
            name.eq_ignore_ascii_case(b"X-Moz") || name.eq_ignore_ascii_case(b"Referer")) {
            // Speculative loads and links from another page must never claim a desktop.
            manual=true;
            continue;
        } else if secure && name.eq_ignore_ascii_case(b"X-Forwarded-Proto") {
            if value!=b"https" {return None;}
            512
        } else if secure && name.eq_ignore_ascii_case(b"X-Forwarded-Host") {
            if !value.strip_suffix(b":443").unwrap_or(value).eq_ignore_ascii_case(dns) {return None;}
            1024
        } else if secure && name.eq_ignore_ascii_case(b"X-Forwarded-For") {
            if value.is_empty() || value.len()>=peer.len() {return None;}
            // Validate while copying. The freestanding Windows DLL has no C runtime.
            for (out,&v) in peer.iter_mut().zip(value) {
                if !v.is_ascii_hexdigit() && !matches!(v,b':'|b'.') {return None;}
                *out=v;
            }
            peer[value.len()]=0;
            2048
        } else if secure && name.eq_ignore_ascii_case(b"Tailscale-User-Login") {
            if value.is_empty() {return None;}
            4096
        } else if name.eq_ignore_ascii_case(b"Tailscale-Funnel-Request") ||
               name.eq_ignore_ascii_case(b"X-Forwarded-Proto") ||
               name.eq_ignore_ascii_case(b"Content-Length") || name.eq_ignore_ascii_case(b"Transfer-Encoding")
               || name.eq_ignore_ascii_case(b"Expect") || name.eq_ignore_ascii_case(b"Forwarded")
               || name.eq_ignore_ascii_case(b"X-Forwarded-For") || name.eq_ignore_ascii_case(b"X-Forwarded-Host") {
            return None;
        } else { continue; };
        if seen & field != 0 { return None; }
        seen |= field;
    }
    if secure && seen & 7680 != 7680 {return None;}
    if !upgrade && seen & 1 == 1 { Some(1 + redirect as u32 + 2 * manual as u32) }
    else if upgrade && seen & 127 == 127 { Some(2+offset) }
    else { None }
}

/// 1: direct page, 2: canonical redirect, 3/4: same but require a user tap.
/// WebSocket upgrades return 2 + the validated key offset (always >4). Reject with 0.
/// # Safety
/// All supplied byte arrays must remain valid for the supplied lengths during this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_web_request(p:*const u8, n:u32, h:*const u8, hn:u32, d:*const u8, dn:u32) -> u32 {
    if p.is_null() || h.is_null() || n>8192 || hn>70 || dn>253 || (dn>0 && d.is_null()) { return 0; }
    let request=unsafe {slice::from_raw_parts(p,n as usize)};
    let host=unsafe {slice::from_raw_parts(h,hn as usize)};
    let dns=if dn==0 { &[] } else { unsafe {slice::from_raw_parts(d,dn as usize)} };
    inspect(request,host,dns).unwrap_or(0)
}

/// Accept only a document request for an address actually assigned to this machine.
/// # Safety
/// The supplied byte arrays must remain valid for their respective lengths.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_web_shortcut(p:*const u8,n:u32,h:*const u8,hn:u32,d:*const u8,dn:u32)->u32 {
    if p.is_null()||h.is_null()||d.is_null()||n>8192||hn>70||dn>253 {return 0;}
    let (data,ip,dns)=unsafe{(slice::from_raw_parts(p,n as usize),slice::from_raw_parts(h,hn as usize),
        slice::from_raw_parts(d,dn as usize))};
    route(data,ip,dns,Some(b""),&mut []).unwrap_or(0)
}

/// The native receiver independently verifies the returned source with Tailscale
/// and checks the current machine, peer, permissions and session before serving.
/// # Safety
/// Each input spans its supplied length. The routing prefix spans 32 bytes, the
/// distinct writable output spans 46 bytes and is ignored on any failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_web_serve(p:*const u8,n:u32,d:*const u8,dn:u32,
                                    key:*const u8,source:*mut u8)->u32 {
    if p.is_null() || d.is_null() || key.is_null() || source.is_null() || n>8192 || dn>253 {return 0;}
    let (data,dns,token,peer)=unsafe{(slice::from_raw_parts(p,n as usize),slice::from_raw_parts(d,dn as usize),
        slice::from_raw_parts(key,32),slice::from_raw_parts_mut(source,46))};
    route(data,b"",dns,Some(token),peer).unwrap_or(0)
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
    const DNS:&[u8]=b"studio.example.ts.net";
    fn inspect(request:&[u8],host:&[u8])->Option<u32>{super::inspect(request,host,DNS)}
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
    fn assigned_name_redirects_only_the_document() {
        let page=b"GET / HTTP/1.1\r\nHost: studio.example.ts.net:47831\r\n\r\n";
        assert_eq!(inspect(page,HOST),Some(2));
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: Studio:47831\r\n\r\n",HOST),Some(2));
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: STUDIO.EXAMPLE.TS.NET.:47831\r\n\r\n",HOST),Some(2));
        assert_eq!(super::inspect(page,HOST,b""),None);
        assert_eq!(super::inspect(page,HOST,b"another.example.ts.net"),None);
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: studio:80\r\n\r\n",HOST),None);
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: studio.example.ts.net.invalid:47831\r\n\r\n",HOST),None);
        assert_eq!(inspect(WS.replace("100.80.32.10","studio.example.ts.net").as_bytes(),HOST),None);
    }
    #[test]
    fn typed_navigation_and_speculative_loads_are_distinct() {
        assert_eq!(inspect(b"GET / HTTP/1.1\r\nHost: 100.80.32.10:47831\r\nSec-Fetch-Site: none\r\nSec-Fetch-Dest: document\r\n\r\n",HOST),Some(1));
        for h in ["Purpose: prefetch","Sec-Purpose: prefetch;prerender","X-Purpose: preview",
            "Sec-Fetch-Site: cross-site","Sec-Fetch-Dest: iframe","Referer: https://example.invalid/"] {
            let doc=std::format!("GET / HTTP/1.1\r\nHost: 100.80.32.10:47831\r\n{h}\r\n\r\n");
            assert_eq!(inspect(doc.as_bytes(),HOST),Some(3));
            assert_eq!(inspect(doc.replace("100.80.32.10","studio").as_bytes(),HOST),Some(4));
        }
    }
    #[test]
    fn short_url_is_only_a_redirect() {
        for host in ["100.80.32.10","100.80.32.10:80","studio","STUDIO.EXAMPLE.TS.NET"] {
            let page=std::format!("GET / HTTP/1.1\r\nHost: {host}\r\n\r\n");
            assert_eq!(route(page.as_bytes(),b"100.80.32.10",DNS,Some(b""),&mut []),Some(2));
        }
        assert_eq!(route(WS.as_bytes(),HOST,DNS,Some(b""),&mut []),None);
        assert_eq!(route(b"GET / HTTP/1.1\r\nHost: wrong\r\n\r\n",b"100.80.32.10",DNS,Some(b""),&mut []),None);
    }
    #[test]
    fn loopback_serve_needs_current_route_identity_and_origin() {
        let token=b"0123456789abcdef0123456789abcdef";
        let document="GET /0123456789abcdef0123456789abcdef/ HTTP/1.1\r\nHost: studio.example.ts.net\r\nX-Forwarded-Host: studio.example.ts.net\r\nX-Forwarded-Proto: https\r\nX-Forwarded-For: 100.80.32.12\r\nTailscale-User-Login: example\r\n\r\n";
        let ws=document.replace("/ HTTP","/session HTTP").replace("\r\n\r\n","\r\n")
            +&WS.split_once("Connection:").map(|(_,s)|std::format!("Connection:{s}")).unwrap()
                .replace("http://100.80.32.10:47831","https://studio.example.ts.net");
        let mut ip=[0u8;46];
        let mut parse=|data:&str|route(data.as_bytes(),b"",DNS,Some(token),&mut ip);
        assert_eq!(parse(document),Some(1));
        for (a,b) in [("X-Forwarded-Host","Wrong"), ("https:","http:"),("Proto: https","Proto: http"),
            ("Tailscale-User-Login","Wrong"),("100.80.32.12","100.80.32.12, 1.2.3.4"),("0123","0124"),
            ("X-Forwarded-For:","X-Forwarded-For: 100.80.32.11\r\nX-Forwarded-For:"),
            ("Origin:","Tailscale-Funnel-Request: ?1\r\nOrigin:"),("studio.","another.")] {
            assert_eq!(parse(&ws.replace(a,b)),None);
        }
        assert_eq!(super::inspect(document.as_bytes(),HOST,DNS),None);
        let offset=(parse(&ws).unwrap()-2) as usize;
        assert_eq!(&ws.as_bytes()[offset..offset+24],b"dGhlIHNhbXBsZSBub25jZQ==");
        assert_eq!(ip.split(|b| *b==0).next().unwrap(),b"100.80.32.12");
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
