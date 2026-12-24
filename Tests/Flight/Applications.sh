#!/bin/bash
# Changed for iOS Dive. See NOTICE.
# Exercise the exact resolver on synthetic dictionaries. No live phone, app records or account.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-names.XXXXXXXX")
trap 'rm -r "$work"' EXIT
mkdir -p "$work/src"
cat >"$work/Cargo.toml" <<'TOML'
[package]
name = "flight-names-check"
version = "0.0.1"
edition = "2021"
[dependencies]
plist = "1"
TOML
cp iOS/Vendor/Context/DiveFlight.lock "$work/Cargo.lock"
sed -n '/^use plist::Value;/,/^\/\/\/ The session/{ /^\/\/\/ The session/!p; }' iOS/Native/Names.rs >"$work/src/lib.rs"
cat >>"$work/src/lib.rs" <<'RS'
#[cfg(test)]
mod tests {
    use super::*;
    fn record(id:&str,label:&str,kind:&str)->Value{
        let mut dict=plist::Dictionary::new();
        for (k,v) in [("CFBundleIdentifier",id),("CFBundleDisplayName",label),("ApplicationType",kind),("CFBundlePackageType","APPL")]{
            dict.insert(k.to_string(),Value::String(v.to_string()));
        }
        Value::Dictionary(dict)
    }
    #[test] fn exact_name_for_system_and_user(){
        for kind in ["User","System"]{
            let a=record("sample.tides","Tide Guide",kind);
            assert_eq!(resolve(&listed(vec![a.clone()]),"  TIDE   guide ").as_deref(),Some("sample.tides"));
            for query in ["tid","Guide","","sample.tides","Tide Guides"]{ assert_eq!(resolve(&listed(vec![a.clone()]),query),None); }
        }
    }
    #[test] fn no_guess_for_duplicate_names(){
        let a=record("first.charts","Charts","User");
        let b=record("second.charts","Charts","System");
        assert_eq!(resolve(&listed(vec![a,b]),"Charts"),None);
    }
    #[test] fn skip_hidden_apps_and_app_clips(){
        for (k,v) in [("IsHidden",Value::Boolean(true)),("IsAppClip",Value::Boolean(true)),
           ("SBAppTags",Value::Array(vec![Value::String("hidden".into())])),
           ("CFBundlePackageType",Value::String("XPC!".into())),
           ("ApplicationType",Value::String("Internal".into()))]{
            let mut a=record("sample.tides","Tide Guide","User");
            a.as_dictionary_mut().unwrap().insert(k.into(),v);
            assert!(resolve(&listed(vec![a]),"Tide Guide").is_none());
        }
    }
    #[test] fn unavailable_read_recovers_once() {
        let mut attempts = vec![];
        let list = requested_list(|budget| {
            attempts.push(budget);
            if attempts.len() == 1 { None }
            else { Some(listed(vec![record("com.example.tide","Tide Guide","User")])) }
        }).unwrap();
        assert_eq!(attempts, [2200, 1000]);
        assert_eq!(resolve(&list, "Tide Guide").as_deref(), Some("com.example.tide"));
    }
    #[test] fn unavailable_read_is_bounded_and_empty_list_is_final() {
        let mut attempts = 0;
        assert!(requested_list(|_| { attempts += 1; None }).is_none());
        assert_eq!(attempts, 2);
        attempts = 0;
        let list = requested_list(|_| { attempts += 1; Some(vec![]) }).unwrap();
        assert_eq!(attempts, 1);
        assert!(resolve(&list, "Missing").is_none());
    }
    #[test] fn another_name_opens_the_installed_app(){
        let phone=listed(vec![record("com.tencent.xin","WeChat","User"),record("com.apple.Preferences","Settings","System"),
            record("com.apple.mobiletimer","Clock","System"),record("tv.danmaku.bilianime","哔哩哔哩","User"),
            record("com.autonavi.amap","高德地图","User"),record("cn.12306.rails12306","铁路12306","User")]);
        for (query,id) in [("微信","com.tencent.xin"),("WeChat","com.tencent.xin"),("设置","com.apple.Preferences"),("設定","com.apple.Preferences"),
           ("闹钟","com.apple.mobiletimer"),("秒表","com.apple.mobiletimer"),("Bilibili","tv.danmaku.bilianime"),("B站","tv.danmaku.bilianime"),
           ("b 站","tv.danmaku.bilianime"),("高德","com.autonavi.amap"),("12306","cn.12306.rails12306")]{
            assert_eq!(resolve(&phone,query).as_deref(),Some(id),"{query}");
        }
        // Part of another name is no more a match than part of a label.
        for query in ["微","闹","系统","com.tencent.xin"]{ assert_eq!(resolve(&phone,query),None,"{query}"); }
        // Listed in Chinese, asked for in English.
        assert_eq!(resolve(&listed(vec![record("com.tencent.xin","微信","User")]),"wechat").as_deref(),Some("com.tencent.xin"));
        // The phone's own spelling of the identifier is what comes back.
        assert_eq!(resolve(&listed(vec![record("com.apple.passwords","Passwords","System")]),"密码").as_deref(),Some("com.apple.passwords"));
    }
    #[test] fn another_name_finds_only_what_is_installed_and_shown(){
        let other=record("sample.tides","Tide Guide","User");
        for (names,id) in OTHER_NAMES { for name in *names {
            assert_eq!(resolve(&listed(vec![other.clone()]),name),None,"{name}");
            assert_eq!(resolve(&[],name),None);
            for (k,v) in [("IsHidden",Value::Boolean(true)),("IsAppClip",Value::Boolean(true)),("SBAppTags",Value::Array(vec![Value::String("hidden".into())]))]{
                let mut a=record(id,"Label","User");
                a.as_dictionary_mut().unwrap().insert(k.into(),v);
                assert_eq!(resolve(&listed(vec![a,other.clone()]),name),None,"{name}");
            }
        }}
    }
    #[test] fn a_label_wins_over_another_name(){
        let tv=record("com.apple.tv","TV","System");
        assert_eq!(resolve(&listed(vec![tv.clone()]),"视频").as_deref(),Some("com.apple.tv"));
        for label in ["视频","视频 App","视频app"]{
            for apps in [vec![tv.clone(),record("sample.video",label,"User")],vec![record("sample.video",label,"User"),tv.clone()]]{
                assert_eq!(resolve(&listed(apps),"视频").as_deref(),Some("sample.video"),"{label}");
            }
        }
    }
    #[test] fn two_apps_with_the_label_stay_unanswered(){
        let tv=record("com.apple.tv","TV","System");
        for labels in [["视频","视频"],["视频 app","视频app"]]{
            let mut apps=vec![tv.clone()];
            apps.extend(labels.iter().enumerate().map(|(i,label)|record(&format!("sample.video{i}"),label,"User")));
            assert_eq!(resolve(&listed(apps),"视频"),None);
        }
    }
    #[test] fn width_and_the_word_app_make_no_difference(){
        let phone=listed(vec![record("sample.tides","Tide Guide","User"),record("sample.wide","ＱＱ音乐","User"),
            record("sample.calendar","Calendar App","User"),record("net.whatsapp.WhatsApp","WhatsApp","User"),record("com.tencent.xin","微信","User")]);
        for (query,id) in [("Tide Guide app","sample.tides"),("Ｔｉｄｅ　Ｇｕｉｄｅ","sample.tides"),("tide guide ＡＰＰ","sample.tides"),
           ("QQ音乐","sample.wide"),("qq音乐 App","sample.wide"),("calendar","sample.calendar"),("Calendar app","sample.calendar"),
           ("WhatsApp","net.whatsapp.WhatsApp"),("微信app","com.tencent.xin"),("微信 APP","com.tencent.xin"),("ＷｅＣｈａｔ app","com.tencent.xin")]{
            assert_eq!(resolve(&phone,query).as_deref(),Some(id),"{query}");
        }
        for query in ["App"," app ","WhatsApp Tide","Whats"]{ assert_eq!(resolve(&phone,query),None,"{query}"); }
        // Said exactly, a label with the word is told from the one without it.
        let both=listed(vec![record("one","Weather","System"),record("two","Weather App","User")]);
        assert_eq!(resolve(&both,"weather").as_deref(),Some("one"));
        assert_eq!(resolve(&both,"weather app").as_deref(),Some("two"));
    }
    #[test] fn each_other_name_means_one_app(){
        let (mut names,mut ids)=(std::collections::HashSet::new(),std::collections::HashSet::new());
        for (said,id) in OTHER_NAMES {
            assert!(!said.is_empty());
            for name in *said {
                assert!(names.insert(*name),"{name} is listed twice");
                // As resolve looks it up, or it would never be found.
                assert_eq!(bare(&normalized(name)).replace(' ',""),*name);
            }
            assert!(ids.insert(id.to_lowercase()),"{id} is listed twice");
            assert!(id.contains('.') && id.chars().all(|c|c.is_ascii_alphanumeric()||c=='.'||c=='-'),"{id}");
        }
    }
    #[test] fn a_process_belongs_to_one_app_or_the_home_screen(){
        let at=|id:&str,label:&str,path:&str|{
            let mut row=record(id,label,"User");
            row.as_dictionary_mut().unwrap().insert("Path".into(),Value::String(path.into()));
            row
        };
        let apps=listed(vec![at("a.tides","Tides","/private/var/containers/Bundle/Application/A1/Tides.app"),
                             at("a.maps","Maps","/Applications/Maps.app"),record("a.none","None","User")]);
        let app=|id:&str|Some(Place::App(id.into()));
        assert_eq!(place(&apps,"/private/var/containers/Bundle/Application/A1/Tides.app/Tides"),app("a.tides"));
        assert_eq!(place(&apps,"/var/containers/Bundle/Application/A1/Tides.app/PlugIns/Share.appex/Share"),app("a.tides"));
        assert_eq!(place(&apps,"/private/Applications/Maps.app/Maps"),app("a.maps"));
        assert_eq!(place(&apps,"/System/Library/CoreServices/SpringBoard.app/SpringBoard"),Some(Place::Home));
        for other in ["/private/var/containers/Bundle/Application/A1/Tides.app2/X","/usr/libexec/backboardd",""] {assert_eq!(place(&apps,other),None);}
    }
    #[test] fn missing_and_malformed_rows(){
        let bad=vec![Value::String("not an app".into()),Value::Dictionary(plist::Dictionary::new()),record("","Calendar","System")];
        assert!(resolve(&listed(bad),"Calendar").is_none());
    }
}
RS
cd "$work"; cargo test --offline --lib
