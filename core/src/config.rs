use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

pub const PORTABLE_KEYS: &[&str] = &[
    "firstTranslationLanguage",
    "secondTranslationLanguage",
    "thirdTranslationLanguage",
    "globalShortcut",
    "showWindowOn",
    "calendarEnabled",
    "showAllDayEvents",
    "launchAtLogin",
    "mediaKeyForwardingEnabled",
    "showUpcomingEvent",
    "scratchPadColor",
    "searchFolders",
    "searchEngine",
    "emojiSkinTone",
    "customSearchUrl",
    "shortcuts",
    "showInAppBrowserBookMarks",
    "hasDismissedGettingStarted",
    "hyperKeyEnabled",
    "customItems",
    "disabledItemIds",
];

pub const RUNTIME_CONFIG_KEYS: &[&str] = &[
    "frequencies",
    "selectionTimestamps",
    "history",
    "note",
    "onboardingStep",
    "apps",
];

pub const PERSISTED_STORE_KEYS: &[&str] = &["calendar", "clipboard", "emoji"];

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CustomItem {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub color: Option<String>,
    #[serde(default)]
    pub text: Option<String>,
    #[serde(default)]
    pub is_applescript: Option<bool>,
    #[serde(default, rename = "type")]
    pub item_type: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CachedApp {
    pub name: String,
    #[serde(default)]
    pub localized_name: String,
    pub url: String,
    #[serde(default)]
    pub is_running: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CalendarPersistedState {
    #[serde(default)]
    pub selected_calendar_ids: Vec<String>,
    #[serde(default)]
    pub has_initialized_selection: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ClipboardPersistedState {
    #[serde(default)]
    pub save_history: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct EmojiPersistedState {
    #[serde(default)]
    pub frequently_used_emojis: HashMap<String, i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BeamConfig {
    #[serde(default = "default_first_lang")]
    pub first_translation_language: String,
    #[serde(default = "default_second_lang")]
    pub second_translation_language: String,
    #[serde(default)]
    pub third_translation_language: Option<String>,
    #[serde(default = "default_global_shortcut")]
    pub global_shortcut: String,
    #[serde(default = "default_show_window_on")]
    pub show_window_on: String,
    #[serde(default = "default_true")]
    pub calendar_enabled: bool,
    #[serde(default = "default_true")]
    pub show_all_day_events: bool,
    #[serde(default = "default_true")]
    pub launch_at_login: bool,
    #[serde(default = "default_true")]
    pub media_key_forwarding_enabled: bool,
    #[serde(default = "default_true")]
    pub show_upcoming_event: bool,
    #[serde(default = "default_scratchpad_color")]
    pub scratch_pad_color: String,
    #[serde(default)]
    pub search_folders: Vec<String>,
    #[serde(default = "default_search_engine")]
    pub search_engine: String,
    #[serde(default = "default_skin_tone")]
    pub emoji_skin_tone: String,
    #[serde(default = "default_custom_search_url")]
    pub custom_search_url: String,
    #[serde(default = "default_shortcuts")]
    pub shortcuts: HashMap<String, String>,
    #[serde(default = "default_true", rename = "showInAppBrowserBookMarks")]
    pub show_in_app_browser_bookmarks: bool,
    #[serde(default)]
    pub has_dismissed_getting_started: bool,
    #[serde(default)]
    pub hyper_key_enabled: bool,
    #[serde(default)]
    pub custom_items: Vec<CustomItem>,
    #[serde(default)]
    pub disabled_item_ids: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BeamRuntimeState {
    #[serde(default)]
    pub frequencies: HashMap<String, i64>,
    #[serde(default)]
    pub selection_timestamps: HashMap<String, i64>,
    #[serde(default)]
    pub history: Vec<String>,
    #[serde(default)]
    pub note: String,
    #[serde(default = "default_onboarding_step")]
    pub onboarding_step: String,
    #[serde(default)]
    pub apps: Vec<CachedApp>,
    #[serde(default)]
    pub calendar: Option<CalendarPersistedState>,
    #[serde(default)]
    pub clipboard: Option<ClipboardPersistedState>,
    #[serde(default)]
    pub emoji: Option<EmojiPersistedState>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FullPersistedState {
    pub config: BeamConfig,
    pub state: BeamRuntimeState,
}

fn default_first_lang() -> String {
    "en".to_string()
}
fn default_second_lang() -> String {
    "de".to_string()
}
fn default_global_shortcut() -> String {
    "option".to_string()
}
fn default_show_window_on() -> String {
    "screenWithFrontmost".to_string()
}
fn default_true() -> bool {
    true
}
fn default_scratchpad_color() -> String {
    "SYSTEM".to_string()
}
fn default_search_engine() -> String {
    "google".to_string()
}
fn default_skin_tone() -> String {
    "default".to_string()
}
fn default_custom_search_url() -> String {
    "https://google.com/search?q=%s".to_string()
}
fn default_onboarding_step() -> String {
    "v1_start".to_string()
}

pub fn default_shortcuts() -> HashMap<String, String> {
    HashMap::from([
        ("resize_fullscreen".into(), "control+option+return".into()),
        ("lock".into(), "command+option+q".into()),
        ("resize_right_half".into(), "control+option+right".into()),
        ("resize_left_half".into(), "control+option+left".into()),
        ("resize_top_half".into(), "control+option+up".into()),
        ("resize_bottom_half".into(), "control+option+down".into()),
        ("resize_top_left".into(), "control+option+u".into()),
        ("resize_top_right".into(), "control+option+i".into()),
        ("resize_bottom_left".into(), "control+option+j".into()),
        ("resize_bottom_right".into(), "control+option+k".into()),
        (
            "move_next_screen".into(),
            "control+option+command+right".into(),
        ),
        (
            "move_previous_screen".into(),
            "control+option+command+left".into(),
        ),
        ("scratchpad".into(), "command+shift+space".into()),
        ("emoji_picker".into(), "command+control+space".into()),
        ("clipboard_manager".into(), "command+option+v".into()),
    ])
}

pub fn default_search_folders(home_dir: &str) -> Vec<String> {
    let base = home_dir.trim_end_matches('/');
    vec![
        format!("{base}/Downloads"),
        format!("{base}/Documents"),
        format!("{base}/Desktop"),
        format!("{base}/Pictures"),
        format!("{base}/Movies"),
        format!("{base}/Music"),
    ]
}

impl Default for BeamConfig {
    fn default() -> Self {
        Self {
            first_translation_language: default_first_lang(),
            second_translation_language: default_second_lang(),
            third_translation_language: None,
            global_shortcut: default_global_shortcut(),
            show_window_on: default_show_window_on(),
            calendar_enabled: true,
            show_all_day_events: true,
            launch_at_login: true,
            media_key_forwarding_enabled: true,
            show_upcoming_event: true,
            scratch_pad_color: default_scratchpad_color(),
            search_folders: Vec::new(),
            search_engine: default_search_engine(),
            emoji_skin_tone: default_skin_tone(),
            custom_search_url: default_custom_search_url(),
            shortcuts: default_shortcuts(),
            show_in_app_browser_bookmarks: true,
            has_dismissed_getting_started: false,
            hyper_key_enabled: false,
            custom_items: Vec::new(),
            disabled_item_ids: Vec::new(),
        }
    }
}

impl Default for BeamRuntimeState {
    fn default() -> Self {
        Self {
            frequencies: HashMap::new(),
            selection_timestamps: HashMap::new(),
            history: Vec::new(),
            note: String::new(),
            onboarding_step: default_onboarding_step(),
            apps: Vec::new(),
            calendar: None,
            clipboard: None,
            emoji: None,
        }
    }
}

fn config_dir(home_dir: &str) -> PathBuf {
    Path::new(home_dir).join(".config").join("beam")
}

pub fn ensure_config_dirs(home_dir: &str) {
    let dir = config_dir(home_dir);
    let _ = fs::create_dir_all(dir.join("scripts"));
    let _ = fs::create_dir_all(dir.join("images_pasteboard"));
}

fn read_json_object(path: &Path) -> Map<String, Value> {
    let Ok(raw) = fs::read_to_string(path) else {
        return Map::new();
    };
    match serde_json::from_str::<Value>(&raw) {
        Ok(Value::Object(map)) => map,
        _ => Map::new(),
    }
}

fn write_json_object(path: &Path, map: &Map<String, Value>) -> bool {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let Ok(json) = serde_json::to_string_pretty(&Value::Object(map.clone())) else {
        return false;
    };
    fs::write(path, json).is_ok()
}

pub fn normalize_shortcut(shortcut: &str) -> String {
    shortcut
        .split('+')
        .map(|tok| {
            let lower = tok.trim().to_lowercase();
            match lower.as_str() {
                "cmd" | "⌘" => "command".to_string(),
                "⌥" => "option".to_string(),
                "⌃" => "control".to_string(),
                "⇧" => "shift".to_string(),
                "↩" | "\r" => "return".to_string(),
                "␣" => "space".to_string(),
                "→" | "\u{f703}" => "right".to_string(),
                "←" | "\u{f702}" => "left".to_string(),
                "↑" | "\u{f700}" => "up".to_string(),
                "↓" | "\u{f701}" => "down".to_string(),
                _ => lower,
            }
        })
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join("+")
}

pub fn load_full_state(home_dir: &str) -> FullPersistedState {
    ensure_config_dirs(home_dir);
    let dir = config_dir(home_dir);
    let config_path = dir.join("config.json");
    let state_path = dir.join("state.json");

    let mut config_map = read_json_object(&config_path);
    let mut state_map = read_json_object(&state_path);

    // Migrate legacy runtime keys from config.json -> state.json cleanly
    let mut migrated_keys = Vec::new();
    for &key in RUNTIME_CONFIG_KEYS
        .iter()
        .chain(PERSISTED_STORE_KEYS.iter())
    {
        if let Some(val) = config_map.get(key).cloned() {
            state_map.entry(key.to_string()).or_insert(val);
            migrated_keys.push(key);
        }
    }
    if !migrated_keys.is_empty() {
        for key in migrated_keys {
            config_map.remove(key);
        }
        if write_json_object(&state_path, &state_map) {
            let _ = write_json_object(&config_path, &config_map);
        }
    }

    let has_portable_data = PORTABLE_KEYS.iter().any(|k| config_map.contains_key(*k));

    let mut config: BeamConfig = serde_json::from_value(Value::Object(config_map))
        .unwrap_or_else(|_| BeamConfig::default());
    if !has_portable_data && config.search_folders.is_empty() {
        config.search_folders = default_search_folders(home_dir);
    } else if !config_path.exists() && config.search_folders.is_empty() {
        config.search_folders = default_search_folders(home_dir);
    }
    // Preserve explicit empty array if user removed all folders; only inject defaults if missing key
    let raw_config_obj = read_json_object(&config_path);
    if !raw_config_obj.contains_key("searchFolders") {
        config.search_folders = default_search_folders(home_dir);
    }

    config.shortcuts = config
        .shortcuts
        .into_iter()
        .map(|(k, v)| (k, normalize_shortcut(&v)))
        .collect();

    let mut state: BeamRuntimeState =
        serde_json::from_value(Value::Object(state_map)).unwrap_or_default();

    // Normalize frequencies > 100 matching legacy behavior
    if let Some(&max_val) = state.frequencies.values().max() {
        if max_val > 100 {
            for val in state.frequencies.values_mut() {
                *val = ((*val as f64 / max_val as f64) * 100.0).floor() as i64;
            }
        }
    }

    if has_portable_data && state.onboarding_step == "v1_start" {
        state.onboarding_step = "v1_completed".to_string();
    }

    FullPersistedState { config, state }
}

pub fn save_config(home_dir: &str, config: &BeamConfig) -> bool {
    let dir = config_dir(home_dir);
    let config_path = dir.join("config.json");
    let mut existing = read_json_object(&config_path);
    if let Ok(Value::Object(new_map)) = serde_json::to_value(config) {
        for &key in PORTABLE_KEYS {
            existing.remove(key);
            if let Some(v) = new_map.get(key) {
                existing.insert(key.to_string(), v.clone());
            }
        }
        return write_json_object(&config_path, &existing);
    }
    false
}

pub fn save_state(home_dir: &str, state: &BeamRuntimeState) -> bool {
    let dir = config_dir(home_dir);
    let state_path = dir.join("state.json");
    let mut existing = read_json_object(&state_path);
    if let Ok(Value::Object(new_map)) = serde_json::to_value(state) {
        for &key in RUNTIME_CONFIG_KEYS
            .iter()
            .chain(PERSISTED_STORE_KEYS.iter())
        {
            existing.remove(key);
            if let Some(v) = new_map.get(key) {
                if !v.is_null() {
                    existing.insert(key.to_string(), v.clone());
                }
            }
        }
        return write_json_object(&state_path, &existing);
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_home(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("beam_core_test_{name}_{nanos}"));
        let _ = fs::create_dir_all(&dir);
        dir
    }

    #[test]
    fn test_config_roundtrip_and_migration() {
        let home = temp_home("cfg");
        let home_str = home.to_string_lossy().to_string();
        let beam_dir = home.join(".config").join("beam");
        fs::create_dir_all(&beam_dir).unwrap();

        // Simulate legacy config.json with runtime keys
        let legacy = serde_json::json!({
            "globalShortcut": "command",
            "searchFolders": ["/tmp/test"],
            "frequencies": { "app1": 5 },
            "note": "hello"
        });
        fs::write(
            beam_dir.join("config.json"),
            serde_json::to_string_pretty(&legacy).unwrap(),
        )
        .unwrap();

        let loaded = load_full_state(&home_str);
        assert_eq!(loaded.config.global_shortcut, "command");
        assert_eq!(loaded.config.search_folders, vec!["/tmp/test"]);
        assert_eq!(loaded.state.frequencies.get("app1"), Some(&5));
        assert_eq!(loaded.state.note, "hello");
        assert_eq!(loaded.state.onboarding_step, "v1_completed");

        let _ = fs::remove_dir_all(&home);
    }
}
