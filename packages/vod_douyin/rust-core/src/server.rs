use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;

use axum::extract::{Query, Request, State};
use axum::http::{header, StatusCode};
use axum::middleware::{self, Next};
use axum::response::{IntoResponse, Response};
use axum::routing::{any, get, post};
use axum::{Json, Router};
use once_cell::sync::OnceCell;
use parking_lot::Mutex;
use rand::RngCore;
use reqwest::Client;
use serde::Deserialize;
use serde_json::{json, Value};
use tokio::runtime::Runtime;
use tokio::sync::oneshot;

use crate::bili::client::{home_partitions, rank_categories, BiliClient, BILI_UA};
use crate::douyin::client::{dy_tabs, DouyinClient, DyCookie, DOUYIN_UA};
use crate::hub::{HistoryItem, HistoryStore};
use crate::proxy::{handle_stream_file, handle_stream_seg, handle_stream_seg_leaf, StreamRegistry};

pub struct CoreStateInner {
    pub port: u16,
    pub token: String,
    pub hg_port: u16,
    pub hg_token: String,
    pub dy: DouyinClient,
    pub bili: BiliClient,
    pub streams: StreamRegistry,
    pub history: HistoryStore,
    pub hg_http: Client,
}

pub type AppState = Arc<CoreStateInner>;

struct RunningServer {
    port: u16,
    token: String,
    hg_ready: bool,
    state: AppState,
    shutdown_tx: Option<oneshot::Sender<()>>,
}

static RUNTIME: OnceCell<Runtime> = OnceCell::new();
static SERVER: Mutex<Option<RunningServer>> = Mutex::new(None);

fn get_runtime() -> Result<&'static Runtime, String> {
    RUNTIME
        .get_or_try_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .thread_name("swipeworld-core")
                .build()
                .map_err(|e| e.to_string())
        })
}

pub fn start(files_dir: &str, _cache_dir: &str, hg_port: i32, hg_token: &str) -> Result<(u16, String, bool), String> {
    let mut guard = SERVER.lock();
    if let Some(ref running) = *guard {
        return Ok((running.port, running.token.clone(), running.hg_ready));
    }

    let rt = get_runtime()?;
    let dy = DouyinClient::new(files_dir)?;
    let bili = BiliClient::new(files_dir)?;
    let history = HistoryStore::new(files_dir);
    let streams = StreamRegistry::new(16);
    let hg_http = Client::builder()
        .timeout(std::time::Duration::from_secs(25))
        .build()
        .map_err(|e| e.to_string())?;

    let mut tok_bytes = [0u8; 24];
    rand::thread_rng().fill_bytes(&mut tok_bytes);
    let token = hex::encode(tok_bytes);

    let listener = rt.block_on(async {
        tokio::net::TcpListener::bind(SocketAddr::from(([127, 0, 0, 1], 0))).await
    }).map_err(|e| e.to_string())?;
    let port = listener.local_addr().map_err(|e| e.to_string())?.port();

    let hp = if hg_port > 0 { hg_port as u16 } else { 0 };
    let hg_ready = hp > 0 && !hg_token.is_empty();

    let state = Arc::new(CoreStateInner {
        port,
        token: token.clone(),
        hg_port: hp,
        hg_token: hg_token.to_string(),
        dy,
        bili,
        streams,
        history,
        hg_http,
    });

    let app = build_router(state.clone());
    let (tx, rx) = oneshot::channel::<()>();

    rt.spawn(async move {
        let _ = axum::serve(listener, app)
            .with_graceful_shutdown(async {
                let _ = rx.await;
            })
            .await;
    });

    *guard = Some(RunningServer {
        port,
        token: token.clone(),
        hg_ready,
        state,
        shutdown_tx: Some(tx),
    });

    Ok((port, token, hg_ready))
}

pub fn stop() {
    let mut guard = SERVER.lock();
    if let Some(mut running) = guard.take() {
        running.state.streams.release_all();
        if let Some(tx) = running.shutdown_tx.take() {
            let _ = tx.send(());
        }
    }
}

fn build_router(state: AppState) -> Router {
    let api = Router::new()
        .route("/api/health", get(handle_health))
        .route("/api/image", get(handle_image))
        .route("/api/stream/release", post(handle_stream_release))
        // Douyin
        .route("/api/dy/feed", get(handle_dy_feed))
        .route("/api/dy/picks", get(handle_dy_picks))
        .route("/api/dy/emoji", get(handle_dy_emoji))
        .route("/api/dy/social", get(handle_dy_social))
        .route("/api/dy/live/following", get(handle_dy_followed_live))
        .route("/api/dy/search", get(handle_dy_search))
        .route("/api/dy/hot", get(handle_dy_hot))
        .route("/api/dy/video", get(handle_dy_video))
        .route("/api/dy/play", post(handle_dy_play))
        .route("/api/dy/comments", get(handle_dy_comments))
        .route("/api/dy/comments/prompt", get(handle_dy_comment_prompt))
        .route("/api/dy/video/panel", get(handle_dy_video_panel))
        .route("/api/dy/replies", get(handle_dy_replies))
        .route("/api/dy/danmaku", get(handle_dy_danmaku))
        .route("/api/dy/live/list", get(handle_dy_live_list))
        .route("/api/dy/live/room", get(handle_dy_live_room))
        .route("/api/dy/live/messages", get(handle_dy_live_messages))
        .route("/api/dy/live/play", post(handle_dy_live_play))
        .route("/api/dy/user", get(handle_dy_user))
        .route("/api/dy/user/posts", get(handle_dy_user_posts))
        .route("/api/dy/self", get(handle_dy_self))
        .route("/api/dy/messages", get(handle_dy_im))
        .route("/api/dy/share/contacts", get(handle_dy_share_contacts))
        .route("/api/dy/notices", get(handle_dy_notices))
        .route("/api/dy/notices/unread", get(handle_dy_unread))
        .route("/api/dy/cookies", post(handle_dy_cookies))
        // Bilibili
        .route("/api/bili/partitions", get(handle_bili_partitions))
        .route("/api/bili/recommend", get(handle_bili_recommend))
        .route("/api/bili/region", get(handle_bili_region))
        .route("/api/bili/popular", get(handle_bili_popular))
        .route("/api/bili/ranking", get(handle_bili_ranking))
        .route("/api/bili/search", get(handle_bili_search))
        .route("/api/bili/hot", get(handle_bili_hot))
        .route("/api/bili/detail", get(handle_bili_detail))
        .route("/api/bili/play", post(handle_bili_play))
        .route("/api/bili/danmaku", get(handle_bili_danmaku))
        .route("/api/bili/comments", get(handle_bili_comments))
        .route("/api/bili/replies", get(handle_bili_replies))
        .route("/api/bili/auth/status", get(handle_bili_auth_status))
        .route("/api/bili/auth/qr", post(handle_bili_auth_qr))
        .route("/api/bili/auth/poll", get(handle_bili_auth_poll))
        .route("/api/bili/auth/logout", post(handle_bili_auth_logout))
        .route("/api/bili/interact", post(handle_bili_interact))
        .route("/api/bili/up", get(handle_bili_up))
        .route("/api/bili/favorites", get(handle_bili_favorites))
        .route("/api/bili/watchlater", get(handle_bili_watch_later))
        .route("/api/bili/live/recommend", get(handle_bili_live_recommend))
        .route("/api/bili/live/play", post(handle_bili_live_play))
        // Hongguo proxy to slim Go bridge
        .route("/api/hg/*rest", any(handle_hg_proxy))
        // Hub
        .route("/api/hub/history", get(handle_hub_history_get).post(handle_hub_history_post).delete(handle_hub_history_delete))
        .route("/api/hub/search", get(handle_hub_search))
        .layer(middleware::from_fn_with_state(state.clone(), auth_middleware));

    Router::new()
        .merge(api)
        .route("/stream/:id/seg/*leaf", get(handle_stream_seg_leaf))
        .route("/stream/:id/seg", get(handle_stream_seg))
        .route("/stream/:id/:leaf", get(handle_stream_file))
        .with_state(state)
}

async fn auth_middleware(State(st): State<AppState>, req: Request, next: Next) -> Response {
    let path = req.uri().path();
    let header_tok = req
        .headers()
        .get("X-Core-Token")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    let ok = if header_tok == st.token {
        true
    } else if path == "/api/image" {
        req.uri()
            .query()
            .and_then(|q| {
                url::form_urlencoded::parse(q.as_bytes())
                    .find(|(k, _)| k == "token")
                    .map(|(_, v)| v.into_owned())
            })
            .map(|t| t == st.token)
            .unwrap_or(false)
    } else {
        false
    };
    if !ok {
        return err_json(StatusCode::UNAUTHORIZED, "unauthorized");
    }
    next.run(req).await
}

fn err_json(status: StatusCode, msg: impl Into<String>) -> Response {
    (status, Json(json!({ "error": msg.into() }))).into_response()
}

async fn handle_health(State(st): State<AppState>) -> impl IntoResponse {
    Json(json!({
        "ok": true,
        "engine": "rust",
        "port": st.port,
        "hgReady": st.hg_port > 0,
    }))
}

#[derive(Deserialize)]
struct ImageQuery {
    src: String,
    url: String,
}

async fn handle_image(State(st): State<AppState>, Query(q): Query<ImageQuery>) -> Response {
    let raw = q.url.trim();
    if raw.is_empty() {
        return err_json(StatusCode::BAD_REQUEST, "missing url");
    }
    match q.src.as_str() {
        "dy" | "douyin" => match st.dy.fetch_image(raw).await {
            Ok((bytes, ct)) => (StatusCode::OK, [("content-type", ct.as_str()), ("cache-control", "public, max-age=3600")], bytes).into_response(),
            Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
        },
        "bili" => match st.bili.fetch_image(raw).await {
            Ok((bytes, ct)) => (StatusCode::OK, [("content-type", ct.as_str()), ("cache-control", "public, max-age=3600")], bytes).into_response(),
            Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
        },
        "hg" | "hongguo" => {
            if st.hg_port == 0 {
                return err_json(StatusCode::SERVICE_UNAVAILABLE, "hongguo bridge not ready");
            }
            let enc: String = url::form_urlencoded::byte_serialize(raw.as_bytes()).collect();
            let target = format!("http://127.0.0.1:{}/api/image?src=hg&url={}", st.hg_port, enc);
            match st.hg_http.get(&target).header("X-Core-Token", &st.hg_token).send().await {
                Ok(resp) => {
                    let status = StatusCode::from_u16(resp.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
                    let ct = resp.headers().get("content-type").and_then(|v| v.to_str().ok()).unwrap_or("image/jpeg").to_string();
                    let bytes = resp.bytes().await.unwrap_or_default().to_vec();
                    (status, [("content-type", ct.as_str())], bytes).into_response()
                }
                Err(e) => err_json(StatusCode::BAD_GATEWAY, e.to_string()),
            }
        }
        other => err_json(StatusCode::BAD_REQUEST, format!("unknown src {}", other)),
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReleaseReq {
    route_id: String,
}

async fn handle_stream_release(State(st): State<AppState>, Json(req): Json<ReleaseReq>) -> impl IntoResponse {
    let released = st.streams.release(&req.route_id);
    Json(json!({ "released": released }))
}

// --- Douyin handlers ---

async fn handle_dy_feed(State(st): State<AppState>) -> Response {
    match st.dy.feed().await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct DyPicksQuery {
    #[serde(default)]
    tab: i32,
    #[serde(default)]
    reset: String,
    page: Option<i32>,
}

async fn handle_dy_picks(State(st): State<AppState>, Query(q): Query<DyPicksQuery>) -> Response {
    let page = match q.page {
        Some(page) => st.dy.picks_page(q.tab, page).await,
        None => st.dy.picks(q.tab, q.reset == "1").await,
    };
    match page {
        Ok(items) => Json(json!({ "tabs": dy_tabs(), "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_dy_emoji(State(st): State<AppState>) -> Response {
    match st.dy.emoji_catalog().await {
        Ok(emoji) => Json(emoji).into_response(),
        Err(_) => err_json(StatusCode::BAD_GATEWAY, "抖音表情暂时不可用"),
    }
}

#[derive(Deserialize)]
struct DySocialQuery {
    section: String,
    #[serde(default)]
    cursor: i64,
}

async fn handle_dy_social(State(st): State<AppState>, Query(q): Query<DySocialQuery>) -> Response {
    if !st.dy.has_session() {
        return err_json(StatusCode::UNAUTHORIZED, "请先登录抖音");
    }
    match st.dy.social_feed(&q.section, q.cursor).await {
        Ok((items, cursor, more)) => Json(json!({ "items": items, "cursor": cursor.to_string(), "hasMore": more })).into_response(),
        Err(_) => err_json(StatusCode::BAD_GATEWAY, "抖音暂时无法加载此栏目"),
    }
}

async fn handle_dy_followed_live(State(st): State<AppState>) -> Response {
    match st.dy.followed_live_rooms().await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(_) => err_json(StatusCode::BAD_GATEWAY, "抖音暂时无法加载关注直播"),
    }
}

#[derive(Deserialize)]
struct SearchResetQuery {
    #[serde(default)]
    q: String,
    #[serde(default)]
    reset: String,
    cursor: Option<i32>,
    #[serde(default, rename = "searchId")]
    search_id: String,
}

async fn handle_dy_search(State(st): State<AppState>, Query(q): Query<SearchResetQuery>) -> Response {
    let kw = q.q.trim();
    if kw.is_empty() {
        return err_json(StatusCode::BAD_REQUEST, "missing q");
    }
    let result = match q.cursor {
        Some(cursor) => st.dy.search_page(kw, cursor, &q.search_id).await,
        None => st.dy.search(kw, q.reset == "1").await,
    };
    match result {
        Ok(page) => Json(page).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_dy_hot(State(st): State<AppState>) -> Response {
    match st.dy.hot_search().await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct IdQuery {
    id: String,
}

async fn handle_dy_video(State(st): State<AppState>, Query(q): Query<IdQuery>) -> Response {
    match st.dy.video(q.id.trim()).await {
        Ok(v) => Json(json!({ "video": v })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct DyPlayReq {
    url: String,
}

async fn handle_dy_play(State(st): State<AppState>, Json(req): Json<DyPlayReq>) -> Response {
    let u = req.url.trim().to_string();
    if u.is_empty() {
        return err_json(StatusCode::BAD_REQUEST, "missing url");
    }
    let headers = HashMap::from([
        ("Referer".to_string(), "https://www.douyin.com/".to_string()),
        ("User-Agent".to_string(), DOUYIN_UA.to_string()),
    ]);
    let base = format!("http://127.0.0.1:{}", st.port);
    let (route_id, proxy_url) = st.streams.register_direct(&base, u, headers);
    Json(json!({ "routeId": route_id, "proxyUrl": proxy_url })).into_response()
}

#[derive(Deserialize)]
struct DyCommentsQuery {
    id: String,
    #[serde(default)]
    reset: String,
}

async fn handle_dy_comment_prompt(State(st): State<AppState>, Query(q): Query<DyCommentsQuery>) -> Response {
    match st.dy.comment_search_prompt(q.id.trim()).await {
        Ok(word) => Json(word).into_response(),
        Err(_) => err_json(StatusCode::BAD_GATEWAY, "抖音评论搜索提示暂不可用"),
    }
}

#[derive(Deserialize)]
struct DyVideoPanelQuery {
    id: String,
    section: String,
    #[serde(default)]
    cursor: String,
    #[serde(default)]
    seen: String,
}

async fn handle_dy_video_panel(State(st): State<AppState>, Query(q): Query<DyVideoPanelQuery>) -> Response {
    match st.dy.video_panel_items(&q.section, q.id.trim(), &q.cursor, &q.seen).await {
        Ok((items, cursor, has_more)) => Json(json!({ "items": items, "cursor": cursor, "hasMore": has_more })).into_response(),
        Err(_) => err_json(StatusCode::BAD_GATEWAY, "抖音暂时无法加载此栏目"),
    }
}

async fn handle_dy_comments(State(st): State<AppState>, Query(q): Query<DyCommentsQuery>) -> Response {
    match st.dy.comments(q.id.trim(), q.reset == "1").await {
        Ok((items, has_more)) => {
            let guest_limited = items.is_empty() && !st.dy.has_session();
            Json(json!({ "items": items, "hasMore": has_more, "guestLimited": guest_limited })).into_response()
        }
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct DyRepliesQuery {
    id: String,
    cid: String,
    #[serde(default)]
    reset: String,
    cursor: Option<i32>,
}

async fn handle_dy_replies(State(st): State<AppState>, Query(q): Query<DyRepliesQuery>) -> Response {
    match st.dy.replies(q.id.trim(), q.cid.trim(), q.reset == "1", q.cursor).await {
        Ok((items, cursor, has_more)) => {
            let guest_limited = items.is_empty() && !st.dy.has_session();
            Json(json!({ "items": items, "cursor": cursor.to_string(), "hasMore": has_more, "guestLimited": guest_limited })).into_response()
        }
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DyDanmakuQuery {
    id: String,
    #[serde(default)]
    duration_ms: i64,
    start_ms: Option<i64>,
}

async fn handle_dy_danmaku(State(st): State<AppState>, Query(q): Query<DyDanmakuQuery>) -> Response {
    match st.dy.danmaku(q.id.trim(), q.duration_ms, q.start_ms).await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct ResetQuery {
    #[serde(default)]
    reset: String,
}

async fn handle_dy_live_list(State(st): State<AppState>, Query(q): Query<ResetQuery>) -> Response {
    match st.dy.live_list(q.reset == "1").await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct DyRoomQuery {
    web_rid: String,
}

async fn handle_dy_live_room(State(st): State<AppState>, Query(q): Query<DyRoomQuery>) -> Response {
    match st.dy.live_room(q.web_rid.trim()).await {
        Ok(video) => Json(json!({ "video": video })).into_response(),
        Err(error) => err_json(StatusCode::BAD_GATEWAY, error),
    }
}

#[derive(Deserialize)]
struct DyLiveMessagesQuery {
    web_rid: String,
    room_id: String,
    visitor: String,
    #[serde(default)]
    cursor: String,
    #[serde(default)]
    extra: String,
}

async fn handle_dy_live_messages(State(st): State<AppState>, Query(q): Query<DyLiveMessagesQuery>) -> Response {
    match st.dy.live_messages(&q.web_rid, &q.room_id, &q.visitor, &q.cursor, &q.extra).await {
        Ok(data) => ([(header::CONTENT_TYPE, "application/x-protobuf")], data).into_response(),
        Err(error) => err_json(StatusCode::BAD_GATEWAY, error),
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DyLivePlayReq {
    #[serde(default)]
    web_rid: String,
    #[serde(default)]
    hls_url: String,
    #[serde(default)]
    force_direct: bool,
}

async fn handle_dy_live_play(State(st): State<AppState>, Json(req): Json<DyLivePlayReq>) -> Response {
    let web_rid = req.web_rid.trim();
    let fallback_hls = req.hls_url.trim();
    let referer = if web_rid.is_empty() {
        "https://live.douyin.com/".to_string()
    } else {
        format!("https://live.douyin.com/{}", web_rid)
    };
    let headers = HashMap::from([
        ("Referer".to_string(), referer),
        ("Origin".to_string(), "https://live.douyin.com".to_string()),
        ("User-Agent".to_string(), DOUYIN_UA.to_string()),
    ]);
    let base = format!("http://127.0.0.1:{}", st.port);

    if req.force_direct && !fallback_hls.is_empty() {
        let (route_id, proxy_url) = st.streams.register_direct(&base, fallback_hls.to_string(), headers);
        return Json(json!({ "routeId": route_id, "proxyUrl": proxy_url })).into_response();
    }

    if !web_rid.is_empty() {
        match st.dy.live_room(web_rid).await {
            Ok(v) => {
                let hls = v.live.as_ref().map(|l| l.hls.clone()).unwrap_or_default();
                if !hls.is_empty() {
                    let (route_id, proxy_url) = st.streams.register_direct(&base, hls, headers);
                    return Json(json!({ "routeId": route_id, "proxyUrl": proxy_url, "video": v })).into_response();
                }
                if !fallback_hls.is_empty() {
                    let (route_id, proxy_url) = st.streams.register_direct(&base, fallback_hls.to_string(), headers);
                    return Json(json!({ "routeId": route_id, "proxyUrl": proxy_url, "video": v })).into_response();
                }
                return err_json(StatusCode::BAD_GATEWAY, "no live hls");
            }
            Err(e) => {
                if !fallback_hls.is_empty() {
                    let (route_id, proxy_url) = st.streams.register_direct(&base, fallback_hls.to_string(), headers);
                    return Json(json!({ "routeId": route_id, "proxyUrl": proxy_url })).into_response();
                }
                return err_json(StatusCode::BAD_GATEWAY, e);
            }
        }
    }

    if !fallback_hls.is_empty() {
        let (route_id, proxy_url) = st.streams.register_direct(&base, fallback_hls.to_string(), headers);
        return Json(json!({ "routeId": route_id, "proxyUrl": proxy_url })).into_response();
    }

    err_json(StatusCode::BAD_GATEWAY, "no live stream url")
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DyUserQuery {
    sec_uid: String,
}

async fn handle_dy_user(State(st): State<AppState>, Query(q): Query<DyUserQuery>) -> Response {
    match st.dy.user_profile(q.sec_uid.trim()).await {
        Ok(u) => Json(json!({ "user": u, "items": [] })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct DyUserPostsQuery {
    sec_uid: String,
    #[serde(default)]
    cursor: String,
    #[serde(default)]
    own: bool,
    #[serde(default)]
    section: String,
}

async fn handle_dy_user_posts(State(st): State<AppState>, Query(q): Query<DyUserPostsQuery>) -> Response {
    let page = if q.section.is_empty() {
        st.dy.user_posts(q.sec_uid.trim(), &q.cursor, q.own).await
    } else if q.own {
        st.dy.account_videos(&q.section, q.sec_uid.trim(), &q.cursor).await
    } else {
        return err_json(StatusCode::BAD_REQUEST, "个人栏目只适用于当前账号");
    };
    match page {
        Ok((items, cursor, has_more)) => Json(json!({
            "items": items, "cursor": cursor, "hasMore": has_more
        })).into_response(),
        Err(error) => err_json(StatusCode::BAD_GATEWAY, error),
    }
}

async fn handle_dy_self(State(st): State<AppState>) -> Response {
    match st.dy.self_profile().await {
        Ok(u) => Json(json!({ "loggedIn": true, "user": u })).into_response(),
        Err(e) => Json(json!({ "loggedIn": false, "error": e })).into_response(),
    }
}

async fn dy_account_action<T: serde::Serialize>(
    client: &DouyinClient,
    action: impl std::future::Future<Output = Result<T, String>>,
) -> Response {
    if !client.has_session() {
        return err_json(StatusCode::UNAUTHORIZED, "请先登录抖音");
    }
    match action.await {
        Ok(value) => Json(value).into_response(),
        Err(error) => err_json(StatusCode::BAD_GATEWAY, error),
    }
}

async fn handle_dy_im(State(st): State<AppState>) -> Response {
    dy_account_action(&st.dy, st.dy.im_chats()).await
}

async fn handle_dy_share_contacts(State(st): State<AppState>) -> Response {
    dy_account_action(&st.dy, st.dy.share_contacts()).await
}

#[derive(Deserialize)]
struct DyNoticeQuery {
    #[serde(default)]
    before: i64,
}

async fn handle_dy_notices(State(st): State<AppState>, Query(q): Query<DyNoticeQuery>) -> Response {
    dy_account_action(&st.dy, async {
        let (items, cursor) = st.dy.notices(q.before.max(0)).await?;
        Ok(json!({ "items": items, "cursor": cursor }))
    }).await
}

async fn handle_dy_unread(State(st): State<AppState>) -> Response {
    dy_account_action(&st.dy, st.dy.unread_notices()).await
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DyCookiesReq {
    #[serde(default)]
    cookie_string: String,
    #[serde(default)]
    cookies: Vec<DyCookie>,
}

async fn handle_dy_cookies(State(st): State<AppState>, Json(req): Json<DyCookiesReq>) -> Response {
    let saved_res = if !req.cookies.is_empty() {
        st.dy.save_cookies(&req.cookies)
    } else {
        st.dy.save_cookie_string(&req.cookie_string)
    };
    let logged_flag = match saved_res {
        Ok(f) => f,
        Err(e) => return err_json(StatusCode::BAD_REQUEST, e),
    };
    match st.dy.self_profile().await {
        Ok(u) => Json(json!({ "saved": true, "loggedIn": true, "user": u })).into_response(),
        Err(e) => Json(json!({ "saved": true, "loggedIn": logged_flag, "error": e })).into_response(),
    }
}

// --- Bilibili handlers ---

async fn handle_bili_partitions() -> impl IntoResponse {
    Json(json!({
        "home": home_partitions(),
        "rank": rank_categories(),
    }))
}

#[derive(Deserialize)]
struct BiliRecommendQuery {
    #[serde(default)]
    idx: i32,
}

async fn handle_bili_recommend(State(st): State<AppState>, Query(q): Query<BiliRecommendQuery>) -> Response {
    match st.bili.recommend(q.idx).await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BiliRegionQuery {
    tid: i32,
    #[serde(default)]
    page: i32,
}

async fn handle_bili_region(State(st): State<AppState>, Query(q): Query<BiliRegionQuery>) -> Response {
    match st.bili.region_feed(q.tid, q.page).await {
        Ok((items, has_more)) => Json(json!({ "items": items, "hasMore": has_more })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct PageQuery {
    #[serde(default)]
    page: i32,
}

async fn handle_bili_popular(State(st): State<AppState>, Query(q): Query<PageQuery>) -> Response {
    match st.bili.popular(q.page).await {
        Ok((items, has_more)) => Json(json!({ "items": items, "hasMore": has_more })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct RidQuery {
    #[serde(default)]
    rid: i32,
}

async fn handle_bili_ranking(State(st): State<AppState>, Query(q): Query<RidQuery>) -> Response {
    match st.bili.ranking(q.rid).await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BiliSearchQuery {
    q: String,
    #[serde(default)]
    page: i32,
}

async fn handle_bili_search(State(st): State<AppState>, Query(q): Query<BiliSearchQuery>) -> Response {
    let kw = q.q.trim();
    if kw.is_empty() {
        return err_json(StatusCode::BAD_REQUEST, "missing q");
    }
    match st.bili.search(kw, q.page).await {
        Ok((items, has_more)) => Json(json!({ "items": items, "hasMore": has_more })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_bili_hot(State(st): State<AppState>) -> Response {
    match st.bili.hot_search().await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BvidQuery {
    bvid: String,
}

async fn handle_bili_detail(State(st): State<AppState>, Query(q): Query<BvidQuery>) -> Response {
    match st.bili.detail(q.bvid.trim()).await {
        Ok((video, pages, season, related, relation)) => Json(json!({
            "video": video,
            "pages": pages,
            "season": season,
            "related": related,
            "relation": relation,
        })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BiliPlayReq {
    bvid: String,
    cid: i64,
    #[serde(default)]
    qn: i32,
}

async fn handle_bili_play(State(st): State<AppState>, Json(req): Json<BiliPlayReq>) -> Response {
    let resolved = match st.bili.play_url(req.bvid.trim(), req.cid, req.qn).await {
        Ok(r) => r,
        Err(e) => return err_json(StatusCode::BAD_GATEWAY, e),
    };
    let headers = HashMap::from([
        ("Referer".to_string(), resolved.referer),
        ("User-Agent".to_string(), BILI_UA.to_string()),
    ]);
    let base = format!("http://127.0.0.1:{}", st.port);

    let (route_id, proxy_url) = if let Some(video) = resolved.video {
        st.streams.register_dash(&base, resolved.duration_ms, video, resolved.audio, headers)
    } else if let Some(first_durl) = resolved.durl_urls.into_iter().next() {
        st.streams.register_direct(&base, first_durl, headers)
    } else {
        return err_json(StatusCode::BAD_GATEWAY, "no playable bilibili stream");
    };

    Json(json!({
        "routeId": route_id,
        "proxyUrl": proxy_url,
        "quality": resolved.quality,
        "qualityLabel": resolved.quality_label,
        "acceptQualities": resolved.accept_qualities,
        "durationMs": resolved.duration_ms,
    }))
    .into_response()
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BiliDanmakuQuery {
    cid: i64,
    #[serde(default)]
    duration_ms: i64,
}

async fn handle_bili_danmaku(State(st): State<AppState>, Query(q): Query<BiliDanmakuQuery>) -> Response {
    match st.bili.danmaku(q.cid, q.duration_ms).await {
        Ok(items) => Json(json!({ "items": items })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BiliCommentsQuery {
    aid: i64,
    #[serde(default)]
    offset: String,
    #[serde(default = "default_bili_comment_sort")]
    sort: i32,
}

fn default_bili_comment_sort() -> i32 { 3 }

async fn handle_bili_comments(State(st): State<AppState>, Query(q): Query<BiliCommentsQuery>) -> Response {
    match st.bili.comments(q.aid, &q.offset, q.sort).await {
        Ok((items, next_offset, has_more, total, guest_limited)) => Json(json!({
            "items": items,
            "nextOffset": next_offset,
            "hasMore": has_more,
            "total": total,
            "guestLimited": guest_limited,
        })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BiliRepliesQuery {
    aid: i64,
    rpid: i64,
    #[serde(default)]
    page: i32,
}

async fn handle_bili_replies(State(st): State<AppState>, Query(q): Query<BiliRepliesQuery>) -> Response {
    match st.bili.replies(q.aid, q.rpid, q.page).await {
        Ok((items, has_more, total)) => Json(json!({
            "items": items,
            "hasMore": has_more,
            "total": total,
        })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_bili_auth_status(State(st): State<AppState>) -> impl IntoResponse {
    Json(json!({
        "loggedIn": st.bili.logged_in(),
        "account": st.bili.current_account(),
    }))
}

async fn handle_bili_auth_qr(State(st): State<AppState>) -> Response {
    match st.bili.qr_generate().await {
        Ok((url, key, qr_png_base64)) => Json(json!({
            "url": url,
            "key": key,
            "qrPngBase64": qr_png_base64,
        })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct KeyQuery {
    key: String,
}

async fn handle_bili_auth_poll(State(st): State<AppState>, Query(q): Query<KeyQuery>) -> Response {
    match st.bili.qr_poll(q.key.trim()).await {
        Ok((status, message, account)) => Json(json!({
            "status": status,
            "message": message,
            "account": account,
        })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_bili_auth_logout(State(st): State<AppState>) -> impl IntoResponse {
    st.bili.logout();
    Json(json!({ "ok": true }))
}

#[derive(Deserialize)]
struct BiliInteractReq {
    action: String,
    bvid: String,
    #[serde(default)]
    like: bool,
    #[serde(default)]
    aid: i64,
}

async fn handle_bili_interact(State(st): State<AppState>, Json(req): Json<BiliInteractReq>) -> Response {
    match st.bili.interact(&req.action, req.bvid.trim(), req.aid, req.like).await {
        Ok(rel) => Json(json!({ "ok": true, "relation": rel })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
struct BiliUpQuery {
    mid: i64,
    #[serde(default)]
    page: i32,
}

async fn handle_bili_up(State(st): State<AppState>, Query(q): Query<BiliUpQuery>) -> Response {
    match st.bili.up_videos(q.mid, q.page).await {
        Ok((items, has_more)) => Json(json!({ "items": items, "hasMore": has_more })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_bili_favorites(State(st): State<AppState>, Query(q): Query<PageQuery>) -> Response {
    match st.bili.favorites(q.page).await {
        Ok((items, has_more)) => Json(json!({ "items": items, "hasMore": has_more })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_bili_watch_later(State(st): State<AppState>) -> Response {
    match st.bili.watch_later_list().await {
        Ok(items) => Json(json!({ "items": items, "hasMore": false })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

async fn handle_bili_live_recommend(State(st): State<AppState>, Query(q): Query<PageQuery>) -> Response {
    match st.bili.live_recommend(q.page).await {
        Ok((items, has_more)) => Json(json!({ "items": items, "hasMore": has_more })).into_response(),
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BiliLivePlayReq {
    room_id: i64,
    #[serde(default)]
    qn: i32,
}

async fn handle_bili_live_play(State(st): State<AppState>, Json(req): Json<BiliLivePlayReq>) -> Response {
    match st.bili.live_play(req.room_id, req.qn).await {
        Ok((urls, quality, quality_label, title, uname, face, online)) => {
            let headers = HashMap::from([
                ("Referer".to_string(), format!("https://live.bilibili.com/{}", req.room_id)),
                ("User-Agent".to_string(), BILI_UA.to_string()),
            ]);
            let base = format!("http://127.0.0.1:{}", st.port);
            let (route_id, proxy_url) = st.streams.register_direct(&base, urls[0].clone(), headers);
            Json(json!({
                "routeId": route_id,
                "proxyUrl": proxy_url,
                "roomId": req.room_id,
                "title": title,
                "uname": uname,
                "face": face,
                "online": online,
                "quality": quality,
                "qualityLabel": quality_label,
            })).into_response()
        }
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e),
    }
}

// --- Hongguo proxy to slim Go bridge ---

async fn handle_hg_proxy(State(st): State<AppState>, req: Request) -> Response {
    if st.hg_port == 0 {
        return err_json(StatusCode::SERVICE_UNAVAILABLE, "红果短剧桥接内核未启动");
    }
    let path_and_query = req
        .uri()
        .path_and_query()
        .map(|pq| pq.as_str())
        .unwrap_or("/api/hg/discover");
    let target = format!("http://127.0.0.1:{}{}", st.hg_port, path_and_query);
    let method = req.method().clone();
    let body_bytes = axum::body::to_bytes(req.into_body(), 4 * 1024 * 1024)
        .await
        .unwrap_or_default();

    let mut out_req = st
        .hg_http
        .request(reqwest::Method::from_bytes(method.as_str().as_bytes()).unwrap_or(reqwest::Method::GET), &target)
        .header("X-Core-Token", &st.hg_token);
    if !body_bytes.is_empty() {
        out_req = out_req
            .header("Content-Type", "application/json")
            .body(body_bytes.to_vec());
    }
    match out_req.send().await {
        Ok(resp) => {
            let status = StatusCode::from_u16(resp.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
            let bytes = resp.bytes().await.unwrap_or_default().to_vec();
            (status, [("content-type", "application/json; charset=utf-8")], bytes).into_response()
        }
        Err(e) => err_json(StatusCode::BAD_GATEWAY, e.to_string()),
    }
}

// --- Hub ---

async fn handle_hub_history_get(State(st): State<AppState>) -> impl IntoResponse {
    Json(json!({ "items": st.history.list() }))
}

async fn handle_hub_history_post(State(st): State<AppState>, Json(item): Json<HistoryItem>) -> Response {
    match st.history.upsert(item) {
        Ok(_) => Json(json!({ "ok": true })).into_response(),
        Err(e) => err_json(StatusCode::BAD_REQUEST, e),
    }
}

async fn handle_hub_history_delete(State(st): State<AppState>) -> Response {
    match st.history.clear() {
        Ok(_) => Json(json!({ "ok": true })).into_response(),
        Err(e) => err_json(StatusCode::INTERNAL_SERVER_ERROR, e),
    }
}

#[derive(Deserialize)]
struct HubSearchQuery {
    q: String,
    #[serde(default)]
    sources: String,
}

async fn handle_hub_search(State(st): State<AppState>, Query(q): Query<HubSearchQuery>) -> Response {
    let kw = q.q.trim().to_string();
    if kw.is_empty() {
        return err_json(StatusCode::BAD_REQUEST, "missing q");
    }
    let srcs: Vec<&str> = if q.sources.trim().is_empty() {
        vec!["douyin", "hongguo", "bili"]
    } else {
        q.sources.split(',').map(|s| s.trim()).collect()
    };

    let want_dy = srcs.contains(&"douyin") || srcs.contains(&"dy");
    let want_hg = srcs.contains(&"hongguo") || srcs.contains(&"hg");
    let want_bili = srcs.contains(&"bili");

    let dy_fut = async {
        if !want_dy {
            return Ok(Vec::new());
        }
        st.dy.search_page(&kw, 0, "").await.map(|page| page.items)
    };
    let bili_fut = async {
        if !want_bili {
            return Ok(Vec::new());
        }
        st.bili.search(&kw, 1).await.map(|(v, _)| v)
    };
    let hg_fut = async {
        if !want_hg || st.hg_port == 0 {
            return Ok(Vec::<Value>::new());
        }
        let enc: String = url::form_urlencoded::byte_serialize(kw.as_bytes()).collect();
        let url = format!("http://127.0.0.1:{}/api/hg/search?q={}", st.hg_port, enc);
        let resp = st
            .hg_http
            .get(&url)
            .header("X-Core-Token", &st.hg_token)
            .send()
            .await
            .map_err(|e| e.to_string())?;
        let val: Value = resp.json().await.map_err(|e| e.to_string())?;
        Ok(val.get("items").and_then(|v| v.as_array()).cloned().unwrap_or_default())
    };

    let (dy_res, hg_res, bili_res) = tokio::join!(dy_fut, hg_fut, bili_fut);
    let mut errors = HashMap::new();
    let dy_items = match dy_res {
        Ok(v) => v,
        Err(e) => {
            errors.insert("douyin", e);
            Vec::new()
        }
    };
    let hg_items = match hg_res {
        Ok(v) => v,
        Err(e) => {
            errors.insert("hongguo", e);
            Vec::new()
        }
    };
    let bili_items = match bili_res {
        Ok(v) => v,
        Err(e) => {
            errors.insert("bili", e);
            Vec::new()
        }
    };

    Json(json!({
        "douyin": dy_items,
        "hongguo": hg_items,
        "bili": bili_items,
        "errors": errors,
    }))
    .into_response()
}
