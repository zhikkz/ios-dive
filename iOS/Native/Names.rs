// Changed for iOS Dive. See NOTICE.
// Resolve only an exact, unambiguous display name on the already paired device,
// or a well-known other name for an app that is in its list.
// No identifiers supplied by the remote party. No app list crosses the FFI or
// outlives the session: names are read once, kept here and matched here.
use super::*;
use idevice::{core_device::AppServiceClient, installation_proxy::InstallationProxyClient};
use plist::Value;

/// An app the owner could open, as (normalized label, identifier, folder).
type Named = (String, String, String);

/// Other names for an app: what owners say, and its identifier. iOS
/// lists its own apps in English whatever language the phone is in, and a
/// Chinese app under either name. Only a fallback, and only for an app that is
/// in the phone's own list, so it can't open one that is missing or hidden.
/// Lower case, no spaces. One line for each app, so a lite edition has its own.
const OTHER_NAMES: &[(&[&str], &str)] = &[
    // Apple's, simplified and then traditional.
    (&["设置","系统设置","設定"], "com.apple.Preferences"),
    (&["相机","照相机","相機"], "com.apple.camera"),
    (&["照片","相册","相片","相簿","相冊"], "com.apple.mobileslideshow"),
    (&["信息","短信","imessage","訊息","簡訊","短訊"], "com.apple.MobileSMS"),
    (&["电话","電話"], "com.apple.mobilephone"),
    (&["邮件","邮箱","郵件"], "com.apple.mobilemail"),
    (&["时钟","闹钟","计时器","秒表","時鐘","鬧鐘","計時器","碼錶","秒錶"], "com.apple.mobiletimer"),
    (&["计算器","计算机","計算機","計算器"], "com.apple.calculator"),
    (&["日历","日曆","行事曆"], "com.apple.mobilecal"),
    (&["提醒事项","提醒","待办事项","提醒事項"], "com.apple.reminders"),
    (&["备忘录","便签","備忘錄"], "com.apple.mobilenotes"),
    (&["地图","苹果地图","地圖"], "com.apple.Maps"),
    (&["天气","天气预报","天氣"], "com.apple.weather"),
    (&["股市","股票"], "com.apple.stocks"),
    (&["健康"], "com.apple.Health"),
    (&["音乐","苹果音乐","applemusic","音樂"], "com.apple.Music"),
    (&["播客"], "com.apple.podcasts"),
    (&["文件","檔案"], "com.apple.DocumentsApp"),
    (&["钱包","苹果钱包","applewallet","錢包"], "com.apple.Passbook"),
    (&["家庭"], "com.apple.Home"),
    (&["指南针","指南針"], "com.apple.compass"),
    (&["语音备忘录","录音","录音机","語音備忘錄"], "com.apple.VoiceMemos"),
    (&["翻译","翻譯"], "com.apple.Translate"),
    (&["快捷指令","捷徑"], "com.apple.shortcuts"),
    (&["图书","苹果图书","applebooks","圖書","書籍"], "com.apple.iBooks"),
    (&["通讯录","联系人","通訊錄","聯絡人","聯絡資訊"], "com.apple.MobileAddressBook"),
    (&["查找","尋找"], "com.apple.findmy"),
    (&["测距仪","測距儀"], "com.apple.measure"),
    (&["appstore","应用商店","app商店"], "com.apple.AppStore"),
    (&["safari","浏览器","safari浏览器","瀏覽器"], "com.apple.mobilesafari"),
    (&["facetime","视频通话","視訊通話"], "com.apple.facetime"),
    (&["提示"], "com.apple.tips"),
    (&["视频","电视","appletv","電視"], "com.apple.tv"),
    (&["健身"], "com.apple.Fitness"),
    (&["无边记","無邊記"], "com.apple.freeform"),
    (&["手记","手記","手札"], "com.apple.journal"),
    (&["密码","密碼"], "com.apple.Passwords"),
    (&["放大器","放大镜","放大鏡"], "com.apple.Magnifier"),
    (&["手表","applewatch","手錶"], "com.apple.Bridge"),
    // Messages, calls and work.
    (&["微信","wechat","weixin"], "com.tencent.xin"),
    (&["qq","腾讯qq"], "com.tencent.mqq"),
    (&["企业微信","企微","wecom","wechatwork"], "com.tencent.ww"),
    (&["钉钉","dingtalk"], "com.laiwang.DingTalk"),
    (&["飞书","feishu"], "com.bytedance.ee.lark"),
    (&["腾讯会议","tencentmeeting"], "com.tencent.meeting"),
    (&["qq邮箱","qqmail"], "com.tencent.qqmail"),
    // Paying, shopping and food.
    (&["支付宝","alipay","支付寶"], "com.alipay.iphoneclient"),
    (&["淘宝","手机淘宝","淘宝网","taobao","淘寶"], "com.taobao.taobao4iphone"),
    (&["天猫","tmall"], "com.taobao.tmall"),
    (&["闲鱼","咸鱼","xianyu","goofish"], "com.taobao.fleamarket"),
    (&["京东","京东商城","jd","jingdong","京東"], "com.360buy.jdmobile"),
    (&["拼多多","pinduoduo","pdd"], "com.xunmeng.pinduoduo"),
    (&["得物","dewu"], "com.siwuai.duapp"),
    (&["唯品会","vipshop"], "com.vipshop.iphone"),
    (&["美团","meituan"], "com.meituan.imeituan"),
    (&["美团外卖"], "com.meituan.itakeaway"),
    (&["大众点评","点评","dianping"], "com.dianping.dpscope"),
    // Renamed 淘宝闪购. Its owners still use the old name.
    (&["饿了么","饿了吗","淘宝闪购","eleme","ele.me"], "me.ele.ios.eleme"),
    // Video, music and reading.
    (&["抖音","douyin"], "com.ss.iphone.ugc.Aweme"),
    (&["抖音极速版"], "com.ss.iphone.ugc.aweme.lite"),
    (&["快手","kuaishou"], "com.jiangjia.gif"),
    (&["快手极速版"], "com.kuaishou.nebula"),
    (&["哔哩哔哩","哔哩","b站","bilibili","嗶哩嗶哩"], "tv.danmaku.bilianime"),
    (&["腾讯视频","tencentvideo"], "com.tencent.live4iphone"),
    (&["爱奇艺","iqiyi"], "com.qiyi.iphone"),
    (&["优酷","优酷视频","youku"], "com.youku.YouKu"),
    (&["芒果tv","芒果"], "com.hunantv.imgotv"),
    (&["网易云音乐","网易云","neteasecloudmusic","neteasemusic"], "com.netease.cloudmusic"),
    (&["qq音乐","qqmusic"], "com.tencent.QQMusic"),
    (&["汽水音乐"], "com.soda.music"),
    (&["微信读书","weread"], "com.tencent.weread"),
    (&["番茄小说"], "com.dragon.read"),
    (&["剪映"], "com.lemon.lv"),
    // News, search and people.
    (&["小红书","rednote","xiaohongshu","小紅書"], "com.xingin.discover"),
    (&["微博","新浪微博","weibo"], "com.sina.weibo"),
    (&["知乎","zhihu"], "com.zhihu.ios"),
    (&["豆瓣","douban"], "com.douban.frodo"),
    (&["今日头条","头条","toutiao"], "com.ss.iphone.article.News"),
    (&["百度","手机百度","baidu"], "com.baidu.BaiduMobile"),
    (&["百度网盘","百度云","baidunetdisk"], "com.baidu.netdisk"),
    (&["百度贴吧","贴吧"], "com.baidu.tieba"),
    (&["夸克","夸克浏览器","quark"], "com.quark.browser"),
    (&["豆包","doubao"], "com.bot.doubao"),
    // Getting around.
    (&["百度地图","baidumap","baidumaps"], "com.baidu.map"),
    (&["高德地图","高德","高德导航","amap","gaode"], "com.autonavi.amap"),
    (&["滴滴出行","滴滴","滴滴打车","didi"], "com.xiaojukeji.didi"),
    (&["携程","携程旅行","ctrip"], "ctrip.com"),
    (&["去哪儿","去哪儿旅行","qunar"], "com.qunar.iphoneclient8"),
    (&["飞猪","飞猪旅行","fliggy"], "com.taobao.travel"),
    (&["铁路12306","12306"], "cn.12306.rails12306"),
    // Listed in English, asked for in Chinese.
    (&["油管"], "com.google.ios.youtube"),
    (&["推特","twitter"], "com.atebits.Tweetie2"),
    (&["谷歌","谷歌搜索"], "com.google.GoogleMobile"),
    (&["谷歌地图"], "com.google.Maps"),
    (&["谷歌浏览器"], "com.google.chrome.ios"),
];

/// One spelling for what is said and what is listed: full-width letters as
/// plain ones, lower case, single spaces.
fn normalized(s: &str) -> String {
    let plain: String = s.chars().map(|c| match c {
        '\u{ff01}'..='\u{ff5e}' => char::from_u32(u32::from(c)-0xfee0).unwrap_or(c),
        _ => c,
    }).collect();
    plain.split_whitespace().collect::<Vec<_>>().join(" ").to_lowercase()
}
/// Without the "app" people add: "calendar app", and "微信app", where Chinese
/// has no space. WhatsApp keeps its own.
fn bare(name: &str) -> &str {
    let Some(rest)=name.strip_suffix("app") else {return name};
    let short=rest.trim_end();
    let added=short.len()<rest.len() || rest.ends_with(|c: char| !c.is_ascii());
    if added && !short.is_empty() {short} else {name}
}
fn listed(entries: Vec<Value>) -> Vec<Named> {
    let mut all = Vec::new();
    for app in entries {
        let Some(d)=app.as_dictionary() else {continue};
        let get = |k: &str| d.get(k).and_then(Value::as_string);
        let Some(id)=get("CFBundleIdentifier") else {continue};
        if !matches!(get("ApplicationType"),Some("System"|"User")) ||
           d.get("IsHidden").and_then(Value::as_boolean)==Some(true) ||
           d.get("IsAppClip").and_then(Value::as_boolean)==Some(true) ||
           d.get("SBAppTags").and_then(Value::as_array).is_some_and(|a|a.iter().any(|s|s.as_string()==Some("hidden"))) ||
           get("CFBundlePackageType").is_some_and(|t|t!="APPL") {continue}
        let Some(label)=get("CFBundleDisplayName").filter(|s|!s.is_empty()).or_else(||get("CFBundleName")) else {continue};
        if id.is_empty() || id.len()>255 {continue}
        all.push((normalized(label),id.to_string(),get("Path").unwrap_or_default().to_string()));
    }
    all
}
fn resolve(apps: &[Named], requested: &str) -> Option<String> {
    let wanted = normalized(requested);
    if wanted.is_empty() || wanted.len()>240 {return None}
    let short = bare(&wanted);
    let said = short.replace(' ',"");
    let known = OTHER_NAMES.iter().find(|(names,_)|names.contains(&said.as_str())).map(|(_,id)|*id);
    // The label as it is, then without "app", then another name. The next is
    // tried only when no app fits. Two that fit are no answer at all.
    let ways: [&dyn Fn(&Named)->bool; 3] = [
        &|(label,_,_)| *label==wanted,
        &|(label,_,_)| bare(label)==short,
        &|(_,id,_)| known.is_some_and(|k|k.eq_ignore_ascii_case(id)),
    ];
    for fits in ways {
        let mut found = None;
        for (_,id,_) in apps.iter().filter(|app|fits(app)) {
            if found.is_some_and(|name: &String| name!=id) {return None}
            found=Some(id);
        }
        if found.is_some() {return found.cloned()}
    }
    None
}
/// What a running program belongs to.
#[derive(Debug, PartialEq)]
enum Place { Home, App(String) }
/// `path` is the program's own file. An app's extensions count as the app.
fn place(apps: &[Named], path: &str) -> Option<Place> {
    // System paths may or may not say that they are on the private volume.
    fn plain(path: &str) -> &str {path.strip_prefix("/private").unwrap_or(path)}
    if plain(path)=="/System/Library/CoreServices/SpringBoard.app/SpringBoard" {return Some(Place::Home)}
    apps.iter().find(|(_,_,folder)|!folder.is_empty() && plain(path).strip_prefix(plain(folder).trim_end_matches('/')).is_some_and(|rest|rest.starts_with('/')))
        .map(|(_,id,_)|Place::App(id.clone()))
}
// Only an explicit lookup retries an unavailable read. A successful list,
// including an empty one, is definitive. Leave time for activation inside
// the 4.5 s navigation deadline. Never retry the activation itself.
fn requested_list(mut read: impl FnMut(u64) -> Option<Vec<Named>>) -> Option<Vec<Named>> {
    read(2200).or_else(|| read(1000))
}

/// The session's list, and when it was read.
pub struct FlightNames(Mutex<Option<(Instant, Vec<Named>)>>);

/// A name that isn't in the list may belong to an app installed since.
const STALE: Duration = Duration::from_secs(20);

/// Asks one service without holding the device, so inputs go on meanwhile.
fn ask<T: Send, F: std::future::Future<Output = Option<T>>>(device: &RRDevice, budget_ms: u64, work: impl FnOnce(AdapterHandle, RsdHandshake) -> F + Send) -> Option<T> {
    with_room(||{
        let (handle,handshake,stop)={
            let link=device.link.lock().unwrap_or_else(|e|e.into_inner());
            (link.handle.clone(),link.handshake.clone(),Stop(link.stop.0))
        };
        device.runtime.block_on(async {
            if stop.raised() {return Err("cancelled".into())}
            let work=tokio::time::timeout(Duration::from_millis(budget_ms),work(handle,handshake));
            let ended=async {while !stop.raised() {tokio::time::sleep(Duration::from_millis(40)).await}};
            tokio::select! {
                answer=work => answer.ok().flatten().ok_or_else(||"unavailable".to_string()),
                ()=ended => Err("cancelled".into()),
            }
        })
    }).ok()
}
fn fetch(device: &RRDevice, budget_ms: u64) -> Option<Vec<Named>> {
    ask(device,budget_ms,|mut handle,mut handshake| async move {
        let mut service=InstallationProxyClient::connect_rsd(&mut handle,&mut handshake).await.ok()?;
        let fields=["CFBundleIdentifier","CFBundleName","CFBundleDisplayName","ApplicationType","CFBundlePackageType","IsHidden","IsAppClip","SBAppTags","Path"];
        let mut opts=plist::Dictionary::new();
        opts.insert("ApplicationType".into(),Value::String("Any".into()));
        opts.insert("ReturnAttributes".into(),Value::Array(fields.into_iter().map(|s|Value::String(s.into())).collect()));
        Some(listed(service.browse(Some(Value::Dictionary(opts))).await.ok()?))
    })
}
/// The file a process runs. Only the one asked for is looked at.
fn program(device: &RRDevice, pid: u32) -> Option<String> {
    ask(device,1500,|mut handle,mut handshake| async move {
        let mut apps=AppServiceClient::connect_rsd(&mut handle,&mut handshake).await.ok()?;
        let all=apps.list_processes().await.ok()?;
        file_path(&all.into_iter().find(|p|p.pid==pid)?.executable_url?.relative)
    })
}

#[no_mangle]
pub extern "C" fn flight_names_new()->*mut FlightNames {Box::into_raw(Box::new(FlightNames(Mutex::new(None))))}
/// # Safety
/// Single owner, called only once, with no lookup under way.
#[no_mangle]
pub unsafe extern "C" fn flight_names_free(names:*mut FlightNames){
    if !names.is_null(){drop(unsafe{Box::from_raw(names)});}
}
/// Reads the list ahead of the first request. True when it is ready.
/// # Safety
/// Both handles are live.
#[no_mangle]
pub unsafe extern "C" fn flight_names_load(names:*mut FlightNames, device:*mut RRDevice)->bool {
    let (Some(names),Some(device))=(unsafe{names.as_ref()},unsafe{device.as_ref()}) else {return false};
    let mut kept=names.0.lock().unwrap_or_else(|e|e.into_inner());
    if kept.is_none() {*kept=fetch(device,2200).map(|list|(Instant::now(),list));}
    kept.is_some()
}
/// # Safety
/// Both handles are live. Name is a NUL-terminated label.
/// The caller frees the sole matching identifier with rr_string_free.
#[no_mangle]
pub unsafe extern "C" fn flight_resolve_application(names:*mut FlightNames, device:*mut RRDevice, name:*const c_char)->*mut c_char {
    let (Some(names),Some(device))=(unsafe{names.as_ref()},unsafe{device.as_ref()}) else {return std::ptr::null_mut()};
    if name.is_null(){return std::ptr::null_mut()}
    let Ok(name)=unsafe{CStr::from_ptr(name)}.to_str() else {return std::ptr::null_mut()};
    let mut kept=names.0.lock().unwrap_or_else(|e|e.into_inner());
    let known=kept.as_ref().and_then(|(_,list)|resolve(list,name));
    let found=known.or_else(||{
        if kept.as_ref().is_some_and(|(read,_)|read.elapsed()<STALE) {return None}
        let list=requested_list(|budget| fetch(device,budget))?;
        *kept=Some((Instant::now(),list));
        resolve(&kept.as_ref()?.1,name)
    });
    found.map(c_string).unwrap_or(std::ptr::null_mut())
}
/// Brings the app that `pid` belongs to back to the front, or the Home Screen
/// if that is what was there. Null, and nothing happens, when it can't tell.
/// # Safety
/// Both handles are live. The caller frees the answer with rr_string_free.
#[no_mangle]
pub unsafe extern "C" fn flight_bring_back(names:*mut FlightNames, device:*mut RRDevice, pid:i32)->*mut c_char {
    let (Some(list),Some(link))=(unsafe{names.as_ref()},unsafe{device.as_ref()}) else {return std::ptr::null_mut()};
    let found=u32::try_from(pid).ok().and_then(|pid|program(link,pid)).and_then(|path|{
        let mut kept=list.0.lock().unwrap_or_else(|e|e.into_inner());
        if kept.is_none() {*kept=fetch(link,2200).map(|apps|(Instant::now(),apps));}
        place(kept.as_ref().map_or(&[],|(_,apps)|apps.as_slice()),&path)
    });
    match found {
        Some(Place::Home) => unsafe{rr_device_button(device,c"home".as_ptr())},
        Some(Place::App(id)) => CString::new(id).map_or(std::ptr::null_mut(),|id|unsafe{rr_device_activate(device,id.as_ptr())}),
        None => std::ptr::null_mut(),
    }
}
