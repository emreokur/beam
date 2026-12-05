use crate::file_index::FileIndex;
use serde::{Deserialize, Serialize};
use std::cmp::Ordering;
use std::collections::{HashMap, HashSet};
use std::sync::RwLock;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogItem {
    pub id: String,
    #[serde(rename = "type")]
    pub item_type: String,
    pub name: String,
    #[serde(default)]
    pub localized_name: Option<String>,
    #[serde(default)]
    pub alias: Option<String>,
    #[serde(default)]
    pub sub_name: Option<String>,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub icon_name: Option<String>,
    #[serde(default)]
    pub color: Option<String>,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub text: Option<String>,
    #[serde(default)]
    pub prevent_close: Option<bool>,
    #[serde(default)]
    pub is_applescript: Option<bool>,
    #[serde(default)]
    pub is_running: Option<bool>,
    #[serde(default)]
    pub is_folder: Option<bool>,
    #[serde(default)]
    pub bookmark_folder: Option<String>,
    #[serde(default)]
    pub favicon_fallback: Option<String>,
    #[serde(default)]
    pub display_path: Option<String>,
    #[serde(default)]
    pub score: f64,
    #[serde(default)]
    pub match_tier: u8,
}

pub struct SearchEngine {
    catalog: RwLock<Vec<CatalogItem>>,
}

impl SearchEngine {
    pub fn new() -> Self {
        Self {
            catalog: RwLock::new(Vec::new()),
        }
    }

    pub fn set_catalog(&self, items: Vec<CatalogItem>) {
        *self.catalog.write().unwrap() = items;
    }

    pub fn search(
        &self,
        query: &str,
        filter: &str,
        disabled_ids: &HashSet<String>,
        frequencies: &HashMap<String, i64>,
        timestamps: &HashMap<String, i64>,
        file_index: Option<&FileIndex>,
        username: &str,
        limit: usize,
    ) -> Vec<CatalogItem> {
        let trimmed = query.trim();

        if filter == "files" {
            let mut files = if let Some(idx) = file_index {
                let raw = if trimmed.is_empty() {
                    idx.recent_files(limit)
                } else {
                    idx.search_files(trimmed, limit)
                };
                raw.into_iter()
                    .map(|f| file_to_catalog_item(f, username))
                    .collect::<Vec<_>>()
            } else {
                Vec::new()
            };
            if !trimmed.is_empty() {
                for item in &mut files {
                    item.match_tier = get_search_match_tier(item, trimmed);
                }
                files.sort_by(|a, b| compare_unified_items(a, b, trimmed, frequencies, timestamps));
            }
            files.truncate(limit);
            return files;
        }

        let catalog_guard = self.catalog.read().unwrap();
        let mut results: Vec<CatalogItem> = Vec::new();

        for item in catalog_guard.iter() {
            if disabled_ids.contains(&item.id) {
                continue;
            }
            if filter == "apps" && item.item_type != "APPLICATION" {
                continue;
            }
            if filter == "actions" && item.item_type == "APPLICATION" {
                continue;
            }

            if trimmed.is_empty() {
                let mut cloned = item.clone();
                cloned.match_tier = 0;
                cloned.score = 0.0;
                results.push(cloned);
            } else if let Some((tier, score)) = match_catalog_item(item, trimmed) {
                let mut cloned = item.clone();
                cloned.match_tier = tier;
                cloned.score = score;
                results.push(cloned);
            }
        }
        drop(catalog_guard);

        if filter == "all" && !trimmed.is_empty() {
            if let Some(idx) = file_index {
                for f in idx.search_files(trimmed, 40) {
                    let mut item = file_to_catalog_item(f, username);
                    item.match_tier = get_search_match_tier(&item, trimmed);
                    results.push(item);
                }
            }
        }

        results.sort_by(|a, b| compare_unified_items(a, b, trimmed, frequencies, timestamps));
        results.truncate(limit);
        results
    }
}

fn file_to_catalog_item(f: crate::file_index::IndexedFile, username: &str) -> CatalogItem {
    let display_path = format_file_parent_path(&f.path, username, 42);
    CatalogItem {
        id: f.path.clone(),
        item_type: "FILE".to_string(),
        name: f.name,
        localized_name: None,
        alias: None,
        sub_name: None,
        icon: None,
        icon_name: None,
        color: None,
        url: Some(f.path),
        text: None,
        prevent_close: Some(false),
        is_applescript: None,
        is_running: None,
        is_folder: Some(f.is_folder),
        bookmark_folder: None,
        favicon_fallback: None,
        display_path: Some(display_path),
        score: f.score,
        match_tier: 0,
    }
}

pub fn format_file_parent_path(full_path: &str, username: &str, max_len: usize) -> String {
    let parent = match full_path.rfind('/') {
        Some(pos) if pos > 0 => &full_path[..pos],
        _ => full_path,
    };
    let home_prefix = if username.is_empty() {
        String::new()
    } else {
        format!("/Users/{username}")
    };
    let shortened = if !home_prefix.is_empty() && parent.starts_with(&home_prefix) {
        let rest = &parent[home_prefix.len()..];
        if rest.is_empty() {
            "~".to_string()
        } else {
            format!("~{rest}")
        }
    } else {
        parent.to_string()
    };

    let char_count = shortened.chars().count();
    if char_count <= max_len {
        return shortened;
    }
    let tail: String = shortened
        .chars()
        .skip(char_count - (max_len - 1))
        .collect();
    format!("…{tail}")
}

fn normalize_text(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    let mut prev_space = false;
    for ch in value.to_lowercase().chars() {
        if ch.is_whitespace() || ch == '.' || ch == '-' {
            if !prev_space {
                out.push(' ');
                prev_space = true;
            }
        } else {
            out.push(ch);
            prev_space = false;
        }
    }
    out
}

fn get_text_match_tier(value: Option<&str>, normalized_query: &str) -> u8 {
    let Some(v) = value else {
        return 4;
    };
    if v.is_empty() {
        return 4;
    }
    let norm = normalize_text(v);
    if norm == normalized_query {
        return 0;
    }
    if norm.starts_with(normalized_query) {
        return 1;
    }
    if norm
        .split_whitespace()
        .any(|word| word.starts_with(normalized_query))
    {
        return 2;
    }
    if norm.contains(normalized_query) {
        return 3;
    }
    4
}

pub fn get_search_match_tier(item: &CatalogItem, raw_query: &str) -> u8 {
    let q = normalize_text(raw_query);
    let q = q.trim();
    if q.is_empty() {
        return 0;
    }
    let t1 = get_text_match_tier(Some(&item.name), q);
    let t2 = get_text_match_tier(item.localized_name.as_deref(), q);
    let t3 = get_text_match_tier(item.alias.as_deref(), q);
    t1.min(t2).min(t3)
}

fn match_catalog_item(item: &CatalogItem, raw_query: &str) -> Option<(u8, f64)> {
    let tier = get_search_match_tier(item, raw_query);
    if tier <= 3 {
        let base_score = match tier {
            0 => 10.0,
            1 => 7.0,
            2 => 5.0,
            _ => 3.0,
        };
        return Some((tier, base_score));
    }
    let f1 = crate::file_index::fuzzy_score(&item.name, raw_query);
    let f2 = item
        .localized_name
        .as_deref()
        .map(|s| crate::file_index::fuzzy_score(s, raw_query))
        .unwrap_or(0.0);
    let f3 = item
        .alias
        .as_deref()
        .map(|s| crate::file_index::fuzzy_score(s, raw_query))
        .unwrap_or(0.0);
    let best = f1.max(f2).max(f3);
    if best > 0.35 {
        Some((4, best))
    } else {
        None
    }
}

pub fn get_ranking_band(item_type: &str, match_tier: u8) -> u8 {
    let is_file_or_bookmark = item_type == "FILE" || item_type == "BOOKMARK";
    if is_file_or_bookmark {
        if match_tier <= 2 {
            1
        } else {
            3
        }
    } else if match_tier <= 2 {
        0
    } else {
        2
    }
}

pub fn get_item_source_priority(item_type: &str) -> u8 {
    match item_type {
        "APPLICATION" => 0,
        "FILE" => 2,
        _ => 1,
    }
}

pub fn compare_unified_items(
    left: &CatalogItem,
    right: &CatalogItem,
    query: &str,
    frequencies: &HashMap<String, i64>,
    timestamps: &HashMap<String, i64>,
) -> Ordering {
    let left_tier = if query.trim().is_empty() {
        0
    } else {
        left.match_tier
    };
    let right_tier = if query.trim().is_empty() {
        0
    } else {
        right.match_tier
    };

    let band_diff =
        get_ranking_band(&left.item_type, left_tier).cmp(&get_ranking_band(&right.item_type, right_tier));
    if band_diff != Ordering::Equal {
        return band_diff;
    }

    let tier_diff = left_tier.cmp(&right_tier);
    if tier_diff != Ordering::Equal {
        return tier_diff;
    }

    let left_count = frequencies
        .get(&left.id)
        .or_else(|| frequencies.get(&left.name))
        .copied()
        .unwrap_or(0);
    let right_count = frequencies
        .get(&right.id)
        .or_else(|| frequencies.get(&right.name))
        .copied()
        .unwrap_or(0);

    let left_selected = left_count > 0;
    let right_selected = right_count > 0;
    if left_selected != right_selected {
        return if left_selected {
            Ordering::Less
        } else {
            Ordering::Greater
        };
    }

    let left_is_file = left.item_type == "FILE";
    let right_is_file = right.item_type == "FILE";
    if left_is_file == right_is_file {
        let score_diff = right
            .score
            .partial_cmp(&left.score)
            .unwrap_or(Ordering::Equal);
        if score_diff != Ordering::Equal {
            return score_diff;
        }
    } else {
        let prio_diff =
            get_item_source_priority(&left.item_type).cmp(&get_item_source_priority(&right.item_type));
        if prio_diff != Ordering::Equal {
            return prio_diff;
        }
    }

    let left_ts = timestamps.get(&left.id).copied().unwrap_or(0);
    let right_ts = timestamps.get(&right.id).copied().unwrap_or(0);
    let ts_diff = right_ts.cmp(&left_ts);
    if ts_diff != Ordering::Equal {
        return ts_diff;
    }

    let count_diff = right_count.cmp(&left_count);
    if count_diff != Ordering::Equal {
        return count_diff;
    }

    left.name.to_lowercase().cmp(&right.name.to_lowercase())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mk(id: &str, name: &str, item_type: &str, alias: Option<&str>) -> CatalogItem {
        CatalogItem {
            id: id.into(),
            item_type: item_type.into(),
            name: name.into(),
            localized_name: None,
            alias: alias.map(|s| s.into()),
            sub_name: None,
            icon: None,
            icon_name: None,
            color: None,
            url: None,
            text: None,
            prevent_close: None,
            is_applescript: None,
            is_running: None,
            is_folder: None,
            bookmark_folder: None,
            favicon_fallback: None,
            display_path: None,
            score: 1.0,
            match_tier: 0,
        }
    }

    #[test]
    fn test_apps_and_settings_beat_files_for_be_settings_exit() {
        let engine = SearchEngine::new();
        engine.set_catalog(vec![
            mk("app_beam", "Beam", "APPLICATION", Some("b")),
            mk("settings", "Beam Settings", "CONFIGURATION", Some("preferences")),
            mk("sys_settings", "System Settings", "PREFERENCE_PANE", None),
            mk("quit_beam", "Quit/Exit Beam", "CONFIGURATION", Some("exit")),
        ]);

        let disabled = HashSet::new();
        let freq = HashMap::new();
        let ts = HashMap::new();

        let be_results = engine.search("be", "all", &disabled, &freq, &ts, None, "alex", 50);
        assert_eq!(be_results[0].id, "app_beam");
        assert_eq!(be_results[1].id, "settings");

        // Compare directly against exact folder "be"
        let mut folder_be = mk("/Users/alex/be", "be", "FILE", None);
        folder_be.match_tier = get_search_match_tier(&folder_be, "be");
        let mut beam_item = be_results[0].clone();
        beam_item.match_tier = get_search_match_tier(&beam_item, "be");
        assert_eq!(
            compare_unified_items(&beam_item, &folder_be, "be", &freq, &ts),
            Ordering::Less
        );

        let exit_results = engine.search("exit", "all", &disabled, &freq, &ts, None, "alex", 50);
        assert_eq!(exit_results[0].id, "quit_beam");
    }
}
