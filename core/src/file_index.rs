use rusqlite::{params, Connection, OpenFlags};
use serde::Serialize;
use std::collections::{HashSet, VecDeque};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;
use std::time::{Duration, Instant};

const SKIPPED_DIR_NAMES: &[&str] = &[
    "node_modules",
    "Pods",
    "DerivedData",
    ".build",
    ".next",
    ".nuxt",
    "target",
    "__pycache__",
    ".venv",
    "venv",
    "dist",
    "build",
    ".cache",
    "_locales",
];

const SKIPPED_BUNDLE_EXTENSIONS: &[&str] = &[
    "app",
    "framework",
    "xcarchive",
    "xcodeproj",
    "xcworkspace",
    "bundle",
    "kext",
    "plugin",
    "appex",
    "photoslibrary",
    "musiclibrary",
    "tvlibrary",
    "playground",
    "rtfd",
    "pages",
    "numbers",
    "key",
];

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IndexedFile {
    pub path: String,
    pub name: String,
    pub is_folder: bool,
    pub score: f64,
}

#[derive(Debug, Clone, Serialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct IndexingProgress {
    pub is_indexing: bool,
    pub current_folder: String,
    pub completed_folders: usize,
    pub total_folders: usize,
    pub indexed_files: usize,
    pub progress: f64,
}

pub struct FileIndex {
    db_path: PathBuf,
    write_lock: Mutex<()>,
    generation: AtomicU64,
    progress: Mutex<IndexingProgress>,
}

impl FileIndex {
    pub fn new(db_path: impl AsRef<Path>) -> rusqlite::Result<Self> {
        let db_path = db_path.as_ref().to_path_buf();
        if let Some(parent) = db_path.parent() {
            let _ = fs::create_dir_all(parent);
        }

        let conn = Self::open_write_conn(&db_path)?;
        conn.execute_batch(
            "
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;

            CREATE TABLE IF NOT EXISTS files (
              path TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              is_folder INTEGER NOT NULL,
              parent_path TEXT,
              indexed_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );

            CREATE INDEX IF NOT EXISTS idx_name ON files(name);
            CREATE INDEX IF NOT EXISTS idx_name_nocase ON files(name COLLATE NOCASE);
            CREATE INDEX IF NOT EXISTS idx_parent ON files(parent_path);
            CREATE INDEX IF NOT EXISTS idx_indexed_at ON files(indexed_at DESC);
            ",
        )?;

        Ok(Self {
            db_path,
            write_lock: Mutex::new(()),
            generation: AtomicU64::new(0),
            progress: Mutex::new(IndexingProgress::default()),
        })
    }

    fn open_write_conn(path: &Path) -> rusqlite::Result<Connection> {
        let conn = Connection::open(path)?;
        conn.busy_timeout(Duration::from_millis(2000))?;
        Ok(conn)
    }

    fn open_read_conn(&self) -> rusqlite::Result<Connection> {
        let conn = Connection::open_with_flags(
            &self.db_path,
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )?;
        conn.busy_timeout(Duration::from_millis(500))?;
        Ok(conn)
    }

    pub fn progress(&self) -> IndexingProgress {
        self.progress.lock().unwrap().clone()
    }

    fn set_progress(&self, p: IndexingProgress) {
        *self.progress.lock().unwrap() = p;
    }

    pub fn has_indexed_content(&self) -> bool {
        let Ok(conn) = self.open_read_conn() else {
            return false;
        };
        conn.query_row("SELECT 1 FROM files LIMIT 1;", [], |_| Ok(true))
            .unwrap_or(false)
    }

    pub fn clear_index(&self) {
        self.generation.fetch_add(1, Ordering::SeqCst);
        let _guard = self.write_lock.lock().unwrap();
        if let Ok(conn) = Self::open_write_conn(&self.db_path) {
            let _ = conn.execute("DELETE FROM files;", []);
        }
        self.set_progress(IndexingProgress::default());
    }

    pub fn remove_indexed_path(&self, base_path: &str) {
        let normalized = base_path.trim_end_matches('/');
        let child_pattern = format!("{}/%", escape_like(normalized));
        let _guard = self.write_lock.lock().unwrap();
        if let Ok(conn) = Self::open_write_conn(&self.db_path) {
            let _ = conn.execute(
                "DELETE FROM files WHERE path = ?1 OR path LIKE ?2 ESCAPE '\\';",
                params![normalized, child_pattern],
            );
        }
    }

    pub fn upsert_file(&self, path: &str, name: &str, is_folder: bool, parent_path: &str) {
        let _guard = self.write_lock.lock().unwrap();
        if let Ok(conn) = Self::open_write_conn(&self.db_path) {
            let _ = conn.execute(
                "INSERT OR REPLACE INTO files (path, name, is_folder, parent_path, indexed_at)
                 VALUES (?1, ?2, ?3, ?4, CURRENT_TIMESTAMP);",
                params![path, name, if is_folder { 1 } else { 0 }, parent_path],
            );
        }
    }

    pub fn remove_file(&self, path: &str) {
        let _guard = self.write_lock.lock().unwrap();
        if let Ok(conn) = Self::open_write_conn(&self.db_path) {
            let _ = conn.execute("DELETE FROM files WHERE path = ?1;", params![path]);
        }
    }

    pub fn index_paths(&self, paths: &[String]) {
        let gen = self.generation.load(Ordering::SeqCst);
        let _guard = self.write_lock.lock().unwrap();
        let Ok(mut conn) = Self::open_write_conn(&self.db_path) else {
            return;
        };

        let total_folders = paths.len();
        let mut completed_folders = 0usize;
        let mut indexed_files = 0usize;
        let mut last_emit;

        self.set_progress(IndexingProgress {
            is_indexing: total_folders > 0,
            current_folder: paths.first().cloned().unwrap_or_default(),
            completed_folders: 0,
            total_folders,
            indexed_files: 0,
            progress: 0.0,
        });

        for folder in paths {
            if self.generation.load(Ordering::SeqCst) != gen {
                break;
            }

            self.set_progress(IndexingProgress {
                is_indexing: true,
                current_folder: folder.clone(),
                completed_folders,
                total_folders,
                indexed_files,
                progress: completed_folders as f64 / (total_folders.max(1) as f64),
            });
            last_emit = Instant::now();

            self.index_single_folder(
                &mut conn,
                folder,
                gen,
                completed_folders,
                total_folders,
                &mut indexed_files,
                &mut last_emit,
            );

            completed_folders += 1;
        }

        self.set_progress(IndexingProgress {
            is_indexing: false,
            current_folder: String::new(),
            completed_folders: total_folders,
            total_folders,
            indexed_files,
            progress: 1.0,
        });
    }

    fn index_single_folder(
        &self,
        conn: &mut Connection,
        root_path: &str,
        gen: u64,
        completed_folders: usize,
        total_folders: usize,
        indexed_files: &mut usize,
        last_emit: &mut Instant,
    ) {
        let mut pending_dirs = VecDeque::new();
        pending_dirs.push_back(PathBuf::from(root_path));
        let mut scanned_dirs = 0usize;
        let mut batch_count = 0usize;

        let Ok(mut tx) = conn.transaction() else {
            return;
        };

        while let Some(current_dir) = pending_dirs.pop_front() {
            if self.generation.load(Ordering::SeqCst) != gen {
                break;
            }
            scanned_dirs += 1;

            let Ok(entries) = fs::read_dir(&current_dir) else {
                continue;
            };
            let current_dir_str = current_dir.to_string_lossy().to_string();

            {
                let Ok(mut stmt) = tx.prepare_cached(
                    "INSERT OR REPLACE INTO files (path, name, is_folder, parent_path, indexed_at)
                     VALUES (?1, ?2, ?3, ?4, CURRENT_TIMESTAMP);",
                ) else {
                    continue;
                };

                for entry in entries.flatten() {
                    if self.generation.load(Ordering::SeqCst) != gen {
                        break;
                    }

                    let file_name = entry.file_name();
                    let name_str = file_name.to_string_lossy();
                    if name_str.starts_with('.') {
                        continue;
                    }

                    let full_path = entry.path();
                    let Ok(meta) = fs::symlink_metadata(&full_path) else {
                        continue;
                    };
                    let is_symlink = meta.file_type().is_symlink();
                    let is_dir = meta.is_dir();

                    let full_path_str = full_path.to_string_lossy();
                    let _ = stmt.execute(params![
                        full_path_str.as_ref(),
                        name_str.as_ref(),
                        if is_dir { 1 } else { 0 },
                        current_dir_str.as_str(),
                    ]);

                    *indexed_files += 1;
                    batch_count += 1;

                    if is_dir && !is_symlink && should_descend(&name_str, &full_path) {
                        pending_dirs.push_back(full_path);
                    }
                }
            }

            if batch_count >= 500 {
                let _ = tx.commit();
                tx = match conn.transaction() {
                    Ok(t) => t,
                    Err(_) => return,
                };
                batch_count = 0;
            }

            if last_emit.elapsed() >= Duration::from_millis(80) {
                *last_emit = Instant::now();
                let folder_progress = (scanned_dirs as f64
                    / (scanned_dirs + pending_dirs.len()).max(1) as f64)
                    .min(0.95);
                let overall =
                    (completed_folders as f64 + folder_progress) / (total_folders.max(1) as f64);
                self.set_progress(IndexingProgress {
                    is_indexing: true,
                    current_folder: root_path.to_string(),
                    completed_folders,
                    total_folders,
                    indexed_files: *indexed_files,
                    progress: overall,
                });
            }
        }

        let _ = tx.commit();
    }

    pub fn search_files(&self, query: &str, limit: usize) -> Vec<IndexedFile> {
        let trimmed = query.trim();
        if trimmed.is_empty() || limit == 0 {
            return Vec::new();
        }

        let Ok(conn) = self.open_read_conn() else {
            return Vec::new();
        };

        let escaped = escape_like(trimmed);
        let substring_pattern = format!("%{escaped}%");
        let prefix_pattern = format!("{escaped}%");
        let lower_query = trimmed.to_lowercase();

        let mut candidates = Vec::new();
        let mut seen = HashSet::new();

        if let Ok(mut stmt) = conn.prepare(
            "SELECT path, name, is_folder FROM files
             WHERE name LIKE ?1 ESCAPE '\\' COLLATE NOCASE
             ORDER BY CASE WHEN name LIKE ?2 ESCAPE '\\' COLLATE NOCASE THEN 0 ELSE 1 END, LENGTH(name) ASC
             LIMIT 500;",
        ) {
            if let Ok(rows) = stmt.query_map(params![substring_pattern, prefix_pattern], |row| {
                Ok(IndexedFile {
                    path: row.get(0)?,
                    name: row.get(1)?,
                    is_folder: row.get::<_, i32>(2)? != 0,
                    score: 0.0,
                })
            }) {
                for row in rows.flatten() {
                    if seen.insert(row.path.clone()) {
                        candidates.push(row);
                    }
                }
            }
        }

        if candidates.len() < 40 && trimmed.chars().count() >= 2 {
            let mut fuzzy_pattern = String::from("%");
            for ch in trimmed.chars().take(12) {
                fuzzy_pattern.push_str(&escape_like(&ch.to_string()));
                fuzzy_pattern.push('%');
            }
            if let Ok(mut stmt) = conn.prepare(
                "SELECT path, name, is_folder FROM files
                 WHERE name LIKE ?1 ESCAPE '\\' COLLATE NOCASE
                 LIMIT 300;",
            ) {
                if let Ok(rows) = stmt.query_map(params![fuzzy_pattern], |row| {
                    Ok(IndexedFile {
                        path: row.get(0)?,
                        name: row.get(1)?,
                        is_folder: row.get::<_, i32>(2)? != 0,
                        score: 0.0,
                    })
                }) {
                    for row in rows.flatten() {
                        if seen.insert(row.path.clone()) {
                            candidates.push(row);
                        }
                    }
                }
            }
        }

        let mut scored: Vec<IndexedFile> = candidates
            .into_iter()
            .filter_map(|mut file| {
                let mut score = fuzzy_score(&file.name, trimmed);
                if file.name.to_lowercase().contains(&lower_query) {
                    score = score.max(0.35);
                }
                if score > 0.3 {
                    file.score = score;
                    Some(file)
                } else {
                    None
                }
            })
            .collect();

        scored.sort_by(|a, b| {
            b.score
                .partial_cmp(&a.score)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then_with(|| a.name.len().cmp(&b.name.len()))
                .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
        });
        scored.truncate(limit);
        scored
    }

    pub fn recent_files(&self, limit: usize) -> Vec<IndexedFile> {
        let Ok(conn) = self.open_read_conn() else {
            return Vec::new();
        };
        let mut results = Vec::new();
        if let Ok(mut stmt) = conn.prepare(
            "SELECT path, name, is_folder FROM files ORDER BY indexed_at DESC LIMIT ?1;",
        ) {
            if let Ok(rows) = stmt.query_map(params![limit as i64], |row| {
                Ok(IndexedFile {
                    path: row.get(0)?,
                    name: row.get(1)?,
                    is_folder: row.get::<_, i32>(2)? != 0,
                    score: 1.0,
                })
            }) {
                for row in rows.flatten() {
                    results.push(row);
                }
            }
        }
        results
    }
}

fn should_descend(name: &str, path: &Path) -> bool {
    if SKIPPED_DIR_NAMES.contains(&name) {
        return false;
    }
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        let lower_ext = ext.to_lowercase();
        if SKIPPED_BUNDLE_EXTENSIONS.contains(&lower_ext.as_str()) {
            return false;
        }
    }
    true
}

pub fn escape_like(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for ch in value.chars() {
        match ch {
            '\\' | '%' | '_' => {
                out.push('\\');
                out.push(ch);
            }
            _ => out.push(ch),
        }
    }
    out
}

/// Fast string similarity score in [0.0, 1.0] inspired by LiquidMetal / NSString+Score.
pub fn fuzzy_score(candidate: &str, query: &str) -> f64 {
    let cand_chars: Vec<char> = candidate.chars().collect();
    let query_chars: Vec<char> = query.chars().collect();
    if query_chars.is_empty() {
        return 1.0;
    }
    if cand_chars.is_empty() || query_chars.len() > cand_chars.len() {
        return 0.0;
    }

    let cand_lower: Vec<char> = candidate.to_lowercase().chars().collect();
    let query_lower: Vec<char> = query.to_lowercase().chars().collect();
    if cand_lower == query_lower {
        return 1.0;
    }

    let mut total_score = 0.0f64;
    let mut start_at = 0usize;
    let mut first_match = true;

    for (q_idx, &q_ch) in query_lower.iter().enumerate() {
        let Some(rel_idx) = cand_lower[start_at..].iter().position(|&c| c == q_ch) else {
            return 0.0;
        };
        let idx = start_at + rel_idx;
        let mut char_score = 0.1f64;

        if cand_chars[idx] == query_chars[q_idx] {
            char_score += 0.1;
        }

        if idx == 0 {
            char_score += 0.6;
            if first_match {
                total_score += 0.1;
            }
        } else if idx == start_at && !first_match {
            char_score += 0.5;
        } else {
            let prev = cand_chars[idx - 1];
            if prev == ' ' || prev == '-' || prev == '_' || prev == '.' || prev == '/' {
                char_score += 0.8;
            } else if cand_chars[idx].is_uppercase() && prev.is_lowercase() {
                char_score += 0.7;
            }
        }

        first_match = false;
        total_score += char_score;
        start_at = idx + 1;
    }

    let len_factor = query_chars.len() as f64 / cand_chars.len() as f64;
    let avg_score = total_score / query_chars.len() as f64;
    ((avg_score * (0.5 + 0.5 * len_factor))).min(0.99)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn test_index_and_search_skips_locales_and_node_modules() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let root = std::env::temp_dir().join(format!("beam_idx_test_{nanos}"));
        let docs = root.join("Docs");
        let nm = docs.join("node_modules").join("pkg");
        let locales = docs.join("uBlock").join("_locales").join("be");
        fs::create_dir_all(&nm).unwrap();
        fs::create_dir_all(&locales).unwrap();
        fs::write(docs.join("QuarterlyReport.pdf"), b"pdf").unwrap();
        fs::write(nm.join("index.js"), b"js").unwrap();
        fs::write(locales.join("messages.json"), b"{}").unwrap();

        let db_path = root.join("filesearch.db");
        let idx = FileIndex::new(&db_path).unwrap();
        idx.index_paths(&[docs.to_string_lossy().to_string()]);

        assert!(idx.has_indexed_content());
        let found = idx.search_files("Quarterly", 20);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].name, "QuarterlyReport.pdf");

        // Ensure node_modules internals & _locales internals were not indexed
        assert!(idx.search_files("messages.json", 20).is_empty());
        assert!(idx.search_files("index.js", 20).is_empty());

        let _ = fs::remove_dir_all(&root);
    }
}
