use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::{AtomicI32, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use parking_lot::RwLock;
use rand::Rng;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use url::form_urlencoded;

use super::abogus::Signer;

pub const DOUYIN_UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36";

const BASE_QUERY: &str = "device_platform=webapp&aid=6383&channel=channel_pc_web&pc_client_type=1&version_code=190500&version_name=19.5.0&cookie_enabled=true&screen_width=1920&screen_height=1080&browser_language=zh-CN&browser_platform=Win32&browser_name=Chrome&browser_version=130.0.0.0&browser_online=true&engine_name=Blink&engine_version=130.0.0.0&os_name=Windows&os_version=10&cpu_core_num=8&device_memory=8&platform=PC";

const ALNUM: &[u8] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
const TOKEN_CHARS: &[u8] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_";

pub fn dy_tabs() -> Vec<DyTab> {
    vec![
        (0, "全部"),
        (100000, "公开课"),
        (300205, "游戏"),
        (300206, "二次元"),
        (300209, "音乐"),
        (300215, "影视"),
        (300204, "美食"),
        (300213, "知识"),
        (300214, "小剧场"),
        (300216, "生活vlog"),
        (300207, "体育"),
        (300221, "旅行"),
        (300217, "亲子"),
        (300220, "动物"),
        (300219, "三农"),
        (300218, "汽车"),
        (300222, "美妆穿搭"),
    ]
    .into_iter()
    .map(|(id, name)| DyTab {
        id,
        name: name.to_string(),
    })
    .collect()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DyCookie {
    pub name: String,
    pub value: String,
    #[serde(default)]
    pub domain: String,
    #[serde(default)]
    pub path: String,
    #[serde(default)]
    pub expires: i64,
    #[serde(default)]
    pub secure: bool,
    #[serde(default, rename = "httpOnly")]
    pub http_only: bool,
}

#[derive(Debug, Clone, Default)]
struct LoginState {
    cookie: String,
    uifid: String,
    ms_token: String,
    verify_fp: String,
    has_session: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DyTab {
    pub id: i32,
    pub name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DyPhoto {
    pub url: String,
    pub fallback_url: String,
    pub width: i32,
    pub height: i32,
    #[serde(skip_serializing_if = "String::is_empty", default)]
    pub live_video_url: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DyAlbum {
    pub photos: Vec<DyPhoto>,
    pub music_url: String,
    pub music_title: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DyLiveInfo {
    pub room_id: String,
    pub web_rid: String,
    pub hls: String,
    pub default_quality: String,
    pub viewers: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DyQuality {
    pub name: String,
    pub play_url: String,
    pub size: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DyVideo {
    pub id: String,
    pub desc: String,
    pub author: String,
    pub author_id: String,
    pub author_uid: String,
    pub mix_id: String,
    pub mix_name: String,
    pub comment_prompt: String,
    pub play_url: String,
    pub width: i32,
    pub height: i32,
    pub duration_ms: i64,
    pub likes: i64,
    pub comments: i64,
    pub collects: i64,
    pub shares: i64,
    #[serde(default)]
    pub recommended: bool,
    pub cover: String,
    pub poster: String,
    pub wide_cover: String,
    pub avatar: String,
    pub created_at: i64,
    pub is_album: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub album: Option<DyAlbum>,
    pub is_live: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub live: Option<DyLiveInfo>,
    #[serde(skip_serializing_if = "Vec::is_empty", default)]
    pub qualities: Vec<DyQuality>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DyComment {
    pub id: String,
    pub author: String,
    pub author_id: String,
    pub avatar: String,
    pub text: String,
    pub place: String,
    pub reply_to: String,
    pub likes: i64,
    pub liked: bool,
    pub replies: i64,
    pub created_at: i64,
    pub pics: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DyUser {
    pub id: String,
    pub uid: String,
    pub handle: String,
    pub name: String,
    pub signature: String,
    pub avatar: String,
    pub following: i64,
    pub followers: i64,
    pub liked: i64,
    pub works: i64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DyDanmaku {
    pub id: String,
    pub at_ms: i64,
    pub text: String,
    pub mode: i32,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DyHotItem {
    pub word: String,
    pub value: i64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DySearchPage {
    pub items: Vec<DyVideo>,
    pub cursor: i32,
    pub search_id: String,
    pub has_more: bool,
}

#[derive(Default)]
pub struct PagerCursors {
    pub picks: HashMap<i32, i32>,
    pub search: HashMap<String, (i32, String)>,
    pub comments: HashMap<String, i32>,
    pub replies: HashMap<String, i32>,
    pub live_seen: HashSet<String>,
}

#[path = "social.rs"]
mod social;

pub struct DouyinClient {
    http: Client,
    signer: Signer,
    cookie_path: PathBuf,
    login: RwLock<LoginState>,
    refresh: AtomicI32,
    pub cursors: RwLock<PagerCursors>,
}

impl DouyinClient {
    pub fn new(files_dir: &str) -> Result<Self, String> {
        let http = Client::builder()
            .user_agent(DOUYIN_UA)
            .timeout(std::time::Duration::from_secs(20))
            .build()
            .map_err(|e| e.to_string())?;

        let cookie_path = PathBuf::from(files_dir)
            .join("config")
            .join("Douyin")
            .join("cookies.json");

        let cli = Self {
            http,
            signer: Signer::new(DOUYIN_UA),
            cookie_path,
            login: RwLock::new(LoginState::default()),
            refresh: AtomicI32::new(0),
            cursors: RwLock::new(PagerCursors::default()),
        };
        cli.load_cookies_from_disk();
        Ok(cli)
    }

    fn load_cookies_from_disk(&self) {
        if let Ok(raw) = std::fs::read_to_string(&self.cookie_path) {
            if let Ok(cs) = serde_json::from_str::<Vec<DyCookie>>(&raw) {
                let st = login_from_cookies(&cs);
                *self.login.write() = st;
            }
        }
    }

    pub async fn ensure_anonymous_if_needed(&self) {
        let empty = self.login.read().cookie.is_empty();
        if !empty {
            return;
        }
        let body = r#"{"region":"cn","aid":1768,"needFid":false,"service":"www.ixigua.com","migrate_info":{"ticket":"","source":"node"},"cbUrlProtocol":"https","union":true}"#;
        if let Ok(resp) = self
            .http
            .post("https://ttwid.bytedance.com/ttwid/union/register/")
            .header("Content-Type", "application/json")
            .body(body)
            .send()
            .await
        {
            let mut pairs = Vec::new();
            for val in resp.headers().get_all(reqwest::header::SET_COOKIE) {
                if let Ok(s) = val.to_str() {
                    if let Some(kv) = s.split(';').next() {
                        if kv.contains("ttwid=") {
                            pairs.push(kv.trim().to_string());
                        }
                    }
                }
            }
            if !pairs.is_empty() {
                let mut l = self.login.write();
                if l.cookie.is_empty() {
                    l.cookie = pairs.join("; ");
                }
            }
        }
    }

    pub fn has_session(&self) -> bool {
        self.login.read().has_session
    }

    pub fn save_cookies(&self, cs: &[DyCookie]) -> Result<bool, String> {
        if let Some(parent) = self.cookie_path.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let raw = serde_json::to_string(cs).map_err(|e| e.to_string())?;
        std::fs::write(&self.cookie_path, raw).map_err(|e| e.to_string())?;
        let st = login_from_cookies(cs);
        let logged_in = st.has_session;
        *self.login.write() = st;
        Ok(logged_in)
    }

    pub fn save_cookie_string(&self, raw: &str) -> Result<bool, String> {
        let mut cookies = Vec::new();
        for part in raw.split(';') {
            let trimmed = part.trim();
            if trimmed.is_empty() {
                continue;
            }
            if let Some((k, v)) = trimmed.split_once('=') {
                let k = k.trim();
                let v = v.trim();
                if !k.is_empty() {
                    cookies.push(DyCookie {
                        name: k.to_string(),
                        value: v.to_string(),
                        domain: ".douyin.com".to_string(),
                        path: "/".to_string(),
                        expires: 0,
                        secure: false,
                        http_only: false,
                    });
                }
            }
        }
        if cookies.is_empty() {
            return Err("no cookies provided".to_string());
        }
        self.save_cookies(&cookies)
    }

    async fn call(&self, method: &str, path: &str, extra: &str, body: &str) -> Result<Vec<u8>, String> {
        self.call_with_referer(method, path, extra, body, None).await
    }

    async fn call_with_referer(
        &self,
        method: &str,
        path: &str,
        extra: &str,
        body: &str,
        referer: Option<&str>,
    ) -> Result<Vec<u8>, String> {
        self.ensure_anonymous_if_needed().await;
        let l = self.login.read().clone();

        let fp = if l.verify_fp.is_empty() {
            let ms = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_millis() as u64;
            format!(
                "verify_{}_{}_{}_{}_{}_{}",
                to_base36(ms),
                rand_str(8, ALNUM),
                rand_str(4, ALNUM),
                rand_str(4, ALNUM),
                rand_str(4, ALNUM),
                rand_str(12, ALNUM)
            )
        } else {
            l.verify_fp.clone()
        };

        let mut q = format!(
            "{}&verifyFp={}&fp={}",
            BASE_QUERY,
            url_enc(&fp),
            url_enc(&fp)
        );
        if !extra.is_empty() {
            q.push('&');
            q.push_str(extra);
        }
        let ms_token = if l.ms_token.is_empty() {
            rand_str(107, TOKEN_CHARS)
        } else {
            l.ms_token.clone()
        };
        q.push_str("&msToken=");
        q.push_str(&url_enc(&ms_token));
        let sig = self.signer.sign(&q, body);
        q.push_str("&a_bogus=");
        q.push_str(&url_enc(&sig));

        let url = format!("https://www.douyin.com{}?{}", path, q);
        let mut req = if method == "POST" {
            self.http
                .post(&url)
                .header("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                .body(body.to_string())
        } else {
            self.http.get(&url)
        };
        req = req
            .header("User-Agent", DOUYIN_UA)
            .header("Referer", referer.unwrap_or("https://www.douyin.com/"))
            .header("Cookie", &l.cookie);
        if !l.uifid.is_empty() {
            req = req
                .header("uifid", &l.uifid)
                .header("x-tt-argus", "1");
        }

        let resp = req.send().await.map_err(|e| e.to_string())?;
        if resp.headers().contains_key("X-Vc-Bdturing-Parameters") {
            return Err("抖音要求先完成验证".to_string());
        }
        if !resp.status().is_success() {
            return Err(format!("dy: {} HTTP {}", path, resp.status()));
        }
        let bytes = resp.bytes().await.map_err(|e| e.to_string())?;
        Ok(bytes.to_vec())
    }

    async fn get_json(&self, method: &str, path: &str, extra: &str) -> Result<Value, String> {
        self.get_json_with_referer(method, path, extra, None).await
    }

    async fn get_json_with_referer(
        &self,
        method: &str,
        path: &str,
        extra: &str,
        referer: Option<&str>,
    ) -> Result<Value, String> {
        let bytes = self.call_with_referer(method, path, extra, "", referer).await?;
        if bytes.is_empty() {
            return Err("抖音返回空响应（可能需要验证或登录）".to_string());
        }
        let val: Value = serde_json::from_slice(&bytes).map_err(|e| format!("dy json: {}", e))?;
        let code = val.get("status_code").and_then(|v| v.as_i64()).unwrap_or(0);
        if code != 0 {
            return Err(format!("dy: {} status {}", path, code));
        }
        Ok(val)
    }

    pub async fn feed(&self) -> Result<Vec<DyVideo>, String> {
        let idx = self.refresh.fetch_add(1, Ordering::Relaxed) + 1;
        let q = format!(
            "count=10&refresh_index={}&video_type_select=1&aweme_pc_rec_raw_data=%7B%7D&globalwid=&pull_type=0",
            idx
        );
        let val = self.get_json("GET", "/aweme/v1/web/tab/feed/", &q).await?;
        let list = val.get("aweme_list").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        Ok(parse_videos(&list))
    }

    pub async fn emoji_catalog(&self) -> Result<HashMap<String, String>, String> {
        let response = self.get_json("GET", "/aweme/v1/web/emoji/list", "").await?;
        Ok(response.get("emoji_list").and_then(Value::as_array).into_iter().flatten()
            .filter_map(|entry| {
                let name = entry.get("display_name")?.as_str()?.trim();
                let image = entry.get("emoji_url").map(first_url)?;
                (!name.is_empty() && !image.is_empty()).then(|| (name.to_string(), https_url(&image)))
            }).collect())
    }

    pub async fn social_feed(&self, section: &str, cursor: i64) -> Result<(Vec<DyVideo>, i64, bool), String> {
        if !self.has_session() {
            return Err("请先登录抖音".into());
        }
        let (method, path, query) = match section {
            "following" => ("GET", "/aweme/v1/web/follow/feed/",
                "level=1&count=20&pull_type=0&aweme_ids=&room_ids=&webcast_sdk_version=170400&webcast_version_code=170400"),
            "friends" => ("POST", "/aweme/v1/web/familiar/feed/",
                "level=1&pull_type=0&address_book_access=2&gps_access=2"),
            _ => return Err("未知抖音栏目".into()),
        };
        let response = self.get_json(method, path, &format!("cursor={cursor}&{query}")).await?;
        let list: Vec<_> = response.get("data").and_then(Value::as_array).into_iter().flatten()
            .filter_map(|entry| entry.get("aweme").filter(|item| item.is_object()).cloned()).collect();
        let next = id_field(&response, "cursor").parse::<i64>().unwrap_or(cursor);
        let more = next != cursor && response.get("has_more").is_some_and(|value| {
            value.as_bool().unwrap_or_else(|| value.as_i64().unwrap_or(0) != 0)
        });
        Ok((parse_videos(&list), next, more))
    }

    pub async fn followed_live_rooms(&self) -> Result<Vec<DyVideo>, String> {
        if !self.has_session() {
            return Err("请先登录抖音".into());
        }
        let bytes = self.call("POST", "/webcast/feed/follow_top/",
            "webcast_sdk_version=170400&webcast_version_code=170400",
            "follow_session_id=0&need_pinned_info=0&enter_source=homepage_pc_followtop&source_key=web_homepage_follow_top&need_map=1").await?;
        let response: Value = serde_json::from_slice(&bytes).map_err(|_| "抖音未返回关注直播".to_string())?;
        if response.get("status_code").and_then(Value::as_i64).unwrap_or(0) != 0 {
            return Err("抖音暂未返回关注直播".into());
        }
        Ok(response.get("data").and_then(Value::as_array).into_iter().flatten().filter_map(|entry| {
            let raw = entry.get("data")?;
            let parsed;
            let data = if let Some(text) = raw.as_str() {
                parsed = serde_json::from_str::<Value>(text).ok()?;
                &parsed
            } else {
                raw
            };
            let mut video = parse_live_room(data, true)?;
            if let Some(live) = &mut video.live {
                if live.web_rid.is_empty() {
                    live.web_rid = id_field(entry, "web_rid");
                }
            }
            Some(video)
        }).collect())
    }

    pub async fn picks(&self, tab: i32, reset: bool) -> Result<Vec<DyVideo>, String> {
        let n = {
            let mut cur = self.cursors.write();
            let entry = cur.picks.entry(tab).or_insert(0);
            if reset {
                *entry = 0;
            }
            *entry += 1;
            *entry
        };
        self.picks_page(tab, n).await
    }

    pub async fn picks_page(&self, tab: i32, n: i32) -> Result<Vec<DyVideo>, String> {
        let n = n.max(1);
        let pull = ((n - 1).min(1)) * 2;
        let mut q = format!(
            "module_id=3003101&count=20&refresh_index={}&refer_type=10&pull_type={}&awemePcRecRawData=%7B%22is_client%22%3Afalse%7D",
            n, pull
        );
        if tab != 0 {
            q.push_str(&format!("&tag_id={}", tab));
        }
        let val = self.get_json("POST", "/aweme/v2/web/module/feed/", &q).await?;
        let list = val.get("aweme_list").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        Ok(parse_videos(&list))
    }

    pub async fn search(&self, keyword: &str, reset: bool) -> Result<DySearchPage, String> {
        let (offset, search_id) = {
            let mut cur = self.cursors.write();
            if reset {
                cur.search.insert(keyword.to_string(), (0, String::new()));
            }
            cur.search.get(keyword).cloned().unwrap_or((0, String::new()))
        };
        let page = self.search_page(keyword, offset, &search_id).await?;
        self.cursors.write().search.insert(
            keyword.to_string(),
            (page.cursor, page.search_id.clone()),
        );
        Ok(page)
    }

    pub async fn search_page(
        &self,
        keyword: &str,
        offset: i32,
        search_id: &str,
    ) -> Result<DySearchPage, String> {
        let mut q = format!(
            "search_channel=aweme_video_web&keyword={}&search_source=normal_search&query_correct_type=1&is_filter_search=0&offset={}&count=10",
            url_enc(keyword),
            offset
        );
        if !search_id.is_empty() {
            q.push_str(&format!("&search_id={}", url_enc(search_id)));
        }
        let val = self.get_json("GET", "/aweme/v1/web/search/item/", &q).await?;
        if val.pointer("/search_nil_info/search_nil_type").and_then(|v| v.as_str()) == Some("verify_check") {
            return Err("抖音搜索触发验证，请稍后再试或先登录".to_string());
        }
        let next_cursor = val.get("cursor").and_then(|v| v.as_i64()).unwrap_or(offset as i64) as i32;
        let search_id = if search_id.is_empty() {
            val.pointer("/extra/logid").and_then(|v| v.as_str()).unwrap_or("")
        } else {
            search_id
        };
        let has_more = next_cursor > offset && val.get("has_more").is_some_and(|value|
            value.as_bool().unwrap_or_else(|| value.as_i64().unwrap_or(0) != 0)
        );

        let mut awemes = Vec::new();
        if let Some(data) = val.get("data").and_then(|v| v.as_array()) {
            for item in data {
                if let Some(aw) = item.get("aweme_info") {
                    awemes.push(aw.clone());
                }
            }
        }
        Ok(DySearchPage {
            items: parse_videos(&awemes),
            cursor: next_cursor,
            search_id: search_id.to_string(),
            has_more,
        })
    }

    pub async fn hot_search(&self) -> Result<Vec<DyHotItem>, String> {
        let val = self
            .get_json("GET", "/aweme/v1/web/hot/search/list/", "detail_list=1&source=6&main_billboard_count=5")
            .await?;
        let mut out = Vec::new();
        if let Some(words) = val.pointer("/data/word_list").and_then(|v| v.as_array()) {
            for w in words {
                let word = w.get("word").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let value = w.get("hot_value").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
                if !word.is_empty() {
                    out.push(DyHotItem { word, value });
                }
            }
        }
        Ok(out)
    }

    pub async fn video(&self, id: &str) -> Result<DyVideo, String> {
        let val = self
            .get_json("GET", "/aweme/v1/web/aweme/detail/", &format!("aweme_id={}", url_enc(id)))
            .await?;
        let aw = val
            .get("aweme_detail")
            .cloned()
            .ok_or_else(|| format!("dy: video {} not found", id))?;
        parse_videos(&[aw])
            .into_iter()
            .next()
            .ok_or_else(|| format!("dy: video {} has no playable address", id))
    }

    pub async fn comments(&self, video_id: &str, reset: bool) -> Result<(Vec<DyComment>, bool), String> {
        let cursor = {
            let mut cur = self.cursors.write();
            if reset {
                cur.comments.insert(video_id.to_string(), 0);
            }
            *cur.comments.get(video_id).unwrap_or(&0)
        };
        let q = format!(
            "aweme_id={}&cursor={}&count=20&item_type=0&insert_ids=&whale_cut_token=&cut_version=1&rcFT=",
            url_enc(video_id),
            cursor
        );
        let referer = format!("https://www.douyin.com/video/{}", video_id);
        let val = self
            .get_json_with_referer("GET", "/aweme/v1/web/comment/list/", &q, Some(&referer))
            .await?;
        let next_cursor = val.get("cursor").and_then(|v| v.as_i64()).unwrap_or(cursor as i64) as i32;
        self.cursors.write().comments.insert(video_id.to_string(), next_cursor);

        let list = val.get("comments").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        let items = parse_comments(&list);
        let has_more = val.get("has_more").and_then(|v| v.as_i64()).unwrap_or(0) != 0 && !items.is_empty();
        Ok((items, has_more))
    }

    pub async fn replies(&self, video_id: &str, comment_id: &str, reset: bool, requested_cursor: Option<i32>) -> Result<(Vec<DyComment>, i32, bool), String> {
        let key = format!("{}:{}", video_id, comment_id);
        let cursor = {
            let mut cur = self.cursors.write();
            if reset {
                cur.replies.insert(key.clone(), 0);
            }
            requested_cursor.unwrap_or_else(|| *cur.replies.get(&key).unwrap_or(&0))
        };
        let q = format!(
            "item_id={}&comment_id={}&cut_version=1&cursor={}&count=20&item_type=0&whale_cut_token=&rcFT=",
            url_enc(video_id),
            url_enc(comment_id),
            cursor
        );
        let referer = format!("https://www.douyin.com/video/{}", video_id);
        let val = self
            .get_json_with_referer("GET", "/aweme/v1/web/comment/list/reply/", &q, Some(&referer))
            .await?;
        let next_cursor = val.get("cursor").and_then(|v| v.as_i64()).unwrap_or(cursor as i64) as i32;
        self.cursors.write().replies.insert(key, next_cursor);

        let list = val
            .get("comments")
            .and_then(|v| v.as_array())
            .or_else(|| val.get("reply_comments").and_then(|v| v.as_array()))
            .cloned()
            .unwrap_or_default();
        let items = parse_comments(&list);
        let has_more = val.get("has_more").is_some_and(|value|
            value.as_bool().unwrap_or_else(|| value.as_i64().unwrap_or(0) != 0)) && next_cursor > cursor;
        Ok((items, next_cursor, has_more))
    }

    pub async fn danmaku(&self, video_id: &str, duration_ms: i64, start_ms: Option<i64>) -> Result<Vec<DyDanmaku>, String> {
        let start = start_ms.unwrap_or(0).max(0);
        let window_end = start.saturating_add(32_000);
        let len = if duration_ms > 0 { duration_ms } else { window_end };
        let end = if start_ms.is_some() { len.min(window_end) } else { len };
        if start >= end {
            return Ok(Vec::new());
        }
        let q = format!(
            "app_name=aweme&format=json&group_id={}&item_id={}&start_time={}&end_time={}&duration={}",
            url_enc(video_id),
            url_enc(video_id),
            start,
            end,
            len
        );
        let val = self.get_json("GET", "/aweme/v1/web/danmaku/get_v2/", &q).await?;
        let mut out = Vec::new();
        if let Some(list) = val.get("danmaku_list").and_then(|v| v.as_array()) {
            for (idx, d) in list.iter().enumerate() {
                let text = d.get("text").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
                let at_ms = d.get("offset_time").and_then(|v| v.as_i64()).unwrap_or(0).max(0);
                if !text.is_empty() && at_ms >= start && at_ms < end {
                    out.push(DyDanmaku {
                        id: format!("dy-{}-{}-{}", start, idx, at_ms),
                        at_ms,
                        text,
                        mode: 1,
                    });
                }
            }
        }
        Ok(out)
    }

    pub async fn live_list(&self, reset: bool) -> Result<Vec<DyVideo>, String> {
        if reset {
            self.cursors.write().live_seen.clear();
        }
        let q = "app_name=douyin_web&live_id=1&request_tag_from=web&need_map=1&liveid=1&is_draw=1&inner_from_drawer=0&custom_count=30&action=load_more&action_type=loadmore&enter_source=web_homepage_hot_web_live_card&source_key=web_homepage_hot_web_live_card&maxtime=0";
        let val = self.get_json("GET", "/webcast/feed/", q).await?;
        let mut out = Vec::new();
        let mut seen = self.cursors.write();
        if let Some(data) = val.get("data").and_then(|v| v.as_array()) {
            for d in data {
                let typ = d.get("type").and_then(|v| v.as_i64()).unwrap_or(0);
                let pseudo = d.get("is_pseudo_living").and_then(|v| v.as_bool()).unwrap_or(false);
                if typ != 1 || pseudo {
                    continue;
                }
                if let Some(rm) = d.get("data") {
                    if let Some(v) = parse_live_room(rm, true) {
                        if seen.live_seen.insert(v.id.clone()) {
                            out.push(v);
                        }
                    }
                }
            }
        }
        Ok(out)
    }

    pub async fn live_room(&self, web_rid: &str) -> Result<DyVideo, String> {
        if web_rid.trim().is_empty() {
            return Err("empty web_rid".to_string());
        }
        self.ensure_anonymous_if_needed().await;
        let encoded = format!(
            "aid=6383&app_name=douyin_web&live_id=1&device_platform=web&language=zh-CN&enter_from=web_live&cookie_enabled=true&screen_width=1920&screen_height=1080&browser_language=zh-CN&browser_platform=MacIntel&browser_name=Chrome&browser_version=131.0.0.0&web_rid={}",
            url_enc(web_rid)
        );
        let sig = self.signer.sign(&encoded, "");
        let address = format!(
            "https://live.douyin.com/webcast/room/web/enter/?{}&a_bogus={}",
            encoded,
            url_enc(&sig)
        );
        let cookie = self.login.read().cookie.clone();
        let mut req = self
            .http
            .get(&address)
            .header("User-Agent", DOUYIN_UA)
            .header("Referer", format!("https://live.douyin.com/{}", web_rid));
        if !cookie.is_empty() {
            req = req.header("Cookie", cookie);
        }
        let resp = req.send().await.map_err(|e| e.to_string())?;
        if resp.headers().contains_key("X-Vc-Bdturing-Parameters") {
            return Err("抖音要求先完成验证".to_string());
        }
        if !resp.status().is_success() {
            return Err(format!("dy live HTTP {}", resp.status()));
        }
        let val: Value = resp.json().await.map_err(|e| e.to_string())?;
        let sc = val.get("status_code").and_then(|v| v.as_i64()).unwrap_or(-1);
        if sc != 0 {
            return Err(format!("dy live status {}", sc));
        }
        if val.pointer("/data/room_status").and_then(Value::as_i64).is_some_and(|status| status != 0) {
            return Err("主播已下播".to_string());
        }
        let rm = val
            .pointer("/data/data/0")
            .or_else(|| val.pointer("/data/room"))
            .ok_or_else(|| "missing room data".to_string())?;
        if rm.get("status").and_then(Value::as_i64).is_some_and(|status| status != 0 && status != 2) {
            return Err("主播已下播".to_string());
        }
        let mut v = parse_live_room(rm, true).ok_or_else(|| "no playable live stream".to_string())?;
        if let Some(ref mut l) = v.live {
            if l.web_rid.is_empty() {
                l.web_rid = web_rid.to_string();
            }
        }
        Ok(v)
    }

    pub async fn live_messages(&self, web_rid: &str, room_id: &str, visitor: &str, cursor: &str, extra: &str) -> Result<Vec<u8>, String> {
        let cookie = {
            let session = self.login.read();
            if !session.has_session {
                return Err("请通过直播网页接收游客弹幕".into());
            }
            session.cookie.clone()
        };
        if [web_rid, room_id, visitor].iter().any(|value| value.is_empty() || !value.bytes().all(|b| b.is_ascii_digit())) {
            return Err("直播间编号无效".into());
        }
        let query = {
            let mut query = form_urlencoded::Serializer::new(String::new());
            query.extend_pairs([
                ("aid", "6383"), ("app_name", "douyin_web"), ("live_id", "1"), ("endpoint", "live_pc"),
                ("room_id", room_id), ("resp_content_type", "protobuf"), ("version_code", "180800"),
                ("did_rule", "3"), ("device_id", ""), ("user_unique_id", visitor),
                ("support_wrds", "1"), ("identity", "audience"), ("fetch_rule", "1"),
                ("need_persist_msg_count", "15"), ("insert_task_id", ""), ("live_reason", ""), ("last_rtt", "0"),
                ("cursor", cursor), ("internal_ext", extra), ("device_platform", "web"),
                ("cookie_enabled", "true"), ("screen_width", "1280"), ("screen_height", "820"),
                ("browser_language", "zh-CN"), ("browser_platform", "Win32"), ("browser_name", "Mozilla"),
                ("browser_version", DOUYIN_UA.trim_start_matches("Mozilla/")),
                ("browser_online", "true"), ("tz_name", "Asia/Shanghai"),
            ]);
            query.append_pair("msToken", &rand_str(107, TOKEN_CHARS));
            query.finish()
        };
        let signature = self.signer.sign(&query, "");
        let url = format!("https://live.douyin.com/webcast/im/fetch/?{query}&a_bogus={}", url_enc(&signature));
        let mut response = self.http.get(url)
            .header("Cookie", cookie)
            .header("User-Agent", DOUYIN_UA)
            .header("Referer", format!("https://live.douyin.com/{web_rid}"))
            .send().await.map_err(|_| "直播消息请求失败".to_string())?;
        if !response.status().is_success() || response.headers().contains_key("X-Vc-Bdturing-Parameters") {
            return Err("抖音直播消息暂不可用".into());
        }
        let mut data = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|_| "直播消息读取失败".to_string())? {
            if data.len() + chunk.len() > 4 * 1024 * 1024 {
                return Err("直播消息超过大小限制".into());
            }
            data.extend_from_slice(&chunk);
        }
        Ok(data)
    }

    pub async fn self_profile(&self) -> Result<DyUser, String> {
        let val = self.get_json("GET", "/aweme/v1/web/user/profile/self/", "").await?;
        let u = val.get("user").ok_or_else(|| "需要登录".to_string())?;
        let sec = str_field(u, "sec_uid");
        if sec.is_empty() {
            return Err("需要登录".to_string());
        }
        Ok(parse_user(u))
    }

    pub async fn user_profile(&self, sec_uid: &str) -> Result<DyUser, String> {
        let val = self
            .get_json(
                "GET",
                "/aweme/v1/web/user/profile/other/",
                &format!("sec_user_id={}&publish_video_strategy_type=2", url_enc(sec_uid)),
            )
            .await?;
        let u = val.get("user").ok_or_else(|| "user not found".to_string())?;
        Ok(parse_user(u))
    }

    pub async fn user_posts(&self, sec_uid: &str, cursor: &str, own: bool) -> Result<(Vec<DyVideo>, String, bool), String> {
        if sec_uid.is_empty() {
            return Err("缺少抖音用户编号".to_string());
        }
        let cursor = cursor.parse::<i64>().unwrap_or(0);
        let strategy = if own { "" } else { "&publish_video_strategy_type=2" };
        let query = format!(
            "sec_user_id={}&max_cursor={cursor}&count=18&locate_query=false&show_live_replay_strategy=1&need_time_list=1&time_list_query=0&whale_cut_token=&cut_version=1{strategy}",
            url_enc(sec_uid)
        );
        let data = self.get_json("GET", "/aweme/v1/web/aweme/post/", &query).await?;
        let next = id_field(&data, "max_cursor");
        let has_more = data.get("has_more").is_some_and(|value| {
            value.as_bool().unwrap_or_else(|| value.as_i64().unwrap_or(0) != 0)
        }) && !next.is_empty() && next != cursor.to_string();
        let items = data.get("aweme_list").and_then(Value::as_array).map(|list| parse_videos(list)).unwrap_or_default();
        Ok((items, next, has_more))
    }

    pub async fn account_videos(&self, section: &str, sec_uid: &str, cursor: &str) -> Result<(Vec<DyVideo>, String, bool), String> {
        if !self.has_session() {
            return Err("请先登录抖音".into());
        }
        let cursor = cursor.parse::<i64>().unwrap_or(0).max(0);
        let (method, path, query, body, list_key, cursor_key) = match section {
            "liked" => ("GET", "/aweme/v1/web/aweme/favorite/",
                format!("sec_user_id={}&max_cursor={cursor}&min_cursor=0&whale_cut_token=&cut_version=1&count=18&publish_video_strategy_type=2", url_enc(sec_uid)),
                String::new(), "aweme_list", "max_cursor"),
            "collected" => ("POST", "/aweme/v1/web/aweme/listcollection/", "publish_video_strategy_type=2".into(),
                format!("count=10&cursor={cursor}"), "aweme_list", "cursor"),
            "history" => ("GET", "/aweme/v1/web/history/read/", format!("max_cursor={cursor}&count=20"),
                String::new(), "aweme_list", "max_cursor"),
            "later" => ("GET", "/aweme/v1/web/watchlater/list/", format!("offset={cursor}&list_type=0&operate_type=0"),
                String::new(), "items", ""),
            _ => return Err("未知个人主页栏目".into()),
        };
        let bytes = self.call(method, path, &query, &body).await?;
        let data: Value = serde_json::from_slice(&bytes).map_err(|_| "抖音暂未返回该栏目的内容".to_string())?;
        let status = data.get("status_code").and_then(Value::as_i64).unwrap_or(0);
        if status != 0 {
            return Err(format!("抖音暂未开放该栏目（{status}）"));
        }
        let list = data.get(list_key).and_then(Value::as_array);
        let next = if cursor_key.is_empty() {
            cursor.saturating_add(list.map_or(0, |items| items.len() as i64)).to_string()
        } else {
            id_field(&data, cursor_key)
        };
        let more = data.get("has_more").is_some_and(|value|
            value.as_bool().unwrap_or_else(|| value.as_i64().unwrap_or(0) != 0))
            && !next.is_empty() && next != cursor.to_string();
        Ok((list.map_or_else(Vec::new, |list| parse_videos(list)), next, more))
    }

    pub async fn comment_search_prompt(&self, video_id: &str) -> Result<String, String> {
        let data = self.get_json("GET", "/aweme/v1/web/api/suggest_words/",
            &format!("business_id=30068&from_group_id={}&count=5", url_enc(video_id))).await?;
        Ok(data.get("data").and_then(Value::as_array).into_iter().flatten()
            .find_map(first_suggestion).unwrap_or_default().to_string())
    }

    pub async fn video_panel_items(&self, section: &str, id: &str, cursor: &str, seen: &str) -> Result<(Vec<DyVideo>, String, bool), String> {
        let index = cursor.parse::<i64>().unwrap_or(0).max(0);
        let (path, query) = match section {
            "mix" => ("/aweme/v1/web/mix/aweme/", format!("mix_id={}&cursor={index}&count=20", url_enc(id))),
            "related" => ("/aweme/v1/web/aweme/related/", format!(
                "aweme_id={}&count=20&filterGids={}&awemePcRecRawData=%7B%7D&sub_channel_id=0&refresh_index={}",
                url_enc(id), url_enc(seen), index.saturating_add(1))),
            _ => return Err("未知视频栏目".into()),
        };
        let data = self.get_json("GET", path, &query).await?;
        let items = data.get("aweme_list").and_then(Value::as_array)
            .map_or_else(Vec::new, |list| parse_videos(list));
        let next = if section == "mix" {
            id_field(&data, "cursor")
        } else {
            index.saturating_add(1).to_string()
        };
        let more = data.get("has_more").is_some_and(|v| v.as_bool().unwrap_or_else(|| v.as_i64().unwrap_or(0) != 0))
            && !next.is_empty() && next != index.to_string() && !items.is_empty() && (section != "related" || index < 9);
        Ok((items, next, more))
    }

    pub async fn fetch_image(&self, url: &str) -> Result<(Vec<u8>, String), String> {
        let resp = self
            .http
            .get(url)
            .header("User-Agent", DOUYIN_UA)
            .header("Referer", "https://www.douyin.com/")
            .send()
            .await
            .map_err(|e| e.to_string())?;
        if !resp.status().is_success() {
            return Err(format!("dy image HTTP {}", resp.status()));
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

fn login_from_cookies(cs: &[DyCookie]) -> LoginState {
    let mut parts = Vec::with_capacity(cs.len());
    let mut uifid = String::new();
    let mut ms_token = String::new();
    let mut verify_fp = String::new();
    let mut has_session = false;
    for ck in cs {
        if ck.name.is_empty() {
            continue;
        }
        parts.push(format!("{}={}", ck.name, ck.value));
        match ck.name.as_str() {
            "UIFID" => uifid = ck.value.clone(),
            "msToken" => ms_token = ck.value.clone(),
            "s_v_web_id" => verify_fp = ck.value.clone(),
            "sessionid" if !ck.value.is_empty() => has_session = true,
            _ => {}
        }
    }
    LoginState {
        cookie: parts.join("; "),
        uifid,
        ms_token,
        verify_fp,
        has_session,
    }
}

fn str_field(v: &Value, key: &str) -> String {
    v.get(key).and_then(|x| x.as_str()).unwrap_or("").to_string()
}

fn id_field(v: &Value, key: &str) -> String {
    match v.get(key) {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.to_string(),
        _ => String::new(),
    }
}

fn first_url(v: &Value) -> String {
    v.get("url_list")
        .and_then(|x| x.as_array())
        .and_then(|a| a.first())
        .and_then(|x| x.as_str())
        .unwrap_or("")
        .to_string()
}

fn first_suggestion(entry: &Value) -> Option<&str> {
    entry.get("words")?.as_array()?.iter()
        .filter_map(|word| word.get("word")?.as_str().map(str::trim)).find(|word| !word.is_empty())
}

fn comment_prompt(video: &Value) -> String {
    let groups = video.pointer("/suggest_words/suggest_words").and_then(Value::as_array);
    groups.into_iter().flatten().filter_map(|entry| {
        let priority = if entry.get("scene").and_then(Value::as_str) == Some("comment_top_rec") {
            2
        } else if str_field(entry, "hint_text").contains("大家都在搜") {
            1
        } else {
            return None;
        };
        first_suggestion(entry).map(|word| (priority, word))
    }).max_by_key(|(priority, _)| *priority).map_or_else(String::new, |(_, word)| word.to_string())
}

fn parse_user(u: &Value) -> DyUser {
    DyUser {
        id: str_field(u, "sec_uid"),
        uid: str_field(u, "uid"),
        handle: ["unique_id", "short_id"].into_iter().map(|key| id_field(u, key))
            .find(|value| !value.is_empty() && value != "0").unwrap_or_default(),
        name: str_field(u, "nickname"),
        signature: str_field(u, "signature"),
        avatar: u.get("avatar_larger").map(first_url).filter(|s| !s.is_empty()).unwrap_or_else(|| {
            u.get("avatar_thumb").map(first_url).unwrap_or_default()
        }),
        following: u.get("following_count").and_then(|v| v.as_i64()).unwrap_or(0),
        followers: u.get("follower_count").and_then(|v| v.as_i64()).unwrap_or(0),
        liked: u.get("total_favorited").and_then(|v| v.as_i64()).unwrap_or(0),
        works: u.get("aweme_count").and_then(|v| v.as_i64()).unwrap_or(0),
    }
}

fn parse_videos(list: &[Value]) -> Vec<DyVideo> {
    let mut out = Vec::new();
    for aw in list {
        if let Some(raw_room) = aw.pointer("/cell_room/rawdata").and_then(|v| v.as_str()) {
            if let Ok(rm) = serde_json::from_str::<Value>(raw_room) {
                if let Some(lv) = parse_live_room(&rm, false) {
                    out.push(lv);
                    continue;
                }
            }
        }
        let id = str_field(aw, "aweme_id");
        if id.is_empty() {
            continue;
        }
        let aweme_type = aw.get("aweme_type").and_then(|v| v.as_i64()).unwrap_or(0);
        let desc = str_field(aw, "desc");
        let created_at = aw.get("create_time").and_then(|v| v.as_i64()).unwrap_or(0) * 1000;
        let author_val = aw.get("author").unwrap_or(&Value::Null);
        let author = str_field(author_val, "nickname");
        let author_id = str_field(author_val, "sec_uid");
        let author_uid = str_field(author_val, "uid");
        let avatar = author_val.get("avatar_thumb").map(first_url).unwrap_or_default();

        let stats = aw.get("statistics").unwrap_or(&Value::Null);
        let likes = stats.get("digg_count").and_then(|v| v.as_i64()).unwrap_or(0);
        let comments = stats.get("comment_count").and_then(|v| v.as_i64()).unwrap_or(0);
        let collects = stats.get("collect_count").and_then(|v| v.as_i64()).unwrap_or(0);
        let shares = stats.get("share_count").and_then(|v| v.as_i64()).unwrap_or(0);

        let vid = aw.get("video").unwrap_or(&Value::Null);
        let cover = vid.get("cover").map(first_url).unwrap_or_default();
        let poster = vid.get("origin_cover").map(first_url).unwrap_or_else(|| cover.clone());
        let wide_cover = vid.get("universal_cover_horizontal169_big").map(first_url).unwrap_or_default();
        let duration_ms = vid.get("duration").and_then(|v| v.as_i64()).unwrap_or(0);

        // Check album post
        if let Some(imgs) = aw.get("images").and_then(|v| v.as_array()) {
            if !imgs.is_empty() || aweme_type == 68 || aweme_type == 2 {
                let mut photos = Vec::new();
                for im in imgs {
                    let urls = im.get("url_list").and_then(|v| v.as_array()).cloned().unwrap_or_default();
                    let url = urls.first().and_then(|v| v.as_str()).unwrap_or("").to_string();
                    let fallback = urls.last().and_then(|v| v.as_str()).unwrap_or(&url).to_string();
                    let w = im.get("width").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
                    let h = im.get("height").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
                    let live_url = im
                        .pointer("/video/play_addr/url_list/0")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    if !url.is_empty() {
                        photos.push(DyPhoto {
                            url,
                            fallback_url: fallback,
                            width: w,
                            height: h,
                            live_video_url: live_url,
                        });
                    }
                }
                if !photos.is_empty() {
                    let mut music_url = aw
                        .pointer("/music/play_url/url_list/0")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    if music_url.is_empty() {
                        let candidate = vid.get("play_addr").map(first_url).unwrap_or_default();
                        if !candidate.contains("images_no_sound_volume_audio_file") {
                            music_url = candidate;
                        }
                    }
                    let music_title = aw
                        .pointer("/music/title")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let first_cover = photos.first().map(|p| p.url.clone()).unwrap_or(cover);
                    out.push(DyVideo {
                        id,
                        desc,
                        author,
                        author_id,
                        author_uid,
                        mix_id: aw.get("mix_info").map(|mix| id_field(mix, "mix_id")).unwrap_or_default(),
                        mix_name: aw.get("mix_info").map(|mix| str_field(mix, "mix_name")).unwrap_or_default(),
                        comment_prompt: comment_prompt(aw),
                        play_url: String::new(),
                        width: photos.first().map(|p| p.width).unwrap_or(0),
                        height: photos.first().map(|p| p.height).unwrap_or(0),
                        duration_ms,
                        likes,
                        comments,
                        collects,
                        shares,
                        recommended: aw["user_recommend_status"].as_i64() == Some(2),
                        cover: first_cover.clone(),
                        poster: first_cover,
                        wide_cover,
                        avatar,
                        created_at,
                        is_album: true,
                        album: Some(DyAlbum {
                            photos,
                            music_url,
                            music_title,
                        }),
                        is_live: false,
                        live: None,
                        qualities: Vec::new(),
                    });
                    continue;
                }
            }
        }

        let (play_url, width, height, qualities) = pick_play_url(vid);
        if play_url.is_empty() {
            continue;
        }

        out.push(DyVideo {
            id,
            desc,
            author,
            author_id,
            author_uid,
            mix_id: aw.get("mix_info").map(|mix| id_field(mix, "mix_id")).unwrap_or_default(),
            mix_name: aw.get("mix_info").map(|mix| str_field(mix, "mix_name")).unwrap_or_default(),
            comment_prompt: comment_prompt(aw),
            play_url,
            width,
            height,
            duration_ms,
            likes,
            comments,
            collects,
            shares,
            recommended: aw["user_recommend_status"].as_i64() == Some(2),
            cover,
            poster,
            wide_cover,
            avatar,
            created_at,
            is_album: false,
            album: None,
            is_live: false,
            live: None,
            qualities,
        });
    }
    out
}

fn find_play_addr(addr: &Value) -> String {
    if let Some(urls) = addr.get("url_list").and_then(|v| v.as_array()) {
        for u in urls {
            if let Some(s) = u.as_str() {
                if s.contains("aweme/v1/play") {
                    return s.to_string();
                }
            }
        }
        if let Some(first) = urls.first().and_then(|v| v.as_str()) {
            return first.to_string();
        }
    }
    String::new()
}

fn pick_play_url(vid: &Value) -> (String, i32, i32, Vec<DyQuality>) {
    let top = vid.get("play_addr").unwrap_or(&Value::Null);
    let mut best_url = String::new();
    let mut best_size = i64::MAX;
    let mut best_w = top.get("width").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
    let mut best_h = top.get("height").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
    let mut qualities = Vec::new();

    if let Some(gears) = vid.get("bit_rate").and_then(|v| v.as_array()) {
        for g in gears {
            let format = str_field(g, "format");
            let name = str_field(g, "gear_name");
            let is_h265 = g.get("is_h265").and_then(|v| v.as_i64()).unwrap_or(0);
            if format == "dash" {
                continue;
            }
            let addr = g.get("play_addr").unwrap_or(&Value::Null);
            let u = find_play_addr(addr);
            if u.is_empty() {
                continue;
            }
            let sz = addr.get("data_size").and_then(|v| v.as_i64()).unwrap_or(0);
            let w = addr.get("width").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
            let h = addr.get("height").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
            let short = w.min(h);
            let q_name = match short {
                2000.. => "4K",
                1400.. => "2K",
                1080.. => "1080P",
                720.. => "720P",
                _ => "540P",
            };
            qualities.push(DyQuality {
                name: q_name.to_string(),
                play_url: u.clone(),
                size: sz,
            });
            if is_h265 == 0 && !name.starts_with("adapt") && sz > 0 && sz < best_size {
                best_size = sz;
                best_url = u;
                best_w = w;
                best_h = h;
            }
        }
    }

    if best_url.is_empty() {
        best_url = find_play_addr(top);
    }
    (best_url, best_w, best_h, qualities)
}

fn https_url(u: &str) -> String {
    if let Some(rest) = u.strip_prefix("http://") {
        format!("https://{}", rest)
    } else {
        u.to_string()
    }
}

fn live_key_rank(key: &str) -> i32 {
    match key.to_ascii_lowercase().as_str() {
        "origin" | "origion" => 6,
        "uhd" | "full_hd1" => 5,
        "hd" | "hd1" => 4,
        "sd" | "sd2" => 3,
        "ld" | "sd1" => 2,
        "md" => 1,
        _ => 0,
    }
}

fn live_sdk_name(key: &str) -> &'static str {
    match key.to_ascii_lowercase().as_str() {
        "origin" | "origion" => "原画",
        "uhd" | "full_hd1" => "蓝光",
        "hd" | "hd1" => "超清",
        "sd" | "sd2" => "高清",
        "ld" | "sd1" => "标清",
        "md" => "流畅",
        _ => "",
    }
}

fn live_map_name(key: &str, res_names: Option<&Value>) -> String {
    if let Some(n) = res_names
        .and_then(|m| m.get(key))
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
    {
        return n.to_string();
    }
    let mapped = live_sdk_name(key);
    if mapped.is_empty() {
        key.to_string()
    } else {
        mapped.to_string()
    }
}

fn sdk_params_h264(params_json: &str) -> bool {
    serde_json::from_str::<Value>(params_json)
        .ok()
        .and_then(|v| {
            v.get("VCodec")
                .or_else(|| v.get("vcodec"))
                .and_then(|x| x.as_str())
                .map(|s| s.eq_ignore_ascii_case("h264"))
        })
        .unwrap_or(false)
}

#[derive(Clone)]
struct ParsedLiveVariant {
    name: String,
    sdk_key: String,
    hls: String,
    h264: bool,
    level: i32,
}

fn parse_live_room(rm: &Value, on_air: bool) -> Option<DyVideo> {
    let status = rm.get("status").and_then(|v| v.as_i64()).unwrap_or(0);
    if !on_air && status != 2 {
        return None;
    }
    let mut id = id_field(rm, "id_str");
    if id.is_empty() {
        id = id_field(rm, "id");
    }
    let title = str_field(rm, "title");
    let cover = rm.get("cover").map(first_url).unwrap_or_default();
    let owner = rm.get("owner").unwrap_or(&Value::Null);
    let author = str_field(owner, "nickname");
    let author_id = str_field(owner, "sec_uid");
    let mut web_rid = id_field(owner, "web_rid");
    if web_rid.is_empty() {
        web_rid = id_field(rm, "web_rid");
    }
    let avatar = owner.get("avatar_thumb").map(first_url).unwrap_or_default();
    let viewers = ["/stats/user_count_str", "/stats/online_user_count", "/user_count", "/stats/user_count"]
        .into_iter().filter_map(|path| rm.pointer(path))
        .find_map(|value| value.as_str().map(str::to_owned).or_else(|| value.as_u64().map(|n| n.to_string()))
            .filter(|text| !text.is_empty()))
        .unwrap_or_default();

    let stream = rm.get("stream_url").unwrap_or(&Value::Null);
    let res_names = stream.get("resolution_name");
    let sdk_data_raw = stream
        .pointer("/live_core_sdk_data/pull_data/stream_data")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let sdk_data_val: Option<Value> = if sdk_data_raw.is_empty() {
        None
    } else {
        serde_json::from_str::<Value>(sdk_data_raw).ok()
    };
    let sdk_map = sdk_data_val
        .as_ref()
        .and_then(|v| v.get("data"))
        .and_then(|v| v.as_object());

    let mut variants: Vec<ParsedLiveVariant> = Vec::new();
    fn build_sdk_variant(name: String, key: &str, level: i32, entry: &Value) -> Option<ParsedLiveVariant> {
        let main = entry.get("main").unwrap_or(&Value::Null);
        let backup = entry.get("backup").unwrap_or(&Value::Null);
        let main_hls = https_url(&str_field(main, "hls"));
        let backup_hls = https_url(&str_field(backup, "hls"));
        let main_h264 = sdk_params_h264(&str_field(main, "sdk_params"));
        let backup_h264 = sdk_params_h264(&str_field(backup, "sdk_params"));
        let (chosen_hls, is_h264) = if !main_hls.is_empty() && (main_h264 || backup_hls.is_empty() || !backup_h264) {
            (main_hls, main_h264)
        } else if !backup_hls.is_empty() {
            (backup_hls, backup_h264)
        } else {
            return None;
        };
        Some(ParsedLiveVariant {
            name,
            sdk_key: key.to_string(),
            hls: chosen_hls,
            h264: is_h264,
            level,
        })
    }

    if let (Some(q_arr), Some(data_map)) = (
        stream
            .pointer("/live_core_sdk_data/pull_data/options/qualities")
            .and_then(|v| v.as_array()),
        sdk_map,
    ) {
        for q in q_arr {
            let sdk_key = str_field(q, "sdk_key");
            if sdk_key.is_empty() || sdk_key.eq_ignore_ascii_case("ao") {
                continue;
            }
            if let Some(entry) = data_map.get(&sdk_key) {
                let raw_name = str_field(q, "name");
                let name = if raw_name.is_empty() {
                    live_map_name(&sdk_key, res_names)
                } else {
                    raw_name
                };
                let level = q.get("level").and_then(|v| v.as_i64()).unwrap_or(0) as i32;
                if let Some(v) = build_sdk_variant(name, &sdk_key, level, entry) {
                    variants.push(v);
                }
            }
        }
    }

    if variants.is_empty() {
        if let Some(data_map) = sdk_map {
            for (sdk_key, entry) in data_map {
                if sdk_key.eq_ignore_ascii_case("ao") {
                    continue;
                }
                let name = live_map_name(sdk_key, res_names);
                if let Some(v) = build_sdk_variant(name, sdk_key, live_key_rank(sdk_key), entry) {
                    variants.push(v);
                }
            }
        }
    }

    if variants.is_empty() {
        if let Some(hls_map) = stream.get("hls_pull_url_map").and_then(|v| v.as_object()) {
            for (sdk_key, val) in hls_map {
                if sdk_key.eq_ignore_ascii_case("ao") {
                    continue;
                }
                let u = https_url(val.as_str().unwrap_or(""));
                if u.is_empty() {
                    continue;
                }
                variants.push(ParsedLiveVariant {
                    name: live_map_name(sdk_key, res_names),
                    sdk_key: sdk_key.clone(),
                    hls: u,
                    h264: false,
                    level: live_key_rank(sdk_key),
                });
            }
        }
    }

    variants.sort_by(|a, b| {
        b.level
            .cmp(&a.level)
            .then_with(|| live_key_rank(&b.sdk_key).cmp(&live_key_rank(&a.sdk_key)))
            .then_with(|| a.name.cmp(&b.name))
    });

    let mut dedup: Vec<ParsedLiveVariant> = Vec::with_capacity(variants.len());
    let mut seen_names: HashMap<String, usize> = HashMap::new();
    for v in variants {
        if let Some(&idx) = seen_names.get(&v.name) {
            if !dedup[idx].h264 && v.h264 {
                dedup[idx] = v;
            }
            continue;
        }
        seen_names.insert(v.name.clone(), dedup.len());
        dedup.push(v);
    }

    let def_name = stream
        .pointer("/live_core_sdk_data/pull_data/options/default_quality/name")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let def_sdk_key = stream
        .pointer("/live_core_sdk_data/pull_data/options/default_quality/sdk_key")
        .and_then(|v| v.as_str())
        .unwrap_or("");

    let mut default_quality = String::new();
    let mut default_hls = String::new();
    if !def_name.is_empty() || !def_sdk_key.is_empty() {
        for st in &dedup {
            if (!def_name.is_empty() && st.name == def_name)
                || (!def_sdk_key.is_empty() && st.sdk_key == def_sdk_key)
            {
                default_quality = st.name.clone();
                default_hls = st.hls.clone();
                break;
            }
        }
        if default_quality.is_empty() {
            default_quality = def_name.to_string();
        }
    }

    let h264_default_hls = dedup
        .iter()
        .find(|st| {
            st.h264
                && ((!def_name.is_empty() && st.name == def_name)
                    || (!def_sdk_key.is_empty() && st.sdk_key == def_sdk_key))
        })
        .map(|st| st.hls.clone())
        .unwrap_or_default();
    let h264_best_hls = dedup
        .iter()
        .find(|st| st.h264)
        .map(|st| st.hls.clone())
        .unwrap_or_default();

    let map_fallback = stream
        .get("hls_pull_url_map")
        .and_then(|m| m.as_object())
        .and_then(|m| {
            ["HD1", "SD2", "FULL_HD1", "ORIGION", "ORIGIN", "SD1"]
                .iter()
                .find_map(|k| m.get(*k).and_then(|x| x.as_str()).filter(|s| !s.is_empty()))
        })
        .map(https_url)
        .unwrap_or_default();
    let raw_hls = https_url(
        stream
            .get("hls_pull_url")
            .and_then(|v| v.as_str())
            .unwrap_or(""),
    );

    let chosen_hls = if !h264_default_hls.is_empty() {
        h264_default_hls
    } else if !h264_best_hls.is_empty() {
        h264_best_hls
    } else if !default_hls.is_empty() {
        default_hls
    } else if !map_fallback.is_empty() {
        map_fallback
    } else if !raw_hls.is_empty() {
        raw_hls
    } else {
        dedup.first().map(|st| st.hls.clone()).unwrap_or_default()
    };

    if chosen_hls.is_empty() {
        return None;
    }

    if default_quality.is_empty() {
        default_quality = dedup
            .iter()
            .find(|st| st.hls == chosen_hls)
            .map(|st| st.name.clone())
            .unwrap_or_else(|| "原画".to_string());
    }

    let qualities: Vec<DyQuality> = dedup
        .into_iter()
        .map(|st| DyQuality {
            name: st.name,
            play_url: st.hls,
            size: 0,
        })
        .collect();

    Some(DyVideo {
        id: format!("live:{}", id),
        desc: title,
        author,
        author_id,
        author_uid: String::new(),
        mix_id: String::new(),
        mix_name: String::new(),
        comment_prompt: String::new(),
        play_url: chosen_hls.clone(),
        width: 0,
        height: 0,
        duration_ms: 0,
        likes: 0,
        comments: 0,
        collects: 0,
        shares: 0,
        recommended: false,
        cover: cover.clone(),
        poster: cover,
        wide_cover: String::new(),
        avatar,
        created_at: 0,
        is_album: false,
        album: None,
        is_live: true,
        live: Some(DyLiveInfo {
            room_id: id,
            web_rid,
            hls: chosen_hls,
            default_quality,
            viewers,
        }),
        qualities,
    })
}

fn parse_comments(list: &[Value]) -> Vec<DyComment> {
    let mut out = Vec::with_capacity(list.len());
    for c in list {
        let user = c.get("user").unwrap_or(&Value::Null);
        let mut pics = Vec::new();
        if let Some(arr) = c.get("image_list").and_then(|v| v.as_array()) {
            for im in arr {
                let u = im
                    .get("origin_url")
                    .map(first_url)
                    .filter(|s| !s.is_empty())
                    .or_else(|| im.get("medium_url").map(first_url).filter(|s| !s.is_empty()))
                    .unwrap_or_else(|| im.get("thumb_url").map(first_url).unwrap_or_default());
                if !u.is_empty() {
                    pics.push(u);
                }
            }
        }
        let sticker = ["static_url", "animate_url"].into_iter()
            .map(|kind| first_url(&c["sticker"][kind]))
            .find(|url| !url.is_empty());
        let mut text = str_field(c, "text");
        if let Some(sticker) = sticker {
            if !pics.contains(&sticker) {
                pics.push(sticker);
            }
            if text.trim() == "[表情]" {
                text.clear();
            }
        }
        out.push(DyComment {
            id: id_field(c, "cid"),
            author: str_field(user, "nickname"),
            author_id: str_field(user, "sec_uid"),
            avatar: user.get("avatar_thumb").map(first_url).unwrap_or_default(),
            text,
            place: str_field(c, "ip_label"),
            reply_to: str_field(c, "reply_to_username"),
            likes: c.get("digg_count").and_then(|v| v.as_i64()).unwrap_or(0),
            liked: c.get("user_digged").is_some_and(|v| v.as_bool().unwrap_or_else(|| v.as_i64().unwrap_or(0) != 0)),
            replies: c.get("reply_comment_total").and_then(|v| v.as_i64()).unwrap_or(0),
            created_at: c.get("create_time").and_then(|v| v.as_i64()).unwrap_or(0) * 1000,
            pics,
        });
    }
    out
}

fn rand_str(n: usize, set: &[u8]) -> String {
    let mut rng = rand::thread_rng();
    let mut out = Vec::with_capacity(n);
    for _ in 0..n {
        out.push(set[rng.gen_range(0..set.len())]);
    }
    String::from_utf8(out).unwrap_or_default()
}

fn to_base36(mut n: u64) -> String {
    if n == 0 {
        return "0".to_string();
    }
    let chars = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut out = Vec::new();
    while n > 0 {
        out.push(chars[(n % 36) as usize]);
        n /= 36;
    }
    out.reverse();
    String::from_utf8(out).unwrap_or_default()
}

fn url_enc(s: &str) -> String {
    form_urlencoded::byte_serialize(s.as_bytes()).collect()
}

#[cfg(test)]
mod comment_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn comment_sticker_becomes_a_picture_when_available() {
        let comments = parse_comments(&[
            json!({
                "cid": "1",
                "text": "[表情]",
                "sticker": { "animate_url": { "url_list": ["https://example.com/sticker.gif"] } }
            }),
            json!({ "cid": "2", "text": "[表情]" }),
        ]);
        assert!(comments[0].text.is_empty());
        assert_eq!(comments[0].pics, ["https://example.com/sticker.gif"]);
        assert_eq!(comments[1].text, "[表情]");
    }
}

#[cfg(test)]
mod live_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn live_room_parses_feed_status_zero_when_on_air() {
        let rm = json!({
            "id_str": "73500112233",
            "status": 0,
            "title": "测试直播间",
            "cover": { "url_list": ["https://p3.douyinpic.com/cover.jpg"] },
            "owner": {
                "nickname": "主播A",
                "sec_uid": "sec-123",
                "web_rid": "889900",
                "avatar_thumb": { "url_list": ["https://p3.douyinpic.com/avatar.jpg"] }
            },
            "stats": { "user_count_str": "1.2万" },
            "stream_url": {
                "hls_pull_url_map": {
                    "HD1": "http://pull-hls.douyincdn.com/live/stream_hd.m3u8"
                }
            }
        });
        assert!(parse_live_room(&rm, false).is_none());
        let parsed = parse_live_room(&rm, true).expect("on_air room with status 0 should parse");
        assert_eq!(parsed.id, "live:73500112233");
        assert!(parsed.is_live);
        let live = parsed.live.expect("live info");
        assert_eq!(live.web_rid, "889900");
        assert_eq!(live.hls, "https://pull-hls.douyincdn.com/live/stream_hd.m3u8");
    }

    #[test]
    fn live_room_prefers_h264_over_hevc_and_skips_audio_only() {
        let sdk_data = serde_json::json!({
            "data": {
                "origin": {
                    "main": {
                        "hls": "http://cdn.example.com/origin_h265.m3u8",
                        "sdk_params": r#"{"VCodec":"h265"}"#
                    },
                    "backup": {
                        "hls": "http://cdn.example.com/origin_h264_bak.m3u8",
                        "sdk_params": r#"{"VCodec":"h264"}"#
                    }
                },
                "hd": {
                    "main": {
                        "hls": "http://cdn.example.com/hd_h264.m3u8",
                        "sdk_params": r#"{"VCodec":"h264"}"#
                    }
                },
                "ao": {
                    "main": {
                        "hls": "http://cdn.example.com/audio_only.m3u8",
                        "sdk_params": r#"{"VCodec":"h264"}"#
                    }
                }
            }
        })
        .to_string();

        let rm = json!({
            "id_str": "73500999",
            "status": 2,
            "title": "SDK流测试",
            "owner": { "nickname": "主播B", "sec_uid": "sec-b", "web_rid": "112233" },
            "stream_url": {
                "live_core_sdk_data": {
                    "pull_data": {
                        "options": {
                            "default_quality": { "name": "原画", "sdk_key": "origin" },
                            "qualities": [
                                { "name": "原画", "sdk_key": "origin", "level": 6 },
                                { "name": "超清", "sdk_key": "hd", "level": 4 },
                                { "name": "仅听", "sdk_key": "ao", "level": 0 }
                            ]
                        },
                        "stream_data": sdk_data
                    }
                }
            }
        });
        let parsed = parse_live_room(&rm, true).expect("sdk stream room");
        let live = parsed.live.expect("live");
        assert_eq!(live.hls, "https://cdn.example.com/origin_h264_bak.m3u8");
        assert_eq!(parsed.qualities.len(), 2);
        assert!(parsed.qualities.iter().all(|q| q.name != "仅听"));
    }
}
