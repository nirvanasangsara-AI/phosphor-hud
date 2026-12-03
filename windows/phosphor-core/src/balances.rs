//! Documented usage payloads. Account identifiers are not copied into the result.

use serde_json::Value;

#[derive(Clone, Debug, PartialEq)]
pub struct Window {
    pub label: String,
    pub amount: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Reading {
    pub plan: Option<String>,
    pub windows: Vec<Window>,
}

pub fn leaks(text: &str) -> bool {
    let lower = text.to_lowercase();
    lower.contains('@')
        || lower.contains("org-")
        || lower.contains("devin-")
        || lower.contains("cog_")
        || lower.contains("apk_")
        || lower.contains("service-user")
}

fn num(value: &Value) -> Option<f64> {
    value
        .as_f64()
        .or_else(|| value.as_i64().map(|n| n as f64))
        .or_else(|| value.as_str().and_then(|s| s.trim().parse().ok()))
}

fn safe_text(value: &Value) -> Option<String> {
    let text = value.as_str()?.trim();
    if text.is_empty() || leaks(text) {
        None
    } else {
        Some(text.to_string())
    }
}

fn unavailable(label: &str, note: &str) -> Window {
    Window {
        label: label.into(),
        amount: note.into(),
    }
}

pub fn elevenlabs(body: &Value) -> Reading {
    let used = body.get("character_count").and_then(num);
    let limit = body.get("character_limit").and_then(num);
    let mut windows = Vec::new();
    match (used, limit) {
        (Some(used), Some(limit)) => windows.push(Window {
            label: "CHARS".into(),
            amount: format!("{} of {} characters left", (limit - used).max(0.0), limit),
        }),
        (Some(used), None) => {
            windows.push(Window {
                label: "CHARS".into(),
                amount: format!("{used} characters used"),
            });
            windows.push(unavailable("LIMIT", "character limit unavailable"));
        }
        _ => windows.push(unavailable("CHARS", "character usage unavailable")),
    }
    if body.get("next_character_count_reset_unix").and_then(num).is_none() {
        windows.push(unavailable("RESET", "reset unavailable"));
    }
    Reading {
        plan: body.get("tier").and_then(safe_text),
        windows,
    }
}

pub fn manus(body: &Value) -> Reading {
    let mut windows = Vec::new();
    if let Some(credits) = body.get("total_credits").and_then(num) {
        windows.push(Window {
            label: "CREDITS".into(),
            amount: format!("{credits} credits left"),
        });
    } else {
        windows.push(unavailable("CREDITS", "credit balance unavailable"));
    }
    let refresh = body.get("next_refresh_time").and_then(num).filter(|n| *n > 0.0);
    let period = body.get("current_period_end").and_then(num).filter(|n| *n > 0.0);
    if refresh.is_none() && period.is_none() {
        windows.push(unavailable("RESET", "reset unavailable"));
    }
    Reading { plan: None, windows }
}

pub fn deepseek(body: &Value) -> Reading {
    let mut windows = Vec::new();
    if let Some(infos) = body.get("balance_infos").and_then(Value::as_array) {
        for info in infos {
            if let Some(total) = info.get("total_balance").and_then(num) {
                let currency = info.get("currency").and_then(safe_text).unwrap_or_else(|| "balance".into());
                windows.push(Window {
                    label: currency,
                    amount: format!("{total} left"),
                });
            }
        }
    }
    if windows.is_empty() {
        windows.push(unavailable("BALANCE", "balance unavailable"));
    }
    windows.push(unavailable("RESET", "reset unavailable"));
    Reading { plan: None, windows }
}

pub fn heygen(body: &Value) -> Reading {
    let data = body.get("data").unwrap_or(body);
    let mut windows = Vec::new();
    let mut plan = None;
    match data.get("billing_type").and_then(Value::as_str) {
        Some("wallet") => {
            let wallet = data.get("wallet").cloned().unwrap_or(Value::Null);
            if let Some(left) = wallet.get("remaining_balance").and_then(num) {
                let unit = if wallet.get("currency").and_then(Value::as_str) == Some("credits") {
                    "credits"
                } else {
                    "usd"
                };
                windows.push(Window {
                    label: "LEFT".into(),
                    amount: format!("{left} {unit} left"),
                });
            } else {
                windows.push(unavailable("LEFT", "balance unavailable"));
            }
        }
        Some("subscription") => {
            let sub = data.get("subscription").cloned().unwrap_or(Value::Null);
            plan = sub.get("plan").and_then(safe_text);
            let premium = sub.pointer("/credits/premium_credits").cloned().unwrap_or(Value::Null);
            if let Some(left) = premium.get("remaining").and_then(num) {
                windows.push(Window {
                    label: "PREMIUM".into(),
                    amount: format!("{left} credits left"),
                });
            } else {
                windows.push(unavailable("PREMIUM", "premium credits unavailable"));
            }
        }
        Some("usage_based") => {
            let usage = data.get("usage_based").cloned().unwrap_or(Value::Null);
            if let Some(spent) = usage.get("spending_current_usd").and_then(num) {
                windows.push(Window {
                    label: "SPENT".into(),
                    amount: format!("{spent} usd"),
                });
            } else {
                windows.push(unavailable("USAGE", "usage unavailable"));
            }
        }
        _ => windows.push(unavailable("QUOTA", "quota unavailable")),
    }
    Reading { plan, windows }
}

pub fn liveavatar(body: &Value) -> Reading {
    let left = body.pointer("/data/credits_left").and_then(num);
    let windows = if let Some(left) = left {
        vec![Window {
            label: "LEFT".into(),
            amount: format!("{left} credits left"),
        }]
    } else {
        vec![unavailable("LEFT", "credits unavailable")]
    };
    Reading { plan: None, windows }
}

pub fn higgsfield(body: &Value) -> Reading {
    let mut cost = 0.0;
    let mut saw = false;
    if let Some(series) = body.get("time_series").and_then(Value::as_array) {
        for bucket in series {
            if let Some(results) = bucket.get("results").and_then(Value::as_array) {
                for result in results {
                    if let Some(value) = result.get("cost").and_then(num) {
                        cost += value;
                        saw = true;
                    }
                }
            }
        }
    }
    let mut windows = Vec::new();
    if saw {
        windows.push(Window {
            label: "USAGE".into(),
            amount: format!("{cost} usd"),
        });
    } else {
        windows.push(unavailable("USAGE", "usage unavailable"));
    }
    windows.push(unavailable("CREDITS", "credit balance unavailable"));
    Reading { plan: None, windows }
}

/// Monthly included credits from the Replit pricing page. Not a live balance.
pub fn replit_allowance(plan: &str) -> String {
    let name = plan.trim().to_lowercase();
    if name.contains("pro") {
        return "replit allowance pro".into();
    }
    if name.contains("core") {
        return "replit allowance core".into();
    }
    "replit allowance".into()
}

pub fn subscription(plan: &str, renewal: &str) -> Reading {
    let plan = plan.trim();
    let renewal = renewal.trim();
    let mut windows = vec![unavailable("LIVE", "live numbers unavailable")];
    if renewal.is_empty() || leaks(renewal) {
        windows.push(unavailable("RENEW", "renewal date not set"));
    } else {
        windows.push(Window {
            label: "RENEW".into(),
            amount: renewal.into(),
        });
    }
    Reading {
        plan: if plan.is_empty() || leaks(plan) { None } else { Some(plan.into()) },
        windows,
    }
}
