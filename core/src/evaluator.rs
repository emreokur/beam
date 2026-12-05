use chrono::{FixedOffset, Local, NaiveTime, Timelike, Utc};
use serde::Serialize;

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum TemporaryResult {
    Text {
        value: String,
        secondary: Option<String>,
    },
    Comparison {
        left: ComparisonSide,
        right: ComparisonSide,
        footer: Option<String>,
    },
}

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ComparisonSide {
    pub label: String,
    pub value: String,
}

pub fn evaluate_query(query: &str) -> Option<TemporaryResult> {
    let trimmed = query.trim();
    if trimmed.is_empty() {
        return None;
    }

    if let Some(tz) = parse_timezone_conversion(trimmed) {
        return Some(tz);
    }

    if let Some(unit) = parse_unit_conversion(trimmed) {
        return Some(unit);
    }

    if let Some(calc) = evaluate_math(trimmed) {
        return Some(calc);
    }

    None
}

pub fn is_likely_url(query: &str) -> bool {
    let q = query.trim();
    if q.contains(' ') || q.is_empty() {
        return false;
    }
    if q.starts_with("http://") || q.starts_with("https://") {
        return q.len() > 8;
    }
    if let Some((host, _)) = q.split_once('/').or(Some((q, ""))) {
        if let Some((_, tld)) = host.rsplit_once('.') {
            return !host.starts_with('.')
                && tld.len() >= 2
                && tld.chars().all(|c| c.is_ascii_alphabetic());
        }
    }
    false
}

fn tz_offset_minutes(abbr: &str) -> Option<i32> {
    match abbr.to_uppercase().as_str() {
        "UTC" | "GMT" => Some(0),
        "EST" => Some(-300),
        "EDT" => Some(-240),
        "CST" => Some(-360),
        "CDT" => Some(-300),
        "MST" => Some(-420),
        "MDT" => Some(-360),
        "PST" => Some(-480),
        "PDT" => Some(-420),
        "CET" => Some(60),
        "CEST" => Some(120),
        "EET" => Some(120),
        "EEST" => Some(180),
        "BST" => Some(60),
        "IST" => Some(330),
        "JST" => Some(540),
        "AEST" => Some(600),
        "AEDT" => Some(660),
        "ACST" => Some(570),
        "ACDT" => Some(630),
        "AWST" => Some(480),
        _ => None,
    }
}

fn parse_time_expr(expr: &str) -> Option<NaiveTime> {
    let lower = expr.trim().to_lowercase();
    if lower == "now" {
        return Some(Local::now().time());
    }
    let is_pm = lower.ends_with("pm");
    let is_am = lower.ends_with("am");
    let core = lower
        .trim_end_matches("pm")
        .trim_end_matches("am")
        .trim();

    let (mut hour, min) = if let Some((h, m)) = core.split_once(':') {
        (h.trim().parse::<u32>().ok()?, m.trim().parse::<u32>().ok()?)
    } else {
        (core.parse::<u32>().ok()?, 0)
    };

    if is_pm && hour < 12 {
        hour += 12;
    } else if is_am && hour == 12 {
        hour = 0;
    }

    NaiveTime::from_hms_opt(hour, min, 0)
}

pub fn parse_timezone_conversion(query: &str) -> Option<TemporaryResult> {
    let tokens: Vec<&str> = query.split_whitespace().collect();
    if tokens.len() < 2 {
        return None;
    }

    let (time_expr, source_tz, target_tz) = if tokens.len() >= 4
        && tokens[tokens.len() - 2].eq_ignore_ascii_case("to")
    {
        let target = tokens[tokens.len() - 1];
        let src = tokens[tokens.len() - 3];
        let time_part = tokens[..tokens.len() - 3].join(" ");
        (time_part, src.to_uppercase(), Some(target.to_uppercase()))
    } else {
        let src = tokens[tokens.len() - 1];
        let time_part = tokens[..tokens.len() - 1].join(" ");
        (time_part, src.to_uppercase(), None)
    };

    let src_mins = tz_offset_minutes(&source_tz)?;
    let parsed_time = parse_time_expr(&time_expr)?;
    let today = Local::now().date_naive();
    let src_offset = FixedOffset::east_opt(src_mins * 60)?;
    let src_dt = today
        .and_hms_opt(parsed_time.hour(), parsed_time.minute(), 0)?
        .and_local_timezone(src_offset)
        .single()?;

    let (target_label, target_fmt) = if let Some(t_tz) = target_tz {
        if t_tz == "LOCAL" {
            let local_dt = src_dt.with_timezone(&Local);
            ("Local".to_string(), local_dt.format("%a %d %b %H:%M").to_string())
        } else {
            let t_mins = tz_offset_minutes(&t_tz)?;
            let t_off = FixedOffset::east_opt(t_mins * 60)?;
            let t_dt = src_dt.with_timezone(&t_off);
            (t_tz, t_dt.format("%a %d %b %H:%M").to_string())
        }
    } else {
        let local_dt = src_dt.with_timezone(&Local);
        (
            "Local".to_string(),
            local_dt.format("%a %d %b %H:%M").to_string(),
        )
    };

    let _ = Utc::now(); // keep Utc available if needed
    Some(TemporaryResult::Comparison {
        left: ComparisonSide {
            label: source_tz,
            value: src_dt.format("%a %d %b %H:%M").to_string(),
        },
        right: ComparisonSide {
            label: target_label,
            value: target_fmt,
        },
        footer: None,
    })
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum UnitKind {
    Length(f64),   // factor to meters
    Mass(f64),     // factor to grams
    Volume(f64),   // factor to liters
    Time(f64),     // factor to seconds
    Data(f64),     // factor to bytes
    Temp(char),    // 'C', 'F', 'K'
}

fn parse_unit(raw: &str) -> Option<(UnitKind, &'static str)> {
    match raw.trim().to_lowercase().as_str() {
        "mm" | "millimeter" | "millimeters" | "millimetre" | "millimetres" => {
            Some((UnitKind::Length(0.001), "mm"))
        }
        "cm" | "centimeter" | "centimeters" | "centimetre" | "centimetres" => {
            Some((UnitKind::Length(0.01), "cm"))
        }
        "m" | "meter" | "meters" | "metre" | "metres" => Some((UnitKind::Length(1.0), "m")),
        "km" | "kilometer" | "kilometers" | "kilometre" | "kilometres" => {
            Some((UnitKind::Length(1000.0), "km"))
        }
        "in" | "inch" | "inches" => Some((UnitKind::Length(0.0254), "in")),
        "ft" | "foot" | "feet" => Some((UnitKind::Length(0.3048), "ft")),
        "yd" | "yard" | "yards" => Some((UnitKind::Length(0.9144), "yd")),
        "mi" | "mile" | "miles" => Some((UnitKind::Length(1609.344), "mi")),
        "mg" | "milligram" | "milligrams" => Some((UnitKind::Mass(0.001), "mg")),
        "g" | "gram" | "grams" => Some((UnitKind::Mass(1.0), "g")),
        "kg" | "kilogram" | "kilograms" => Some((UnitKind::Mass(1000.0), "kg")),
        "oz" | "ounce" | "ounces" => Some((UnitKind::Mass(28.349523125), "oz")),
        "lb" | "lbs" | "pound" | "pounds" => Some((UnitKind::Mass(453.59237), "lb")),
        "ml" | "milliliter" | "milliliters" | "millilitre" | "millilitres" => {
            Some((UnitKind::Volume(0.001), "ml"))
        }
        "l" | "liter" | "liters" | "litre" | "litres" => Some((UnitKind::Volume(1.0), "l")),
        "gal" | "gallon" | "gallons" => Some((UnitKind::Volume(3.785411784), "gal")),
        "s" | "sec" | "second" | "seconds" => Some((UnitKind::Time(1.0), "s")),
        "min" | "minute" | "minutes" => Some((UnitKind::Time(60.0), "min")),
        "h" | "hr" | "hour" | "hours" => Some((UnitKind::Time(3600.0), "h")),
        "d" | "day" | "days" => Some((UnitKind::Time(86400.0), "d")),
        "b" | "byte" | "bytes" => Some((UnitKind::Data(1.0), "B")),
        "kb" => Some((UnitKind::Data(1024.0), "KB")),
        "mb" => Some((UnitKind::Data(1024.0 * 1024.0), "MB")),
        "gb" => Some((UnitKind::Data(1024.0 * 1024.0 * 1024.0), "GB")),
        "tb" => Some((UnitKind::Data(1024.0 * 1024.0 * 1024.0 * 1024.0), "TB")),
        "c" | "celsius" => Some((UnitKind::Temp('C'), "C")),
        "f" | "fahrenheit" => Some((UnitKind::Temp('F'), "F")),
        "k" | "kelvin" => Some((UnitKind::Temp('K'), "K")),
        _ => None,
    }
}

pub fn parse_unit_conversion(query: &str) -> Option<TemporaryResult> {
    let cleaned = query.replace(',', "");
    let lower = cleaned.to_lowercase();
    let (left_part, to_part) = lower
        .split_once(" to ")
        .or_else(|| lower.split_once(" in "))?;

    let left_trimmed = left_part.trim();
    let split_idx = left_trimmed
        .find(|c: char| !c.is_ascii_digit() && c != '.' && c != '-')
        .unwrap_or(left_trimmed.len());
    let num_str = left_trimmed[..split_idx].trim();
    let from_str = left_trimmed[split_idx..].trim();
    if num_str.is_empty() || from_str.is_empty() {
        return None;
    }

    let val: f64 = num_str.parse().ok()?;
    let (from_kind, from_label) = parse_unit(from_str)?;
    let (to_kind, to_label) = parse_unit(to_part)?;

    let converted = match (from_kind, to_kind) {
        (UnitKind::Length(a), UnitKind::Length(b)) => val * a / b,
        (UnitKind::Mass(a), UnitKind::Mass(b)) => val * a / b,
        (UnitKind::Volume(a), UnitKind::Volume(b)) => val * a / b,
        (UnitKind::Time(a), UnitKind::Time(b)) => val * a / b,
        (UnitKind::Data(a), UnitKind::Data(b)) => val * a / b,
        (UnitKind::Temp(a), UnitKind::Temp(b)) => {
            let c = match a {
                'C' => val,
                'F' => (val - 32.0) * 5.0 / 9.0,
                'K' => val - 273.15,
                _ => return None,
            };
            match b {
                'C' => c,
                'F' => c * 9.0 / 5.0 + 32.0,
                'K' => c + 273.15,
                _ => return None,
            }
        }
        _ => return None,
    };

    Some(TemporaryResult::Comparison {
        left: ComparisonSide {
            label: from_label.to_string(),
            value: format_number(val, 6),
        },
        right: ComparisonSide {
            label: to_label.to_string(),
            value: format_number(converted, 6),
        },
        footer: None,
    })
}

fn format_number(val: f64, decimals: usize) -> String {
    if !val.is_finite() {
        return val.to_string();
    }
    let scale = 10f64.powi(decimals as i32);
    let rounded = (val * scale).round() / scale;
    let mut s = format!("{rounded:.prec$}", prec = decimals);
    if s.contains('.') {
        while s.ends_with('0') {
            s.pop();
        }
        if s.ends_with('.') {
            s.pop();
        }
    }
    if s == "-0" {
        "0".to_string()
    } else {
        s
    }
}

pub fn evaluate_math(query: &str) -> Option<TemporaryResult> {
    let trimmed = query.trim();
    if trimmed.parse::<f64>().is_ok() {
        return None;
    }
    let normalized = normalize_math_query(trimmed);
    let mut parser = MathParser::new(&normalized);
    let res = parser.parse_expr()?;
    parser.skip_ws();
    if !parser.is_eof() || !res.is_finite() {
        return None;
    }
    let mut formatted = format_number(res, 10);
    if trimmed.contains(',') && !trimmed.contains('.') {
        formatted = formatted.replace('.', ",");
    }
    Some(TemporaryResult::Text {
        value: formatted,
        secondary: Some(trimmed.to_string()),
    })
}

fn normalize_math_query(query: &str) -> String {
    let mut out = String::with_capacity(query.len());
    let chars: Vec<char> = query.chars().collect();
    for i in 0..chars.len() {
        let ch = chars[i];
        if ch == ',' {
            let prev_digit = i > 0 && chars[i - 1].is_ascii_digit();
            let next_digit = i + 1 < chars.len() && chars[i + 1].is_ascii_digit();
            if prev_digit && next_digit {
                out.push('.');
            } else {
                out.push(ch);
            }
        } else {
            out.push(ch);
        }
    }
    out
}

struct MathParser<'a> {
    src: &'a [u8],
    pos: usize,
}

impl<'a> MathParser<'a> {
    fn new(input: &'a str) -> Self {
        Self {
            src: input.as_bytes(),
            pos: 0,
        }
    }

    fn is_eof(&self) -> bool {
        self.pos >= self.src.len()
    }

    fn skip_ws(&mut self) {
        while self.pos < self.src.len() && self.src[self.pos].is_ascii_whitespace() {
            self.pos += 1;
        }
    }

    fn peek(&self) -> Option<u8> {
        self.src.get(self.pos).copied()
    }

    fn parse_expr(&mut self) -> Option<f64> {
        let mut val = self.parse_term()?;
        loop {
            self.skip_ws();
            match self.peek() {
                Some(b'+') => {
                    self.pos += 1;
                    val += self.parse_term()?;
                }
                Some(b'-') => {
                    self.pos += 1;
                    val -= self.parse_term()?;
                }
                _ => break,
            }
        }
        Some(val)
    }

    fn parse_term(&mut self) -> Option<f64> {
        let mut val = self.parse_power()?;
        loop {
            self.skip_ws();
            match self.peek() {
                Some(b'*') => {
                    self.pos += 1;
                    val *= self.parse_power()?;
                }
                Some(b'/') => {
                    self.pos += 1;
                    let rhs = self.parse_power()?;
                    if rhs == 0.0 {
                        return None;
                    }
                    val /= rhs;
                }
                Some(b'%') => {
                    self.pos += 1;
                    let rhs = self.parse_power()?;
                    if rhs == 0.0 {
                        return None;
                    }
                    val %= rhs;
                }
                _ => break,
            }
        }
        Some(val)
    }

    fn parse_power(&mut self) -> Option<f64> {
        let base = self.parse_unary()?;
        self.skip_ws();
        if self.peek() == Some(b'^') {
            self.pos += 1;
            let exp = self.parse_power()?;
            Some(base.powf(exp))
        } else {
            Some(base)
        }
    }

    fn parse_unary(&mut self) -> Option<f64> {
        self.skip_ws();
        match self.peek() {
            Some(b'-') => {
                self.pos += 1;
                Some(-self.parse_unary()?)
            }
            Some(b'+') => {
                self.pos += 1;
                self.parse_unary()
            }
            _ => self.parse_primary(),
        }
    }

    fn parse_primary(&mut self) -> Option<f64> {
        self.skip_ws();
        if self.peek() == Some(b'(') {
            self.pos += 1;
            let val = self.parse_expr()?;
            self.skip_ws();
            if self.peek() != Some(b')') {
                return None;
            }
            self.pos += 1;
            return Some(val);
        }

        if let Some(ch) = self.peek() {
            if ch.is_ascii_alphabetic() {
                let start = self.pos;
                while self.pos < self.src.len() && self.src[self.pos].is_ascii_alphanumeric() {
                    self.pos += 1;
                }
                let ident = std::str::from_utf8(&self.src[start..self.pos])
                    .ok()?
                    .to_lowercase();
                self.skip_ws();
                if self.peek() == Some(b'(') {
                    self.pos += 1;
                    let arg = self.parse_expr()?;
                    self.skip_ws();
                    if self.peek() != Some(b')') {
                        return None;
                    }
                    self.pos += 1;
                    return match ident.as_str() {
                        "sqrt" => Some(arg.sqrt()),
                        "abs" => Some(arg.abs()),
                        "sin" => Some(arg.sin()),
                        "cos" => Some(arg.cos()),
                        "tan" => Some(arg.tan()),
                        "round" => Some(arg.round()),
                        "floor" => Some(arg.floor()),
                        "ceil" => Some(arg.ceil()),
                        "ln" => Some(arg.ln()),
                        "log" => Some(arg.log10()),
                        _ => None,
                    };
                }
                return match ident.as_str() {
                    "pi" => Some(std::f64::consts::PI),
                    "e" => Some(std::f64::consts::E),
                    _ => None,
                };
            }
        }

        let start = self.pos;
        let mut seen_dot = false;
        while self.pos < self.src.len() {
            let b = self.src[self.pos];
            if b.is_ascii_digit() {
                self.pos += 1;
            } else if b == b'.' && !seen_dot {
                seen_dot = true;
                self.pos += 1;
            } else {
                break;
            }
        }
        if self.pos == start {
            return None;
        }
        std::str::from_utf8(&self.src[start..self.pos])
            .ok()?
            .parse::<f64>()
            .ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_math_and_units_and_timezones() {
        assert_eq!(
            evaluate_query("2 + 3 * 4"),
            Some(TemporaryResult::Text {
                value: "14".into(),
                secondary: Some("2 + 3 * 4".into())
            })
        );
        assert_eq!(
            evaluate_query("100 km to miles"),
            Some(TemporaryResult::Comparison {
                left: ComparisonSide {
                    label: "km".into(),
                    value: "100".into()
                },
                right: ComparisonSide {
                    label: "mi".into(),
                    value: "62.137119".into()
                },
                footer: None
            })
        );
        assert!(matches!(
            evaluate_query("3pm PST to UTC"),
            Some(TemporaryResult::Comparison { .. })
        ));
    }
}
