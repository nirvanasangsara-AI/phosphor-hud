use phosphor_core::balances;
use serde_json::json;

#[test]
fn elevenlabs_characters_do_not_include_ids() {
    let reading = balances::elevenlabs(&json!({
        "tier": "starter",
        "character_count": 1000,
        "character_limit": 10000,
        "next_character_count_reset_unix": 1738356858,
        "workspace_id": "ws-secret"
    }));
    assert_eq!(reading.plan.as_deref(), Some("starter"));
    assert!(reading.windows.iter().any(|w| w.amount.contains("9000")));
    let dump = format!("{reading:?}");
    assert!(!dump.contains("ws-secret"));
    assert!(!balances::leaks(&dump));
}

#[test]
fn manus_total_credits_and_zero_period_is_not_a_reset() {
    let reading = balances::manus(&json!({
        "total_credits": 1500,
        "request_id": "req-secret",
        "next_refresh_time": "1767225600",
        "current_period_end": "0"
    }));
    assert!(reading.windows.iter().any(|w| w.label == "CREDITS" && w.amount.contains("1500")));
    assert!(!reading.windows.iter().any(|w| w.amount.contains("req-secret")));
}

#[test]
fn heygen_ignores_email() {
    let reading = balances::heygen(&json!({
        "data": {
            "email": "person@example.com",
            "billing_type": "wallet",
            "wallet": { "currency": "usd", "remaining_balance": 12.5 }
        }
    }));
    let dump = format!("{reading:?}");
    assert!(dump.contains("12.5"));
    assert!(!dump.contains("person@example.com"));
}

#[test]
fn higgsfield_hides_the_key_id_and_has_no_credit_balance() {
    let reading = balances::higgsfield(&json!({
        "time_series": [{ "results": [{ "cost": "1.50", "auth_method": "3f0c8a2e-secret" }] }]
    }));
    assert!(reading.windows.iter().any(|w| w.amount.contains("1.5")));
    assert!(reading.windows.iter().any(|w| w.amount.contains("credit balance unavailable")));
    assert!(!format!("{reading:?}").contains("3f0c8a2e"));
}

#[test]
fn subscription_has_no_live_numbers() {
    let reading = balances::subscription("Pro", "2026-12-15");
    assert_eq!(reading.plan.as_deref(), Some("Pro"));
    assert!(reading.windows.iter().any(|w| w.amount.contains("live numbers unavailable")));
    let leaked = balances::subscription("a@b.co", "org-1");
    assert!(leaked.plan.is_none());
    assert!(leaked.windows.iter().any(|w| w.amount.contains("renewal date not set")));
}

#[test]
fn replit_allowance_is_labeled_and_not_a_key() {
    assert_eq!(balances::replit_allowance("Core"), "replit allowance core");
    assert_eq!(balances::replit_allowance("Pro"), "replit allowance pro");
    assert_eq!(balances::replit_allowance(""), "replit allowance");
    assert!(phosphor_core::catalog::is_subscription("replit"));
    assert!(phosphor_core::catalog::api_key_env("replit").is_none());
    assert!(!phosphor_core::catalog::keyed_ids().contains(&"replit"));
    let meta = phosphor_core::catalog::meta("replit").unwrap();
    assert_eq!(meta.name, "Replit");
}
