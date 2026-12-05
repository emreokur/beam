use serde::Serialize;
use std::cmp::Ordering;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessInfo {
    pub id: i32,
    pub pid: i32,
    pub cpu: f64,
    pub mem: i64,
    #[serde(rename = "type")]
    pub proc_type: String,
    pub path: String,
    pub process_name: String,
}

pub fn parse_processes(ps_output: &str, query: &str) -> Vec<ProcessInfo> {
    let trimmed_q = query.trim().to_lowercase();
    let mut list: Vec<ProcessInfo> = ps_output
        .lines()
        .filter_map(|line| {
            let mut parts = line.split_whitespace();
            let pid_str = parts.next()?;
            let ppid_str = parts.next()?;
            let cpu_str = parts.next()?.replace(',', ".");
            let rss_str = parts.next()?;
            let rest: Vec<&str> = parts.collect();
            if rest.is_empty() {
                return None;
            }
            let path = rest.join(" ");
            let pid: i32 = pid_str.parse().ok()?;
            let ppid: i32 = ppid_str.parse().ok()?;
            let cpu: f64 = cpu_str.parse().unwrap_or(0.0);
            let mem: i64 = rss_str.parse().unwrap_or(0);
            let process_name = path.rsplit('/').next().unwrap_or(&path).to_string();
            if process_name.is_empty() {
                return None;
            }
            let proc_type = if path.contains(".prefPane") {
                "prefPane"
            } else if path.contains(".app/") {
                "app"
            } else {
                "binary"
            }
            .to_string();

            if !trimmed_q.is_empty() && !path.to_lowercase().contains(&trimmed_q) {
                return None;
            }

            Some(ProcessInfo {
                id: pid,
                pid: ppid,
                cpu,
                mem,
                proc_type,
                path,
                process_name,
            })
        })
        .collect();

    list.sort_by(|a, b| b.cpu.partial_cmp(&a.cpu).unwrap_or(Ordering::Equal));
    list
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_processes() {
        let sample = "  PID  PPID  %CPU   RSS COMM\n  123     1  12.5 40960 /Applications/Safari.app/Contents/MacOS/Safari\n  456     1   1.0  2048 /usr/sbin/syslogd\n";
        let all = parse_processes(sample, "");
        assert_eq!(all.len(), 2);
        assert_eq!(all[0].process_name, "Safari");
        assert_eq!(all[0].proc_type, "app");
        let filtered = parse_processes(sample, "syslog");
        assert_eq!(filtered.len(), 1);
    }
}
