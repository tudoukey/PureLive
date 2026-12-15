use std::collections::{BTreeMap, HashSet};
use std::io::Read;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use base64::Engine;
use flate2::read::DeflateDecoder;
use parking_lot::RwLock;
use qrcode::QrCode;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use url::form_urlencoded;

use super::danmaku::{parse_danmaku_seg, BiliDanmaku};
use super::wbi::{extract_wbi_key, mixin_key, sign_wbi};

pub const BILI_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
const BASE_URL: &str = "https://api.bilibili.com";
const LIVE_BASE_URL: &str = "https://api.live.bilibili.com";
const PASSPORT_URL: &str = "https://passport.bilibili.com";
const DEFAULT_REFERER: &str = "https://www.bilibili.com/";
const LIVE_REFERER: &str = "https://live.bilibili.com/";
const SEARCH_REFERER: &str = "https://search.bilibili.com/";

#[derive(Debug, Clone, Serialize)]
pub struct BiliPartition {
    pub id: i32,
    pub name: String,
}

pub fn home_partitions() -> Vec<BiliPartition> {
    vec![
        (0, "推荐"), (1005, "动画"), (1008, "游戏"), (1010, "知识"), (1012, "科技数码"),
        (1020, "美食"), (1003, "音乐"), (1007, "鬼畜"), (1001, "影视"), (1002, "娱乐"),
        (1004, "舞蹈"), (1009, "资讯"), (1018, "体育运动"), (1013, "汽车"), (1014, "时尚美妆"),
        (1024, "动物"), (1029, "vlog"), (1011, "人工智能"), (1006, "绘画"), (1021, "小剧场"),
        (1019, "手工"), (1022, "旅游出行"), (1031, "生活经验"),
    ]
    .into_iter()
    .map(|(id, name)| BiliPartition { id, name: name.to_string() })
    .collect()
}

pub fn rank_categories() -> Vec<BiliPartition> {
    vec![
        (0, "全站"), (1, "动画"), (4, "游戏"), (36, "知识"), (188, "科技"),
        (211, "美食"), (3, "音乐"), (129, "舞蹈"), (160, "生活"), (119, "鬼畜"),
        (181, "影视"), (5, "娱乐"), (234, "运动"), (223, "汽车"), (217, "动物圈"),
        (155, "时尚"),
    ]
    .into_iter()
    .map(|(id, name)| BiliPartition { id, name: name.to_string() })
    .collect()
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliAccount {
    pub mid: i64,
    pub name: String,
    pub avatar: String,
    pub level: i32,
    pub vip_type: i32,
    pub vip_label: String,
    pub coins: f64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct Session {
    #[serde(default)]
    sessdata: String,
    #[serde(default)]
    bili_jct: String,
    #[serde(default)]
    dede_user_id: String,
    #[serde(default)]
    dede_user_id_ckmd5: String,
    #[serde(default)]
    refresh_token: String,
    #[serde(default)]
    account: BiliAccount,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct DeviceFP {
    #[serde(default)]
    buvid3: String,
    #[serde(default)]
    buvid4: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliVideo {
    pub aid: i64,
    pub bvid: String,
    pub cid: i64,
    pub title: String,
    pub cover: String,
    pub duration_ms: i64,
    pub pub_date: i64,
    pub pub_text: String,
    pub author: String,
    pub author_mid: i64,
    pub avatar: String,
    pub view: i64,
    pub danmaku: i64,
    pub reply: i64,
    pub like: i64,
    pub coin: i64,
    pub favorite: i64,
    pub share: i64,
    pub desc: String,
    pub tname: String,
    pub rcmd_reason: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliPage {
    pub cid: i64,
    pub index: i32,
    pub part: String,
    pub duration_ms: i64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliSeasonEpisode {
    pub aid: i64,
    pub bvid: String,
    pub cid: i64,
    pub title: String,
    pub cover: String,
    pub duration_ms: i64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliSeason {
    pub id: i64,
    pub title: String,
    pub episodes: Vec<BiliSeasonEpisode>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliRelation {
    pub liked: bool,
    pub coins: i32,
    pub favorited: bool,
    pub watch_later: Option<bool>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliQualityOption {
    pub qn: i32,
    pub label: String,
    pub need_login: bool,
    pub need_vip: bool,
}

#[derive(Debug, Clone)]
pub struct DashTrackSpec {
    pub id: i32,
    pub urls: Vec<String>,
    pub bandwidth: i64,
    pub codecs: String,
    pub codec_id: i32,
    pub width: i32,
    pub height: i32,
    pub frame_rate: String,
    pub init_range: String,
    pub index_range: String,
}

pub struct BiliResolvedPlay {
    pub quality: i32,
    pub quality_label: String,
    pub accept_qualities: Vec<BiliQualityOption>,
    pub duration_ms: i64,
    pub video: Option<DashTrackSpec>,
    pub audio: Option<DashTrackSpec>,
    pub durl_urls: Vec<String>,
    pub referer: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliComment {
    pub id: String,
    pub rpid: i64,
    pub mid: i64,
    pub author: String,
    pub avatar: String,
    pub level: i32,
    pub vip: bool,
    pub pinned: bool,
    pub reply_to: String,
    pub text: String,
    pub place: String,
    pub likes: i64,
    pub liked: bool,
    pub replies: i64,
    pub created_at: i64,
    pub pics: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliHotWord {
    pub keyword: String,
    pub show_name: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliLiveRoom {
    pub room_id: i64,
    pub uid: i64,
    pub title: String,
    pub uname: String,
    pub face: String,
    pub cover: String,
    pub area_name: String,
    pub online: i64,
}

pub struct BiliClient {
    http: Client,
    profile_dir: PathBuf,
    session: RwLock<Session>,
    device: RwLock<DeviceFP>,
    wbi: RwLock<(String, i64)>,
}

impl BiliClient {
    pub fn new(files_dir: &str) -> Result<Self, String> {
        let http = Client::builder()
            .user_agent(BILI_UA)
            .timeout(std::time::Duration::from_secs(20))
            .build()
            .map_err(|e| e.to_string())?;
        let profile_dir = PathBuf::from(files_dir).join("bili");
        let _ = std::fs::create_dir_all(&profile_dir);

        let session = std::fs::read_to_string(profile_dir.join("bilibili-session.json"))
            .ok()
            .and_then(|s| serde_json::from_str::<Session>(&s).ok())
            .unwrap_or_default();
        let device = std::fs::read_to_string(profile_dir.join("bilibili-device.json"))
            .ok()
            .and_then(|s| serde_json::from_str::<DeviceFP>(&s).ok())
            .unwrap_or_default();

        Ok(Self {
            http,
            profile_dir,
            session: RwLock::new(session),
            device: RwLock::new(device),
            wbi: RwLock::new((String::new(), 0)),
        })
    }

    pub fn logged_in(&self) -> bool {
        let s = self.session.read();
        !s.sessdata.is_empty() && !s.bili_jct.is_empty()
    }

    pub fn current_account(&self) -> BiliAccount {
        self.session.read().account.clone()
    }

    fn save_session(&self) {
        let s = self.session.read().clone();
        if let Ok(raw) = serde_json::to_string_pretty(&s) {
            let _ = std::fs::write(self.profile_dir.join("bilibili-session.json"), raw);
        }
    }

    fn save_device(&self) {
        let d = self.device.read().clone();
        if let Ok(raw) = serde_json::to_string_pretty(&d) {
            let _ = std::fs::write(self.profile_dir.join("bilibili-device.json"), raw);
        }
    }

    async fn ensure_buvid(&self) {
        if !self.device.read().buvid3.is_empty() {
            return;
        }
        if let Ok(resp) = self
            .http
            .get(format!("{}/x/frontend/finger/spi", BASE_URL))
            .header("Referer", DEFAULT_REFERER)
            .send()
            .await
        {
            if let Ok(val) = resp.json::<Value>().await {
                let b3 = str_at(&val, "/data/b_3");
                let b4 = str_at(&val, "/data/b_4");
                if !b3.is_empty() {
                    *self.device.write() = DeviceFP { buvid3: b3, buvid4: b4 };
                    self.save_device();
                }
            }
        }
    }

    async fn cookie_header(&self) -> String {
        self.ensure_buvid().await;
        let s = self.session.read().clone();
        let d = self.device.read().clone();
        let mut parts = Vec::new();
        if !d.buvid3.is_empty() {
            parts.push(format!("buvid3={}", d.buvid3));
        }
        if !d.buvid4.is_empty() {
            parts.push(format!("buvid4={}", d.buvid4));
        }
        if !s.sessdata.is_empty() {
            parts.push(format!("SESSDATA={}", s.sessdata));
        }
        if !s.bili_jct.is_empty() {
            parts.push(format!("bili_jct={}", s.bili_jct));
        }
        if !s.dede_user_id.is_empty() {
            parts.push(format!("DedeUserID={}", s.dede_user_id));
        }
        if !s.dede_user_id_ckmd5.is_empty() {
            parts.push(format!("DedeUserID__ckMd5={}", s.dede_user_id_ckmd5));
        }
        parts.join("; ")
    }

    async fn ensure_wbi(&self, force: bool) -> Result<String, String> {
        let now = now_secs();
        if !force {
            let (k, at) = self.wbi.read().clone();
            if !k.is_empty() && now - at < 43200 {
                return Ok(k);
            }
        }
        let cookie = self.cookie_header().await;
        let mut req = self
            .http
            .get(format!("{}/x/web-interface/nav", BASE_URL))
            .header("Referer", DEFAULT_REFERER);
        if !cookie.is_empty() {
            req = req.header("Cookie", cookie);
        }
        let val: Value = req.send().await.map_err(|e| e.to_string())?.json().await.map_err(|e| e.to_string())?;
        let img = extract_wbi_key(&str_at(&val, "/data/wbi_img/img_url"));
        let sub = extract_wbi_key(&str_at(&val, "/data/wbi_img/sub_url"));
        let mixin = mixin_key(&img, &sub);
        if mixin.len() < 32 {
            return Err("bili: failed to obtain WBI keys".to_string());
        }
        *self.wbi.write() = (mixin.clone(), now);
        Ok(mixin)
    }

    async fn get_api(
        &self,
        host: &str,
        path: &str,
        params: BTreeMap<String, String>,
        sign: bool,
        referer: &str,
    ) -> Result<Value, String> {
        let cookie = self.cookie_header().await;
        let mut refreshed = false;
        for attempt in 0..3 {
            let q_map = if sign {
                let mixin = self.ensure_wbi(refreshed).await?;
                sign_wbi(&params, &mixin, now_secs())
            } else {
                params.clone()
            };
            let query: String = q_map
                .iter()
                .map(|(k, v)| format!("{}={}", url_enc(k), url_enc(v)))
                .collect::<Vec<_>>()
                .join("&");
            let url = if query.is_empty() {
                format!("{}{}", host, path)
            } else {
                format!("{}{}?{}", host, path, query)
            };
            let mut req = self
                .http
                .get(&url)
                .header("Referer", referer)
                .header("Accept", "application/json, text/plain, */*")
                .header("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");
            if !cookie.is_empty() {
                req = req.header("Cookie", &cookie);
            }
            let resp = req.send().await.map_err(|e| e.to_string())?;
            if resp.status().as_u16() == 412 && attempt < 2 {
                tokio::time::sleep(std::time::Duration::from_millis(400 * (attempt + 1))).await;
                continue;
            }
            if !resp.status().is_success() {
                return Err(format!("bili {} HTTP {}", path, resp.status()));
            }
            let env: Value = resp.json().await.map_err(|e| e.to_string())?;
            let code = env.get("code").and_then(|v| v.as_i64()).unwrap_or(-1);
            if code == 0 {
                return Ok(env.get("data").cloned().unwrap_or(Value::Null));
            }
            if sign && !refreshed && (code == -352 || code == -403) {
                refreshed = true;
                continue;
            }
            let msg = env.get("message").and_then(|v| v.as_str()).unwrap_or("api error");
            return Err(format!("bili ({}): {}", code, msg));
        }
        Err("bili: rate limited".to_string())
    }

    async fn post_api(&self, path: &str, mut form: BTreeMap<String, String>, referer: &str) -> Result<Value, String> {
        let cookie = self.cookie_header().await;
        let csrf = self.session.read().bili_jct.clone();
        if csrf.is_empty() || self.session.read().sessdata.is_empty() {
            return Err("请先登录 B 站账号".to_string());
        }
        form.entry("csrf".to_string()).or_insert(csrf);
        let resp = self
            .http
            .post(format!("{}{}", BASE_URL, path))
            .header("Referer", referer)
            .header("Origin", "https://www.bilibili.com")
            .header("Cookie", cookie)
            .form(&form)
            .send()
            .await
            .map_err(|e| e.to_string())?;
        let env: Value = resp.json().await.map_err(|e| e.to_string())?;
        let code = env.get("code").and_then(|v| v.as_i64()).unwrap_or(-1);
        let already_liked = code == 65006 && path == "/x/web-interface/archive/like"
            && form.get("like").is_some_and(|like| like == "1");
        if code == 0 || already_liked {
            return Ok(env.get("data").cloned().unwrap_or(Value::Null));
        }
        let msg = env.get("message").and_then(|v| v.as_str()).unwrap_or("post failed");
        Err(format!("bili ({}): {}", code, msg))
    }

    pub async fn recommend(&self, fresh_idx: i32) -> Result<Vec<BiliVideo>, String> {
        let idx = fresh_idx.max(1).to_string();
        let p = BTreeMap::from([
            ("version".into(), "1".into()),
            ("feed_version".into(), "V8".into()),
            ("homepage_ver".into(), "1".into()),
            ("ps".into(), "20".into()),
            ("fresh_idx".into(), idx.clone()),
            ("brush".into(), idx),
            ("fresh_type".into(), "4".into()),
        ]);
        let data = self.get_api(BASE_URL, "/x/web-interface/wbi/index/top/feed/rcmd", p, true, DEFAULT_REFERER).await?;
        let arr = data.get("item").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        Ok(arr
            .into_iter()
            .filter(|it| {
                let g = it.get("goto").and_then(|v| v.as_str()).unwrap_or("");
                g.is_empty() || g == "av"
            })
            .filter_map(|it| parse_raw_video(&it))
            .collect())
    }

    pub async fn region_feed(&self, tid: i32, page: i32) -> Result<(Vec<BiliVideo>, bool), String> {
        let p = BTreeMap::from([
            ("display_id".into(), page.max(1).to_string()),
            ("request_cnt".into(), "20".into()),
            ("from_region".into(), tid.to_string()),
            ("device".into(), "web".into()),
            ("plat".into(), "30".into()),
        ]);
        let data = self.get_api(BASE_URL, "/x/web-interface/region/feed/rcmd", p, false, DEFAULT_REFERER).await?;
        let list: Vec<BiliVideo> = data
            .get("archives")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| parse_raw_video(&it))
            .collect();
        let has_more = !list.is_empty();
        Ok((list, has_more))
    }

    pub async fn popular(&self, page: i32) -> Result<(Vec<BiliVideo>, bool), String> {
        let p = BTreeMap::from([("pn".into(), page.max(1).to_string()), ("ps".into(), "20".into())]);
        let data = self.get_api(BASE_URL, "/x/web-interface/popular", p, false, DEFAULT_REFERER).await?;
        let no_more = data.get("no_more").and_then(|v| v.as_bool()).unwrap_or(false);
        let list: Vec<BiliVideo> = data
            .get("list")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| parse_raw_video(&it))
            .collect();
        let has_more = !no_more && !list.is_empty();
        Ok((list, has_more))
    }

    pub async fn ranking(&self, rid: i32) -> Result<Vec<BiliVideo>, String> {
        let p = BTreeMap::from([("rid".into(), rid.to_string()), ("type".into(), "all".into())]);
        let data = self.get_api(BASE_URL, "/x/web-interface/ranking/v2", p, true, DEFAULT_REFERER).await?;
        Ok(data
            .get("list")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| parse_raw_video(&it))
            .collect())
    }

    pub async fn search(&self, keyword: &str, page: i32) -> Result<(Vec<BiliVideo>, bool), String> {
        let p = BTreeMap::from([
            ("search_type".into(), "video".into()),
            ("keyword".into(), keyword.to_string()),
            ("page".into(), page.max(1).to_string()),
        ]);
        let data = self.get_api(BASE_URL, "/x/web-interface/wbi/search/type", p, true, SEARCH_REFERER).await?;
        let num_pages = flex_i64(data.get("numPages"));
        let list: Vec<BiliVideo> = data
            .get("result")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| {
                let bvid = str_field(&it, "bvid");
                if bvid.is_empty() {
                    return None;
                }
                Some(BiliVideo {
                    aid: flex_i64(it.get("aid")),
                    bvid,
                    cid: 0,
                    title: clean_html(&str_field(&it, "title")),
                    cover: norm_img(&str_field(&it, "pic")),
                    duration_ms: parse_clock_ms(&str_field(&it, "duration")),
                    pub_date: flex_i64(it.get("pubdate")) * 1000,
                    pub_text: String::new(),
                    author: str_field(&it, "author"),
                    author_mid: flex_i64(it.get("mid")),
                    avatar: norm_img(&str_field(&it, "upic")),
                    view: flex_i64(it.get("play")),
                    danmaku: flex_i64(it.get("danmaku")).max(flex_i64(it.get("video_review"))),
                    reply: 0,
                    like: flex_i64(it.get("like")),
                    coin: 0,
                    favorite: flex_i64(it.get("favorites")),
                    share: 0,
                    desc: clean_html(&str_field(&it, "description")),
                    tname: str_field(&it, "typename"),
                    rcmd_reason: String::new(),
                })
            })
            .collect();
        let has_more = !list.is_empty() && (num_pages == 0 || (page as i64) < num_pages);
        Ok((list, has_more))
    }

    pub async fn hot_search(&self) -> Result<Vec<BiliHotWord>, String> {
        let p = BTreeMap::from([("limit".into(), "10".into())]);
        let data = self.get_api(BASE_URL, "/x/web-interface/wbi/search/square", p, true, SEARCH_REFERER).await?;
        let mut out = Vec::new();
        if let Some(arr) = data.pointer("/trending/list").and_then(|v| v.as_array()) {
            for it in arr {
                let kw = str_field(it, "keyword");
                let show = str_field(it, "show_name");
                let k = if kw.is_empty() { show.clone() } else { kw };
                let s = if show.is_empty() { k.clone() } else { show };
                if !k.is_empty() {
                    out.push(BiliHotWord { keyword: k, show_name: s });
                }
            }
        }
        Ok(out)
    }

    pub async fn detail(&self, bvid: &str) -> Result<(BiliVideo, Vec<BiliPage>, Option<BiliSeason>, Vec<BiliVideo>, BiliRelation), String> {
        let ref_url = format!("https://www.bilibili.com/video/{}/", bvid);
        let data = self
            .get_api(BASE_URL, "/x/web-interface/wbi/view", BTreeMap::from([("bvid".into(), bvid.to_string())]), true, &ref_url)
            .await?;
        let mut video = parse_raw_video(&data).ok_or_else(|| "video not found".to_string())?;
        let pages: Vec<BiliPage> = data
            .get("pages")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .enumerate()
            .map(|(i, p)| BiliPage {
                cid: flex_i64(p.get("cid")),
                index: p.get("page").and_then(|v| v.as_i64()).unwrap_or((i + 1) as i64) as i32,
                part: str_field(&p, "part"),
                duration_ms: flex_i64(p.get("duration")) * 1000,
            })
            .collect();
        if video.cid == 0 {
            if let Some(first) = pages.first() {
                video.cid = first.cid;
            }
        }

        let season = data.get("ugc_season").and_then(|sn| {
            let sid = flex_i64(sn.get("id"));
            let title = str_field(sn, "title");
            let mut eps = Vec::new();
            if let Some(sections) = sn.get("sections").and_then(|v| v.as_array()) {
                for sec in sections {
                    if let Some(list) = sec.get("episodes").and_then(|v| v.as_array()) {
                        for ep in list {
                            eps.push(BiliSeasonEpisode {
                                aid: flex_i64(ep.get("aid")),
                                bvid: str_field(ep, "bvid"),
                                cid: flex_i64(ep.get("cid")),
                                title: str_field(ep, "title"),
                                cover: norm_img(&str_at(ep, "/arc/pic")),
                                duration_ms: flex_i64(ep.pointer("/arc/duration")) * 1000,
                            });
                        }
                    }
                }
            }
            if eps.is_empty() {
                None
            } else {
                Some(BiliSeason { id: sid, title, episodes: eps })
            }
        });

        let related = self
            .get_api(BASE_URL, "/x/web-interface/archive/related", BTreeMap::from([("bvid".into(), bvid.to_string())]), false, &ref_url)
            .await
            .ok()
            .and_then(|d| d.as_array().cloned())
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| parse_raw_video(&it))
            .collect();

        let rel = if self.logged_in() {
            let (mut relation, watch_later) = tokio::join!(
                self.video_relation(bvid, video.aid),
                self.watch_later_contains(bvid, video.aid)
            );
            relation.watch_later = watch_later.ok();
            relation
        } else {
            BiliRelation { liked: false, coins: 0, favorited: false, watch_later: None }
        };

        Ok((video, pages, season, related, rel))
    }

    async fn video_relation(&self, bvid: &str, aid: i64) -> BiliRelation {
        let ref_url = format!("https://www.bilibili.com/video/{}/", bvid);
        let liked = self
            .get_api(BASE_URL, "/x/web-interface/archive/has/like", BTreeMap::from([("bvid".into(), bvid.to_string())]), false, &ref_url)
            .await
            .ok()
            .and_then(|d| d.as_i64())
            .unwrap_or(0)
            == 1;
        let coins = self
            .get_api(BASE_URL, "/x/web-interface/archive/coins", BTreeMap::from([("bvid".into(), bvid.to_string())]), false, &ref_url)
            .await
            .ok()
            .and_then(|d| d.get("multiply").and_then(|v| v.as_i64()))
            .unwrap_or(0) as i32;
        let favorited = self
            .get_api(BASE_URL, "/x/v2/fav/video/favoured", BTreeMap::from([("aid".into(), if aid > 0 { aid.to_string() } else { bvid.to_string() })]), false, &ref_url)
            .await
            .ok()
            .and_then(|d| d.get("favoured").and_then(|v| v.as_bool()))
            .unwrap_or(false);
        BiliRelation { liked, coins, favorited, watch_later: None }
    }

    async fn watch_later_contains(&self, bvid: &str, aid: i64) -> Result<bool, String> {
        let data = self.get_api(BASE_URL, "/x/v2/history/toview", BTreeMap::new(), false, DEFAULT_REFERER).await?;
        Ok(data.get("list").and_then(Value::as_array).into_iter().flatten().any(|entry| {
            str_field(entry, "bvid") == bvid || (aid > 0 && flex_i64(entry.get("aid")) == aid)
        }))
    }

    pub async fn play_url(&self, bvid: &str, cid: i64, qn: i32) -> Result<BiliResolvedPlay, String> {
        let logged_in = self.logged_in();
        let want_dash = logged_in || qn <= 0 || qn >= 80;
        let req_qn = if qn > 0 { qn } else if want_dash { 120 } else { 64 };
        let ref_url = format!("https://www.bilibili.com/video/{}/", bvid);
        let p = BTreeMap::from([
            ("bvid".into(), bvid.to_string()),
            ("cid".into(), cid.to_string()),
            ("qn".into(), req_qn.to_string()),
            ("fnval".into(), if want_dash { "4048" } else { "1" }.into()),
            ("fnver".into(), "0".into()),
            ("fourk".into(), "1".into()),
        ]);
        let data = self.get_api(BASE_URL, "/x/player/wbi/playurl", p, true, &ref_url).await?;
        let duration_ms = flex_i64(data.get("timelength"));

        let accept_qns = data.get("accept_quality").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        let accept_desc = data.get("accept_description").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        let mut accept_qualities = Vec::new();
        for (i, qv) in accept_qns.iter().enumerate() {
            let q = qv.as_i64().unwrap_or(0) as i32;
            let lbl = accept_desc.get(i).and_then(|v| v.as_str()).unwrap_or("").to_string();
            if q > 0 {
                accept_qualities.push(BiliQualityOption {
                    qn: q,
                    label: if lbl.is_empty() { qn_label(q).to_string() } else { lbl },
                    need_login: q >= 80 && !logged_in,
                    need_vip: q >= 112,
                });
            }
        }

        let mut video: Option<DashTrackSpec> = None;
        let mut audio: Option<DashTrackSpec> = None;
        let mut chosen_qn = data.get("quality").and_then(|v| v.as_i64()).unwrap_or(req_qn as i64) as i32;

        if let Some(dash) = data.get("dash") {
            let videos: Vec<DashTrackSpec> = dash
                .get("video")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default()
                .into_iter()
                .filter_map(|v| parse_dash_track(&v))
                .collect();
            let audios: Vec<DashTrackSpec> = dash
                .get("audio")
                .and_then(|v| v.as_array())
                .cloned()
                .unwrap_or_default()
                .into_iter()
                .filter_map(|v| parse_dash_track(&v))
                .collect();

            if let Some(v_best) = select_dash_video(&videos, qn) {
                chosen_qn = v_best.id;
                video = Some(v_best);
            }
            audio = audios.into_iter().max_by_key(|a| a.bandwidth);
        }

        let mut durl_urls = Vec::new();
        if let Some(durl) = data.get("durl").and_then(|v| v.as_array()) {
            for d in durl {
                let u = str_field(d, "url");
                if !u.is_empty() {
                    durl_urls.push(u);
                }
                if let Some(bks) = d.get("backup_url").and_then(|v| v.as_array()) {
                    for b in bks {
                        if let Some(s) = b.as_str() {
                            if !s.is_empty() {
                                durl_urls.push(s.to_string());
                            }
                        }
                    }
                }
            }
        }

        let quality_label = accept_qualities
            .iter()
            .find(|x| x.qn == chosen_qn)
            .map(|x| x.label.clone())
            .unwrap_or_else(|| qn_label(chosen_qn).to_string());

        Ok(BiliResolvedPlay {
            quality: chosen_qn,
            quality_label,
            accept_qualities,
            duration_ms,
            video,
            audio,
            durl_urls,
            referer: ref_url,
        })
    }

    pub async fn danmaku(&self, cid: i64, duration_ms: i64) -> Result<Vec<BiliDanmaku>, String> {
        let secs = ((duration_ms.max(60_000) + 999) / 1000) as usize;
        let segs = ((secs + 359) / 360).clamp(1, 20);
        let cookie = self.cookie_header().await;
        let mut out = Vec::new();
        for idx in 1..=segs {
            let url = format!("{}/x/v2/dm/web/seg.so?type=1&oid={}&segment_index={}", BASE_URL, cid, idx);
            let mut req = self.http.get(&url).header("Referer", DEFAULT_REFERER);
            if !cookie.is_empty() {
                req = req.header("Cookie", &cookie);
            }
            let Ok(resp) = req.send().await else { continue };
            if !resp.status().is_success() {
                continue;
            }
            let Ok(bytes) = resp.bytes().await else { continue };
            let raw = bytes.to_vec();
            let parsed = if raw.first().copied() == Some(0x0a) {
                parse_danmaku_seg(&raw, 3000)
            } else {
                let mut dec = DeflateDecoder::new(&raw[..]);
                let mut inflated = Vec::new();
                if dec.read_to_end(&mut inflated).is_ok() && !inflated.is_empty() {
                    parse_danmaku_seg(&inflated, 3000)
                } else {
                    parse_danmaku_seg(&raw, 3000)
                }
            };
            out.extend(parsed);
        }
        out.sort_by_key(|d| d.at_ms);
        Ok(out)
    }

    pub async fn comments(&self, aid: i64, offset: &str, sort_mode: i32) -> Result<(Vec<BiliComment>, String, bool, i64, bool), String> {
        let pag_str = serde_json::json!({"offset": offset}).to_string();
        let mode = if sort_mode == 2 { 2 } else { 3 };
        let p = BTreeMap::from([
            ("type".into(), "1".into()),
            ("oid".into(), aid.to_string()),
            ("mode".into(), mode.to_string()),
            ("pagination_str".into(), pag_str),
            ("plat".into(), "1".into()),
            ("web_location".into(), "1315875".into()),
        ]);
        let data = self.get_api(BASE_URL, "/x/v2/reply/wbi/main", p, true, DEFAULT_REFERER).await?;
        Ok(parse_comments_page(&data, offset, self.logged_in()))
    }

    pub async fn replies(&self, aid: i64, rpid: i64, page: i32) -> Result<(Vec<BiliComment>, bool, i64), String> {
        let p = BTreeMap::from([
            ("type".into(), "1".into()),
            ("oid".into(), aid.to_string()),
            ("root".into(), rpid.to_string()),
            ("pn".into(), page.max(1).to_string()),
            ("ps".into(), "20".into()),
        ]);
        let data = self.get_api(BASE_URL, "/x/v2/reply/reply", p, false, DEFAULT_REFERER).await?;
        let total = flex_i64(data.pointer("/page/count"));
        let size = flex_i64(data.pointer("/page/size")).max(1);
        let items: Vec<BiliComment> = data
            .get("replies")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .map(|r| parse_comment(&r, false))
            .collect();
        let has_more = (i64::from(page.max(1)) * size) < total && !items.is_empty();
        Ok((items, has_more, total))
    }

    pub async fn qr_generate(&self) -> Result<(String, String, String), String> {
        let data = self
            .get_api(PASSPORT_URL, "/x/passport-login/web/qrcode/generate", BTreeMap::new(), false, DEFAULT_REFERER)
            .await?;
        let url = str_field(&data, "url");
        let key = str_field(&data, "qrcode_key");
        if url.is_empty() || key.is_empty() {
            return Err("bili: empty qr data".to_string());
        }
        let png_b64 = render_qr_png_base64(&url)?;
        Ok((url, key, png_b64))
    }

    pub async fn qr_poll(&self, key: &str) -> Result<(String, String, BiliAccount), String> {
        let cookie = self.cookie_header().await;
        let url = format!("{}/x/passport-login/web/qrcode/poll?qrcode_key={}", PASSPORT_URL, url_enc(key));
        let mut req = self.http.get(&url).header("Referer", DEFAULT_REFERER);
        if !cookie.is_empty() {
            req = req.header("Cookie", cookie);
        }
        let resp = req.send().await.map_err(|e| e.to_string())?;
        let mut set_cookies = Vec::new();
        for h in resp.headers().get_all(reqwest::header::SET_COOKIE) {
            if let Ok(s) = h.to_str() {
                if let Some(kv) = s.split(';').next() {
                    if let Some((k, v)) = kv.split_once('=') {
                        set_cookies.push((k.trim().to_string(), v.trim().to_string()));
                    }
                }
            }
        }
        let env: Value = resp.json().await.map_err(|e| e.to_string())?;
        let data = env.get("data").cloned().unwrap_or(Value::Null);
        let code = data.get("code").and_then(|v| v.as_i64()).unwrap_or(-1);
        match code {
            86101 => Ok(("waiting".into(), "等待扫码或确认".into(), BiliAccount::default())),
            86090 => Ok(("scanned".into(), "已扫码，请在手机上点击确认".into(), BiliAccount::default())),
            86038 => Ok(("expired".into(), "二维码已过期".into(), BiliAccount::default())),
            0 => {
                let mut sess = Session::default();
                for (k, v) in set_cookies {
                    match k.as_str() {
                        "SESSDATA" => sess.sessdata = v,
                        "bili_jct" => sess.bili_jct = v,
                        "DedeUserID" => sess.dede_user_id = v,
                        "DedeUserID__ckMd5" => sess.dede_user_id_ckmd5 = v,
                        _ => {}
                    }
                }
                let cb_url = str_field(&data, "url");
                if let Ok(parsed) = url::Url::parse(&cb_url) {
                    for (k, v) in parsed.query_pairs() {
                        match k.as_ref() {
                            "SESSDATA" if sess.sessdata.is_empty() => sess.sessdata = v.into_owned(),
                            "bili_jct" if sess.bili_jct.is_empty() => sess.bili_jct = v.into_owned(),
                            "DedeUserID" if sess.dede_user_id.is_empty() => sess.dede_user_id = v.into_owned(),
                            "DedeUserID__ckMd5" if sess.dede_user_id_ckmd5.is_empty() => sess.dede_user_id_ckmd5 = v.into_owned(),
                            _ => {}
                        }
                    }
                }
                sess.refresh_token = str_field(&data, "refresh_token");
                if sess.sessdata.is_empty() || sess.bili_jct.is_empty() {
                    return Err("登录成功但未返回有效凭证".to_string());
                }
                *self.session.write() = sess;
                *self.wbi.write() = (String::new(), 0);
                self.save_session();

                let acc = self.fetch_nav_account().await.unwrap_or_default();
                self.session.write().account = acc.clone();
                self.save_session();
                Ok(("success".into(), "登录成功".into(), acc))
            }
            _ => Ok(("waiting".into(), str_field(&data, "message"), BiliAccount::default())),
        }
    }

    async fn fetch_nav_account(&self) -> Result<BiliAccount, String> {
        let data = self.get_api(BASE_URL, "/x/web-interface/nav", BTreeMap::new(), false, DEFAULT_REFERER).await?;
        Ok(BiliAccount {
            mid: flex_i64(data.get("mid")),
            name: str_field(&data, "uname"),
            avatar: norm_img(&str_field(&data, "face")),
            level: flex_i64(data.pointer("/level_info/current_level")) as i32,
            vip_type: flex_i64(data.get("vipType")) as i32,
            vip_label: str_at(&data, "/vip_label/text"),
            coins: data.get("money").and_then(|v| v.as_f64()).unwrap_or(0.0),
        })
    }

    pub fn logout(&self) {
        *self.session.write() = Session::default();
        let _ = std::fs::remove_file(self.profile_dir.join("bilibili-session.json"));
    }

    pub async fn interact(&self, action: &str, bvid: &str, aid: i64, on: bool) -> Result<BiliRelation, String> {
        if !self.logged_in() {
            return Err("请先登录 B 站账号".to_string());
        }
        if bvid.is_empty() {
            return Err("缺少视频编号".to_string());
        }
        let ref_url = format!("https://www.bilibili.com/video/{}/", bvid);
        match action {
            "like" => {
                let form = BTreeMap::from([
                    ("bvid".into(), bvid.to_string()),
                    ("like".into(), if on { "1" } else { "2" }.into()),
                ]);
                self.post_api("/x/web-interface/archive/like", form, &ref_url).await?;
            }
            "coin" => {
                let form = BTreeMap::from([
                    ("bvid".into(), bvid.to_string()),
                    ("multiply".into(), "1".into()),
                    ("select_like".into(), "0".into()),
                ]);
                self.post_api("/x/web-interface/coin/add", form, &ref_url).await?;
            }
            "triple" => {
                let form = BTreeMap::from([("bvid".into(), bvid.to_string())]);
                self.post_api("/x/web-interface/archive/like/triple", form, &ref_url).await?;
            }
            "favorite" => self.set_favorite(aid, on, &ref_url).await?,
            "watch_later" => {
                if on {
                    let form = BTreeMap::from([("bvid".into(), bvid.to_string())]);
                    self.post_api("/x/v2/history/toview/add", form, &ref_url).await?;
                } else {
                    if aid <= 0 {
                        return Err("缺少视频编号".to_string());
                    }
                    let form = BTreeMap::from([("aid".into(), aid.to_string())]);
                    self.post_api("/x/v2/history/toview/del", form, &ref_url).await?;
                }
            }
            _ => return Err("unsupported action".to_string()),
        }
        let mut relation = self.video_relation(bvid, aid).await;
        match action {
            "like" => relation.liked = on,
            "favorite" => relation.favorited = on,
            "watch_later" => relation.watch_later = Some(on),
            _ => {}
        }
        Ok(relation)
    }

    async fn set_favorite(&self, aid: i64, on: bool, referer: &str) -> Result<(), String> {
        if aid <= 0 {
            return Err("缺少视频编号".to_string());
        }
        let mut mid = self.current_account().mid;
        if mid <= 0 {
            let data = self.get_api(BASE_URL, "/x/web-interface/nav", BTreeMap::new(), false, referer).await?;
            mid = flex_i64(data.get("mid"));
        }
        if mid <= 0 {
            return Err("请重新登录 B 站账号".to_string());
        }
        let params = BTreeMap::from([
            ("up_mid".into(), mid.to_string()),
            ("type".into(), "2".into()),
            ("rid".into(), aid.to_string()),
        ]);
        let data = self.get_api(BASE_URL, "/x/v3/fav/folder/created/list-all", params, false, referer).await?;
        let folders = data.get("list").and_then(Value::as_array).ok_or("没有可用的 B 站收藏夹")?;
        let ids: Vec<i64> = folders.iter()
            .filter(|folder| on || flex_i64(folder.get("fav_state")) == 1)
            .map(|folder| flex_i64(folder.get("id")))
            .filter(|id| *id > 0)
            .collect();
        let (add, remove) = if on {
            (ids.first().ok_or("没有可用的 B 站收藏夹")?.to_string(), String::new())
        } else {
            if ids.is_empty() { return Ok(()); }
            (String::new(), ids.iter().map(ToString::to_string).collect::<Vec<_>>().join(","))
        };
        let form = BTreeMap::from([
            ("rid".into(), aid.to_string()),
            ("type".into(), "2".into()),
            ("add_media_ids".into(), add),
            ("del_media_ids".into(), remove),
        ]);
        self.post_api("/x/v3/fav/resource/deal", form, referer).await?;
        Ok(())
    }

    /// One UP's uploaded videos, newest first (WBI signed).
    pub async fn up_videos(&self, mid: i64, page: i32) -> Result<(Vec<BiliVideo>, bool), String> {
        if mid <= 0 {
            return Err("缺少 UP 主编号".to_string());
        }
        let pn = page.max(1);
        let p = BTreeMap::from([
            ("mid".into(), mid.to_string()),
            ("pn".into(), pn.to_string()),
            ("ps".into(), "30".into()),
            ("order".into(), "pubdate".into()),
        ]);
        let referer = format!("https://space.bilibili.com/{}/video", mid);
        let data = self.get_api(BASE_URL, "/x/space/wbi/arc/search", p, true, &referer).await?;
        let count = flex_i64(data.pointer("/page/count"));
        let size = flex_i64(data.pointer("/page/ps")).max(1);
        let list: Vec<BiliVideo> = data
            .pointer("/list/vlist")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| {
                let bvid = str_field(&it, "bvid");
                if bvid.is_empty() {
                    return None;
                }
                Some(BiliVideo {
                    aid: flex_i64(it.get("aid")),
                    bvid,
                    cid: 0,
                    title: clean_html(&str_field(&it, "title")),
                    cover: norm_img(&str_field(&it, "pic")),
                    duration_ms: parse_clock_ms(&str_field(&it, "length")),
                    pub_date: flex_i64(it.get("created")) * 1000,
                    pub_text: String::new(),
                    author: str_field(&it, "author"),
                    author_mid: flex_i64(it.get("mid")),
                    avatar: String::new(),
                    view: flex_i64(it.get("play")),
                    danmaku: flex_i64(it.get("video_review")),
                    reply: flex_i64(it.get("comment")),
                    like: 0,
                    coin: 0,
                    favorite: 0,
                    share: 0,
                    desc: clean_html(&str_field(&it, "description")),
                    tname: String::new(),
                    rcmd_reason: String::new(),
                })
            })
            .collect();
        let has_more = !list.is_empty() && (i64::from(pn) * size) < count;
        Ok((list, has_more))
    }

    /// The signed-in account's default favourites folder, one page.
    pub async fn favorites(&self, page: i32) -> Result<(Vec<BiliVideo>, bool), String> {
        if !self.logged_in() {
            return Err("请先登录 B 站账号".to_string());
        }
        let mut mid = self.current_account().mid;
        if mid <= 0 {
            let data = self.get_api(BASE_URL, "/x/web-interface/nav", BTreeMap::new(), false, DEFAULT_REFERER).await?;
            mid = flex_i64(data.get("mid"));
        }
        if mid <= 0 {
            return Err("请重新登录 B 站账号".to_string());
        }
        let folders = self
            .get_api(
                BASE_URL,
                "/x/v3/fav/folder/created/list-all",
                BTreeMap::from([("up_mid".into(), mid.to_string())]),
                false,
                DEFAULT_REFERER,
            )
            .await?;
        let folder = folders
            .get("list")
            .and_then(Value::as_array)
            .and_then(|list| {
                list.iter()
                    .find(|f| flex_i64(f.get("attr")) == 0)
                    .or_else(|| list.first())
            })
            .ok_or("没有可用的 B 站收藏夹")?;
        let media_id = flex_i64(folder.get("id"));
        if media_id <= 0 {
            return Err("没有可用的 B 站收藏夹".to_string());
        }
        let p = BTreeMap::from([
            ("media_id".into(), media_id.to_string()),
            ("pn".into(), page.max(1).to_string()),
            ("ps".into(), "20".into()),
            ("platform".into(), "web".into()),
        ]);
        let data = self.get_api(BASE_URL, "/x/v3/fav/resource/list", p, false, DEFAULT_REFERER).await?;
        let has_more = data.get("has_more").and_then(|v| v.as_bool()).unwrap_or(false);
        let list: Vec<BiliVideo> = data
            .get("medias")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| {
                let bvid = str_field(&it, "bvid");
                if bvid.is_empty() {
                    return None;
                }
                let upper = it.get("upper").unwrap_or(&Value::Null);
                let cnt = it.get("cnt_info").unwrap_or(&Value::Null);
                let pub_secs = flex_i64(it.get("pubtime")).max(flex_i64(it.get("fav_time")));
                Some(BiliVideo {
                    aid: flex_i64(it.get("id")),
                    bvid,
                    cid: 0,
                    title: clean_html(&str_field(&it, "title")),
                    cover: norm_img(&str_field(&it, "cover")),
                    duration_ms: flex_i64(it.get("duration")) * 1000,
                    pub_date: pub_secs * 1000,
                    pub_text: String::new(),
                    author: str_field(upper, "name"),
                    author_mid: flex_i64(upper.get("mid")),
                    avatar: norm_img(&str_field(upper, "face")),
                    view: flex_i64(cnt.get("play")),
                    danmaku: flex_i64(cnt.get("danmaku")),
                    reply: 0,
                    like: 0,
                    coin: 0,
                    favorite: flex_i64(cnt.get("collect")),
                    share: 0,
                    desc: clean_html(&str_field(&it, "intro")),
                    tname: String::new(),
                    rcmd_reason: String::new(),
                })
            })
            .collect();
        let has_more = has_more && !list.is_empty();
        Ok((list, has_more))
    }

    /// The signed-in account's watch-later list.
    pub async fn watch_later_list(&self) -> Result<Vec<BiliVideo>, String> {
        if !self.logged_in() {
            return Err("请先登录 B 站账号".to_string());
        }
        let data = self.get_api(BASE_URL, "/x/v2/history/toview/web", BTreeMap::new(), false, DEFAULT_REFERER).await?;
        Ok(data
            .get("list")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter_map(|it| parse_raw_video(&it))
            .collect())
    }

    pub async fn live_recommend(&self, page: i32) -> Result<(Vec<BiliLiveRoom>, bool), String> {
        let endpoint = if page <= 1 {
            "/xlive/web-interface/v1/webMain/getList"
        } else {
            "/xlive/web-interface/v1/webMain/getMoreRecList"
        };
        let data = self
            .get_api(LIVE_BASE_URL, endpoint, BTreeMap::from([("platform".into(), "web".into())]), false, LIVE_REFERER)
            .await?;
        let mut seen = HashSet::new();
        let mut out = Vec::new();
        for key in ["recommend_room_list", "ranking_list"] {
            if let Some(arr) = data.get(key).and_then(|v| v.as_array()) {
                for r in arr {
                    let rid = flex_i64(r.get("roomid"));
                    if rid <= 0 || !seen.insert(rid) {
                        continue;
                    }
                    let cover = {
                        let c = str_field(r, "cover");
                        if c.is_empty() { str_field(r, "keyframe") } else { c }
                    };
                    let area = {
                        let a = str_field(r, "area_v2_name");
                        if a.is_empty() { str_field(r, "area_name") } else { a }
                    };
                    out.push(BiliLiveRoom {
                        room_id: rid,
                        uid: flex_i64(r.get("uid")),
                        title: clean_html(&str_field(r, "title")),
                        uname: str_field(r, "uname"),
                        face: norm_img(&str_field(r, "face")),
                        cover: norm_img(&cover),
                        area_name: area,
                        online: flex_i64(r.get("online")),
                    });
                }
            }
        }
        let has_more = !out.is_empty();
        Ok((out, has_more))
    }

    pub async fn live_play(&self, room_id: i64, qn: i32) -> Result<(Vec<String>, i32, String, String, String, String, i64), String> {
        let ref_url = format!("https://live.bilibili.com/{}", room_id);
        let req_qn = if qn > 0 { qn } else { 10000 };
        let p = BTreeMap::from([
            ("room_id".into(), room_id.to_string()),
            ("protocol".into(), "0,1".into()),
            ("format".into(), "0,1,2".into()),
            ("codec".into(), "0,1".into()),
            ("qn".into(), req_qn.to_string()),
            ("platform".into(), "web".into()),
            ("ptype".into(), "8".into()),
        ]);
        let data = self
            .get_api(LIVE_BASE_URL, "/xlive/web-room/v2/index/getRoomPlayInfo", p, false, &ref_url)
            .await?;
        let mut urls = Vec::new();
        let mut chosen_qn = req_qn;
        if let Some(streams) = data.pointer("/playurl_info/playurl/stream").and_then(|v| v.as_array()) {
            // Prefer fmp4 / ts HLS over FLV
            for st in streams {
                let proto = str_field(st, "protocol_name");
                if let Some(formats) = st.get("format").and_then(|v| v.as_array()) {
                    for fmt in formats {
                        if let Some(codecs) = fmt.get("codec").and_then(|v| v.as_array()) {
                            for c in codecs {
                                chosen_qn = flex_i64(c.get("current_qn")) as i32;
                                let base_url = str_field(c, "base_url");
                                if let Some(url_infos) = c.get("url_info").and_then(|v| v.as_array()) {
                                    for ui in url_infos {
                                        let host = str_field(ui, "host");
                                        let extra = str_field(ui, "extra");
                                        let full = format!("{}{}{}", host, base_url, extra);
                                        if proto == "http_hls" {
                                            urls.insert(0, full);
                                        } else {
                                            urls.push(full);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if urls.is_empty() {
            return Err("未找到可播放直播流".to_string());
        }
        Ok((urls, chosen_qn, "原画".into(), "".into(), "".into(), "".into(), 0))
    }

    pub async fn fetch_image(&self, url: &str) -> Result<(Vec<u8>, String), String> {
        let fixed = norm_img(url);
        let resp = self
            .http
            .get(&fixed)
            .header("User-Agent", BILI_UA)
            .header("Referer", DEFAULT_REFERER)
            .send()
            .await
            .map_err(|e| e.to_string())?;
        if !resp.status().is_success() {
            return Err(format!("bili image HTTP {}", resp.status()));
        }
        let ct = resp
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("image/jpeg")
            .to_string();
        let bytes = resp.bytes().await.map_err(|e| e.to_string())?;
        Ok((bytes.to_vec(), ct))
    }
}

fn render_qr_png_base64(text: &str) -> Result<String, String> {
    let code = QrCode::new(text.as_bytes()).map_err(|e| e.to_string())?;
    let w = code.width();
    let scale = 6usize;
    let border = 2usize;
    let img_size = (w + border * 2) * scale;
    let mut pixels = vec![255u8; img_size * img_size];
    for y in 0..w {
        for x in 0..w {
            if code[(x, y)] == qrcode::Color::Dark {
                for sy in 0..scale {
                    for sx in 0..scale {
                        let py = (y + border) * scale + sy;
                        let px = (x + border) * scale + sx;
                        pixels[py * img_size + px] = 0;
                    }
                }
            }
        }
    }
    let mut png_bytes = Vec::new();
    {
        let mut enc = png::Encoder::new(&mut png_bytes, img_size as u32, img_size as u32);
        enc.set_color(png::ColorType::Grayscale);
        enc.set_depth(png::BitDepth::Eight);
        let mut writer = enc.write_header().map_err(|e| e.to_string())?;
        writer.write_image_data(&pixels).map_err(|e| e.to_string())?;
    }
    Ok(base64::engine::general_purpose::STANDARD.encode(&png_bytes))
}

fn parse_dash_track(v: &Value) -> Option<DashTrackSpec> {
    let id = v.get("id").and_then(|x| x.as_i64()).unwrap_or(0) as i32;
    let base = str_field(v, "baseUrl");
    let base_alt = str_field(v, "base_url");
    let mut urls = Vec::new();
    let primary = if !base.is_empty() { base } else { base_alt };
    if !primary.is_empty() {
        urls.push(primary);
    }
    for k in ["backupUrl", "backup_url"] {
        if let Some(arr) = v.get(k).and_then(|x| x.as_array()) {
            for b in arr {
                if let Some(s) = b.as_str() {
                    if !s.is_empty() && !urls.contains(&s.to_string()) {
                        urls.push(s.to_string());
                    }
                }
            }
        }
    }
    if urls.is_empty() {
        return None;
    }
    let sb = v.get("SegmentBase").or_else(|| v.get("segment_base")).unwrap_or(&Value::Null);
    let init_range = str_field(sb, "initialization").if_empty(|| str_field(sb, "Initialization"));
    let index_range = str_field(sb, "indexRange").if_empty(|| str_field(sb, "index_range"));

    Some(DashTrackSpec {
        id,
        urls,
        bandwidth: flex_i64(v.get("bandwidth")),
        codecs: str_field(v, "codecs"),
        codec_id: flex_i64(v.get("codecid")) as i32,
        width: flex_i64(v.get("width")) as i32,
        height: flex_i64(v.get("height")) as i32,
        frame_rate: str_field(v, "frameRate").if_empty(|| str_field(v, "frame_rate")),
        init_range,
        index_range,
    })
}

fn select_dash_video(tracks: &[DashTrackSpec], want_qn: i32) -> Option<DashTrackSpec> {
    if tracks.is_empty() {
        return None;
    }
    let non_av1: Vec<&DashTrackSpec> = tracks.iter().filter(|t| t.codec_id != 13).collect();
    let pool: Vec<&DashTrackSpec> = if non_av1.is_empty() { tracks.iter().collect() } else { non_av1 };

    let target_qn = if want_qn > 0 {
        if pool.iter().any(|t| t.id == want_qn) {
            want_qn
        } else {
            pool.iter()
                .filter(|t| t.id <= want_qn)
                .map(|t| t.id)
                .max()
                .unwrap_or_else(|| pool.iter().map(|t| t.id).min().unwrap_or(0))
        }
    } else {
        pool.iter().filter(|t| t.id <= 120).map(|t| t.id).max().unwrap_or(80)
    };

    pool.into_iter()
        .filter(|t| t.id == target_qn)
        .max_by_key(|t| {
            let codec_score = match t.codec_id {
                7 => 40,
                12 => 30,
                _ => 10,
            };
            (codec_score, t.bandwidth)
        })
        .cloned()
}

fn parse_raw_video(it: &Value) -> Option<BiliVideo> {
    let bvid = str_field(it, "bvid");
    let title = clean_html(&str_field(it, "title"));
    if bvid.is_empty() || title.is_empty() {
        return None;
    }
    let owner = it.get("owner").unwrap_or(&Value::Null);
    let stat = it.get("stat").unwrap_or(&Value::Null);
    let mut dur_s = flex_i64(it.get("duration"));
    if dur_s == 0 {
        dur_s = flex_i64(it.pointer("/page/duration"));
    }
    Some(BiliVideo {
        aid: flex_i64(it.get("aid")).max(flex_i64(it.get("id"))),
        bvid,
        cid: flex_i64(it.get("cid")),
        title,
        cover: norm_img(&str_field(it, "pic")),
        duration_ms: dur_s * 1000,
        pub_date: flex_i64(it.get("pubdate")) * 1000,
        pub_text: str_field(it, "pubdate_text"),
        author: str_field(owner, "name"),
        author_mid: flex_i64(owner.get("mid")),
        avatar: norm_img(&str_field(owner, "face")),
        view: flex_i64(stat.get("view")),
        danmaku: flex_i64(stat.get("danmaku")),
        reply: flex_i64(stat.get("reply")),
        like: flex_i64(stat.get("like")),
        coin: flex_i64(stat.get("coin")),
        favorite: flex_i64(stat.get("favorite")),
        share: flex_i64(stat.get("share")),
        desc: clean_html(&str_field(it, "desc")),
        tname: str_field(it, "tname"),
        rcmd_reason: str_at(it, "/rcmd_reason/content"),
    })
}

fn parse_comments_page(data: &Value, offset: &str, signed_in: bool) -> (Vec<BiliComment>, String, bool, i64, bool) {
    let total = flex_i64(data.pointer("/cursor/all_count"));
    let next_offset = str_at(data, "/cursor/pagination_reply/next_offset");
    let is_end = data.pointer("/cursor/is_end").is_some_and(|end| {
        end.as_bool().unwrap_or_else(|| flex_i64(Some(end)) == 1)
    });
    let has_more = !is_end && !next_offset.is_empty() && next_offset != offset;
    let mut seen = HashSet::new();
    let mut items = Vec::new();
    let mut add = |row: &Value, pinned| {
        let comment = parse_comment(row, pinned);
        if comment.rpid > 0 && seen.insert(comment.rpid) {
            items.push(comment);
        }
    };
    if offset.is_empty() {
        for row in data.get("top_replies").and_then(Value::as_array).into_iter().flatten() {
            add(row, true);
        }
        for path in ["/top/upper", "/top/admin", "/top/vote"] {
            if let Some(row) = data.pointer(path) {
                add(row, true);
            }
        }
    }
    for row in data.get("replies").and_then(Value::as_array).into_iter().flatten() {
        add(row, false);
    }
    let represented = items.iter().map(|comment| 1 + comment.replies.max(0)).sum::<i64>();
    let guest_limited = !signed_in && offset.is_empty() && !has_more && total > represented;
    (items, next_offset, has_more, total, guest_limited)
}

#[cfg(test)]
mod comment_pagination_tests {
    use super::parse_comments_page;
    use serde_json::json;

    #[test]
    fn preserves_a_new_cursor_and_deduplicates_pinned_comments() {
        let payload = json!({
            "cursor": {"all_count": 25, "pagination_reply": {"next_offset": "{\"type\":3}"}},
            "top_replies": [{"rpid": 7}],
            "replies": [{"rpid": 7}, {"rpid": 8}]
        });
        let (comments, cursor, more, total, limited) = parse_comments_page(&payload, "", false);
        assert_eq!(comments.iter().map(|reply| reply.rpid).collect::<Vec<_>>(), [7, 8]);
        assert!(comments[0].pinned);
        assert_eq!(cursor, "{\"type\":3}");
        assert!(more && !limited);
        assert_eq!(total, 25);

        let (comments, _, more, _, _) = parse_comments_page(&payload, &cursor, true);
        assert!(comments.iter().all(|reply| !reply.pinned));
        assert!(!more);
    }

    #[test]
    fn nested_replies_do_not_imply_the_guest_feed_is_truncated() {
        let payload = json!({
            "cursor": {"all_count": 25, "is_end": true},
            "replies": [{"rpid": 8, "rcount": 24}]
        });
        let (_, _, more, _, limited) = parse_comments_page(&payload, "", false);
        assert!(!more && !limited);
    }
}

fn parse_comment(r: &Value, pinned: bool) -> BiliComment {
    let rpid = flex_i64(r.get("rpid"));
    let member = r.get("member").unwrap_or(&Value::Null);
    let content = r.get("content").unwrap_or(&Value::Null);
    let mut pics = Vec::new();
    if let Some(arr) = content.get("pictures").and_then(|v| v.as_array()) {
        for p in arr {
            let u = norm_img(&str_field(p, "img_src"));
            if !u.is_empty() {
                pics.push(u);
            }
        }
    }
    BiliComment {
        id: rpid.to_string(),
        rpid,
        mid: flex_i64(r.get("mid")),
        author: str_field(member, "uname"),
        avatar: norm_img(&str_field(member, "avatar")),
        level: flex_i64(member.pointer("/level_info/current_level")) as i32,
        vip: flex_i64(member.pointer("/vip/vipStatus")) > 0,
        pinned,
        reply_to: String::new(),
        text: str_field(content, "message"),
        place: str_at(r, "/reply_control/location").trim_start_matches("IP属地：").to_string(),
        likes: flex_i64(r.get("like")),
        liked: flex_i64(r.get("action")) == 1,
        replies: flex_i64(r.get("rcount")),
        created_at: flex_i64(r.get("ctime")) * 1000,
        pics,
    }
}

fn qn_label(qn: i32) -> &'static str {
    match qn {
        120 => "4K",
        116 => "1080P60",
        112 => "1080P+",
        80 => "1080P",
        64 => "720P",
        32 => "480P",
        16 => "360P",
        _ => "自动",
    }
}

fn str_field(v: &Value, k: &str) -> String {
    v.get(k).and_then(|x| x.as_str()).unwrap_or("").trim().to_string()
}

fn str_at(v: &Value, ptr: &str) -> String {
    v.pointer(ptr).and_then(|x| x.as_str()).unwrap_or("").trim().to_string()
}

fn flex_i64(v: Option<&Value>) -> i64 {
    let Some(val) = v else { return 0 };
    if let Some(n) = val.as_i64() {
        return n;
    }
    if let Some(f) = val.as_f64() {
        return f as i64;
    }
    if let Some(s) = val.as_str() {
        return s.trim().parse::<i64>().unwrap_or(0);
    }
    0
}

fn norm_img(raw: &str) -> String {
    let s = raw.trim();
    if s.starts_with("//") {
        format!("https:{}", s)
    } else if let Some(rest) = s.strip_prefix("http://") {
        format!("https://{}", rest)
    } else {
        s.to_string()
    }
}

fn clean_html(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut in_tag = false;
    for ch in raw.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(ch),
            _ => {}
        }
    }
    out.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
}

fn parse_clock_ms(raw: &str) -> i64 {
    let parts: Vec<i64> = raw.split(':').filter_map(|p| p.trim().parse::<i64>().ok()).collect();
    let secs = match parts.as_slice() {
        [m, s] => m * 60 + s,
        [h, m, s] => h * 3600 + m * 60 + s,
        _ => 0,
    };
    secs * 1000
}

fn now_secs() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs() as i64
}

fn url_enc(s: &str) -> String {
    form_urlencoded::byte_serialize(s.as_bytes()).collect()
}

trait StrExt {
    fn if_empty<F: FnOnce() -> String>(self, f: F) -> String;
}

impl StrExt for String {
    fn if_empty<F: FnOnce() -> String>(self, f: F) -> String {
        if self.is_empty() { f() } else { self }
    }
}
