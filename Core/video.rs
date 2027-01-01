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

// A few distant changes can enclose a whole desktop. Keep a tight bound
// on the extra work, even for a fully changing 4K surface. We never allocate
// tiles or keep pixel addresses between calls.
#[derive(Default,Clone,Copy)]
struct Region { left:u32, top:u32, right:u32, bottom:u32 }
impl Region {
    fn include(&mut self,x:u32,y:u32,end:u32) {
        if self.right==0 { *self=Self{left:x,top:y,right:end,bottom:y+1};return; }
        self.left=self.left.min(x);
        self.top=self.top.min(y);
        self.right=self.right.max(end);
        self.bottom=self.bottom.max(y+1);
    }
    fn close(self,x:u32,y:u32)->bool {
        self.right==0 || (x+48>=self.left && y+48>=self.top &&
            x<=self.right+48 && y<=self.bottom+48)
    }
    fn contains(self,r:Self)->bool {
        r.left>=self.left && r.top>=self.top && r.right<=self.right && r.bottom<=self.bottom
    }
    fn overlaps(self,r:Self)->bool {
        self.left<r.right && r.left<self.right && self.top<r.bottom && r.top<self.bottom
    }
    fn separate(self,r:Self)->bool {
        self.right+16<=r.left || r.right+16<=self.left ||
        self.bottom+16<=r.top || r.bottom+16<=self.top
    }
    fn aligned(self,w:u32,h:u32)->Self {
        Self{left:self.left&!15,top:self.top&!15,
            right:(self.right.div_ceil(16)*16).min(w),bottom:(self.bottom.div_ceil(16)*16).min(h)}
    }
    fn pack(self)->u64 {
        rect(self.left,self.top,self.right-self.left,self.bottom-self.top)
    }
    fn area(self)->u32 { (self.right-self.left)*(self.bottom-self.top) }
    fn unpack(value:u64,w:u32,h:u32)->Option<Self>{
        if value==0 {return Some(Self::default());}
        let left=(value>>48) as u32;
        let top=(value>>32) as u16 as u32;
        let right=left+(value>>16) as u16 as u32;
        let bottom=top+value as u16 as u32;
        (left<right&&top<bottom&&right<=w&&bottom<=h).then_some(Self{left,top,right,bottom})
    }
}
const MAX_REGIONS:usize=4;
struct Sparse {
    regions:[Region;MAX_REGIONS], used:usize, remaining:u32,
}
impl Sparse {
    fn add(&mut self,x:u32,y:u32,end:u32) {
        self.remaining-=1;
        for r in &mut self.regions[..self.used] {
            if r.close(x,y) { r.include(x,y,end);return; }
        }
        if self.used==MAX_REGIONS { self.remaining=0;return; }
        self.regions[self.used].include(x,y,end);
        self.used+=1;
    }
    // Before a decoder has a position, one blinking caret can make the
    // first rectangle as big as the desktop. Join nearby changed runs,
    // keeping the ordinary sparse diff and its complete fallback intact.
    // Bound the work to four boxes and at most four runs per row on average.
    fn span(&mut self,left:u32,y:u32,right:u32) {
        self.remaining-=1;
        let mut piece=Region{left,top:y,right,bottom:y+1};
        let mut i=0;
        while i<self.used {
            let r=self.regions[i];
            if piece.right+96<r.left || r.right+96<piece.left ||
               piece.bottom+64<r.top || r.bottom+64<piece.top {i+=1;continue;}
            piece=join(piece,r);
            self.used-=1;
            self.regions[i]=self.regions[self.used];
            // A run can bridge two previously separate clusters.
            i=0;
        }
        if self.used==MAX_REGIONS {self.remaining=0;return;}
        self.regions[self.used]=piece;
        self.used+=1;
    }
    fn first_pane(&self,w:u32,h:u32,changes:&mut PaneChanges,s:&mut VideoState)->Option<u64> {
        if self.remaining==0 || self.used<2 {return None;}
        for r in &self.regions[..self.used] {
            let r=r.aligned(w,h);
            if r.area()>196_608 {
                if changes.pane.right!=0 || !clip_ok(r,w,h) {return None;}
                changes.pane=r;
                changes.inside=r;
            } else {
                let i=changes.marks.used;
                changes.marks.regions[i]=r;
                changes.marks.used+=1;
            }
        }
        // The same spacing, overlap, area and credit rules apply as during
        // playback. The schedule still decides whether motion has continued.
        changes.select(w,h,s)
    }
    fn select(mut self,all:Region,w:u32,h:u32,s:&mut VideoState)->u64 {
        let full=all.aligned(w,h);
        if self.remaining==0 || self.used<2 || full.area()<8192 {return full.pack();}
        let mut area=0;
        for i in 0..self.used {
            let a=self.regions[i].aligned(w,h);
            area+=a.area();
            if area>65_536 || area*4>full.area() {return full.pack();}
            for b in &self.regions[..i] {
                if a.overlaps(*b) {
                    return full.pack();
                }
            }
            self.regions[i]=a;
        }
        // Oldest outstanding coordinates come first. A later diff updates
        // those regions in place, never storing stale pixels for transmission.
        s.pending=self.regions[1].pack();
        if self.used>=3 {s.pending2=self.regions[2].pack();}
        if self.used>=4 {s.pending3=self.regions[3].pack();}
        self.regions[0].pack()
    }
}

// Track up to three small, distant changes around a pinned decoder region.
// Each pending slot owns coordinates only. Never keep a second pixel buffer.
struct PaneChanges {
    pane:Region,
    inside:Region,
    marks:Sparse,
    inside_slot:Option<usize>,
    waiting:usize,
}
impl PaneChanges {
    fn new(pane:Region)->Self {
        Self{pane,inside:Region::default(),inside_slot:None,waiting:0,
             marks:Sparse{regions:[Region::default();MAX_REGIONS],used:0,remaining:16_385}}
    }
    fn restore(&mut self,r:Region)->bool {
        if self.pane.contains(r) {
            if self.inside_slot.is_some() {return false;}
            self.inside=r;
            self.inside_slot=Some(self.waiting);
        } else {
            if !r.separate(self.pane) || r.area()>65_536 {return false;}
            self.marks.regions[self.waiting]=r;
            self.waiting+=1;
            self.marks.used=self.waiting;
        }
        true
    }
    fn record(&mut self,x:u32,y:u32,end:u32) {
        if x>=self.pane.left && end<=self.pane.right && y>=self.pane.top && y<self.pane.bottom {
            self.inside.include(x,y,end);
        } else if self.marks.remaining!=0 {
            self.marks.add(x,y,end);
        }
    }
    fn select(&mut self,w:u32,h:u32,s:&mut VideoState)->Option<u64> {
        let n=self.marks.used;
        if n==0 || n>=MAX_REGIONS || self.marks.remaining==0 {return None;}
        if s.preview==0 && self.inside.area()<=196_608 {return None;}
        // A change on the edge of the movie may be an expanding window.
        // Bound the total PNG area, even with three simultaneous marks.
        let mut pixels=0;
        for i in 0..n {
            let a=self.marks.regions[i].aligned(w,h);
            pixels+=a.area();
            if pixels>65_536 || !a.separate(self.pane) ||
               self.marks.regions[..i].iter().any(|&b|a.overlaps(b)) {return None;}
            self.marks.regions[i]=a;
        }
        // Preserve the order of outstanding work, including a deferred movie.
        // If the movie is already running, let the first new mark go before
        // a new frame. A new movie must start before its first overlay.
        let mut order=[0u64;MAX_REGIONS];
        let slot=self.inside_slot.unwrap_or(if s.preview==0 {0} else {self.waiting.max(1)});
        let present=self.inside.right!=0;
        if present {
            let box_in=self.inside.aligned(w,h);
            order[slot]=if box_in.area()>65_536 {self.pane.pack()} else {box_in.pack()};
        }
        for i in 0..n {
            order[i+usize::from(present && i>=slot)]=self.marks.regions[i].pack();
        }
        [s.pending,s.pending2,s.pending3]=[order[1],order[2],order[3]];
        Some(order[0])
    }
}

// Source is a read-only BGRA bitmap. Shadow is writable, tightly packed, and
// distinct from the source and state. One scan updates shadow for both hosts.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_regions(source:*const u8, bytes:u32, pitch:u32, w:u32, h:u32,
                                     shadow:*mut u8, capacity:u32,state:*mut VideoState) -> u64 {
    if !valid(w,h) || source.is_null() || shadow.is_null() || pitch < w*4 ||
        pitch>65536 || bytes<pitch*(h-1)+w*4 || capacity<w*h*4 || state.is_null() {
        return u64::MAX;
    }
    let s=unsafe { &mut *state };
    s.followup_at=0;s.granted=0;
    let same=s.width==w && s.height==h;
    let split=same && s.preview==0;
    let candidate=split && s.burst!=0 && matches!(s.codec&!CLIPS,3|4);
    let mut track=same && (s.preview==2 || candidate) && s.clip!=0;
    let discover=split && s.clip==0 && s.pending==0 && s.codec&CLIPS!=0 &&
        matches!(s.codec&!CLIPS,3|4) && (w|h)&1==0 && w*h>393_216;
    let mut starts=Sparse{regions:[Region::default();MAX_REGIONS],used:0,
                          remaining:if discover {h*4+1}else{0}};
    let mut all=Region::default();
    let mut sparse=Sparse{regions:[Region::default();MAX_REGIONS],used:0,remaining:if split{8193}else{0}};
    let mut changes=PaneChanges::new(Region::default());
    if track {
        let Some(r)=Region::unpack(s.clip,w,h) else {return u64::MAX;};
        if !clip_ok(r,w,h) {return u64::MAX;}
        changes.pane=r;
        let mut gap=false;
        for value in [s.pending,s.pending2,s.pending3] {
            if value==0 {gap=true;continue;}
            let Some(owed)=Region::unpack(value,w,h) else {return u64::MAX;};
            if gap {return u64::MAX;}
            if !changes.restore(owed) {
                // Before the first video frame the normal still-image planner
                // may have queued several edits inside the same candidate.
                if !split {return u64::MAX;}
                track=false;
                all=Region::default();
                break;
            }
            all=if all.right==0 {owed} else {join(all,owed)};
        }
    }
    if split {
        for (i,value) in [s.pending,s.pending2,s.pending3].into_iter().enumerate() {
            if value==0 {continue;}
            if i!=sparse.used {return u64::MAX;}
            let Some(r)=Region::unpack(value,w,h) else {return u64::MAX;};
            sparse.regions[i]=r;sparse.used+=1;
            // Keep the entire union for a safe one-frame fallback, even
            // when a fifth mark appears or a new edit overlaps an old box.
            all.include(r.left,r.top,r.right);
            all.bottom=all.bottom.max(r.bottom);
        }
    }
    s.pending=0;s.pending2=0;s.pending3=0;
    let current=unsafe{slice::from_raw_parts(source,(pitch*(h-1)+w*4) as usize)};
    let previous=unsafe{slice::from_raw_parts_mut(shadow,(w*h*4) as usize)};
    let row=(w*4) as usize;
    for y in 0..h {
        let a=(pitch*y) as usize;
        let b=row*y as usize;
        let src=&current[a..a+row];
        let dst=&mut previous[b..b+row];
        // Fixed-width loads avoid a C runtime dependency in the Windows DLL.
        let (mut start,mut end,mut run)=(w,0,0);
        let (pixels,tail)=src.as_chunks::<16>();
        let (old,old_tail)=dst.as_chunks_mut::<16>();
        for (i,(a,b)) in pixels.iter().zip(old.iter_mut()).enumerate() {
            if u128::from_ne_bytes(*a)!=u128::from_ne_bytes(*b) {
                *b=*a;
                let x=(i*4) as u32;
                if x>end+96 && starts.remaining!=0 {
                    if end!=0 {starts.span(start.max(run),y,end);}
                    run=x;
                }
                start=start.min(x);end=x+4;
                if track {changes.record(x,y,end);}
                if sparse.remaining!=0 { sparse.add(x,y,end); }
            }
        }
        let mut tail_dirty=false;
        for (v,t) in tail.iter().zip(old_tail.iter_mut()) {
            if *v!=*t { *t=*v; tail_dirty=true; }
        }
        if tail_dirty {
            let x=w&!3;
            if x>end+96 && starts.remaining!=0 {
                if end!=0 {starts.span(start.max(run),y,end);}
                run=x;
            }
            start=start.min(x);end=w;
            if track {changes.record(x,y,w);}
            if sparse.remaining!=0 { sparse.add(x,y,w); }
        }
        if end!=0 {
            all.include(start,y,end);
            if starts.remaining!=0 {starts.span(start.max(run),y,end);}
        }
    }
    if discover && let Some(first)=starts.first_pane(w,h,&mut changes,s) {return first;}
    if track && let Some(first)=changes.select(w,h,s) {return first;}
    sparse.select(all,w,h,s)
}

#[repr(C)]
#[derive(Default)]
pub struct VideoState {
    width:u32, height:u32, movement:u32, refined_at:u32, next_row:u32,
    preview:u32, throttled:u32, slow_at:u32, codec:u32, burst:u32, part:u32,
    followup_at:u32, pending:u64, pending2:u64, pending3:u64,
    clip:u64,
    probe:u64, probe_at:u32, samples:u32, last_return:u32, tile:u32, granted:u32,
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

// A new viewer advertises support before any input. The low byte still
// identifies the codec. A clip is either a candidate (ordinary JPEG) or
// the fixed position encoded throughout one burst (preview == 2).
const CLIPS:u32=0x100;
fn clip_ok(r:Region,w:u32,h:u32)->bool {
    let (dx,dy)=(r.right-r.left,r.bottom-r.top);
    (w|h|r.left|r.top|dx|dy)&1==0 && dx.min(dy)>=128 && r.area()<=w*h/2
}
fn join(a:Region,b:Region)->Region {
    if b.right==0 {return a;}
    Region{left:a.left.min(b.left),top:a.top.min(b.top),
           right:a.right.max(b.right),bottom:a.bottom.max(b.bottom)}
}
fn from_region(r:Region,mode:u32)->VideoPlan {
    VideoPlan{x:r.left,y:r.top,width:r.right-r.left,height:r.bottom-r.top,mode}
}
fn settle(s:&mut VideoState,now:u32,full:VideoPlan,changed:Region)->VideoPlan {
    let prior=s.clip;
    s.probe=0;s.tile=0;s.granted=0;
    s.clip=0;s.preview=0;s.next_row=0;s.part=0;s.refined_at=now;
    if prior!=0 && let Some(r)=Region::unpack(prior,full.width,full.height) {
        // The refresh supersedes any waiting movie. Keep the remaining
        // changes in order, including a small new one on this very turn.
        let mut q=[0u64;3];
        let mut used=0;
        for value in [s.pending,s.pending2,s.pending3] {
            if value!=0 && Region::unpack(value,full.width,full.height).is_some_and(|b|!r.contains(b)) {
                q[used]=value;
                used+=1;
            }
        }
        let mut area=join(r,changed);
        // With no other waiting work keep the one-shot repaint contract:
        // the very last frame must contain an isolated final cursor.
        if s.pending!=0 && used<3 && changed.right!=0 && changed.area()<=65_536 && r.separate(changed) {
            q.rotate_right(1);
            q[0]=changed.pack();
            area=r;
        }
        [s.pending,s.pending2,s.pending3]=q;
        return from_region(area,JPEG);
    }
    s.pending=0;s.pending2=0;s.pending3=0;
    full
}

// After a scroll or window change, require a sustained cluster of changes
// before shrinking the encoder again. Measure both samples and elapsed time.
// A moving window or a second large change cancels the candidate immediately.
fn reacquire(s:&mut VideoState,current:Region,now:u32,gap:u32)->Option<Region> {
    let (w,h)=(s.width,s.height);
    if s.codec&CLIPS==0 || current.area()<=196_608 || !clip_ok(current,w,h) ||
       (s.last_return!=0 && (now|1).wrapping_sub(s.last_return)<2000) {
        s.probe=0;
        return None;
    }
    if gap<=120 && s.probe!=0 && let Some(r)=Region::unpack(s.probe,w,h) {
        let union=join(r,current);
        if clip_ok(union,w,h) && union.area()*8<=r.area().min(current.area())*9 {
            s.probe=union.pack();
            s.samples=s.samples.saturating_add(1);
            if s.samples>=8 && now.wrapping_sub(s.probe_at)>=400 {
                s.probe=0;s.last_return=now|1;
                s.tile=1;s.refined_at=now.wrapping_sub(16);
                return Some(union);
            }
            return None;
        }
    }
    s.probe=current.pack();s.probe_at=now;s.samples=1;
    None
}

// Restoration is disjoint from the movie. Enumerate the four surrounding
// rectangles in small pieces, storing only a one-based cursor. An oversized
// PNG is skipped; it must never block the next real capture.
fn background_piece(s:&VideoState,number:u32)->Option<VideoPlan> {
    let mut index=number.checked_sub(1)?;
    let (w,h)=(s.width,s.height);
    let r=Region::unpack(s.clip,w,h)?;
    if !clip_ok(r,w,h) {return None;}
    for band in [
        Region{left:0,top:0,right:w,bottom:r.top},
        Region{left:0,top:r.top,right:r.left,bottom:r.bottom},
        Region{left:r.right,top:r.top,right:w,bottom:r.bottom},
        Region{left:0,top:r.bottom,right:w,bottom:h}
    ] {
        let (width,height)=(band.right-band.left,band.bottom-band.top);
        if width==0 || height==0 {continue;}
        let cols=width.div_ceil(1024);
        let stride=width.div_ceil(cols);
        let rows=(MAX_PATCH/PARTS/stride).min(256);
        let count=cols*height.div_ceil(rows);
        if index>=count {index-=count;continue;}
        let x=band.left+index%cols*stride;
        let y=band.top+index/cols*rows;
        return Some(VideoPlan{x,y,width:stride.min(band.right-x),height:rows.min(band.bottom-y),mode:POLISH});
    }
    None
}

// The wire stays ordered and only carries two unacknowledged pictures. The
// preview is allowed only during sustained motion while writes or acks stall.
// It always yields to a full native frame on settling, even with no new sample.
fn schedule(s:&mut VideoState,w:u32,h:u32,dirty:u64,now:u32,delay:u32) -> Option<VideoPlan> {
    s.followup_at=0;
    let granted=core::mem::take(&mut s.granted)!=0;
    if s.preview!=2 {s.probe=0;s.tile=0;}
    if !valid(w,h) || dirty==u64::MAX {return None;}
    let full=VideoPlan{x:0,y:0,width:w,height:h,mode:JPEG};
    if s.width!=w || s.height!=h {
        *s=VideoState{width:w,height:h,movement:now,refined_at:now,codec:s.codec,..VideoState::default()};
        return Some(VideoPlan{mode: if w*h<=MAX_PATCH {EXACT}else{JPEG},..full});
    }
    // Drain one region per ordinary send credit. With a fresh surface the
    // scan has already reconciled every outstanding region with new pixels.
    let dirty=if dirty==0 {
        let first=s.pending;
        s.pending=s.pending2;s.pending2=s.pending3;s.pending3=0;
        first
    } else {dirty};
    if s.clip!=0 && s.pending!=0 {
        s.followup_at=now|1;
    }
    if delay>=85 {s.throttled=1; s.slow_at=now;}
    if s.throttled!=0 && now.wrapping_sub(s.slow_at)>900 {s.throttled=0;}
    let age=now.wrapping_sub(s.movement);
    if age>=260 && s.preview==0 {s.clip=0;}
    if dirty!=0 {
        let (x,y,dx,dy)=((dirty>>48) as u32,(dirty>>32) as u16 as u32,
                           (dirty>>16) as u16 as u32,dirty as u16 as u32);
        if dx==0 || dy==0 || x+dx>w || y+dy>h {return None;}
        let area=dx*dy;
        let current=Region{left:x,top:y,right:x+dx,bottom:y+dy};
        if s.preview!=0 && age>=210 && area<=MAX_PATCH {
            return Some(settle(s,now,full,current));
        }
        let moving=area>196_608 || (s.preview==2 && area>65_536 && age<210);
        if moving {
            // A single large repaint can be a window switch. Start the real-time codec
            // only for continuing motion. Never shrink the desktop's coordinate space.
            let capable=matches!(s.codec&!CLIPS,3|4) && (w|h)&1==0 && w.min(h)>=64;
            // When discovery has queued small marks for an unpinned pane,
            // even a recent previous burst must start with a fresh still.
            let first=s.preview==0 && s.clip==0 && s.pending!=0;
            let video=capable && !first && s.burst!=0 && age<260;
            s.burst=1;
            if video {
                let old=s.preview;
                s.movement=now; s.next_row=0; s.part=0; s.preview=2;
                // The first two repaints establish a position. A wider change
                // must be sent in full before considering another crop.
                if s.codec&CLIPS!=0 && s.clip!=0 && old!=1 &&
                   let Some(r)=Region::unpack(s.clip,w,h) {
                    let combined=join(r,current);
                    let stable=if old==2 {combined.pack()==s.clip}
                        else {combined.area()<=r.area().max(area)*5/4};
                    if stable && clip_ok(combined,w,h) {
                        s.clip=combined.pack();
                        if s.pending!=0 || (s.tile!=0 && delay<=12 && s.throttled==0) {
                            s.followup_at=now|1;
                        }
                        return Some(from_region(combined,MOTION));
                    }
                }
                s.tile=0;
                if old==2 && s.clip==0 {
                    if let Some(found)=reacquire(s,current,now,age) {
                        s.clip=found.pack();
                        if delay<=12 && s.throttled==0 {s.followup_at=now|1;}
                        return Some(from_region(found,MOTION));
                    }
                } else {
                    s.probe=0;
                }
                s.clip=0;
                return Some(VideoPlan{mode:MOTION,..full});
            }
            if s.preview!=0 && area>196_608 {
                s.movement=now;
                return Some(settle(s,now,full,current));
            }
            if area>196_608 {
                s.clip=if s.codec&CLIPS!=0 && clip_ok(current,w,h) {dirty} else {0};
                if s.clip!=0 && s.pending!=0 {s.followup_at=now|1;}
            }
        }
        if area<=196_608 {
            // A pointer or small animation must not indefinitely postpone
            // restoring unrelated text. Never jump ahead of a waiting patch.
            if area<=16_384 && s.pending==0 && s.preview==0 && s.throttled==0 &&
               s.next_row<h && age>=280 {
                // Round up to odd ticks so zero can mean "no offer" at wrap.
                s.followup_at=now|1;
            }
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
        return Some(settle(s,now,full,Region::default()));
    }
    if granted && s.preview==2 && s.tile!=0 && s.clip!=0 && s.throttled==0 && delay<=12 &&
       let Some(plan)=background_piece(s,s.tile) {
        s.refined_at=now;
        s.tile=if background_piece(s,s.tile+1).is_some() {s.tile+1} else {0};
        return Some(plan);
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

// The host calls this once after obtaining its next normal send credit,
// before changing its retained surface. Pending changes take priority
// over a single optional background repair or a static text refinement.
// Every new diff/plan cancels the offer. No second surface or queue.
fn followup(s:&mut VideoState,now:u32,delay:u32)->bool {
    let offered=core::mem::take(&mut s.followup_at);
    if offered==0 || (now|1).wrapping_sub(offered)>24 || delay>12 ||
       !valid(s.width,s.height) || s.throttled!=0 {return false;}
    if s.clip!=0 && s.pending!=0 {
        return (now|1).wrapping_sub(offered)<=12;
    }
    if s.preview==2 && s.clip!=0 && s.tile!=0 && s.pending==0 &&
       (now|1).wrapping_sub(offered)<=12 && now.wrapping_sub(s.refined_at)>=16 {
        s.granted=1;
        return true;
    }
    s.preview==0 && s.pending==0 && s.next_row<s.height && now.wrapping_sub(s.movement)>=280 &&
        now.wrapping_sub(s.refined_at)>=if s.part==0 {80} else {32}
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn rr_video_followup(state:*mut VideoState,now:u32,delay:u32)->u32 {
    if state.is_null(){return 0;}
    u32::from(followup(unsafe{&mut *state},now,delay))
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
    if s.preview==2 && s.clip!=0 {
        let Some(movie)=Region::unpack(s.clip,s.width,s.height) else {return false;};
        let piece=Region{left:p.x,top:p.y,right:p.x+p.width,bottom:p.y+p.height};
        return !movie.overlaps(piece) && piece.area()<=MAX_PATCH/PARTS &&
               (1..=BAND_BYTES/PARTS).contains(&size);
    }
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
        // Video flags: bit 0 key frame, bit 1 explicitly cropped stream.
        // Display.js also checks the exact SPS crop before creating a decoder.
        (3|4,flags @ 0..=3) if (flags<2 && dx==w && dy==h && (w|h)&1==0 && w.min(h)>=64)
            || (flags>=2 && clip_ok(Region{left:x,top:y,right:x+dx,bottom:y+dy},w,h)) => {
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
            unsafe{rr_regions(src.as_ptr(),src.len() as u32,96,19,17,old.as_mut_ptr(),old.len() as u32,&mut VideoState::default())}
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
        assert_eq!(unsafe{rr_regions(core::ptr::null(),0,96,19,17,old.as_mut_ptr(),1292,&mut VideoState::default())},u64::MAX);
    }

    fn compare(s:&mut VideoState,src:&[u8],old:&mut [u8],w:u32,h:u32)->u64{
        unsafe{rr_regions(src.as_ptr(),src.len() as u32,w*4,w,h,old.as_mut_ptr(),old.len() as u32,s)}
    }
    const CLIP_TEST_W:u32=1024;
    const CLIP_TEST_H:u32=640;
    fn pane_state()->VideoState{
        VideoState{width:CLIP_TEST_W,height:CLIP_TEST_H,preview:2,burst:1,movement:10,
            codec:CLIPS|3,clip:rect(64,64,512,400),..VideoState::default()}
    }
    fn update_pair(s:&mut VideoState,old:&mut [u8],value:u8,x:usize,y:usize,t:u32,d:u32)->VideoPlan{
        let mut src=old.to_vec();
        for (a,b) in [(64,64),(575,463),(x,y)] {src[4*(1024*b+a)]=value;}
        let dirty=compare(s,&src,old,CLIP_TEST_W,CLIP_TEST_H);
        assert_eq!(old,src);
        schedule(s,CLIP_TEST_W,CLIP_TEST_H,dirty,t,d).unwrap()
    }
    fn start_frame(value:u8)->Vec<u8> {
        let mut frame=vec![0u8;1024*640*4];
        for y in 64..464 {frame[4*(1024*y+64)..4*(1024*y+576)].fill(value);}
        frame[(1024*224+704)*4]=value;
        frame[(1024*224+992)*4]=value;
        frame[(1024*592+24)*4]=value;
        frame
    }
    #[test]
    fn startup_distinguishes_notifications_along_the_same_row() {
        for codec in [CLIPS|3,CLIPS|4] {
            for burst in [0,1] {
                let mut s=VideoState{width:1024,height:640,codec,burst,..VideoState::default()};
                let mut old=vec![0;1024*640*4];
                let first=compare(&mut s,&start_frame(1),&mut old,1024,640);
                assert_eq!(first,rect(64,64,512,400));
                let image=schedule(&mut s,1024,640,first,40,3).unwrap();
                assert_eq!((image.mode,image.width,image.height,s.clip),(JPEG,512,400,first));
                let mut marks=vec![];
                for t in [43,46,49] {
                    assert!(followup(&mut s,t,3));
                    let p=schedule(&mut s,1024,640,0,t,3).unwrap();
                    assert_eq!((p.mode,p.width,p.height),(EXACT,16,16));
                    marks.push((p.x,p.y));
                }
                marks.sort();
                assert_eq!(marks,vec![(16,592),(704,224),(992,224)]);
                assert!(!followup(&mut s,52,3));
                let next=compare(&mut s,&start_frame(2),&mut old,1024,640);
                let movie=schedule(&mut s,1024,640,next,57,3).unwrap();
                assert_eq!((movie.mode,movie.x,movie.width),(MOTION,64,512));
            }
        }
    }
    #[test]
    fn delayed_first_marks_recrop_after_they_disappear() {
        let mut s=VideoState{width:1024,height:640,codec:CLIPS|4,..VideoState::default()};
        let mut old=vec![0;1024*640*4];
        let a=compare(&mut s,&start_frame(1),&mut old,1024,640);
        assert_eq!(schedule(&mut s,1024,640,a,300,93).unwrap().mode,JPEG);
        assert!(!followup(&mut s,303,2));
        let mut clean=start_frame(2);
        let indices=[(1024*224+704)*4,(1024*224+992)*4,(1024*592+24)*4];
        for i in indices {clean[i]=0;}
        let b=compare(&mut s,&clean,&mut old,1024,640);
        let movie=schedule(&mut s,1024,640,b,343,91).unwrap();
        assert_eq!((movie.mode,movie.width),(MOTION,512));
        for i in indices {assert_eq!(old[i],0);}
        for now in [374,405,436] {
            let dirty=compare(&mut s,&clean,&mut old,1024,640);
            let p=schedule(&mut s,1024,640,dirty,now,90).unwrap();
            assert_eq!((p.mode,p.width,p.height),(EXACT,16,16));
        }
        assert_eq!(s.pending|s.pending2|s.pending3,0);
    }
    #[test]
    fn first_pane_needs_consent_and_one_clear_winner() {
        let mut frame=start_frame(1);
        for codec in [0,3,4,CLIPS] {
            let mut old=vec![0;frame.len()];
            let mut s=VideoState{width:1024,height:640,codec,..VideoState::default()};
            let d=compare(&mut s,&frame,&mut old,1024,640);
            assert_eq!(d,rect(16,64,992,544));
            assert_eq!(s.pending|s.pending2|s.pending3,0);
        }
        // Two windows with similar areas are not a single video and a badge.
        frame.fill(0);
        for y in 0..610 {
            for a in [0,624] {frame[4*(1024*y+a)..4*(1024*y+a+400)].fill(3);}
        }
        let mut old=vec![0;frame.len()];
        let mut s=VideoState{width:1024,height:640,codec:CLIPS|3,..VideoState::default()};
        let dirty=compare(&mut s,&frame,&mut old,1024,640);
        assert_eq!(dirty,rect(0,0,1024,624));
        assert_eq!(s.pending|s.pending2|s.pending3,0);
    }
    const MARKS:[(usize,usize);4]=[(0,0),(968,80),(864,608),(16,624)];
    fn change_set(s:&mut VideoState,old:&mut [u8],value:u8,n:usize,moving:bool)->u64 {
        let mut src=old.to_vec();
        if moving {
            for (x,y) in [(64,64),(575,463)] {src[(y*1024+x)*4]=value;}
        }
        for &(x,y) in &MARKS[..n] {src[(y*1024+x)*4]=value;}
        compare(s,&src,old,1024,640)
    }
    #[test]
    fn three_marks_and_movie_rotate_oldest_first_in_four_normal_credits() {
        let mut s=pane_state();
        let mut old=vec![0;1024*640*4];
        let order=[rect(0,0,16,16),s.clip,rect(960,80,16,16),rect(864,608,16,16)];
        for j in 0..96 {
            let first=change_set(&mut s,&mut old,1+j as u8,3,true);
            assert_eq!([first,s.pending,s.pending2,s.pending3],core::array::from_fn(|k|order[(j+k)%4]));
            let plan=schedule(&mut s,1024,640,first,24+j as u32*31,93).unwrap();
            assert_eq!(plan.mode,if j%4==1 {MOTION}else{EXACT});
            assert_eq!(rect(plan.x,plan.y,plan.width,plan.height),order[j%4]);
            assert!(!followup(&mut s,27+j as u32*31,3));
            for &(x,y) in &MARKS[..3] {assert_eq!(old[4*(1024*y+x)],1+j as u8);}
        }
        for (j,expected) in order[..3].iter().enumerate() {
            let p=schedule(&mut s,1024,640,0,3000+j as u32,2).unwrap();
            assert_eq!(rect(p.x,p.y,p.width,p.height),*expected);
        }
        assert_eq!(s.pending|s.pending2|s.pending3,0);
    }
    #[test]
    fn first_movie_starts_and_three_marker_credits_drain_once() {
        let mut s=pane_state();s.preview=0;
        let mut old=vec![0;1024*640*4];
        let first=change_set(&mut s,&mut old,3,3,true);
        assert_eq!(first,s.clip);
        let p=schedule(&mut s,1024,640,first,24,3).unwrap();
        assert_eq!((p.mode,p.width),(MOTION,512));
        for (i,(x,y)) in [(0,0),(960,80),(864,608)].into_iter().enumerate() {
            let t=27+3*i as u32;
            assert!(followup(&mut s,t,3));
            assert!(!followup(&mut s,t,3));
            let p=schedule(&mut s,1024,640,0,t,3).unwrap();
            assert_eq!((p.mode,p.x,p.y),(EXACT,x,y));
        }
        assert!(!followup(&mut s,36,3));
        assert_eq!(s.pending|s.pending2|s.pending3,0);
    }
    #[test]
    fn ending_movie_keeps_marks_compact_and_clears_their_old_pixels() {
        let mut s=pane_state();
        let mut old=vec![0;1024*640*4];
        let start=change_set(&mut s,&mut old,17,3,true);
        let sent=schedule(&mut s,1024,640,start,32,5).unwrap();
        assert_eq!(sent.mode,EXACT);
        // Wait until the movie takes its turn to stop, with other work behind it.
        let stop=schedule(&mut s,1024,640,0,300,5).unwrap();
        assert_eq!((stop.mode,stop.x,stop.width,s.clip),(JPEG,64,512,0));
        assert_ne!(s.pending,0);assert_ne!(s.pending2,0);assert_eq!(s.pending3,0);
        // Unsent marks have already disappeared. Source pixels, never old bytes, win.
        let clear=change_set(&mut s,&mut old,0,3,false);
        for (i,(x,y)) in [(960u32,80u32),(864,608),(0,0)].into_iter().enumerate() {
            let p=schedule(&mut s,1024,640,if i==0 {clear}else{0},310+i as u32,3).unwrap();
            assert_eq!((p.x,p.y,p.mode),(x,y,EXACT));
            assert_eq!(old[4*(1024*y+x) as usize],0);
        }
        assert_eq!(s.pending|s.pending2|s.pending3,0);
        assert_eq!(change_set(&mut s,&mut old,0,0,false),0);
    }
    #[test]
    fn mixed_motion_and_disappearing_marks_never_lose_unpainted_pixels() {
        let (w,h)=(1024,640);
        let locations=[(64u32,64u32),(575,463),(0,0),(968,80),(864,608),(16,624),(388,265)];
        let mut s=pane_state();
        let mut src=vec![0u8;1024*640*4];
        let mut old=src.clone();
        let mut seen=[0u8;7];
        let mut now=30u32;
        let mut seed=117u32;
        for i in 1..=420u32 {
            now+=if i%43==0 {275}else{17};
            let delay=if i%11<4 {95}else{2};
            seed=seed.wrapping_mul(1664525).wrapping_add(1013904223);
            if i<=416 {
                for (j,&(x,y)) in locations.iter().enumerate() {
                    let toggled=match j {
                        0|1=>i%37<32,5=>i%47==0,_=>seed&(1<<j)!=0
                    };
                    if toggled {src[(4*(y*w+x)) as usize]^=0x7f;}
                }
            }
            let dirty=compare(&mut s,&src,&mut old,w,h);
            let mut send=|q:&VideoState,p:VideoPlan| {
                let changed=Region{left:p.x,top:p.y,right:p.x+p.width,bottom:p.y+p.height};
                for (j,&(x,y)) in locations.iter().enumerate() {
                    let a=Region{left:x,top:y,right:x+1,bottom:y+1};
                    let value=src[(4*(y*w+x)) as usize];
                    if changed.contains(a) {seen[j]=value;}
                    if seen[j]!=value {
                        assert!([q.pending,q.pending2,q.pending3].into_iter()
                            .any(|v|Region::unpack(v,w,h).unwrap().contains(a)),"lost {x},{y} at {i}");
                    }
                }
            };
            let p=schedule(&mut s,w,h,dirty,now,delay).unwrap();
            send(&s,p);
            for k in 1..=seed%4 {
                if !followup(&mut s,now+k*3,delay) {break;}
                let more=schedule(&mut s,w,h,0,now+k*3,delay).unwrap();
                send(&s,more);
            }
        }
        assert_eq!(s.pending|s.pending2|s.pending3,0);
    }
    #[test]
    fn fourth_mark_falls_back_and_orientation_change_discards_all_waiting_slots() {
        let mut s=pane_state();
        let mut old=vec![0;1024*640*4];
        let a=change_set(&mut s,&mut old,1,3,true);
        assert_eq!(schedule(&mut s,1024,640,a,24,4).unwrap().mode,EXACT);
        let b=change_set(&mut s,&mut old,2,4,true);
        let p=schedule(&mut s,1024,640,b,41,4).unwrap();
        assert_eq!((p.mode,p.width,p.height),(MOTION,1024,640));
        assert_eq!(s.clip|s.pending|s.pending2|s.pending3,0);
        s=pane_state();
        let d=change_set(&mut s,&mut old,3,3,true);
        assert_eq!(schedule(&mut s,1024,640,d,45,4).unwrap().mode,EXACT);
        assert_ne!(s.pending3,0);
        let rotated=schedule(&mut s,640,1024,0,50,0).unwrap();
        assert_eq!((rotated.width,rotated.height),(640,1024));
        assert_eq!(s.clip|s.pending|s.pending2|s.pending3,0);
    }
    #[test]
    fn simultaneous_blink_does_not_break_the_first_video_or_consume_extra_credits(){
        let mut s=pane_state();s.preview=0;
        let mut old=vec![0;1024*640*4];
        let video=update_pair(&mut s,&mut old,1,900,180,27,3);
        assert_eq!((video.mode,video.width,s.pending),(MOTION,512,rect(896,176,16,16)));
        assert!(followup(&mut s,30,3));
        assert!(!followup(&mut s,31,3));
        let detail=schedule(&mut s,1024,640,0,30,3).unwrap();
        assert_eq!((detail.mode,detail.x,s.pending),(EXACT,896,0));
        for n in 2..=80 {
            let t=10+n*17;
            let changed=update_pair(&mut s,&mut old,n as u8,880,560,t,3);
            assert_eq!((changed.mode,changed.x,s.pending),(EXACT,880,s.clip));
            assert!(followup(&mut s,t+3,3));
            let p=schedule(&mut s,1024,640,0,t+3,3).unwrap();
            assert_eq!((p.mode,p.x,p.y,p.width,p.height,s.pending),(MOTION,64,64,512,400,0));
        }
    }
    #[test]
    fn motion_and_marker_rotate_at_slow_credits_without_sending_old_pixels(){
        let mut s=pane_state();
        let mut old=vec![0;1024*640*4];
        for i in 1..=39 {
            let t=10+i*30;
            let p=update_pair(&mut s,&mut old,i as u8,980,300,t,95);
            let small=i%2==1;
            assert_eq!(p.mode,if small {EXACT} else {MOTION});
            assert_eq!(p.x,if small {976} else {64});
            assert_eq!(old[(1024*300+980)*4],i as u8);
            assert!(!followup(&mut s,t+4,1));
        }
        let settled=schedule(&mut s,1024,640,0,1500,0).unwrap();
        assert_eq!((settled.mode,settled.x,settled.width,s.pending,s.clip),(JPEG,64,512,0,0));
    }
    #[test]
    fn pending_pairs_survive_wrap_and_are_cancelled_by_resize_or_large_changes(){
        let mut s=pane_state();
        let mut old=vec![0;1024*640*4];
        s.movement=u32::MAX-33;
        let mark=update_pair(&mut s,&mut old,1,2,0,u32::MAX-3,0);
        assert_eq!((mark.mode,mark.x,s.pending),(EXACT,0,s.clip));
        assert!(followup(&mut s,2,2));
        let resized=schedule(&mut s,640,1024,0,3,3).unwrap();
        assert_eq!((resized.width,resized.height,s.pending,s.clip),(640,1024,0,0));
        s=pane_state();
        update_pair(&mut s,&mut old,2,964,618,36,5);
        assert!(!followup(&mut s,50,2));
        let source=vec![9;old.len()];
        let all=compare(&mut s,&source,&mut old,1024,640);
        let new=schedule(&mut s,1024,640,all,52,10).unwrap();
        assert_eq!((all,new.width,s.pending,s.clip),(rect(0,0,1024,640),1024,0,0));
    }
    #[test]
    fn touching_borders_and_invalid_waiting_coordinates_are_not_silent_crops(){
        let mut old=vec![0;1024*640*4];
        let mut s=pane_state();
        let expanded=update_pair(&mut s,&mut old,1,576,100,28,0);
        assert_eq!((expanded.mode,expanded.width,s.pending,s.clip),(MOTION,1024,0,0));
        s=pane_state();s.pending=rect(1023,4,50,4);
        let src=old.clone();
        assert_eq!(compare(&mut s,&src,&mut old,1024,640),u64::MAX);
        s=pane_state();s.pending2=rect(40,30,8,8);
        assert_eq!(compare(&mut s,&src,&mut old,1024,640),u64::MAX);
    }
    #[test]
    fn sparse_pair_tracks_the_newest_frame_without_starvation() {
        let (w,h)=(1025u32,513u32);
        let mut src=vec![0u8;(w*h*4) as usize];
        let mut old=src.clone();
        let mut s=VideoState{width:w,height:h,next_row:h,codec:3,..VideoState::default()};
        let last=src.len()-1;
        for i in 1..=24 {
            src[0]=i;src[last]=i;
            let changed=compare(&mut s,&src,&mut old,w,h);
            let a=rect(0,0,16,16);
            let b=rect(1024,512,1,1);
            assert_eq!((changed,s.pending),if i%2==1 {(a,b)}else{(b,a)});
            let plan=schedule(&mut s,w,h,changed,i as u32*16,120).unwrap();
            assert_eq!((plan.mode,s.preview,s.burst),(EXACT,0,0));
        }
        let final_plan=schedule(&mut s,w,h,0,407,0).unwrap();
        assert_eq!((final_plan.mode,final_plan.x,s.pending),(EXACT,0,0));
        assert_eq!(compare(&mut s,&src,&mut old,w,h),0);
        assert_eq!(schedule(&mut s,w,h,0,430,0).unwrap().mode,0);
    }
    #[test]
    fn sparse_edits_preserve_age_order_and_yield_to_recovery_or_resize(){
        let (w,h)=(960u32,608u32);
        let mut src=vec![0u8;(w*h*4) as usize];
        let mut old=src.clone();
        let mut s=VideoState{width:w,height:h,..VideoState::default()};
        src[0]=1;src[4*959]=2;
        assert_eq!(compare(&mut s,&src,&mut old,w,h),rect(0,0,16,16));
        assert_eq!(s.pending,rect(944,0,16,16));
        src[0]=3;src[(4*607*w+4*480) as usize]=4;
        assert_eq!(compare(&mut s,&src,&mut old,w,h),rect(944,0,16,16));
        assert_eq!((s.pending,s.pending2,s.pending3),(rect(0,0,16,16),rect(480,592,16,16),0));
        old.fill(0);src[(4*607*w+4*480) as usize]=0;
        s.preview=2;
        let next=compare(&mut s,&src,&mut old,w,h);
        assert_eq!((next,s.pending),(rect(0,0,w,16),0));
        let recovered=schedule(&mut s,w,h,next,260,0).unwrap();
        assert_eq!((recovered.mode,recovered.width,recovered.height),(JPEG,w,h));
        old.fill(0);
        assert_eq!(compare(&mut s,&src,&mut old,w,h),rect(0,0,16,16));
        assert_ne!(s.pending,0);
        let resized=schedule(&mut s,h,w,0,310,0).unwrap();
        assert_eq!((resized.width,resized.height,s.pending),(h,w,0));
        s.pending=rect(999,5,7,9);
        assert_eq!(compare(&mut s,&src,&mut old,h,w),u64::MAX);
    }
    #[test]
    fn four_corners_rotate_in_order_and_recut_the_latest_pixels() {
        let (w,h)=(1025u32,513u32);
        let mut src=vec![0u8;(w*h*4) as usize];
        let mut old=src.clone();
        let mut s=VideoState{width:w,height:h,next_row:h,codec:4,..VideoState::default()};
        let points=[0,4*(w-1),4*w*(h-1),4*(w*h-1)];
        let boxes=[rect(0,0,16,16),rect(1024,0,1,16),rect(0,512,16,1),rect(1024,512,1,1)];
        for i in 0..96usize {
            for n in points {src[n as usize]=1+i as u8;}
            let first=compare(&mut s,&src,&mut old,w,h);
            assert_eq!([first,s.pending,s.pending2,s.pending3],core::array::from_fn(|k|boxes[(k+i)%4]));
            assert_eq!(old[points[i%4] as usize],1+i as u8);
            let t=17*i as u32;
            let p=schedule(&mut s,w,h,first,t,0).unwrap();
            assert_eq!((p.mode,s.preview,s.burst),(EXACT,0,0));
            assert!(!followup(&mut s,t+1,0));
        }
        for i in 0..3usize {
            let p=schedule(&mut s,w,h,0,1700+i as u32,0).unwrap();
            assert_eq!(rect(p.x,p.y,p.width,p.height),boxes[i]);
        }
        assert_eq!(s.pending|s.pending2|s.pending3,0);
        assert_eq!(compare(&mut s,&src,&mut old,w,h),0);
        assert_eq!(schedule(&mut s,w,h,0,1800,0).unwrap().mode,0);
    }

    #[test]
    fn fifth_distant_change_falls_back_without_losing_old_regions() {
        let (w,h)=(1024u32,512u32);
        let mut src=vec![0u8;(w*h*4) as usize];let mut old=src.clone();
        let mut s=VideoState{width:w,height:h,..VideoState::default()};
        for pixel in [0,w-1,w*(h-1),w*h-1]{src[pixel as usize*4]=77;}
        assert_eq!(compare(&mut s,&src,&mut old,w,h),rect(0,0,16,16));
        assert_ne!(s.pending3,0);
        for pixel in [150*w+220,250*w+700]{src[pixel as usize*4]=191;}
        // Three unsent corners and two new marks cannot fit in four slots.
        assert_eq!(compare(&mut s,&src,&mut old,w,h),rect(0,0,w,h));
        assert_eq!(s.pending|s.pending2|s.pending3,0);
        assert_eq!(compare(&mut s,&src,&mut old,w,h),0);
    }

    #[test]
    fn sparse_overlap_and_over_budget_never_emit_partial_work() {
        let (w,h)=(1200,600);
        let r=|x,y,right,bottom|Region{left:x,top:y,right,bottom};
        let mut s=VideoState::default();
        for regions in [
            [r(1,4,70,32),r(69,19,72,28),r(800,471,818,490),r(1168,576,w,h)],
            [r(0,0,141,120),r(350,22,500,149),r(86,175,229,300),r(1016,472,w,h)]
        ]{
            let group=Sparse{regions,used:4,remaining:100};
            assert_eq!(group.select(r(0,0,w,h),w,h,&mut s),rect(0,0,w,h));
            assert_eq!(s.pending|s.pending2|s.pending3,0);
        }
    }

    #[test]
    fn queued_edits_are_invalidated_by_resize_and_invalid_state_cannot_skip_a_slot() {
        let (w,h)=(320u32,200u32);
        let mut state=VideoState{width:w,height:h,pending2:rect(40,40,8,8),..VideoState::default()};
        let src=vec![0u8;(w*h*4) as usize];let mut old=src.clone();
        assert_eq!(compare(&mut state,&src,&mut old,w,h),u64::MAX);
        state.pending=rect(0,0,4,4);state.pending3=rect(w-1,h-1,2,2);
        assert_eq!(compare(&mut state,&src,&mut old,w,h),u64::MAX);
        state.pending3=rect(w-1,h-1,1,1);
        let p=schedule(&mut state,h,w,0,400,0).unwrap();
        assert_eq!((p.width,p.height,p.x,p.y),(h,w,0,0));
        assert_eq!(state.pending|state.pending2|state.pending3,0);
    }

    #[test]
    fn sparse_replay_covers_every_pixel_after_random_edits() {
        let (w,h)=(517u32,263u32);
        let mut src=vec![0u8;(w*h*4) as usize];
        let mut old=src.clone();let mut painted=src.clone();
        let mut s=VideoState{width:w,height:h,next_row:h,..VideoState::default()};
        let mut seed=491u32;
        for frame in 0..512u32 {
            for _ in 0..(frame%5)+1 {
                seed=seed.wrapping_mul(1664525).wrapping_add(1013904223);
                let i=seed as usize%src.len();
                src[i]=src[i].wrapping_add(1);
            }
            let dirty=compare(&mut s,&src,&mut old,w,h);
            let plan=schedule(&mut s,w,h,dirty,frame*16,0).unwrap();
            assert_eq!(plan.mode,EXACT);
            for y in plan.y..plan.y+plan.height {
                let i=((y*w+plan.x)*4) as usize;
                let j=i+(4*plan.width) as usize;
                painted[i..j].copy_from_slice(&old[i..j]);
            }
            // Fill the outstanding rectangles only in a copy. No other pixel
            // may be missing and the next step must start at the real viewer.
            let mut check=painted.clone();
            for q in [s.pending,s.pending2,s.pending3] {
                let p=Region::unpack(q,w,h).unwrap();
                for y in p.top..p.bottom {
                    let i=((y*w+p.left)*4) as usize;
                    let j=((y*w+p.right)*4) as usize;
                    check[i..j].copy_from_slice(&src[i..j]);
                }
            }
            assert!(check==src,"unaccounted changed pixels at frame {frame}");
        }
        for _ in 0..3 {
            if s.pending==0 {break;}
            let plan=schedule(&mut s,w,h,0,8300,0).unwrap();
            assert_eq!(plan.mode,EXACT);
            for y in plan.y..plan.y+plan.height {
                let i=((y*w+plan.x)*4) as usize;
                let j=i+(4*plan.width) as usize;
                painted[i..j].copy_from_slice(&old[i..j]);
            }
        }
        assert!(painted==src);
        assert_eq!(s.pending|s.pending2|s.pending3,0);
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
    fn ongoing_small_changes_do_not_starve_background_or_delay_patches() {
        let mut s=VideoState::default();
        let (w,h)=(3840,2160);
        assert_eq!(schedule(&mut s,w,h,0,1000,0).unwrap().mode,JPEG);
        let (mut bands,mut rows)=(0,0);
        for n in 1..=180 {
            let now=1000+17*n;
            let front=schedule(&mut s,w,h,rect(24,93,32,32),now,0).unwrap();
            assert_eq!((front.mode,front.x,front.y),(EXACT,24,93));
            if followup(&mut s,now+3,3) {
                let p=schedule(&mut s,w,h,0,now+3,3).unwrap();
                assert_eq!((p.mode,p.y,p.width),(POLISH,rows,w));
                assert!(polish(&mut s,p,40000));
                rows+=p.height;bands+=1;
            }
            assert!(!followup(&mut s,now+4,0));
        }
        assert_eq!((bands,rows),(16,h));
    }

    #[test]
    fn a_spare_credit_expires_and_never_jumps_the_second_region() {
        let mut s=VideoState::default();
        let tiny=rect(0,0,32,32);
        let step=|s:&mut VideoState,t| schedule(s,3840,2160,tiny,t,0).unwrap().mode;
        assert_eq!(step(&mut s,20),JPEG);
        assert_eq!(step(&mut s,350),EXACT);
        assert!(!followup(&mut s,380,0));
        assert_eq!(step(&mut s,390),EXACT);
        assert!(!followup(&mut s,391,18));
        assert!(!followup(&mut s,392,1));
        s.pending=rect(3400,1230,32,32);
        assert_eq!(step(&mut s,400),EXACT);
        assert!(!followup(&mut s,405,3));
        let second=schedule(&mut s,3840,2160,0,416,1).unwrap();
        assert_eq!((second.mode,second.x),(EXACT,3400));
        assert!(followup(&mut s,418,1));
        assert!(!followup(&mut s,418,1));
    }

    #[test]
    fn active_polish_defers_to_delay_preview_motion_and_new_geometry() {
        let mut s=VideoState::default();
        let tiny=rect(10,10,10,10);
        let step=|s:&mut VideoState,d,t,delay|schedule(s,3840,2160,d,t,delay).unwrap().mode;
        assert_eq!(step(&mut s,0,5,0),JPEG);
        assert_eq!(step(&mut s,tiny,310,110),EXACT);
        assert!(!followup(&mut s,313,0));
        assert_eq!(step(&mut s,tiny,1110,1),EXACT);
        assert!(!followup(&mut s,1111,1));
        assert_eq!(step(&mut s,tiny,1211,1),EXACT);
        assert!(followup(&mut s,1212,1));
        assert_eq!(step(&mut s,tiny,1250,0),EXACT);
        assert_eq!(step(&mut s,rect(0,0,3840,2160),1260,90),PREVIEW);
        assert!(!followup(&mut s,1262,0));
        assert_eq!(step(&mut s,tiny,1270,0),EXACT);
        assert!(!followup(&mut s,1271,0));
        assert_eq!(step(&mut s,0,1500,0),JPEG);
        assert_eq!(step(&mut s,tiny,2210,0),EXACT);
        assert_ne!(s.followup_at,0);
        assert_eq!(schedule(&mut s,1200,2000,0,2211,0).unwrap().mode,JPEG);
        assert!(!followup(&mut s,2212,0));
    }

    #[test]
    fn spare_credits_survive_clock_wrap_and_honor_split_limits() {
        let mut s=VideoState::default();
        let tiny=rect(0,0,32,32);
        let step=|s:&mut VideoState,d,t|schedule(s,1920,1080,d,t,0).unwrap();
        let t=u32::MAX;
        assert_eq!(step(&mut s,0,t-450).mode,JPEG);
        assert_eq!(step(&mut s,tiny,t-3).mode,EXACT);
        assert!(followup(&mut s,2,3));
        let p=step(&mut s,0,2);
        assert_eq!(p.mode,POLISH);
        assert!(!polish(&mut s,p,BAND_BYTES+1));
        for n in 1..=4 {
            let t=2+n*34;
            assert_eq!(step(&mut s,tiny,t-2).mode,EXACT);
            assert!(followup(&mut s,t,2));
            let part=step(&mut s,0,t);
            assert_eq!((part.mode,part.x,part.width),(POLISH,(n-1)*480,480));
            assert_eq!(polish(&mut s,part,BAND_BYTES/4+n%2),n%2==0);
        }
        assert_eq!((s.part,s.next_row),(0,p.height));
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
    fn negotiated_motion_preserves_the_rest_of_the_desktop() {
        let pane=rect(1280,256,960,544);
        for codec in [3,4,3|CLIPS,4|CLIPS] {
            let mut s=VideoState{codec,..VideoState::default()};
            let step=|s:&mut VideoState,d,t|schedule(s,3840,2160,d,t,0).unwrap();
            assert_eq!(step(&mut s,0,0).mode,JPEG);
            assert_eq!(step(&mut s,pane,1000).mode,JPEG);
            for n in 1..=120 {
                let p=step(&mut s,if n%2==0 {pane} else {rect(1300,300,832,380)},1000+n*17);
                assert_eq!(p.mode,MOTION);
                let bounds=if codec&CLIPS==0 {(0,0,3840,2160)}else{(1280,256,960,544)};
                assert_eq!((p.x,p.y,p.width,p.height),bounds);
            }
            let settled=step(&mut s,0,3250);
            assert_eq!((settled.mode,settled.width,s.clip),(JPEG,if codec&CLIPS==0 {3840}else{960},0));
        }
    }

    #[test]
    fn an_outlying_change_never_gets_cut_off_at_the_end_of_motion() {
        let pane=rect(0,256,960,544);
        for end in [0,120,210,500] {
            let mut s=VideoState{codec:CLIPS|4,..VideoState::default()};
            let step=|s:&mut VideoState,d,t|schedule(s,3840,2160,d,t,0).unwrap();
            step(&mut s,0,0);step(&mut s,pane,30);
            assert_eq!(step(&mut s,pane,60).width,960);
            let p=step(&mut s,rect(3792,2144,48,16),60+end);
            assert!(p.x+p.width==3840 && p.y+p.height==2160);
            if end>=210 {assert_eq!((p.mode,p.x,p.y,s.preview,s.clip),(JPEG,0,256,0,0));}
            else {assert_eq!(p.mode,EXACT);}
        }
    }

    fn recovered_state(start:u32)->(VideoState,u32) {
        let mut s=VideoState{width:3840,height:2160,preview:2,codec:CLIPS|3,
                             movement:start.wrapping_sub(17),burst:1,..VideoState::default()};
        let clip=rect(1280,256,960,544);
        for i in 0..=24 {
            let now=start.wrapping_add(17*i);
            let p=schedule(&mut s,3840,2160,clip,now,2).unwrap();
            assert_eq!(p.mode,MOTION);
            if i<24 {assert_eq!((p.width,s.clip,s.tile),(3840,0,0));}
            else {assert_eq!((p.width,p.x,s.clip,s.tile),(960,1280,clip,1));}
        }
        (s,start.wrapping_add(408))
    }
    #[test]
    fn recovery_observes_dwell_and_limits_repeated_changes_across_wrap() {
        let (mut s,now)=recovered_state(u32::MAX-260);
        let clip=s.clip;
        assert!(followup(&mut s,now+3,2));
        let wide=schedule(&mut s,3840,2160,rect(0,0,3840,2160),now+17,0).unwrap();
        assert_eq!((wide.width,s.clip,s.tile,s.granted),(3840,0,0,0));
        for j in 2..=135 {
            let p=schedule(&mut s,3840,2160,clip,now+17*j,0).unwrap();
            assert_eq!((p.mode,p.width,s.tile),(MOTION,3840,0));
        }
        let p=schedule(&mut s,2160,3840,0,now+2400,0).unwrap();
        assert_eq!((p.width,p.height,s.probe,s.clip,s.tile,s.last_return),(2160,3840,0,0,0,0));
    }
    #[test]
    fn short_bursts_moving_windows_and_old_viewers_do_not_reconfigure() {
        for scenario in 0..3 {
            let mut s=VideoState{width:3840,height:2160,preview:2,burst:1,
                codec:if scenario==0 {4}else{4|CLIPS},..VideoState::default()};
            for j in 1..=360 {
                let x=if scenario==1 {(j%24)*48}else{1280};
                let area=if scenario==2 && j%24==0 {rect(0,0,3840,2160)}else{rect(x,256,960,544)};
                let p=schedule(&mut s,3840,2160,area,17*j,2).unwrap();
                assert_eq!((p.mode,p.width,s.clip,s.tile),(MOTION,3840,0,0));
                assert!(!followup(&mut s,17*j+3,2));
            }
        }
    }
    #[test]
    fn background_tiles_cover_each_stationary_pixel_exactly_once() {
        for (w,h,clip) in [
            (3840,2160,rect(1280,256,960,544)),(3840,2160,rect(0,0,1280,720)),
            (2160,3840,rect(1408,3200,752,640)),(640,512,rect(0,128,640,240)),
            (4096,2400,rect(8,2,3200,800)),(768,1024,rect(400,0,368,1024))
        ] {
            let mut s=VideoState{width:w,height:h,preview:2,codec:CLIPS|4,clip,..VideoState::default()};
            let r=Region::unpack(clip,w,h).unwrap();
            let mut covered=Vec::new();
            let mut pixels=0;
            for n in 1..=240 {
                let Some(p)=background_piece(&s,n) else {break;};
                assert!(p.width*p.height<=MAX_PATCH/PARTS && p.width>0 && p.height>0);
                let d=Region{left:p.x,top:p.y,right:p.x+p.width,bottom:p.y+p.height};
                assert!(d.right<=w && d.bottom<=h && !r.overlaps(d));
                assert!(!covered.iter().any(|prev|d.overlaps(*prev)));
                covered.push(d);pixels+=d.area();
                assert!(polish(&mut s,p,BAND_BYTES/PARTS));
                assert!(!polish(&mut s,p,BAND_BYTES/PARTS+1));
            }
            assert_eq!(pixels,w*h-r.area());
            assert!(!polish(&mut s,VideoPlan{x:r.left,y:r.top,width:4,height:4,mode:POLISH},20));
            assert!(background_piece(&s,0).is_none());
        }
    }
    #[test]
    fn repair_requires_a_fresh_credit_and_yields_to_motion_markers_or_delay() {
        let (mut s,t)=recovered_state(1510);
        let (w,h,clip)=(s.width,s.height,s.clip);
        assert!(!followup(&mut s,t+3,14));
        assert_eq!(schedule(&mut s,w,h,0,t+6,0).unwrap().mode,0);
        schedule(&mut s,w,h,clip,t+17,3).unwrap();
        assert!(followup(&mut s,t+20,3));
        let pending=schedule(&mut s,w,h,rect(0,0,32,32),t+20,0).unwrap();
        assert_eq!((pending.mode,s.tile,s.granted),(EXACT,1,0));
        let mut count=0;
        for i in 2..=110 {
            let now=t+i*17;
            let p=schedule(&mut s,w,h,clip,now,3).unwrap();
            assert_eq!((p.mode,p.width),(MOTION,960));
            if followup(&mut s,now+3,3) {
                let tile=schedule(&mut s,w,h,0,now+3,3).unwrap();
                assert_eq!(tile.mode,POLISH);
                assert!(!followup(&mut s,now+4,1));
                count+=1;
            }
        }
        assert_eq!((count,s.tile),(62,0));
        let (mut s,t)=recovered_state(10);
        assert!(followup(&mut s,t+2,2));
        let slow=schedule(&mut s,w,h,0,t+3,100).unwrap();
        assert_eq!((slow.mode,s.tile),(0,1));
        let _=schedule(&mut s,w,h,clip,t+17,2);
        assert!(!followup(&mut s,t+19,2));
        let stopped=schedule(&mut s,w,h,0,t+270,0).unwrap();
        assert_eq!((stopped.mode,stopped.width,s.tile,s.clip),(JPEG,960,0,0));
    }
    #[test]
    fn clipped_video_expands_once_and_resets_with_the_canvas() {
        let mut s=VideoState{codec:CLIPS|3,..VideoState::default()};
        let pane=rect(320,320,800,448);
        let step=|s:&mut VideoState,d,t|schedule(s,1920,1080,d,t,5).unwrap();
        step(&mut s,0,0);step(&mut s,pane,30);
        let shifted=step(&mut s,rect(320,336,800,448),60);
        assert_eq!((shifted.width,shifted.height),(800,464));
        assert_eq!(step(&mut s,rect(0,0,800,448),80).width,1920);
        assert_eq!(step(&mut s,pane,100).width,1920);
        assert_eq!(s.clip,0);
        step(&mut s,0,400); step(&mut s,pane,600); step(&mut s,pane,640);
        assert_ne!(s.clip,0);
        let new=schedule(&mut s,768,1024,0,660,0).unwrap();
        assert_eq!((new.mode,new.width,s.clip),(JPEG,768,0));
    }

    #[test]
    fn video_crop_flag_and_bounds_agree() {
        let mut a=[0;48];
        a[..18].copy_from_slice(b"RRD\x01\x0f\0\x08\x70\x05\0\x01\0\x03\xc0\x02\x20\x03\x03");
        a[18..23].copy_from_slice(&[0,0,0,1,39]);
        assert!(detail_ok(&a));
        a[17]=2;
        assert!(detail_ok(&a));
        for (i,value) in [(17,0),(17,1),(17,4),(9,1),(8,14),(11,1),(13,1),(12,13),(14,0),(16,1)] {
            let mut b=a;b[i]=value;
            assert!(!detail_ok(&b),"{i}");
        }
    }

    #[test]
    fn reject_oversized_or_unflagged_partial_video_and_bad_images() {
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
