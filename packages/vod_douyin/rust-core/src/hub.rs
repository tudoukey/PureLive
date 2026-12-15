use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use parking_lot::Mutex;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HistoryItem {
    pub src: String,
    pub id: String,
    #[serde(default)]
    pub ep: i32,
    #[serde(default, rename = "epId")]
    pub ep_id: String,
    #[serde(default)]
    pub cid: i64,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub author: String,
    #[serde(default)]
    pub cover: String,
    #[serde(default, rename = "durMs")]
    pub dur_ms: i64,
    #[serde(default, rename = "posMs")]
    pub pos_ms: i64,
    #[serde(default)]
    pub at: i64,
}

pub struct HistoryStore {
    mu: Mutex<()>,
    path: PathBuf,
}

impl HistoryStore {
    pub fn new(files_dir: &str) -> Self {
        let dir = PathBuf::from(files_dir).join("hub");
        let _ = std::fs::create_dir_all(&dir);
        Self {
            mu: Mutex::new(()),
            path: dir.join("history.json"),
        }
    }

    pub fn list(&self) -> Vec<HistoryItem> {
        let _guard = self.mu.lock();
        self.read_locked()
    }

    pub fn upsert(&self, mut item: HistoryItem) -> Result<(), String> {
        if item.src.is_empty() || item.id.is_empty() {
            return Err("invalid history item".to_string());
        }
        if item.at == 0 {
            item.at = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_millis() as i64;
        }
        let _guard = self.mu.lock();
        let existing = self.read_locked();
        let key = format!("{}:{}", item.src, item.id);
        let mut next = Vec::with_capacity(existing.len() + 1);
        next.push(item);
        for ex in existing {
            if format!("{}:{}", ex.src, ex.id) != key {
                next.push(ex);
            }
            if next.len() >= 200 {
                break;
            }
        }
        let raw = serde_json::to_string_pretty(&next).map_err(|e| e.to_string())?;
        std::fs::write(&self.path, raw).map_err(|e| e.to_string())
    }

    pub fn clear(&self) -> Result<(), String> {
        let _guard = self.mu.lock();
        std::fs::write(&self.path, "[]").map_err(|e| e.to_string())
    }

    fn read_locked(&self) -> Vec<HistoryItem> {
        std::fs::read_to_string(&self.path)
            .ok()
            .and_then(|s| serde_json::from_str::<Vec<HistoryItem>>(&s).ok())
            .unwrap_or_default()
    }
}
