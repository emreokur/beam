use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashSet;
use std::fs;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedBookmark {
    pub id: String,
    pub title: String,
    pub url: String,
    pub browser: String,
    pub bookmark_folder: Option<String>,
}

pub fn parse_chromium_bookmarks(home_dir: &str) -> Vec<ParsedBookmark> {
    let sources = [
        (
            "brave",
            "Library/Application Support/BraveSoftware/Brave-Browser/Default/Bookmarks",
        ),
        (
            "chrome",
            "Library/Application Support/Google/Chrome/Default/Bookmarks",
        ),
        (
            "vivaldi",
            "Library/Application Support/Vivaldi/Default/Bookmarks",
        ),
        (
            "edge",
            "Library/Application Support/Microsoft Edge/Default/Bookmarks",
        ),
    ];

    let mut out = Vec::new();
    let mut seen_ids = HashSet::new();

    for (browser, rel_path) in sources {
        let full_path = Path::new(home_dir).join(rel_path);
        let Ok(raw) = fs::read_to_string(&full_path) else {
            continue;
        };
        let Ok(json) = serde_json::from_str::<Value>(&raw) else {
            continue;
        };
        let Some(roots) = json.get("roots").and_then(|r| r.as_object()) else {
            continue;
        };

        let mut collected = Vec::new();
        for root_val in roots.values() {
            if let Some(children) = root_val.get("children").and_then(|c| c.as_array()) {
                traverse(&mut collected, children, None);
            }
        }

        for (idx, (title, url, folder)) in collected.into_iter().enumerate() {
            let id = format!("{title}_{browser}_{idx}");
            if seen_ids.insert(id.clone()) {
                out.push(ParsedBookmark {
                    id,
                    title,
                    url,
                    browser: browser.to_string(),
                    bookmark_folder: folder,
                });
            }
        }
    }

    out
}

fn traverse(
    out: &mut Vec<(String, String, Option<String>)>,
    nodes: &[Value],
    folder: Option<String>,
) {
    for node in nodes {
        let node_type = node.get("type").and_then(|t| t.as_str()).unwrap_or("");
        let name = node
            .get("name")
            .and_then(|n| n.as_str())
            .unwrap_or("")
            .to_string();
        if node_type == "folder" {
            if let Some(children) = node.get("children").and_then(|c| c.as_array()) {
                traverse(out, children, Some(name));
            }
        } else if node_type == "url" {
            if let Some(url) = node.get("url").and_then(|u| u.as_str()) {
                out.push((name, url.to_string(), folder.clone()));
            }
        }
    }
}
