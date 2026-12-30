//! Windows shell. Reads local CLI files through phosphor-core and, when a token
//! file is already there, asks that provider's own usage API. Tokens are not
//! logged, stored, or shown.

use phosphor_core::collect::{load_hud, HudModel, HudOptions, TransportError, UsageTransport};
use phosphor_core::devstats::{self, DevCounts};
use phosphor_core::paths;
use phosphor_core::pricing::PriceTable;
use phosphor_core::timeutil;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Mutex;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tauri::menu::{Menu, MenuItem, Submenu};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Manager, State, WebviewWindow};
use tauri_plugin_autostart::ManagerExt;

struct Prefs {
    demo: Mutex<bool>,
    show_dev: Mutex<bool>,
    phone_sync: Mutex<bool>,
    phone: Mutex<Option<phosphor_core::sync::PhoneSync>>,
    collapse_mode: Mutex<String>,
    collapse_remembered: Mutex<String>,
    expanded_height: Mutex<f64>,
}

#[derive(Default, Serialize, Deserialize)]
struct PrefFile {
    #[serde(default)]
    demo: bool,
    #[serde(default)]
    show_dev: bool,
    #[serde(default)]
    phone_sync: bool,
    #[serde(default)]
    collapse_mode: String,
    #[serde(default)]
    collapse_remembered: String,
    #[serde(default)]
    show_unavailable: bool,
    #[serde(default)]
    language: String,
}

struct Net;

impl UsageTransport for Net {
    fn get_json(&self, url: &str, headers: &[(&str, String)]) -> Result<Value, TransportError> {
        if !allowed(url) {
            return Err(TransportError::Other(
                "that address is not a provider usage endpoint".into(),
            ));
        }
        let timeout = if url.starts_with("http://127.0.0.1") || url.starts_with("http://localhost")
        {
            Duration::from_secs(2)
        } else {
            Duration::from_secs(15)
        };
        let agent = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(timeout)
            .build();
        let mut req = agent.get(url);
        for (k, v) in headers {
            req = req.set(k, v);
        }
        match req.call() {
            Ok(resp) => resp
                .into_json()
                .map_err(|_| TransportError::Other("usage response was not JSON".into())),
            Err(ureq::Error::Status(code, _)) => Err(TransportError::Http(code)),
            Err(_) => Err(TransportError::Other(
                "could not reach the usage service".into(),
            )),
        }
    }

    fn command(&self, command: &str) -> Result<String, TransportError> {
        let output = if cfg!(windows) {
            Command::new("cmd").args(["/C", command]).output()
        } else {
            Command::new("sh").args(["-c", command]).output()
        }
        .map_err(|_| TransportError::Other("could not run the custom provider command".into()))?;
        if !output.status.success() {
            return Err(TransportError::Other(
                "custom provider command failed".into(),
            ));
        }
        String::from_utf8(output.stdout)
            .map_err(|_| TransportError::Other("custom provider command did not print text".into()))
    }

    fn gh_token(&self) -> Result<Option<String>, TransportError> {
        let Some(gh) = find_gh() else {
            return Ok(None);
        };
        let output = Command::new(gh)
            .args(["auth", "token"])
            .output()
            .map_err(|_| TransportError::Other("could not run gh".into()))?;
        if !output.status.success() {
            return Ok(None);
        }
        let token = String::from_utf8_lossy(&output.stdout).trim().to_string();
        if token.is_empty() {
            Ok(None)
        } else {
            Ok(Some(token))
        }
    }
}

fn allowed(url: &str) -> bool {
    const PREFIXES: &[&str] = &[
        "https://api.anthropic.com/",
        "https://chatgpt.com/",
        "https://cli-chat-proxy.grok.com/",
        "https://api.github.com/",
        "https://api.elevenlabs.io/",
        "https://api.manus.ai/",
        "https://api.deepseek.com/",
        "https://api.heygen.com/",
        "https://api.liveavatar.com/",
        "https://api.higgsfield.ai/",
        "https://api.devin.ai/",
        "http://127.0.0.1:",
        "http://localhost:",
    ];
    PREFIXES.iter().any(|p| url.starts_with(p))
}

fn now_secs() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn home_dir() -> PathBuf {
    std::env::var_os("USERPROFILE")
        .or_else(|| std::env::var_os("HOME"))
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

fn env_map() -> HashMap<String, String> {
    std::env::vars().collect()
}

fn prefs_path(support: &Path) -> PathBuf {
    support.join("prefs.json")
}

fn read_prefs(support: &Path) -> PrefFile {
    std::fs::read(prefs_path(support))
        .ok()
        .and_then(|d| serde_json::from_slice(&d).ok())
        .unwrap_or_default()
}

fn write_prefs(support: &Path, prefs: &PrefFile) {
    if let Some(parent) = prefs_path(support).parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Ok(data) = serde_json::to_vec_pretty(prefs) {
        let _ = std::fs::write(prefs_path(support), data);
    }
}

fn support_dir() -> PathBuf {
    let env = env_map();
    paths::phosphor_support_dir(&env, &home_dir())
}

fn build_model(demo: bool, show_dev: bool) -> HudModel {
    let env = env_map();
    let home = home_dir();
    let now = now_secs();
    let tz = timeutil::local_offset_secs(now);
    let support = paths::phosphor_support_dir(&env, &home);
    let config = paths::phosphor_config_dir(&home);
    let prices = load_prices(&paths::price_cache_file(&env, &home));
    let fx = load_fx(&support.join("fx.json"));
    let dev = if show_dev && !demo {
        fetch_dev(&env, now, tz)
    } else {
        None
    };
    let keys = stored_keys();
    load_hud(&HudOptions {
        home: &home,
        env: &env,
        now,
        tz_offset_secs: tz,
        config_dir: &config,
        support_dir: &support,
        prices: &prices,
        fx: &fx,
        transport: &Net,
        demo,
        show_dev,
        dev_counts: dev.as_ref(),
        persist: !demo,
        keys: &keys,
        show_unavailable: read_prefs(&support).show_unavailable,
    })
}

fn stored_keys() -> HashMap<String, String> {
    let mut keys = HashMap::new();
    for id in phosphor_core::catalog::keyed_ids() {
        if let Some(secret) = read_secret(id) {
            if !secret.trim().is_empty() {
                keys.insert((*id).to_string(), secret);
            }
        }
    }
    keys
}

fn secret_target(id: &str) -> String {
    format!("Phosphor:{id}")
}

fn read_secret(id: &str) -> Option<String> {
    #[cfg(windows)]
    {
        return wincred::read(&secret_target(id));
    }
    #[cfg(not(windows))]
    {
        let _ = id;
        None
    }
}

fn write_secret(id: &str, secret: &str) -> bool {
    #[cfg(windows)]
    {
        return wincred::write(&secret_target(id), secret);
    }
    #[cfg(not(windows))]
    {
        let _ = (id, secret);
        false
    }
}

fn load_prices(path: &Path) -> PriceTable {
    if stale(path) {
        let _ = std::fs::create_dir_all(path.parent().unwrap_or(Path::new(".")));
        let agent = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(Duration::from_secs(20))
            .build();
        if let Ok(resp) = agent.get(PriceTable::SOURCE_URL).call() {
            if let Ok(text) = resp.into_string() {
                if text.contains("input_cost_per_token") {
                    let _ = std::fs::write(path, text);
                }
            }
        }
    }
    std::fs::read(path)
        .ok()
        .and_then(|d| PriceTable::from_litellm_json(&d).ok())
        .unwrap_or_default()
}

fn load_fx(path: &Path) -> HashMap<String, f64> {
    if stale(path) {
        let _ = std::fs::create_dir_all(path.parent().unwrap_or(Path::new(".")));
        let agent = ureq::AgentBuilder::new()
            .redirects(0)
            .timeout(Duration::from_secs(15))
            .build();
        if let Ok(resp) = agent.get("https://open.er-api.com/v6/latest/USD").call() {
            if let Ok(text) = resp.into_string() {
                let _ = std::fs::write(path, text);
            }
        }
    }
    let Ok(data) = std::fs::read(path) else {
        return HashMap::new();
    };
    let Ok(v) = serde_json::from_slice::<Value>(&data) else {
        return HashMap::new();
    };
    let Some(rates) = v.get("rates").and_then(Value::as_object) else {
        return HashMap::new();
    };
    rates
        .iter()
        .filter_map(|(k, n)| n.as_f64().map(|n| (k.to_uppercase(), n)))
        .collect()
}

fn stale(path: &Path) -> bool {
    let Ok(meta) = std::fs::metadata(path) else {
        return true;
    };
    meta.modified()
        .ok()
        .and_then(|t| t.elapsed().ok())
        .map(|d| d.as_secs() > 86_400)
        .unwrap_or(true)
}

fn find_gh() -> Option<PathBuf> {
    let env = env_map();
    if let Some(found) = paths::which(&["gh"], &env) {
        return Some(found);
    }
    for key in ["ProgramFiles", "ProgramFiles(x86)"] {
        if let Some(dir) = env.get(key) {
            let candidate = PathBuf::from(dir).join("GitHub CLI").join("gh.exe");
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }
    None
}

fn fetch_dev(env: &HashMap<String, String>, now: f64, tz: i32) -> Option<DevCounts> {
    let gh = find_gh()?;
    let login = command_text(&gh, &["api", "user", "--jq", ".login"])?;
    let login = login.trim();
    if login.is_empty() {
        return None;
    }
    let mut results = HashMap::new();
    for q in devstats::github_queries(login, now, tz) {
        let flag = format!("q={}", q.q);
        let text = command_text(
            &gh,
            &["api", &q.endpoint, "-f", &flag, "--jq", ".total_count"],
        )?;
        results.insert(q.key, text.trim().parse().unwrap_or(0));
    }
    let _ = env;
    Some(DevCounts::from_results(login, &results, now))
}

fn command_text(program: &Path, args: &[&str]) -> Option<String> {
    let output = Command::new(program).args(args).output().ok()?;
    if !output.status.success() {
        return None;
    }
    Some(String::from_utf8_lossy(&output.stdout).to_string())
}

fn canon_mode(raw: &str) -> String {
    match raw {
        "pin" | "auto" | "doubleClick" => raw.to_string(),
        _ => "doubleClick".to_string(),
    }
}

fn canon_remembered(raw: &str) -> String {
    match raw {
        "auto" | "doubleClick" => raw.to_string(),
        _ => "doubleClick".to_string(),
    }
}

fn save_prefs(prefs: &Prefs) {
    let demo = prefs.demo.lock().map(|g| *g).unwrap_or(false);
    let show_dev = prefs.show_dev.lock().map(|g| *g).unwrap_or(false);
    let phone_sync = prefs.phone_sync.lock().map(|g| *g).unwrap_or(false);
    let collapse_mode = prefs
        .collapse_mode
        .lock()
        .map(|g| canon_mode(&g))
        .unwrap_or_else(|_| "doubleClick".into());
    let collapse_remembered = prefs
        .collapse_remembered
        .lock()
        .map(|g| canon_remembered(&g))
        .unwrap_or_else(|_| "doubleClick".into());
    let kept = read_prefs(&support_dir());
    write_prefs(
        &support_dir(),
        &PrefFile {
            demo,
            show_dev,
            phone_sync,
            collapse_mode,
            collapse_remembered,
            show_unavailable: kept.show_unavailable,
            language: kept.language,
        },
    );
}

#[derive(Serialize)]
struct CollapsePrefs {
    mode: String,
    remembered: String,
}

fn resize_hud(window: &WebviewWindow, prefs: &Prefs, collapsed: bool) {
    use tauri::{LogicalPosition, LogicalSize};
    let scale = window.scale_factor().unwrap_or(1.0).max(0.5);
    let Ok(pos) = window.outer_position() else { return };
    let Ok(size) = window.outer_size() else { return };
    let width = size.width as f64 / scale;
    let height = size.height as f64 / scale;
    let x = pos.x as f64 / scale;
    let y = pos.y as f64 / scale;
    if collapsed {
        if height > 80.0 {
            if let Ok(mut slot) = prefs.expanded_height.lock() {
                *slot = height;
            }
        }
        let _ = window.set_min_size(Some(LogicalSize::new(300.0, 44.0)));
        let _ = window.set_size(LogicalSize::new(width.max(300.0), 52.0));
    } else {
        let saved = prefs.expanded_height.lock().map(|g| *g).unwrap_or(0.0);
        let target = if saved > 80.0 { saved } else { 640.0 };
        let _ = window.set_size(LogicalSize::new(width.max(300.0), target));
        let _ = window.set_min_size(Some(LogicalSize::new(300.0, 220.0)));
    }
    let _ = window.set_position(LogicalPosition::new(x, y));
}

fn host_label() -> String {
    std::env::var("COMPUTERNAME")
        .or_else(|_| std::env::var("HOSTNAME"))
        .unwrap_or_else(|_| "Phosphor".into())
}

fn ensure_phone(prefs: &Prefs) -> bool {
    let mut slot = match prefs.phone.lock() {
        Ok(g) => g,
        Err(_) => return false,
    };
    if slot.is_some() {
        return true;
    }
    let path = support_dir().join("phone-sync.json");
    for port in phosphor_core::sync::DEFAULT_PORT..phosphor_core::sync::DEFAULT_PORT + 10 {
        if let Ok(server) = phosphor_core::sync::PhoneSync::start(
            &format!("0.0.0.0:{port}"),
            &path,
            &host_label(),
            now_secs(),
        ) {
            *slot = Some(server);
            return true;
        }
    }
    false
}

fn publish_phone(prefs: &Prefs, model: &HudModel) {
    if let Ok(slot) = prefs.phone.lock() {
        if let Some(server) = slot.as_ref() {
            server.set_rows(phosphor_core::sync::rows_from_hud(model), now_secs());
        }
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PhoneSyncView {
    enabled: bool,
    host: String,
    port: u16,
    code: String,
    link: String,
    qr_svg: String,
}

fn phone_view(prefs: &Prefs) -> PhoneSyncView {
    let enabled = prefs.phone_sync.lock().map(|g| *g).unwrap_or(false);
    if !enabled {
        return PhoneSyncView {
            enabled: false,
            host: String::new(),
            port: 0,
            code: String::new(),
            link: String::new(),
            qr_svg: String::new(),
        };
    }
    let host = phosphor_core::sync::lan_ip();
    let (port, code) = prefs
        .phone
        .lock()
        .ok()
        .and_then(|slot| {
            slot.as_ref()
                .map(|server| (server.port, server.pairing().0))
        })
        .unwrap_or((0, String::new()));
    let link = phosphor_core::sync::pair_link(&host, port, &code);
    PhoneSyncView {
        enabled: true,
        host,
        port,
        code,
        link: link.clone(),
        qr_svg: qr_svg(&link),
    }
}

fn qr_svg(text: &str) -> String {
    use qrcode::render::svg;
    use qrcode::QrCode;
    match QrCode::new(text.as_bytes()) {
        Ok(code) => code
            .render::<svg::Color<'_>>()
            .min_dimensions(180, 180)
            .build(),
        Err(_) => String::new(),
    }
}

fn hud(app: &AppHandle) -> Option<WebviewWindow> {
    app.get_webview_window("hud")
}

fn show_hud_window(app: &AppHandle) {
    if let Some(window) = hud(app) {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}

fn hide_hud_window(app: &AppHandle) {
    if let Some(window) = hud(app) {
        let _ = window.hide();
    }
}

#[tauri::command]
fn app_version() -> String {
    env!("PHOSPHOR_VERSION").to_string()
}

#[tauri::command]
fn show_unavailable_enabled() -> bool {
    read_prefs(&support_dir()).show_unavailable
}

#[tauri::command]
fn set_show_unavailable(enabled: bool) {
    let support = support_dir();
    let mut prefs = read_prefs(&support);
    prefs.show_unavailable = enabled;
    write_prefs(&support, &prefs);
}

#[tauri::command]
fn ui_language() -> String {
    let lang = read_prefs(&support_dir()).language;
    if lang == "korean" { "korean".into() } else { "english".into() }
}

#[tauri::command]
fn set_ui_language(language: String) {
    let support = support_dir();
    let mut prefs = read_prefs(&support);
    prefs.language = if language == "korean" { "korean".into() } else { "english".into() };
    write_prefs(&support, &prefs);
}

#[tauri::command]
fn open_external(url: String) {
    const PAGES: &[&str] = &[
        "https://app.devin.ai/settings/devin-api",
        "https://elevenlabs.io/app/settings/api-keys",
        "https://manus.im/app#settings/developers",
        "https://platform.deepseek.com/api_keys",
        "https://platform.heygen.com/api-keys",
        "https://app.liveavatar.com/developers",
        "https://open.higgsfield.ai",
        "https://openrouter.ai/keys",
        "https://platform.openai.com/settings/organization/admin-keys",
        "https://console.anthropic.com/settings/admin-keys",
        "https://aistudio.google.com/apikey",
        "https://replit.com/settings/usage",
        "https://replit.com/settings/billing",
        "https://www.perplexity.ai/settings",
        "https://suno.com/account",
    ];
    if !PAGES.contains(&url.as_str()) {
        return;
    }
    #[cfg(windows)]
    {
        let _ = std::process::Command::new("cmd")
            .args(["/C", "start", "", &url])
            .spawn();
    }
}

#[tauri::command]
fn open_login(command: String) {
    const COMMANDS: &[&str] = &[
        "claude auth login",
        "codex login",
        "gemini",
        "grok login",
        "agy",
        "gh auth login --hostname github.com --web --git-protocol https",
        "muse login",
    ];
    if !COMMANDS.contains(&command.as_str()) {
        return;
    }
    #[cfg(windows)]
    {
        let _ = std::process::Command::new("cmd")
            .args(["/C", "start", "cmd", "/K", &command])
            .spawn();
    }
}

#[tauri::command]
fn set_service_key(id: String, secret: String) -> bool {
    if !phosphor_core::catalog::keyed_ids().contains(&id.as_str()) {
        return false;
    }
    let secret = secret.trim();
    if secret.is_empty() || secret.contains('\n') || secret.contains('\r') {
        return false;
    }
    write_secret(&id, secret)
}

#[tauri::command]
fn set_subscription(id: String, plan: String, renewal: String) -> bool {
    if !phosphor_core::catalog::is_subscription(&id) {
        return false;
    }
    let path = paths::phosphor_config_dir(&home_dir()).join("subscription-notes.json");
    let mut notes: serde_json::Map<String, Value> = std::fs::read(&path)
        .ok()
        .and_then(|d| serde_json::from_slice(&d).ok())
        .and_then(|v: Value| v.as_object().cloned())
        .unwrap_or_default();
    notes.insert(
        id,
        serde_json::json!({
            "plan": plan.trim(),
            "renewal": renewal.trim(),
        }),
    );
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    serde_json::to_vec_pretty(&Value::Object(notes))
        .ok()
        .and_then(|data| std::fs::write(path, data).ok())
        .is_some()
}

#[tauri::command]
fn open_url(url: String) {
    let ok = url.starts_with("https://github.com/nirvanasangsara-AI/phosphor-hud/");
    if ok {
        let _ = std::process::Command::new("cmd")
            .args(["/C", "start", "", &url])
            .spawn();
    }
}

#[tauri::command]
fn hud_state(prefs: State<Prefs>) -> HudModel {
    let demo = *prefs.demo.lock().unwrap_or_else(|e| e.into_inner());
    let show_dev = *prefs.show_dev.lock().unwrap_or_else(|e| e.into_inner());
    let model = build_model(demo, show_dev);
    publish_phone(&prefs, &model);
    model
}

#[tauri::command]
fn hide_hud(app: AppHandle) {
    hide_hud_window(&app);
}

#[tauri::command]
fn show_hud(app: AppHandle) {
    show_hud_window(&app);
}

#[tauri::command]
fn set_demo(prefs: State<Prefs>, enabled: bool) {
    if let Ok(mut demo) = prefs.demo.lock() {
        *demo = enabled;
    }
    save_prefs(&prefs);
}

#[tauri::command]
fn set_show_dev(prefs: State<Prefs>, enabled: bool) {
    if let Ok(mut flag) = prefs.show_dev.lock() {
        *flag = enabled;
    }
    save_prefs(&prefs);
}

#[tauri::command]
fn phone_sync_state(prefs: State<Prefs>) -> PhoneSyncView {
    phone_view(&prefs)
}

#[tauri::command]
fn set_phone_sync(prefs: State<Prefs>, enabled: bool) -> PhoneSyncView {
    if let Ok(mut flag) = prefs.phone_sync.lock() {
        *flag = enabled;
    }
    if enabled {
        let _ = ensure_phone(&prefs);
        let demo = prefs.demo.lock().map(|g| *g).unwrap_or(false);
        let show_dev = prefs.show_dev.lock().map(|g| *g).unwrap_or(false);
        let model = build_model(demo, show_dev);
        publish_phone(&prefs, &model);
    } else if let Ok(mut slot) = prefs.phone.lock() {
        if let Some(mut server) = slot.take() {
            server.stop();
        }
    }
    save_prefs(&prefs);
    phone_view(&prefs)
}

#[tauri::command]
fn collapse_prefs(prefs: State<Prefs>) -> CollapsePrefs {
    CollapsePrefs {
        mode: prefs
            .collapse_mode
            .lock()
            .map(|g| g.clone())
            .unwrap_or_else(|_| "doubleClick".into()),
        remembered: prefs
            .collapse_remembered
            .lock()
            .map(|g| g.clone())
            .unwrap_or_else(|_| "doubleClick".into()),
    }
}

#[tauri::command]
fn set_collapse_mode(prefs: State<Prefs>, mode: String, remembered: String) {
    if let Ok(mut slot) = prefs.collapse_mode.lock() {
        *slot = canon_mode(&mode);
    }
    if let Ok(mut slot) = prefs.collapse_remembered.lock() {
        *slot = canon_remembered(&remembered);
    }
    save_prefs(&prefs);
}

#[tauri::command]
fn set_hud_collapsed(app: AppHandle, prefs: State<Prefs>, collapsed: bool) {
    if let Some(window) = hud(&app) {
        resize_hud(&window, &prefs, collapsed);
    }
}

#[tauri::command]
fn rotate_phone_code(prefs: State<Prefs>) -> PhoneSyncView {
    if let Ok(slot) = prefs.phone.lock() {
        if let Some(server) = slot.as_ref() {
            server.rotate_code(now_secs());
        }
    }
    phone_view(&prefs)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let saved = read_prefs(&support_dir());
    tauri::Builder::default()
        .plugin(tauri_plugin_autostart::init(
            tauri_plugin_autostart::MacosLauncher::LaunchAgent,
            None,
        ))
        .manage(Prefs {
            demo: Mutex::new(saved.demo),
            show_dev: Mutex::new(saved.show_dev),
            phone_sync: Mutex::new(saved.phone_sync),
            phone: Mutex::new(None),
            collapse_mode: Mutex::new(canon_mode(&saved.collapse_mode)),
            collapse_remembered: Mutex::new(canon_remembered(&saved.collapse_remembered)),
            expanded_height: Mutex::new(0.0),
        })
        .setup(|app| {
            if let Some(prefs) = app.try_state::<Prefs>() {
                if *prefs.phone_sync.lock().unwrap_or_else(|e| e.into_inner()) {
                    let _ = ensure_phone(&prefs);
                }
            }
            if let Some(window) = app.get_webview_window("hud") {
                let _ = window.set_title(&format!("Phosphor {}", env!("PHOSPHOR_VERSION")));
                let hidden = window.clone();
                window.on_window_event(move |event| {
                    if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                        api.prevent_close();
                        let _ = hidden.hide();
                    }
                });
            }
            let korean = read_prefs(&support_dir()).language == "korean";
            let version_label = format!("Phosphor {}", env!("PHOSPHOR_VERSION"));
            let version = MenuItem::with_id(app, "version", version_label, false, None::<&str>)?;
            let show = MenuItem::with_id(app, "show", if korean { "HUD 보기" } else { "Show HUD" }, true, None::<&str>)?;
            let hide = MenuItem::with_id(app, "hide", if korean { "HUD 숨기기" } else { "Hide HUD" }, true, None::<&str>)?;
            let login = MenuItem::with_id(app, "login", if korean { "로그인 시 실행" } else { "Launch at login" }, true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", if korean { "Phosphor 종료" } else { "Quit Phosphor" }, true, None::<&str>)?;
            let display = Submenu::with_items(app, if korean { "화면" } else { "Display" }, true, &[&login])?;
            let about = Submenu::with_items(app, if korean { "정보" } else { "About" }, true, &[&version])?;
            let menu = Menu::with_items(app, &[&show, &hide, &display, &about, &quit])?;
            let icon = tauri::image::Image::from_bytes(include_bytes!("../icons/32x32.png"))?;
            let _tray = TrayIconBuilder::with_id("phosphor")
                .menu(&menu)
                .tooltip("Phosphor")
                .icon(icon)
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "show" => show_hud_window(app),
                    "hide" => hide_hud_window(app),
                    "quit" => app.exit(0),
                    "login" => {
                        let auto = app.autolaunch();
                        if auto.is_enabled().unwrap_or(false) {
                            let _ = auto.disable();
                        } else {
                            let _ = auto.enable();
                        }
                    }
                    _ => {}
                })
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        let app = tray.app_handle();
                        if let Some(window) = app.get_webview_window("hud") {
                            if window.is_visible().unwrap_or(false) {
                                let _ = window.hide();
                            } else {
                                let _ = window.show();
                                let _ = window.set_focus();
                            }
                        }
                    }
                })
                .build(app)?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            app_version,
            show_unavailable_enabled,
            set_show_unavailable,
            ui_language,
            set_ui_language,
            open_external,
            open_login,
            set_service_key,
            set_subscription,
            hud_state,
            hide_hud,
            show_hud,
            set_demo,
            set_show_dev,
            phone_sync_state,
            set_phone_sync,
            rotate_phone_code,
            collapse_prefs,
            set_collapse_mode,
            set_hud_collapsed,
            open_url
        ])
        .run(tauri::generate_context!())
        .expect("error while running Phosphor");
}

#[cfg(windows)]
mod wincred {
    use std::ffi::c_void;
    use std::os::windows::ffi::OsStrExt;
    use std::ptr;

    #[repr(C)]
    struct CredentialW {
        flags: u32,
        type_: u32,
        target_name: *mut u16,
        comment: *mut u16,
        last_written: i64,
        credential_blob_size: u32,
        credential_blob: *mut u8,
        persist: u32,
        attribute_count: u32,
        attributes: *mut c_void,
        target_alias: *mut u16,
        user_name: *mut u16,
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn CredWriteW(credential: *const CredentialW, flags: u32) -> i32;
        fn CredReadW(target: *const u16, type_: u32, flags: u32, credential: *mut *mut CredentialW) -> i32;
        fn CredFree(buffer: *mut c_void);
    }

    fn wide(text: &str) -> Vec<u16> {
        std::ffi::OsStr::new(text).encode_wide().chain(std::iter::once(0)).collect()
    }

    pub fn write(target: &str, secret: &str) -> bool {
        let mut target = wide(target);
        let mut user = wide("phosphor");
        let mut blob = secret.as_bytes().to_vec();
        let cred = CredentialW {
            flags: 0,
            type_: 1,
            target_name: target.as_mut_ptr(),
            comment: ptr::null_mut(),
            last_written: 0,
            credential_blob_size: blob.len() as u32,
            credential_blob: blob.as_mut_ptr(),
            persist: 2,
            attribute_count: 0,
            attributes: ptr::null_mut(),
            target_alias: ptr::null_mut(),
            user_name: user.as_mut_ptr(),
        };
        unsafe { CredWriteW(&cred, 0) != 0 }
    }

    pub fn read(target: &str) -> Option<String> {
        let target = wide(target);
        let mut cred = ptr::null_mut();
        let ok = unsafe { CredReadW(target.as_ptr(), 1, 0, &mut cred) != 0 };
        if !ok || cred.is_null() {
            return None;
        }
        let secret = unsafe {
            let size = (*cred).credential_blob_size as usize;
            let bytes = std::slice::from_raw_parts((*cred).credential_blob, size);
            let text = String::from_utf8_lossy(bytes).trim().to_string();
            CredFree(cred as *mut c_void);
            text
        };
        if secret.is_empty() { None } else { Some(secret) }
    }
}
