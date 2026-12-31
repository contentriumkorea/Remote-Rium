//! Opt-in desktop frames. Screen memory, the shadow buffer, and the planner belong to
//! one authorized session. Coordinates use the upper left pixel on both platforms.
use super::{jpeg_size, rr_capture_size, rr_jpeg, rr_size_ok};
use core::slice;

const LONG: u32 = 4096;
const SHORT: u32 = 2400;
const HEADER: usize = 18; // multiple of three so a WebView can skip a base64 prefix
const MAX_PATCH: u32 = 524_288;

#[unsafe(no_mangle)]
pub extern "C" fn rr_detail_size(width: u32, height: u32) -> u32 {
    let (a,b) = (width.max(height),width.min(height));
    if a>65_535 || b<2 { return 0; }
    let (w,h) = if a<=LONG && b<=SHORT { (a,b) }
        else if a*SHORT>=b*LONG { (LONG, (b*LONG+a/2)/a) }
        else { ((a*SHORT+b/2)/b, SHORT) };
    if w<2 || h<2 { return 0; }
    if width>=height { (w<<16)|h } else { (h<<16)|w }
}

fn valid(w:u32,h:u32)->bool {
    w>=2 && h>=2 && w.max(h)<=LONG && w.min(h)<=SHORT
}

fn rect(x:u32,y:u32,w:u32,h:u32)->u64 {
    ((x as u64)<<48) | ((y as u64)<<32) | ((w as u64)<<16) | h as u64
}

// Source is a read-only BGRA bitmap. Shadow is writable, tightly packed, and does
// not alias it. Neither pointer is kept. A changed row is copied only once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_changed(source:*const u8, bytes:u32, pitch:u32, w:u32, h:u32,
                                    shadow:*mut u8, capacity:u32) -> u64 {
    if !valid(w,h) || source.is_null() || shadow.is_null() || pitch < w*4 ||
        pitch>65536 || bytes<pitch*(h-1)+w*4 || capacity<w*h*4 {
        return u64::MAX;
    }
    let current=unsafe{slice::from_raw_parts(source,(pitch*(h-1)+w*4) as usize)};
    let previous=unsafe{slice::from_raw_parts_mut(shadow,(w*h*4) as usize)};
    let row=(w*4) as usize;
    let (mut left,mut top,mut right,mut bottom)=(row,h,0usize,0);
    for y in 0..h {
        let a=(pitch*y) as usize;
        let b=row*y as usize;
        let src=&current[a..a+row];
        let dst=&mut previous[b..b+row];
        // Fixed-width loads avoid a C runtime dependency in the freestanding Windows DLL.
        let mut any=false;
        let (pixels,tail)=src.as_chunks::<16>();
        let (old,old_tail)=dst.as_chunks_mut::<16>();
        for (i,(a,b)) in pixels.iter().zip(old.iter_mut()).enumerate() {
            if u128::from_ne_bytes(*a)!=u128::from_ne_bytes(*b) {
                *b=*a; any=true; left=left.min(i*16); right=right.max(i*16+16);
            }
        }
        for (v,t) in tail.iter().zip(old_tail.iter_mut()) {
            if *v!=*t {
                *t=*v; any=true; left=left.min(row-tail.len()); right=row;
            }
        }
        if any {top=top.min(y); bottom=y+1;}
    }
    if top==h {return 0;}
    // Align to JPEG MCU boundaries. This also leaves room around a moving cursor.
    let x=(left as u32/4)&!15;
    let y=top&!15;
    let xmax=((right as u32).div_ceil(64)*16).min(w);
    let ymax=(bottom.div_ceil(16)*16).min(h);
    rect(x,y,xmax-x,ymax-y)
}

#[repr(C)]
#[derive(Default)]
pub struct VideoState {
    width:u32, height:u32, movement:u32, refined_at:u32, next_row:u32,
    preview:u32, throttled:u32, slow_at:u32, codec:u32, burst:u32, part:u32,
}
#[repr(C)]
#[derive(Default, Clone, Copy, Debug, PartialEq, Eq)]
pub struct VideoPlan {
    x:u32,y:u32,width:u32,height:u32,mode:u32,
}

const JPEG:u32=1;
const EXACT:u32=2;
const POLISH:u32=3;
const PREVIEW:u32=4;
const MOTION:u32=5;

// The wire stays ordered and only carries two unacknowledged pictures. The
// preview is allowed only during sustained motion while writes or acks stall.
// It always yields to a full native frame on settling, even with no new sample.
fn schedule(s:&mut VideoState,w:u32,h:u32,dirty:u64,now:u32,delay:u32) -> Option<VideoPlan> {
    if !valid(w,h) || dirty==u64::MAX {return None;}
    let full=VideoPlan{x:0,y:0,width:w,height:h,mode:JPEG};
    if s.width!=w || s.height!=h {
        *s=VideoState{width:w,height:h,movement:now,codec:s.codec,..VideoState::default()};
        return Some(VideoPlan{mode: if w*h<=MAX_PATCH {EXACT}else{JPEG},..full});
    }
    if delay>=85 {s.throttled=1; s.slow_at=now;}
    if s.throttled!=0 && now.wrapping_sub(s.slow_at)>900 {s.throttled=0;}
    let age=now.wrapping_sub(s.movement);
    if dirty!=0 {
        let (x,y,dx,dy)=((dirty>>48) as u32,(dirty>>32) as u16 as u32,
                           (dirty>>16) as u16 as u32,dirty as u16 as u32);
        if dx==0 || dy==0 || x+dx>w || y+dy>h {return None;}
        let area=dx*dy;
        if s.preview!=0 && age>=210 && area<=MAX_PATCH {
            s.preview=0; s.next_row=0; s.part=0; s.refined_at=now;
            return Some(full);
        }
        let moving=area>196_608 || (s.preview==2 && area>65_536 && age<210);
        if moving {
            // A single large repaint can be a window switch. Start the real-time codec
            // only for continuing motion. Never shrink the desktop's coordinate space.
            let video=matches!(s.codec,3|4) && (w|h)&1==0 && w.min(h)>=64 &&
                s.burst!=0 && age<260;
            s.burst=1;
            if video {
                s.movement=now; s.next_row=0; s.part=0; s.preview=2;
                return Some(VideoPlan{mode:MOTION,..full});
            }
        }
        if area<=196_608 {
            return Some(VideoPlan{x,y,width:dx,height:dy,mode:EXACT});
        }
        s.movement=now; s.next_row=0; s.part=0;
        if area*4>=w*h*3 && s.throttled!=0 && age<1300 && rr_capture_size(w,h)!=((w<<16)|h) {
            s.preview=1;
            return Some(VideoPlan{mode:PREVIEW,..full});
        }
        if area*4>=w*h*3 {
            s.preview=0;
            return Some(full);
        }
        return Some(VideoPlan{x,y,width:dx,height:dy,mode:JPEG});
    }
    if age>=210 && s.preview!=0 {
        s.preview=0; s.next_row=0; s.part=0; s.refined_at=now;
        return Some(full);
    }
    let interval=match (s.throttled!=0,s.part!=0) {
        (false,false)=>40, (true,false)=>130,
        (false,true)=>14, (true,true)=>44,
    };
    if age>=280 && s.next_row<h && now.wrapping_sub(s.refined_at)>=interval {
        // Always recrop the latest surface. Motion or a resize clears pending
        // work, and a small cursor update can take priority without losing it.
        let y=s.next_row;
        let height=(MAX_PATCH/w).min(h-y);
        let (x,width)=if (1..=PARTS).contains(&s.part) {
            let left=w*(s.part-1)/PARTS;
            let right=w*s.part/PARTS;
            s.part=if s.part==PARTS {0} else {s.part+1};
            (left,right-left)
        } else {
            s.part=0;
            (0,w)
        };
        if s.part==0 { s.next_row+=height; }
        s.refined_at=now;
        return Some(VideoPlan{x,y,width,height,mode:POLISH});
    }
    Some(VideoPlan::default())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_video_step(state:*mut VideoState,w:u32,h:u32,dirty:u64,now:u32,delay:u32,
                                       plan:*mut VideoPlan) -> u32 {
    if state.is_null() || plan.is_null() {return 0;}
    let Some(next)=schedule(unsafe{&mut *state},w,h,dirty,now,delay) else {return 0;};
    unsafe {plan.write(next)};
    1
}

const BAND_BYTES:u32=256*1024;
const PARTS:u32=4;

// A dense photo or video beside an editor can make a whole PNG band too
// large. Give each quarter one chance using a share of the original budget.
// The caller reports synchronously on the single capture worker. Neither
// platform holds a stale tile or submits an unbounded retry queue.
fn polish(s:&mut VideoState,p:VideoPlan,size:u32) -> bool {
    if p.mode!=POLISH || !valid(s.width,s.height) || p.width==0 || p.height==0 ||
       p.x.saturating_add(p.width)>s.width || p.y.saturating_add(p.height)>s.height ||
       p.width*p.height>MAX_PATCH {return false;}
    if p.width<s.width {return (1..=BAND_BYTES/PARTS).contains(&size);}
    if s.part!=0 || p.y+p.height!=s.next_row {return false;}
    if (1..=BAND_BYTES).contains(&size) {return true;}
    if s.width>=PARTS*64 {
        s.next_row=p.y;
        s.part=1;
    }
    false
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_video_polish(state:*mut VideoState,plan:*const VideoPlan,size:u32)->u32 {
    if state.is_null() || plan.is_null() {return 0;}
    let p=unsafe{plan.read()};
    polish(unsafe{&mut *state},p,size) as u32
}

// Check the bounded true-colour PNG subset emitted by Core Image and GDI+.
// No animation frames, indexed palettes, interlacing or secondary images.
fn png_ok(a:&[u8],w:u32,h:u32)->bool {
    if a.len()<57 || w*h>MAX_PATCH || !a.starts_with(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR") ||
        a[16..20]!=w.to_be_bytes() || a[20..24]!=h.to_be_bytes() || a[24]!=8 ||
        !matches!(a[25],2|6) || a[26..29]!=[0,0,0] {return false;}
    let mut at=33;
    let mut data=false;
    let mut metadata=0;
    let mut count=0;
    while at+12<=a.len() && count<1024 {
        let n=u32::from_be_bytes([a[at],a[at+1],a[at+2],a[at+3]]) as usize;
        if n>a.len()-at-12 {return false;}
        match &a[at+4..at+8] {
            b"IDAT" => data|=n>0,
            b"IEND" => return data && n==0 && at+12==a.len(),
            b"iCCP"|b"gAMA"|b"cHRM"|b"sRGB"|b"pHYs"|b"bKGD"|b"sBIT"|b"tEXt"|b"eXIf"|b"cICP" => {
                metadata+=n+12;
                if metadata>65536 {return false;}
            }
            _=>return false,
        }
        at+=n+12;count+=1;
    }
    false
}

fn detail_ok(a:&[u8])->bool {
    if a.len()<HEADER+6 || !a.starts_with(b"RRD\x01") {return false;}
    let word=|i:usize| u16::from_be_bytes([a[i],a[i+1]]) as u32;
    let (w,h,x,y,dx,dy)=(word(4),word(6),word(8),word(10),word(12),word(14));
    if !valid(w,h) || dx==0 || dy==0 || x+dx>w || y+dy>h {return false;}
    let body=&a[HEADER..];
    match (a[16],a[17]) {
        (1,0) => jpeg_size(body)==Some((dx,dy)),
        (1,1) if dx==w && dy==h => {
            let legacy=rr_capture_size(w,h);
            legacy!=0 && jpeg_size(body)==Some((legacy>>16,legacy&0xffff))
        }
        (2,0) => png_ok(body,dx,dy),
        // Only Annex B access units, and only on full even-sized canvases.
        // Display.js also checks the exact SPS crop before creating a decoder.
        (3|4,0|1) if dx==w && dy==h && (w|h)&1==0 && w.min(h)>=64 => {
            let Some(nal)=body.strip_prefix(&[0,0,0,1]).or_else(||body.strip_prefix(&[0,0,1])) else {return false;};
            if nal[0]&0x80!=0 {return false;}
            if a[16]==3 { matches!(nal[0]&31,1|5..=9) }
            else { nal[1]&7!=0 && matches!(nal[0]>>1,0..=9|16..=21|32..=35|39|40) }
        }
        _=>false,
    }
}

// The exact 18-byte header is emitted by both native hosts. Regular JPEGs
// remain subject to the original, narrower pixel limit.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_picture(p:*const u8,n:u32)->u32 {
    if p.is_null() || rr_size_ok(8,n)==0 {return 0;}
    let a=unsafe {slice::from_raw_parts(p,n as usize)};
    if a.starts_with(&[0xff,0xd8]) {return unsafe{rr_jpeg(p,n)};}
    u32::from(detail_ok(a))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detail_retina_portrait_wide_and_small() {
        for (w,h,x,y) in [(1920,1080,1920,1080),(3840,2160,3840,2160),
            (2160,3840,2160,3840),(3456,2234,3456,2234),(5120,2880,4096,2304),
            (2880,5120,2304,4096),(6000,6000,2400,2400),(5120,1440,4096,1152)] {
            assert_eq!(rr_detail_size(w,h),(x<<16)|y);
        }
        for (w,h) in [(1,1),(0,0),(65536,10),(u32::MAX,2160),(2,65535)] {
            assert_eq!(rr_detail_size(w,h),0);
        }
        for w in (2..65536).step_by(137) {
            for h in (2..65536).step_by(193) {
                let packed=rr_detail_size(w,h);
                if packed==0 {continue;}
                let (x,y)=(packed>>16,packed&65535);
                assert!(valid(x,y) && x<=w && y<=h);
                assert!((x*h).abs_diff(y*w)<=w.max(h)/2);
                assert_eq!(rr_detail_size(h,w),(y<<16)|x);
            }
        }
    }

    #[test]
    fn compare_excludes_padding_and_owns_no_screen_memory() {
        let mut src=[0u8; 96*17];
        let mut old=[0u8; 19*17*4];
        fn changed(src:&[u8],old:&mut [u8])->u64 {
            unsafe{rr_changed(src.as_ptr(),src.len() as u32,96,19,17,old.as_mut_ptr(),old.len() as u32)}
        }
        src[88]=1;
        assert_eq!(changed(&src,&mut old),0);
        src[96*16+75]=31;
        assert_eq!(changed(&src,&mut old),rect(16,16,3,1));
        assert_eq!(old.last(),Some(&31));
        assert_eq!(changed(&src,&mut old),0);
        src[0]=1; src[96*16+75]=0;
        assert_eq!(changed(&src,&mut old),rect(0,0,19,17));
        assert_eq!(changed(&src[..96*16+75],&mut old),u64::MAX);
        assert_eq!(changed(&src,&mut old[..1100]),u64::MAX);
        assert_eq!(unsafe{rr_changed(core::ptr::null(),0,96,19,17,old.as_mut_ptr(),1292)},u64::MAX);
    }

    #[test]
    fn motion_needs_negotiation_and_restores_still_without_capture() {
        let mut s=VideoState::default();
        let full=rect(0,0,3840,2160);
        let step=|s:&mut VideoState,d,t,l| schedule(s,3840,2160,d,t,l).unwrap().mode;
        assert_eq!(step(&mut s,full,1000,0),JPEG);
        assert_eq!(step(&mut s,full,1100,0),JPEG);
        assert_eq!(step(&mut s,full,1120,110),PREVIEW);
        assert_eq!(step(&mut s,0,1329,0),0);
        assert_eq!(step(&mut s,0,1330,0),JPEG);
        s.codec=4;
        assert_eq!(step(&mut s,full,5000,0),JPEG);
        assert_eq!(step(&mut s,full,5020,0),MOTION);
        assert_eq!(step(&mut s,rect(12,14,3,2),5040,0),EXACT);
        assert_eq!(step(&mut s,0,5230,0),JPEG);
        assert_eq!(step(&mut s,0,5310,0),POLISH);
        assert_eq!(step(&mut s,full,5400,0),JPEG);
        assert_eq!(step(&mut s,full,5417,0),MOTION);
        assert_eq!(step(&mut s,rect(0,0,48,16),5640,0),JPEG);
        assert!(schedule(&mut s,3840,2160,rect(3839,0,2,1),5641,0).is_none());
        assert!(schedule(&mut s,3840,2160,u64::MAX,5642,0).is_none());
    }

    #[test]
    fn bounded_polish_covers_each_scanline_across_clock_wrap() {
        for (w,h) in [(4096,2400),(1440,2560),(2200,1301),(320,180)] {
            let mut s=VideoState::default();
            let mut t=u32::MAX-140;
            schedule(&mut s,w,h,0,t,0).unwrap();
            t=t.wrapping_add(280);
            let mut y=0;
            while y<h {
                let p=schedule(&mut s,w,h,0,t,0).unwrap();
                assert_eq!((p.mode,p.x,p.y,p.width),(POLISH,0,y,w));
                assert!(p.height>0 && p.width*p.height<=MAX_PATCH);
                y+=p.height; t+=40;
            }
            assert_eq!(y,h);
            assert_eq!(schedule(&mut s,w,h,0,t,0).unwrap().mode,0);
        }
    }

    #[test]
    fn oversize_strips_split_once_and_preserve_odd_edges() {
        for (w,h) in [(3840,2160),(4095,2159),(1199,2501),(320,180)] {
            let mut s=VideoState::default();
            let mut t=u32::MAX-300;
            schedule(&mut s,w,h,0,t,0).unwrap();
            let mut top=0;
            while top<h {
                t=t.wrapping_add(300);
                let whole=schedule(&mut s,w,h,0,t,0).unwrap();
                assert_eq!((whole.x,whole.y,whole.width,whole.mode),(0,top,w,POLISH));
                assert!(!polish(&mut s,whole,BAND_BYTES+1));
                let mut left=0;
                let mut sum=0;
                for column in 0..PARTS {
                    t=t.wrapping_add(14);
                    let p=schedule(&mut s,w,h,0,t,0).unwrap();
                    assert_eq!((p.x,p.y,p.height,p.mode),(left,top,whole.height,POLISH));
                    assert!(p.width>0);
                    left+=p.width;
                    let bytes=BAND_BYTES/PARTS+column%2;
                    if polish(&mut s,p,bytes) {sum+=bytes;}
                }
                assert_eq!(left,w);
                assert_eq!(sum,BAND_BYTES/2);
                assert_eq!(s.part,0);
                top+=whole.height;
            }
            assert_eq!(top,h);
            assert_eq!(schedule(&mut s,w,h,0,t.wrapping_add(600),0).unwrap().mode,0);
        }
    }

    #[test]
    fn mixed_refresh_yields_to_pointer_motion_and_resize() {
        let mut s=VideoState::default();
        let step=|s:&mut VideoState,d,t,l| schedule(s,3840,2160,d,t,l).unwrap();
        assert_eq!(step(&mut s,0,1,0).mode,JPEG);
        let p=step(&mut s,0,350,100);
        assert!(!polish(&mut s,p,0));
        assert_eq!(step(&mut s,0,393,0).mode,0);
        let cursor=step(&mut s,rect(21,18,32,32),394,0);
        assert_eq!(cursor.mode,EXACT);
        assert_eq!(s.part,1);
        let part=step(&mut s,0,395,0);
        assert!(polish(&mut s,part,100));
        assert_eq!(s.part,2);
        assert!(step(&mut s,rect(0,0,3840,2160),401,0).mode!=POLISH);
        assert_eq!(s.part,0);
        assert_eq!(step(&mut s,0,620,0).mode,JPEG);
        let stripe=step(&mut s,0,760,0);
        assert!(!polish(&mut s,stripe,800000));
        assert_eq!(s.part,1);
        assert_eq!(schedule(&mut s,1200,2000,0,761,0).unwrap().mode,JPEG);
        assert_eq!((s.next_row,s.part),(0,0));
        assert!(!polish(&mut s,stripe,800000));
        assert_eq!(s.part,0);
        assert_eq!(unsafe{rr_video_polish(&mut s,core::ptr::null(),1)},0);
    }

    #[test]
    fn whole_strip_that_fits_is_never_duplicated() {
        let mut s=VideoState::default();
        schedule(&mut s,3840,2160,0,0,0).unwrap();
        let p=schedule(&mut s,3840,2160,0,289,0).unwrap();
        assert!(polish(&mut s,p,BAND_BYTES));
        let q=schedule(&mut s,3840,2160,0,340,0).unwrap();
        assert_eq!((q.y,q.width),(p.height,p.width));
        assert!(!polish(&mut s,p,BAND_BYTES+1));
        assert_eq!(s.part,0);
    }

    #[test]
    fn reject_oversized_or_partial_video_and_bad_images() {
        let mut p=[0;48];
        p[..18].copy_from_slice(b"RRD\x01\x0f\0\x08\x70\0\0\0\0\x0f\0\x08\x70\x03\x01");
        p[18..23].copy_from_slice(&[0,0,0,1,39]);
        assert!(detail_ok(&p));
        for (pos,v) in [(0,0),(3,2),(4,17),(9,1),(10,3),(12,3),(13,1),(14,0),
                        (16,0),(16,1),(16,2),(16,7),(17,2),(18,33),(21,4),(22,255)] {
            let mut invalid=p;invalid[pos]=v;
            assert!(!detail_ok(&invalid),"{pos}");
        }
        for n in 0..24 {assert!(!detail_ok(&p[..n]));}
        assert_eq!(unsafe{rr_picture(core::ptr::null(),40)},0);
    }
}
