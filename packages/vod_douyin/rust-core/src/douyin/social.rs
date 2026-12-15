use super::{first_url, id_field, str_field, url_enc, DouyinClient, DOUYIN_UA};
use serde::Serialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Contact {
    pub id: String,
    pub name: String,
    pub avatar: String,
    pub group: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Message {
    id: u64,
    #[serde(skip_serializing)]
    sender: String,
    sender_name: String,
    mine: bool,
    tip: bool,
    text: String,
    video_id: String,
    image: String,
    created_at: u64,
}

#[derive(Default, Serialize)]
pub struct Chat {
    id: String,
    peer: Contact,
    messages: Vec<Message>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Notice {
    user: Contact,
    action: &'static str,
    text: String,
    video_id: String,
    created_at: i64,
}

#[derive(Default)]
struct Proto(Vec<u8>);

impl Proto {
    fn varint(&mut self, mut value: u64) {
        while value >= 128 {
            self.0.push((value as u8) | 128);
            value >>= 7;
        }
        self.0.push(value as u8);
    }

    fn uint(&mut self, field: u64, value: u64) {
        self.varint(field << 3);
        self.varint(value);
    }

    fn bytes(&mut self, field: u64, value: &[u8]) {
        self.varint((field << 3) | 2);
        self.varint(value.len() as u64);
        self.0.extend(value);
    }

    fn text(&mut self, field: u64, value: &str) {
        self.bytes(field, value.as_bytes());
    }
}

#[derive(Default)]
struct Field<'a> {
    number: u64,
    uint: u64,
    raw: &'a [u8],
}

impl Field<'_> {
    fn text(&self) -> &str {
        std::str::from_utf8(self.raw).unwrap_or("")
    }
}

const INVALID_IM: &str = "抖音返回了无法读取的消息数据";

fn read_varint(data: &mut &[u8]) -> Result<u64, String> {
    let mut value = 0;
    for shift in (0..=63).step_by(7) {
        let (&byte, rest) = data.split_first().ok_or(INVALID_IM)?;
        *data = rest;
        if shift == 63 && byte > 1 {
            return Err(INVALID_IM.into());
        }
        value |= u64::from(byte & 127) << shift;
        if byte < 128 {
            return Ok(value);
        }
    }
    Err(INVALID_IM.into())
}

fn fields(mut data: &[u8]) -> Result<Vec<Field<'_>>, String> {
    let mut result = Vec::new();
    while !data.is_empty() {
        let key = read_varint(&mut data)?;
        let mut field = Field { number: key >> 3, ..Field::default() };
        let length = match key & 7 {
            0 => {
                field.uint = read_varint(&mut data)?;
                0
            }
            1 => 8,
            2 => usize::try_from(read_varint(&mut data)?).map_err(|_| INVALID_IM)?,
            5 => 4,
            _ => return Err(INVALID_IM.into()),
        };
        field.raw = data.get(..length).ok_or(INVALID_IM)?;
        data = &data[length..];
        result.push(field);
    }
    Ok(result)
}

fn uint(fields: &[Field<'_>], number: u64) -> u64 {
    fields.iter().find(|f| f.number == number).map_or(0, |f| f.uint)
}

fn text<'a>(fields: &'a [Field<'_>], number: u64) -> &'a str {
    fields.iter().find(|f| f.number == number).map_or("", Field::text)
}

fn raw<'a>(fields: &[Field<'a>], number: u64) -> &'a [u8] {
    fields.iter().find(|f| f.number == number).map_or(&[], |f| f.raw)
}

fn contact(value: &Value) -> Contact {
    Contact {
        id: id_field(value, "sec_uid"),
        name: str_field(value, "nickname"),
        avatar: first_url(&value["avatar_thumb"]),
        group: false,
    }
}

fn group(info: &[Field<'_>]) -> Result<Option<(Contact, bool)>, String> {
    if uint(info, 3) != 2 {
        return Ok(None);
    }
    let metadata = fields(raw(info, 50))?;
    let mut avatar = text(&metadata, 7).to_owned();
    let mut shareable = uint(info, 8) != 0;
    for entry in metadata.iter().filter(|f| f.number == 11) {
        let kv = fields(entry.raw)?;
        match (text(&kv, 1), text(&kv, 2)) {
            ("a:ab_avatar", url) if !url.is_empty() => avatar = url.to_owned(),
            ("a:s_banned", "1") | ("a:s_group_type", "1021") => shareable = false,
            _ => {}
        }
    }
    Ok(Some((Contact {
        id: uint(info, 2).to_string(),
        name: text(&metadata, 5).to_owned(),
        avatar,
        group: true,
    }, shareable)))
}

fn decode_chat(bytes: &[u8], my_id: &str, my_uid: &str) -> Result<Chat, String> {
    let entry = fields(bytes)?;
    let info = fields(raw(&entry, 1))?;
    let mut chat = Chat { id: text(&info, 1).to_owned(), ..Chat::default() };
    let mut uid = my_uid.parse::<u64>().unwrap_or(0);
    if let Some((group, _)) = group(&info)? {
        chat.peer = group;
    }
    for participant in fields(raw(&info, 6))?.iter().filter(|f| f.number == 1) {
        let person = fields(participant.raw)?;
        let id = text(&person, 5);
        if !my_id.is_empty() && id == my_id {
            uid = uint(&person, 1);
        } else if !chat.peer.group {
            chat.peer.id = id.to_owned();
        }
    }
    if !chat.peer.group && chat.peer.id.is_empty() && uid != 0 {
        chat.peer.id = my_id.to_owned();
    }
    for value in entry.iter().filter(|f| f.number == 2) {
        let message = fields(value.raw)?;
        let body: Value = serde_json::from_slice(raw(&message, 8)).unwrap_or_default();
        let kind = uint(&message, 6);
        let video_id = id_field(&body, "itemId");
        let sticker = matches!(kind, 5 | 51) || matches!(body["aweType"].as_i64(), Some(500..=508 | 510));
        let tip = kind == 1 || body["tips"].as_str().is_some_and(|s| !s.is_empty());
        let content = if tip {
            let mut tips = str_field(&body, "tips");
            for item in body["template"].as_array().into_iter().flatten() {
                tips = tips.replace(&format!("{{{{{}}}}}", str_field(item, "key")), &str_field(item, "name"));
            }
            tips
        } else if sticker {
            "[表情]".to_string()
        } else if let Some(content) = body["text"].as_str().filter(|s| !s.is_empty()) {
            content.to_owned()
        } else if !video_id.is_empty() {
            let comment = str_field(&body, "comment");
            if comment.is_empty() {
                format!("{} {}", if kind == 77 { "[图文]" } else { "[视频]" }, str_field(&body, "content_title"))
            } else {
                format!("[评论] {comment}")
            }
        } else {
            "[分享或卡片，请在抖音查看]".to_string()
        };
        if content.is_empty() {
            continue;
        }
        let image = if sticker {
            let mut url = first_url(&body["url"]);
            if url.is_empty() {
                url = first_url(&body["animate_url"]["static_url"]);
            }
            url
        } else if !video_id.is_empty() {
            first_url(&body["cover_url"])
        } else {
            String::new()
        };
        let sender = text(&message, 14);
        chat.messages.push(Message {
            id: uint(&message, 3),
            sender: sender.to_owned(),
            sender_name: String::new(),
            mine: !my_id.is_empty() && sender == my_id || uid != 0 && uint(&message, 7) == uid,
            tip,
            text: content,
            video_id,
            image,
            created_at: uint(&message, 10),
        });
    }
    Ok(chat)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_group_and_shared_work() {
        let mut meta = Proto::default();
        meta.text(5, "测试群");
        let mut info = Proto::default();
        info.text(1, "group:42");
        info.uint(2, 42);
        info.uint(3, 2);
        info.uint(8, 1);
        info.bytes(50, &meta.0);
        let mut message = Proto::default();
        message.uint(2, 2);
        message.uint(3, 99);
        message.uint(6, 77);
        message.uint(7, 21);
        message.text(8, r#"{"itemId":"123","content_title":"照片"}"#);
        message.uint(10, 1_765_000_000_000);
        message.text(14, "self");
        let mut entry = Proto::default();
        entry.bytes(1, &info.0);
        entry.bytes(2, &message.0);

        let chat = decode_chat(&entry.0, "self", "21").unwrap();
        assert_eq!(chat.id, "group:42");
        assert!(chat.peer.group);
        assert_eq!(chat.peer.name, "测试群");
        assert!(chat.messages[0].mine);
        assert_eq!(chat.messages[0].id, 99);
        assert_eq!(chat.messages[0].video_id, "123");
        assert_eq!(chat.messages[0].text, "[图文] 照片");
    }

    #[test]
    fn retains_recent_messages_that_share_the_same_conversation_type() {
        let mut info = Proto::default();
        info.text(1, "private:17");
        let mut entry = Proto::default();
        entry.bytes(1, &info.0);
        for (id, time) in [(8, 2000), (7, 1000), (8, 2000)] {
            let mut message = Proto::default();
            message.uint(2, 1);
            message.uint(3, id);
            message.uint(6, 7);
            message.uint(10, time);
            message.text(8, r#"{"text":"测试消息"}"#);
            entry.bytes(2, &message.0);
        }
        let mut chat = decode_chat(&entry.0, "self", "21").unwrap();
        sort_messages(&mut chat.messages);
        assert_eq!(chat.messages.iter().map(|message| message.id).collect::<Vec<_>>(), [7, 8]);
    }

    #[test]
    fn rejects_truncated_fields() {
        assert!(fields(&[0x0a, 0x02, 0x11]).is_err());
        assert!(fields(&[0x08, 0x80]).is_err());
    }
}

fn sort_messages(messages: &mut Vec<Message>) {
    let mut seen = HashSet::new();
    messages.retain(|message| message.id == 0 || seen.insert(message.id));
    messages.sort_by_key(|message| message.created_at);
}

impl DouyinClient {
    async fn im_call(&self, path: &str, command: u64, body: Proto) -> Result<Vec<u8>, String> {
        static NEXT_SEQ: AtomicU64 = AtomicU64::new(10001);
        if !self.has_session() {
            return Err("请先登录抖音".into());
        }
        let mut inner = Proto::default();
        inner.bytes(command, &body.0);
        let mut request = Proto::default();
        request.uint(1, command);
        request.uint(2, NEXT_SEQ.fetch_add(1, Ordering::Relaxed));
        request.text(3, "0.1.8");
        request.text(4, "");
        request.uint(5, 3);
        request.uint(6, 1);
        request.text(7, "0d50935:feat/pc-im-group");
        request.bytes(8, &inner.0);
        request.text(9, "0");
        request.text(11, "douyin_pc");
        request.text(14, "360000");
        for (key, value) in [
            ("session_aid", "6383"), ("session_did", "0"), ("app_name", "douyin_pc"),
            ("priority_region", "cn"), ("user_agent", DOUYIN_UA), ("cookie_enabled", "true"),
            ("browser_language", "zh-CN"), ("browser_platform", "Win32"),
        ] {
            let mut entry = Proto::default();
            entry.text(1, key);
            entry.text(2, value);
            request.bytes(15, &entry.0);
        }
        request.uint(18, 1);
        request.text(21, "douyin_web");
        request.text(22, "web_sdk");
        let cookie = self.login.read().cookie.clone();
        let mut response = self.http.post(format!("https://imapi.douyin.com{path}"))
            .header("Content-Type", "application/x-protobuf")
            .header("Accept", "application/x-protobuf")
            .header("Referer", "https://www.douyin.com/")
            .header("Cookie", cookie)
            .body(request.0).send().await.map_err(|_| "暂时无法连接抖音消息服务".to_string())?;
        if !response.status().is_success() {
            return Err(format!("抖音消息暂不可用（HTTP {}）", response.status().as_u16()));
        }
        let mut data = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|_| INVALID_IM.to_string())? {
            if data.len() + chunk.len() > 32 << 20 {
                return Err(INVALID_IM.into());
            }
            data.extend_from_slice(&chunk);
        }
        let envelope = fields(&data)?;
        let status = uint(&envelope, 3);
        if status != 0 {
            return Err(format!("抖音消息暂不可用（{status}）"));
        }
        let body = fields(raw(&envelope, 6))?;
        body.iter().find(|f| f.number == command).map(|f| f.raw.to_vec()).ok_or_else(|| INVALID_IM.into())
    }

    async fn im_users(&self, ids: &[String]) -> Result<HashMap<String, Contact>, String> {
        let mut users = HashMap::new();
        for batch in ids.chunks(40) {
            let payload = format!("sec_user_ids={}", url_enc(&serde_json::to_string(batch).map_err(|_| INVALID_IM)?));
            let bytes = self.call_with_referer("POST", "/aweme/v1/web/im/user/info/", "", &payload, None).await?;
            let data: Value = serde_json::from_slice(&bytes).map_err(|_| INVALID_IM)?;
            if data["status_code"].as_i64().unwrap_or(0) != 0 {
                return Err("无法读取抖音会话联系人".into());
            }
            for value in data["data"].as_array().into_iter().flatten() {
                if !value["is_block"].as_bool().unwrap_or(false) {
                    let account = contact(value);
                    users.insert(account.id.clone(), account);
                }
            }
        }
        Ok(users)
    }

    pub async fn im_chats(&self) -> Result<Vec<Chat>, String> {
        let me = self.self_profile().await?;
        let mut chats: HashMap<String, Chat> = HashMap::new();
        let mut cursor = 0;
        let mut requested_cursors = HashSet::new();
        for _ in 0..10 {
            if !requested_cursors.insert(cursor) {
                break;
            }
            let mut payload = Proto::default();
            if cursor != 0 {
                payload.uint(1, cursor);
            }
            let page = self.im_call("/v1/message/get_message_by_init", 2043, payload).await?;
            let entries = fields(&page)?;
            for row in entries.iter().filter(|f| f.number == 1) {
                let mut chat = decode_chat(row.raw, &me.id, &me.uid)?;
                if !chat.id.is_empty() {
                    match chats.entry(chat.id.clone()) {
                        std::collections::hash_map::Entry::Occupied(mut existing) => {
                            existing.get_mut().messages.append(&mut chat.messages);
                        }
                        std::collections::hash_map::Entry::Vacant(entry) => {
                            entry.insert(chat);
                        }
                    }
                }
            }
            let next = uint(&entries, 3);
            if uint(&entries, 2) == 0 || next == 0 || next == cursor {
                break;
            }
            cursor = next;
        }
        let ids: HashSet<_> = chats.values().flat_map(|chat| {
            let peer = (!chat.peer.group).then_some(chat.peer.id.as_str());
            peer.into_iter().chain(chat.messages.iter().filter_map(|m| {
                (chat.peer.group && !m.mine && !m.tip).then_some(m.sender.as_str())
            }))
        }).filter(|id| !id.is_empty()).map(str::to_owned).collect();
        let users = self.im_users(&ids.into_iter().collect::<Vec<_>>()).await.unwrap_or_default();
        let mut result: Vec<_> = chats.into_values().collect();
        for chat in &mut result {
            if !chat.peer.group {
                if let Some(user) = users.get(&chat.peer.id) {
                    chat.peer = user.clone();
                }
            }
            sort_messages(&mut chat.messages);
            for message in &mut chat.messages {
                if let Some(user) = users.get(&message.sender) {
                    message.sender_name = user.name.clone();
                }
            }
        }
        result.sort_by_key(|chat| std::cmp::Reverse(chat.messages.last().map(|m| m.created_at)));
        Ok(result)
    }

    pub async fn share_contacts(&self) -> Result<Vec<Contact>, String> {
        let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis();
        let query = format!("count=50&source=coldup&max_time={now}&min_time=0&need_remove_share_panel=true&need_sorted_info=true&with_fstatus=1");
        let response = self.get_json("GET", "/aweme/v1/web/im/spotlight/relation/", &query).await?;
        let mut seen: HashSet<_> = response["remove_share_panel_info"].as_array().into_iter().flatten()
            .flat_map(|item| [id_field(item, "conv_id"), id_field(item, "sec_uid")]).collect();
        let mut recent = Vec::new();
        for key in ["mix_recent_share_users", "sorted_info"] {
            for item in response[key].as_array().into_iter().flatten() {
                let user = id_field(item, "sec_uid");
                let mut group = id_field(item, "conv_short_id_str");
                if group.is_empty() {
                    group = id_field(item, "conv_id");
                }
                let entry = if user.is_empty() { (group, true) } else { (user, false) };
                if !entry.0.is_empty() && seen.insert(entry.0.clone()) {
                    recent.push(entry);
                }
            }
        }
        let users = self.im_users(&recent.iter().filter(|(_, group)| !group).map(|(id, _)| id.clone()).collect::<Vec<_>>()).await?;
        let mut groups = HashMap::new();
        let mut payload = Proto::default();
        for (id, is_group) in &recent {
            if *is_group {
                if let Ok(id) = id.parse() {
                    let mut entry = Proto::default();
                    entry.uint(2, id);
                    entry.uint(3, 2);
                    payload.bytes(1, &entry.0);
                }
            }
        }
        if !payload.0.is_empty() {
            let data = self.im_call("/v2/conversation/get_info_list", 610, payload).await?;
            for value in fields(&data)?.iter().filter(|f| f.number == 1) {
                if let Some((contact, true)) = group(&fields(value.raw)?)? {
                    groups.insert(contact.id.clone(), contact);
                }
            }
        }
        let mut result: Vec<_> = recent.into_iter().filter_map(|(id, group)| {
            if group { groups.get(&id) } else { users.get(&id) }.cloned()
        }).filter(|item| !item.name.is_empty()).collect();
        let mut following = Vec::new();
        for item in response["followings"].as_array().into_iter().flatten() {
            let contact = contact(item);
            if !contact.id.is_empty() && !contact.name.is_empty() && !item["is_block"].as_bool().unwrap_or(false)
                && seen.insert(contact.id.clone())
            {
                following.push((item["follow_status"].as_i64().unwrap_or(0), contact));
            }
        }
        following.sort_by_key(|(status, _)| std::cmp::Reverse(*status));
        result.extend(following.into_iter().map(|(_, user)| user));
        Ok(result)
    }

    pub async fn notices(&self, before: i64) -> Result<(Vec<Notice>, i64), String> {
        let query = format!("is_new_notice=1&is_mark_read=0&notice_group=960&count=20&min_time=0&max_time={before}");
        let data = self.get_json("GET", "/aweme/v1/web/notice/", &query).await?;
        let mut result = Vec::new();
        for value in data["notice_list_v2"].as_array().into_iter().flatten() {
            let digg = &value["digg"];
            let comment = &value["comment"];
            let (user, action, content) = match value["type"].as_i64() {
                Some(41) if digg["digg_type"].as_i64() == Some(3) =>
                    (&digg["from_user"][0], "赞了你的评论", &digg["comment"]["text"]),
                Some(41) => (&digg["from_user"][0], "赞了你的作品", &digg["aweme"]["desc"]),
                Some(31) if comment["comment_type"].as_i64() == Some(2) =>
                    (&comment["comment"]["user"], "回复了你的评论", &comment["comment"]["text"]),
                Some(31) => (&comment["comment"]["user"], "评论了你的作品", &comment["comment"]["text"]),
                Some(33) => (&value["follow"]["from_user"], "关注了你", &Value::Null),
                _ => continue,
            };
            result.push(Notice {
                user: contact(user),
                action,
                text: content.as_str().unwrap_or("").to_owned(),
                video_id: id_field(value, "aweme_id"),
                created_at: value["create_time"].as_i64().unwrap_or(0).saturating_mul(1000),
            });
        }
        let cursor = data["max_time"].as_i64().unwrap_or(0);
        let more = data["has_more"].as_bool().unwrap_or_else(|| data["has_more"].as_i64().unwrap_or(0) != 0);
        Ok((result, if more && (before == 0 || cursor < before) { cursor } else { 0 }))
    }

    pub async fn unread_notices(&self) -> Result<i64, String> {
        let data = self.get_json("GET", "/aweme/v1/web/notice/count/", "is_new_notice=1&need_social_count=1").await?;
        Ok(data["notice_count"].as_array().into_iter().flatten().filter_map(|group| group["count"].as_i64()).sum())
    }
}
