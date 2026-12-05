pub mod bookmarks;
pub mod clipboard;
pub mod config;
pub mod emoji;
pub mod evaluator;
pub mod file_index;
pub mod processes;
pub mod search;

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::{OnceLock, RwLock};

use config::{BeamConfig, BeamRuntimeState};
use file_index::FileIndex;
use search::{CatalogItem, SearchEngine};

struct CoreContext {
    username: String,
    home_dir: String,
    file_index: FileIndex,
    search_engine: SearchEngine,
}

static CONTEXT: OnceLock<RwLock<CoreContext>> = OnceLock::new();

fn c_str_to_string(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn beam_core_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn beam_core_init(
    username: *const c_char,
    home_dir: *const c_char,
    db_path: *const c_char,
) -> bool {
    let username = c_str_to_string(username);
    let home_dir = c_str_to_string(home_dir);
    let db_path = c_str_to_string(db_path);

    let Ok(file_index) = FileIndex::new(&db_path) else {
        return false;
    };
    let ctx = CoreContext {
        username,
        home_dir,
        file_index,
        search_engine: SearchEngine::new(),
    };

    if let Some(existing) = CONTEXT.get() {
        if let Ok(mut guard) = existing.write() {
            *guard = ctx;
        }
        return true;
    }

    let _ = CONTEXT.set(RwLock::new(ctx));
    true
}

#[no_mangle]
pub extern "C" fn beam_core_load_full_state() -> *mut c_char {
    let Some(lock) = CONTEXT.get() else {
        return to_c_string("{}".into());
    };
    let home_dir = lock.read().unwrap().home_dir.clone();
    let full = config::load_full_state(&home_dir);
    to_c_string(serde_json::to_string(&full).unwrap_or_else(|_| "{}".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_save_config(json: *const c_char) -> bool {
    let Some(lock) = CONTEXT.get() else {
        return false;
    };
    let home_dir = lock.read().unwrap().home_dir.clone();
    let raw = c_str_to_string(json);
    let Ok(cfg) = serde_json::from_str::<BeamConfig>(&raw) else {
        return false;
    };
    config::save_config(&home_dir, &cfg)
}

#[no_mangle]
pub extern "C" fn beam_core_save_state(json: *const c_char) -> bool {
    let Some(lock) = CONTEXT.get() else {
        return false;
    };
    let home_dir = lock.read().unwrap().home_dir.clone();
    let raw = c_str_to_string(json);
    let Ok(st) = serde_json::from_str::<BeamRuntimeState>(&raw) else {
        return false;
    };
    config::save_state(&home_dir, &st)
}

#[no_mangle]
pub extern "C" fn beam_core_set_catalog(json: *const c_char) -> bool {
    let Some(lock) = CONTEXT.get() else {
        return false;
    };
    let raw = c_str_to_string(json);
    let Ok(items) = serde_json::from_str::<Vec<CatalogItem>>(&raw) else {
        return false;
    };
    lock.read().unwrap().search_engine.set_catalog(items);
    true
}

#[no_mangle]
pub extern "C" fn beam_core_search_unified(
    query: *const c_char,
    filter: *const c_char,
    disabled_ids_json: *const c_char,
    frequencies_json: *const c_char,
    timestamps_json: *const c_char,
    limit: i32,
) -> *mut c_char {
    let Some(lock) = CONTEXT.get() else {
        return to_c_string("[]".into());
    };
    let guard = lock.read().unwrap();
    let q = c_str_to_string(query);
    let flt = c_str_to_string(filter);
    let disabled: HashSet<String> =
        serde_json::from_str::<Vec<String>>(&c_str_to_string(disabled_ids_json))
            .unwrap_or_default()
            .into_iter()
            .collect();
    let freq: HashMap<String, i64> =
        serde_json::from_str(&c_str_to_string(frequencies_json)).unwrap_or_default();
    let ts: HashMap<String, i64> =
        serde_json::from_str(&c_str_to_string(timestamps_json)).unwrap_or_default();

    let results = guard.search_engine.search(
        &q,
        &flt,
        &disabled,
        &freq,
        &ts,
        Some(&guard.file_index),
        &guard.username,
        limit.max(1) as usize,
    );
    to_c_string(serde_json::to_string(&results).unwrap_or_else(|_| "[]".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_recent_files(limit: i32) -> *mut c_char {
    let Some(lock) = CONTEXT.get() else {
        return to_c_string("[]".into());
    };
    let guard = lock.read().unwrap();
    let items = guard.search_engine.search(
        "",
        "files",
        &HashSet::new(),
        &HashMap::new(),
        &HashMap::new(),
        Some(&guard.file_index),
        &guard.username,
        limit.max(1) as usize,
    );
    to_c_string(serde_json::to_string(&items).unwrap_or_else(|_| "[]".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_index_paths(paths_json: *const c_char) {
    let Some(lock) = CONTEXT.get() else {
        return;
    };
    let paths: Vec<String> =
        serde_json::from_str(&c_str_to_string(paths_json)).unwrap_or_default();
    lock.read().unwrap().file_index.index_paths(&paths);
}

#[no_mangle]
pub extern "C" fn beam_core_get_indexing_progress() -> *mut c_char {
    let Some(lock) = CONTEXT.get() else {
        return to_c_string("{}".into());
    };
    let progress = lock.read().unwrap().file_index.progress();
    to_c_string(serde_json::to_string(&progress).unwrap_or_else(|_| "{}".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_remove_indexed_path(path: *const c_char) {
    let Some(lock) = CONTEXT.get() else {
        return;
    };
    let p = c_str_to_string(path);
    lock.read().unwrap().file_index.remove_indexed_path(&p);
}

#[no_mangle]
pub extern "C" fn beam_core_clear_index() {
    let Some(lock) = CONTEXT.get() else {
        return;
    };
    lock.read().unwrap().file_index.clear_index();
}

#[no_mangle]
pub extern "C" fn beam_core_upsert_file(
    path: *const c_char,
    name: *const c_char,
    is_folder: bool,
    parent_path: *const c_char,
) {
    let Some(lock) = CONTEXT.get() else {
        return;
    };
    lock.read().unwrap().file_index.upsert_file(
        &c_str_to_string(path),
        &c_str_to_string(name),
        is_folder,
        &c_str_to_string(parent_path),
    );
}

#[no_mangle]
pub extern "C" fn beam_core_remove_file(path: *const c_char) {
    let Some(lock) = CONTEXT.get() else {
        return;
    };
    lock.read()
        .unwrap()
        .file_index
        .remove_file(&c_str_to_string(path));
}

#[no_mangle]
pub extern "C" fn beam_core_has_indexed_content() -> bool {
    let Some(lock) = CONTEXT.get() else {
        return false;
    };
    lock.read().unwrap().file_index.has_indexed_content()
}

#[no_mangle]
pub extern "C" fn beam_core_evaluate_query(query: *const c_char) -> *mut c_char {
    let q = c_str_to_string(query);
    if let Some(res) = evaluator::evaluate_query(&q) {
        return to_c_string(serde_json::to_string(&res).unwrap_or_else(|_| "null".into()));
    }
    to_c_string("null".into())
}

#[no_mangle]
pub extern "C" fn beam_core_parse_chromium_bookmarks(home_dir: *const c_char) -> *mut c_char {
    let dir = c_str_to_string(home_dir);
    let parsed = bookmarks::parse_chromium_bookmarks(&dir);
    to_c_string(serde_json::to_string(&parsed).unwrap_or_else(|_| "[]".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_search_clipboard(
    items_json: *const c_char,
    query: *const c_char,
) -> *mut c_char {
    let items: Vec<clipboard::ClipboardItem> =
        serde_json::from_str(&c_str_to_string(items_json)).unwrap_or_default();
    let q = c_str_to_string(query);
    let res = clipboard::search_clipboard(&items, &q);
    to_c_string(serde_json::to_string(&res).unwrap_or_else(|_| "[]".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_search_emojis(
    query: *const c_char,
    skin_tone: *const c_char,
    macos_version: *const c_char,
    favorites_json: *const c_char,
) -> *mut c_char {
    let q = c_str_to_string(query);
    let tone = c_str_to_string(skin_tone);
    let ver = c_str_to_string(macos_version);
    let favs: HashMap<String, i64> =
        serde_json::from_str(&c_str_to_string(favorites_json)).unwrap_or_default();
    let resp = emoji::search_emojis(&q, &tone, &ver, &favs);
    to_c_string(serde_json::to_string(&resp).unwrap_or_else(|_| "{}".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_get_languages() -> *mut c_char {
    to_c_string(emoji::get_languages_json().to_string())
}

#[no_mangle]
pub extern "C" fn beam_core_parse_processes(
    ps_output: *const c_char,
    query: *const c_char,
) -> *mut c_char {
    let output = c_str_to_string(ps_output);
    let q = c_str_to_string(query);
    let list = processes::parse_processes(&output, &q);
    to_c_string(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()))
}

#[no_mangle]
pub extern "C" fn beam_core_generate_uuid() -> *mut c_char {
    to_c_string(uuid::Uuid::new_v4().to_string())
}

#[no_mangle]
pub extern "C" fn beam_core_generate_nanoid() -> *mut c_char {
    to_c_string(nanoid::nanoid!())
}

#[no_mangle]
pub extern "C" fn beam_core_generate_lorem() -> *mut c_char {
    to_c_string("Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat. Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur.".into())
}

#[no_mangle]
pub extern "C" fn beam_core_format_json(input: *const c_char) -> *mut c_char {
    let raw = c_str_to_string(input);
    match serde_json::from_str::<serde_json::Value>(&raw) {
        Ok(val) => to_c_string(serde_json::to_string_pretty(&val).unwrap_or(raw)),
        Err(_) => to_c_string(String::new()),
    }
}
