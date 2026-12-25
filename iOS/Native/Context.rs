//! Keep the PID binding local to this connection. No page content,
//! app catalog, labels, or field values are needed to detect app switches.
//! Lookups never hold the device while they wait, so a slow app in front can't
//! delay a tap. Inputs and lookups run side by side.
use super::{c_string, find_touchscreen, quoted, with_room, AdapterHandle, Link, RRDevice, Stop};
use ictl_ax::Session;
use idevice::{core_device::{IndigoHidClient, UniversalHidServiceClient}, ReadWrite, RsdService as _};
use std::{ffi::c_char, sync::Mutex, time::{Duration, Instant}};

type Ax = Session<Box<dyn ReadWrite>>;
type Status<T> = Result<T, &'static str>;

/// What a lookup needs of the device, taken once.
struct Way {
    device: usize,
    handle: AdapterHandle,
    port: u16,
    stop: Stop,
}
#[derive(Default)]
struct State {
    way: Option<Way>,
    ax: Option<Ax>,
    /// A channel was opened, so iOS switched accessibility on for it.
    asked: bool,
}
pub struct FlightContext(Mutex<State>);

fn way(link: &Link, device: usize) -> Status<Way> {
    let port = link.handshake.services.get(ictl_ax::SERVICE).ok_or("ax-unavailable")?.port;
    Ok(Way { device, handle: link.handle.clone(), port, stop: Stop(link.stop.0) })
}
async fn read(state:&mut State,budget:Duration)->Status<String> {
    let way=state.way.as_mut().ok_or("ax-unavailable")?;
    if way.stop.raised() {return Err("stopped")}
    // A channel that already failed answers at once. Open another in the same
    // lookup, and never keep one that didn't answer for the next.
    let mut kept=state.ax.take().filter(|ax|!ax.is_closed());
    let front=loop {
        let reused=kept.is_some();
        let ax=match kept.take() {
            Some(ax)=>ax,
            None=>{
                let stream:Box<dyn ReadWrite>=Box::new(way.handle.connect(way.port).await.map_err(|_|"ax-connect")?);
                state.asked=true;
                Ax::connect(stream,budget).await.map_err(|_|"ax-handshake")?
            }
        };
        match ax.frontmost_app_within(budget).await {
            Ok(front)=>{state.ax=Some(ax);break front}
            Err(_) if reused && ax.is_closed()=>{}
            Err(_)=>return Err("foreground"),
        }
    };
    let pid=front.pid;
    if pid<=0 {return Err("invalid-pid")}
    if way.stop.raised() {return Err("stopped")}
    Ok(format!(r#"{{"ok":true,"pid":{pid}}}"#))
}
/// While somebody reads the front app, iOS keeps accessibility on in every
/// app, and that work makes even the Home Screen stutter. Hanging up doesn't
/// surely switch it off, so say it and wait until iOS has taken it in. A
/// channel that broke can't say it any more. Then a new one does.
async fn quiet(state:&mut State,budget:Duration) {
    let end=Instant::now()+budget;
    let left=||end.saturating_duration_since(Instant::now());
    if let Some(ax)=state.ax.take().filter(|ax|!ax.is_closed()) {
        if ax.finish(left().min(Duration::from_millis(700))).await.is_ok() {return}
    }
    let Some(way)=state.way.as_mut() else {return};
    let _=tokio::time::timeout(left(),async {
        let stream:Box<dyn ReadWrite>=Box::new(way.handle.connect(way.port).await.ok()?);
        let ax=Ax::connect(stream,left()).await.ok()?;
        ax.finish(left()).await.ok()
    }).await;
}
/// The call is over, and nobody needs the answer. Wait a moment for it all the
/// same: the channel it comes on is the quickest way to say goodbye.
async fn over(stop:&Stop) {
    while !stop.raised() {tokio::time::sleep(Duration::from_millis(40)).await}
    tokio::time::sleep(Duration::from_millis(300)).await;
}
fn error(reason:&str)->*mut c_char {
    c_string(format!(r#"{{"ok":false,"reason":{}}}"#,quoted(reason)))
}
unsafe fn fetch(ctx:*mut FlightContext,dev:*mut RRDevice,timeout_ms:u32)->*mut c_char {
    let (Some(ctx),Some(device))=(unsafe{ctx.as_ref()},unsafe{dev.as_ref()}) else{return error("invalid")};
    let budget=Duration::from_millis(u64::from(timeout_ms.min(6000)));
    let start=Instant::now();
    let answer=with_room(|| {
        let mut state=ctx.0.try_lock().map_err(|_|"busy".to_owned())?;
        let key=std::ptr::from_ref(device) as usize;
        if state.way.as_ref().is_some_and(|way|way.device!=key) {return Err("connection-changed".into())}
        if state.way.is_none() {
            // Held only to copy the address. An input under way ends first.
            state.way=Some(way(&device.link.lock().unwrap_or_else(|e|e.into_inner()),key)?);
        }
        let rem=budget.checked_sub(start.elapsed()).ok_or("timeout")?;
        let stop=Stop(state.way.as_ref().ok_or("ax-unavailable")?.stop.0);
        device.runtime.block_on(async {
            tokio::select! {
                answer=tokio::time::timeout(rem,read(&mut state,rem))=>answer.map_err(|_|"timeout")?.map_err(str::to_owned),
                ()=over(&stop)=>Err("stopped".into()),
            }
        })
    });
    match answer {Ok(s)=>c_string(s),Err(reason)=>error(&reason)}
}
#[no_mangle]
pub extern "C" fn flight_context_new()->*mut FlightContext {Box::into_raw(Box::new(FlightContext(Mutex::default())))}
/// Drops a channel that stalled, and asks the device anew where to open one.
/// # Safety
/// The context is live and no lookup is under way.
#[no_mangle]
pub unsafe extern "C" fn flight_context_reset(ctx:*mut FlightContext){
    let Some(ctx)=(unsafe{ctx.as_ref()}) else {return};
    let mut state=ctx.0.lock().unwrap_or_else(|e|e.into_inner());
    state.ax=None;
    state.way=None;
}
/// # Safety
/// Single owner, called only once, before disposing of the paired device. That
/// is the device it read, or null to only hang up, when another connection
/// goes on reading. Raising the stop flag before is fine.
#[no_mangle]
pub unsafe extern "C" fn flight_context_free(ctx:*mut FlightContext,dev:*mut RRDevice,ms:u32){
    if ctx.is_null() {return}
    let ctx=unsafe{Box::from_raw(ctx)};
    let Some(device)=(unsafe{dev.as_ref()}) else {return};
    let mut state=ctx.0.into_inner().unwrap_or_else(|e|e.into_inner());
    let key=std::ptr::from_ref(device) as usize;
    if !state.asked || state.way.as_ref().is_some_and(|way|way.device!=key) {return}
    let _=with_room(|| {
        if state.way.is_none() {state.way=way(&device.link.lock().unwrap_or_else(|e|e.into_inner()),key).ok();}
        device.runtime.block_on(quiet(&mut state,Duration::from_millis(u64::from(ms.min(3000)))));
        Ok(())
    });
}
/// # Safety
/// Both handles are live and for the same connection. One read at a time.
/// Inputs may run on another thread meanwhile.
#[no_mangle]
pub unsafe extern "C" fn flight_context_read(ctx:*mut FlightContext,dev:*mut RRDevice,ms:u32)->*mut c_char{
    unsafe{fetch(ctx,dev,ms)}
}

/// Opens the touch and key channels before the first action needs them. Sends
/// no input. An action opens whatever is still missing itself.
/// # Safety
/// The device is live.
#[no_mangle]
pub unsafe extern "C" fn flight_warm(dev:*mut RRDevice)->bool {
    let Some(device)=(unsafe{dev.as_ref()}) else {return false};
    with_room(|| {
        let mut link=device.link.lock().unwrap_or_else(|e|e.into_inner());
        if link.stop.raised() {return Err("stopped".into())}
        let link=&mut *link;
        device.runtime.block_on(async {
            tokio::time::timeout(Duration::from_millis(1500),async {
                if link.hid.is_none() {link.hid=UniversalHidServiceClient::connect_rsd(&mut link.handle,&mut link.handshake).await.ok();}
                if link.hid.is_some() && link.touchscreen.is_none() {link.touchscreen=find_touchscreen(link).await;}
                if link.keys.is_none() {link.keys=IndigoHidClient::connect_rsd(&mut link.handle,&mut link.handshake).await.ok();}
                link.hid.is_some() && link.touchscreen.is_some() && link.keys.is_some()
            }).await.map_err(|_|"timeout".to_owned())
        })
    }).unwrap_or(false)
}
