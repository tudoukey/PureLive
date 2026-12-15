use std::collections::BTreeMap;

use md5::{Digest, Md5};
use url::form_urlencoded;

const WBI_MIXIN_TAB: [usize; 32] = [
    46, 47, 18, 2, 53, 8, 23, 32,
    15, 50, 10, 31, 58, 3, 45, 35,
    27, 43, 5, 49, 33, 9, 42, 19,
    29, 28, 14, 39, 12, 38, 41, 13,
];

pub fn mixin_key(img_key: &str, sub_key: &str) -> String {
    let orig = format!("{}{}", img_key, sub_key);
    let bytes = orig.as_bytes();
    let mut out = String::with_capacity(32);
    for &idx in &WBI_MIXIN_TAB {
        if idx < bytes.len() {
            out.push(bytes[idx] as char);
        }
    }
    out
}

pub fn extract_wbi_key(raw_url: &str) -> String {
    if raw_url.is_empty() {
        return String::new();
    }
    let no_q = raw_url.split('?').next().unwrap_or("");
    let file = no_q.rsplit('/').next().unwrap_or("");
    file.split('.').next().unwrap_or("").to_string()
}

fn filter_value(s: &str) -> String {
    s.chars()
        .filter(|&c| !matches!(c, '!' | '\'' | '(' | ')' | '*'))
        .collect()
}

fn wbi_escape(s: &str) -> String {
    let enc: String = form_urlencoded::byte_serialize(s.as_bytes()).collect();
    enc.replace('+', "%20")
}

pub fn sign_wbi(params: &BTreeMap<String, String>, mixin: &str, wts: i64) -> BTreeMap<String, String> {
    let mut out = params.clone();
    out.insert("wts".to_string(), wts.to_string());
    let query = out
        .iter()
        .map(|(k, v)| format!("{}={}", wbi_escape(k), wbi_escape(&filter_value(v))))
        .collect::<Vec<_>>()
        .join("&");

    let mut hasher = Md5::new();
    hasher.update(query.as_bytes());
    hasher.update(mixin.as_bytes());
    let w_rid = hex::encode(hasher.finalize());
    out.insert("w_rid".to_string(), w_rid);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_wbi_mixin_and_sign() {
        let img = extract_wbi_key("https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png");
        let sub = extract_wbi_key("https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png");
        let key = mixin_key(&img, &sub);
        assert_eq!(key.len(), 32);
        let mut p = BTreeMap::new();
        p.insert("foo".to_string(), "114".to_string());
        let signed = sign_wbi(&p, &key, 1702204169);
        assert_eq!(signed.get("w_rid").map(|s| s.len()), Some(32));
    }
}
