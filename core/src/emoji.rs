use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

const EMOJIS_JSON: &str = include_str!("../data/emojis.json");
const SKIN_TONES_JSON: &str = include_str!("../data/emoji_skin_tones.json");
const LANGUAGES_JSON: &str = include_str!("../data/languages.json");

#[derive(Debug, Clone, Deserialize)]
pub struct RawEmoji {
    pub emoji: String,
    pub description: String,
    #[serde(default)]
    pub category: String,
    #[serde(default)]
    pub aliases: Vec<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub macos_version: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SkinToneVariant {
    pub emoji: String,
    #[serde(default)]
    pub macos_version: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EmojiResult {
    pub emoji: String,
    pub base_emoji: String,
    pub description: String,
    pub category: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EmojiSearchResponse {
    pub favorites: Vec<EmojiResult>,
    pub emojis: Vec<EmojiResult>,
}

static EMOJI_CATALOG: OnceLock<Vec<RawEmoji>> = OnceLock::new();
static SKIN_TONE_MAP: OnceLock<HashMap<String, SkinToneVariant>> = OnceLock::new();

fn catalog() -> &'static [RawEmoji] {
    EMOJI_CATALOG.get_or_init(|| serde_json::from_str(EMOJIS_JSON).unwrap_or_default())
}

fn variants() -> &'static HashMap<String, SkinToneVariant> {
    SKIN_TONE_MAP.get_or_init(|| serde_json::from_str(SKIN_TONES_JSON).unwrap_or_default())
}

pub fn get_languages_json() -> &'static str {
    LANGUAGES_JSON
}

pub fn is_version_supported(required: Option<&str>, current: &str) -> bool {
    let Some(req) = required else {
        return true;
    };
    let cur_parts: Vec<u32> = current.split('.').filter_map(|p| p.parse().ok()).collect();
    let req_parts: Vec<u32> = req.split('.').filter_map(|p| p.parse().ok()).collect();
    let len = cur_parts.len().max(req_parts.len());
    for i in 0..len {
        let c = cur_parts.get(i).copied().unwrap_or(0);
        let r = req_parts.get(i).copied().unwrap_or(0);
        if c != r {
            return c > r;
        }
    }
    true
}

fn skin_tone_modifier(tone: &str) -> Option<&'static str> {
    match tone {
        "light" => Some("🏻"),
        "medium-light" => Some("🏼"),
        "medium" => Some("🏽"),
        "medium-dark" => Some("🏾"),
        "dark" => Some("🏿"),
        _ => None,
    }
}

pub fn apply_skin_tone(base: &str, tone: &str, macos_version: &str) -> String {
    let Some(modifier) = skin_tone_modifier(tone) else {
        return base.to_string();
    };
    let Some(variant) = variants().get(base) else {
        return base.to_string();
    };
    if !is_version_supported(variant.macos_version.as_deref(), macos_version) {
        return base.to_string();
    }
    variant.emoji.replace('🏻', modifier)
}

fn decode_cp_key(key: &str) -> Option<String> {
    if let Some(hex_list) = key.strip_prefix("cp:") {
        let mut s = String::new();
        for part in hex_list.split('-').filter(|p| !p.is_empty()) {
            let cp = u32::from_str_radix(part, 16).ok()?;
            s.push(char::from_u32(cp)?);
        }
        if s.is_empty() {
            None
        } else {
            Some(s)
        }
    } else {
        Some(key.to_string())
    }
}

pub fn search_emojis(
    query: &str,
    skin_tone: &str,
    macos_version: &str,
    favorites_freq: &HashMap<String, i64>,
) -> EmojiSearchResponse {
    let supported: Vec<&RawEmoji> = catalog()
        .iter()
        .filter(|e| is_version_supported(e.macos_version.as_deref(), macos_version))
        .collect();

    let supported_set: HashSet<&str> = supported.iter().map(|e| e.emoji.as_str()).collect();
    let trimmed = query.trim().to_lowercase();

    let favorites = if trimmed.is_empty() {
        let mut decoded_favs: Vec<(String, i64)> = favorites_freq
            .iter()
            .filter_map(|(k, &count)| {
                if count <= 0 {
                    return None;
                }
                let ch = decode_cp_key(k)?;
                if supported_set.contains(ch.as_str()) {
                    Some((ch, count))
                } else {
                    None
                }
            })
            .collect();
        decoded_favs.sort_by(|a, b| b.1.cmp(&a.1));
        decoded_favs.truncate(7);
        decoded_favs
            .into_iter()
            .map(|(base, _)| EmojiResult {
                emoji: apply_skin_tone(&base, skin_tone, macos_version),
                base_emoji: base,
                description: String::new(),
                category: String::new(),
            })
            .collect()
    } else {
        Vec::new()
    };

    let emojis: Vec<EmojiResult> = if trimmed.is_empty() {
        supported
            .into_iter()
            .map(|e| EmojiResult {
                emoji: apply_skin_tone(&e.emoji, skin_tone, macos_version),
                base_emoji: e.emoji.clone(),
                description: e.description.clone(),
                category: e.category.clone(),
            })
            .collect()
    } else {
        let mut matched: Vec<(u8, &RawEmoji)> = supported
            .into_iter()
            .filter_map(|e| {
                let desc = e.description.to_lowercase();
                if desc == trimmed || e.aliases.iter().any(|a| a.to_lowercase() == trimmed) {
                    return Some((0, e));
                }
                if desc.starts_with(&trimmed)
                    || e.aliases.iter().any(|a| a.to_lowercase().starts_with(&trimmed))
                {
                    return Some((1, e));
                }
                if desc.contains(&trimmed)
                    || e.category.to_lowercase().contains(&trimmed)
                    || e.aliases.iter().any(|a| a.to_lowercase().contains(&trimmed))
                    || e.tags.iter().any(|t| t.to_lowercase().contains(&trimmed))
                {
                    return Some((2, e));
                }
                None
            })
            .collect();
        matched.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.description.len().cmp(&b.1.description.len())));
        matched
            .into_iter()
            .map(|(_, e)| EmojiResult {
                emoji: apply_skin_tone(&e.emoji, skin_tone, macos_version),
                base_emoji: e.emoji.clone(),
                description: e.description.clone(),
                category: e.category.clone(),
            })
            .collect()
    };

    EmojiSearchResponse { favorites, emojis }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_emoji_search_and_skin_tone() {
        let resp = search_emojis("wave", "medium-dark", "26.6.2", &HashMap::new());
        assert!(!resp.emojis.is_empty());
        assert_eq!(apply_skin_tone("👋", "medium-dark", "26.6.2"), "👋🏾");
    }
}
