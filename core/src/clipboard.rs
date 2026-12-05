use crate::file_index::fuzzy_score;
use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::cmp::Ordering;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClipboardItem {
    pub id: i64,
    pub text: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub bundle: Option<String>,
    pub datetime: i64,
}

fn match_tier(text: &str, query: &str) -> u8 {
    let q = query.trim().to_lowercase();
    if q.is_empty() {
        return 0;
    }
    let t = text.to_lowercase();
    if t.starts_with(&q) {
        return 0;
    }
    if t.split_whitespace().any(|w| w.starts_with(&q)) {
        return 1;
    }
    if t.contains(&q) {
        2
    } else {
        3
    }
}

pub fn search_clipboard(items: &[ClipboardItem], query: &str) -> Vec<ClipboardItem> {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return items.to_vec();
    }

    let now_ms = Utc::now().timestamp_millis();
    let lower_q = trimmed.to_lowercase();

    let mut scored: Vec<(u8, f64, &ClipboardItem)> = items
        .iter()
        .filter_map(|item| {
            let tier = match_tier(&item.text, trimmed);
            let mut score = fuzzy_score(&item.text, trimmed);
            if tier <= 2 || item.text.to_lowercase().contains(&lower_q) {
                score = score.max(0.45);
            }
            if score <= 0.3 && tier == 3 {
                return None;
            }
            let hours_ago = ((now_ms - item.datetime).max(0) as f64) / (1000.0 * 60.0 * 60.0);
            let boost = if hours_ago < 1.0 {
                1.2
            } else if hours_ago < 24.0 {
                1.1
            } else {
                1.0
            };
            Some((tier, score * boost, item))
        })
        .collect();

    scored.sort_by(|a, b| {
        a.0.cmp(&b.0)
            .then_with(|| b.1.partial_cmp(&a.1).unwrap_or(Ordering::Equal))
    });

    scored.into_iter().map(|(_, _, item)| item.clone()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_clipboard_search_tiers() {
        let now = Utc::now().timestamp_millis();
        let items = vec![
            ClipboardItem {
                id: 1,
                text: "hello world".into(),
                url: None,
                bundle: None,
                datetime: now - 5000,
            },
            ClipboardItem {
                id: 2,
                text: "rust cargo test".into(),
                url: None,
                bundle: None,
                datetime: now - 1000,
            },
        ];
        let res = search_clipboard(&items, "cargo");
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].id, 2);
    }
}
