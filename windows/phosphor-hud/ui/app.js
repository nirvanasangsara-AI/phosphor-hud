const invoke = (cmd, args) => window.__TAURI__.core.invoke(cmd, args);

// Same transitions as Collapse.reduce in Sources/PhosphorCore/Collapse.swift.
const HOVER_LEAVE_MS = 800;

function freshCollapse() {
  return { mode: "doubleClick", remembered: "doubleClick", expanded: true, held: false, armed: false };
}

function restoreCollapse(mode, remembered) {
  if (mode === "pin") {
    return {
      mode: "pin",
      remembered: remembered === "auto" ? "auto" : "doubleClick",
      expanded: true,
      held: false,
      armed: false,
    };
  }
  if (mode === "auto") {
    return { mode: "auto", remembered: "auto", expanded: false, held: false, armed: false };
  }
  return freshCollapse();
}

function applyMode(state, mode) {
  const next = { ...state, held: false, armed: false };
  if (mode === "pin") {
    if (next.mode !== "pin") next.remembered = next.mode;
    next.mode = "pin";
    next.expanded = true;
  } else if (mode === "auto") {
    next.mode = "auto";
    next.remembered = "auto";
    next.expanded = false;
  } else {
    const switching = next.mode !== "doubleClick";
    next.mode = "doubleClick";
    next.remembered = "doubleClick";
    if (switching) next.expanded = true;
  }
  return next;
}

function reduceCollapse(state, event) {
  if (event === "pin") {
    if (state.mode === "pin") return applyMode(state, state.remembered === "auto" ? "auto" : "doubleClick");
    const next = { ...state, remembered: state.mode };
    return applyMode(next, "pin");
  }
  if (event.choose) return applyMode(state, event.choose);
  if (event === "double") {
    if (state.mode !== "doubleClick") return state;
    return { ...state, expanded: !state.expanded, held: false, armed: false, hoverPeek: false };
  }
  if (event === "enter") {
    if (state.mode === "doubleClick" && !state.expanded) {
      return { ...state, expanded: true, hoverPeek: true, armed: false };
    }
    if (state.mode !== "auto") return state;
    return { ...state, expanded: true, armed: false };
  }
  if (event === "leave") {
    if (state.mode === "doubleClick" && state.hoverPeek) {
      return { ...state, expanded: false, hoverPeek: false, armed: false };
    }
    if (state.mode !== "auto" || !state.expanded) return state;
    if (state.held) return { ...state, expanded: false, held: false, armed: false };
    return { ...state, armed: true };
  }
  if (event === "delay") {
    if (state.mode !== "auto" || !state.armed || state.held) return state;
    return { ...state, expanded: false, armed: false };
  }
  if (event === "click") {
    if (state.mode !== "auto") return state;
    if (!state.expanded) return { ...state, expanded: true, held: false, armed: false };
    return { ...state, held: true, armed: false };
  }
  return state;
}

const STRINGS = {
  english: {
    pin: "Pin", pinned: "Pinned", fold: "Collapse", doubleClick: "Double-click", auto: "Automatic",
    pinHelp: "Keep the panel open. Click again to restore the previous collapse mode.",
    refresh: "Refresh", keys: "Keys", hide: "Hide", services: "Services to show",
    todayUnknown: "Today unavailable", balanceUnknown: "Balance unavailable",
    rankBasis: "Rank basis", world: "Worldwide", korea: "Korea", rankLoading: "Checking rank…",
    updateLoading: "Checking for an update…", koreaPending: "Korea rank not ready",
    rankAsOf: "Rank date", lookedUp: "looked up", personalUnknown: "Personal figure unavailable",
    rankUnknown: "Rank unavailable", noPr: "No public PRs", offTable: "off the table", publicCount: "Public",
    personalTop: "Personal top", updateReady: "available", update: "Update", updateUnknown: "Update unavailable",
    keyPrompt: "Service id (devin, elevenlabs, manus, deepseek, heygen, liveavatar, higgsfield, perplexity, suno, replit)",
    replitPlan: "Plan name (Core or Pro)",
    replitAllowanceCore: "Core monthly allowance from the Replit pricing page: $20/mo includes $20 of credits, no rollover. Not a live balance.",
    replitAllowancePro: "Pro monthly allowance from the Replit pricing page: from $100/mo. Not a live balance.",
    replitAllowance: "Replit does not report live credits or usage. Core is $20/mo and includes $20 of credits with no rollover. Pro starts at $100/mo. Those figures are the plan's monthly allowance from the pricing page.",
    planPrompt: "Plan name", renewalPrompt: "Renewal date", secretPrompt: "API key",
    keyNeeded: "API key needed", showUnavailable: "Show unavailable", connect: "Connect",
    cancel: "Cancel", continue: "Continue",
    subscription: "subscription", apiBilling: "API billing", adminKey: "admin key",
    openPage: "Open this page?\n{0}", runCommand: "Run this command in a terminal?\n{0}\n\nPhosphor will not install software.",
    logsLine: "Logs {0}D: {1} tokens", apiBit: " · ≈${0} API-equivalent",
    roiLine: "ROI {0}x over {1} days", plansLine: "Plans ${0} / month",
    mergedLine: "{0} · merged {1}/{2}/{3} · {4}",
    ghBlank: "GitHub CLI is not logged in, so PR counts stay blank.",
    demo: "Demo data", githubPRs: "GitHub PRs", phone: "Phone sync",
  },
  korean: {
    pin: "고정", pinned: "고정됨", fold: "접기", doubleClick: "더블클릭", auto: "자동",
    pinHelp: "항상 펼칩니다. 다시 누르면 이전 접기 방식으로 돌아갑니다.",
    refresh: "새로고침", keys: "키", hide: "숨기기", services: "표시할 서비스",
    todayUnknown: "오늘 확인 불가", balanceUnknown: "잔액 확인 불가",
    rankBasis: "순위 기준", world: "전 세계", korea: "한국", rankLoading: "순위 확인 중…",
    updateLoading: "업데이트 확인 중…", koreaPending: "한국 순위 준비 중",
    rankAsOf: "순위 기준일", lookedUp: "조회", personalUnknown: "개인 수치 확인 불가",
    rankUnknown: "순위 확인 불가", noPr: "공개 PR 없음", offTable: "표 밖", publicCount: "공개",
    personalTop: "개인 상위", updateReady: "사용 가능", update: "업데이트", updateUnknown: "업데이트 확인 불가",
    keyPrompt: "서비스 id (devin, elevenlabs, manus, deepseek, heygen, liveavatar, higgsfield, perplexity, suno, replit)",
    replitPlan: "요금제 이름 (Core 또는 Pro)",
    replitAllowanceCore: "Replit 가격표의 Core 월 포함량입니다. 월 $20에 크레딧 $20이 포함되고 이월되지 않습니다. 실시간 잔액이 아닙니다.",
    replitAllowancePro: "Replit 가격표의 Pro 월 포함량입니다. 월 $100부터입니다. 실시간 잔액이 아닙니다.",
    replitAllowance: "Replit은 실시간 크레딧과 사용량을 알려 주지 않습니다. Core는 월 $20에 크레딧 $20이 포함되고 이월되지 않습니다. Pro는 월 $100부터입니다. 이 금액은 가격표의 월 포함량입니다.",
    planPrompt: "요금제 이름", renewalPrompt: "갱신일", secretPrompt: "API 키",
    keyNeeded: "API 키 필요", showUnavailable: "연결 없는 서비스 표시", connect: "연결",
    cancel: "취소", continue: "계속",
    subscription: "구독", apiBilling: "API 결제", adminKey: "관리자 키",
    openPage: "이 페이지를 열까요?\n{0}", runCommand: "터미널에서 이 명령을 실행할까요?\n{0}\n\nPhosphor는 설치하지 않습니다.",
    logsLine: "{0}일 로그: 토큰 {1}", apiBit: " · ≈${0} API 환산",
    roiLine: "ROI {0}배 · {1}일", plansLine: "요금제 월 ${0}",
    mergedLine: "{0} · 머지 {1}/{2}/{3} · {4}",
    ghBlank: "GitHub CLI에 로그인되어 있지 않아 PR 수가 비어 있습니다.",
    demo: "데모 데이터", githubPRs: "GitHub PR", phone: "폰 동기화",
  },
};
let uiLang = "english";
function t(key) { return (STRINGS[uiLang] || STRINGS.english)[key] || STRINGS.english[key] || key; }
function tf(key, ...args) {
  let s = t(key);
  args.forEach((a, i) => { s = s.split(`{${i}}`).join(String(a)); });
  return s;
}
function applyChrome() {
  const pin = document.getElementById("pin");
  if (pin) {
    pin.textContent = collapse.mode === "pin" ? t("pinned") : t("pin");
    pin.title = t("pinHelp");
  }
  const select = document.getElementById("collapse-mode");
  if (select) {
    select.title = t("fold");
    select.setAttribute("aria-label", t("fold"));
    const labels = { pin: t("pin"), doubleClick: t("doubleClick"), auto: t("auto") };
    for (const option of select.options) option.textContent = labels[option.value] || option.textContent;
  }
  const names = { refresh: "refresh", keys: "keys", hide: "hide", unavailable: "showUnavailable" };
  for (const [id, key] of Object.entries(names)) {
    const el = document.getElementById(id);
    if (el) { el.textContent = t(key); el.title = t(key); }
  }
}

let collapse = freshCollapse();
let collapseTimer = 0;
let collapseReady = false;

function sendCollapse(event) {
  const before = collapse;
  const next = reduceCollapse(before, event);
  if (next.armed && !before.armed) {
    clearTimeout(collapseTimer);
    collapseTimer = setTimeout(() => sendCollapse("delay"), HOVER_LEAVE_MS);
  } else if (!next.armed) {
    clearTimeout(collapseTimer);
  }
  collapse = next;
  const panel = document.getElementById("panel");
  panel.classList.toggle("collapsed", !collapse.expanded);
  const pin = document.getElementById("pin");
  pin.classList.toggle("on", collapse.mode === "pin");
  applyChrome();
  const select = document.getElementById("collapse-mode");
  if (select.value !== collapse.mode) select.value = collapse.mode;
  if (before.expanded !== collapse.expanded) {
    invoke("set_hud_collapsed", { collapsed: !collapse.expanded }).catch(() => {});
  }
  if (collapseReady && (before.mode !== collapse.mode || before.remembered !== collapse.remembered)) {
    invoke("set_collapse_mode", { mode: collapse.mode, remembered: collapse.remembered }).catch(() => {});
  }
}

const rowsEl = document.getElementById("rows");
const footEl = document.getElementById("foot");
const alertsEl = document.getElementById("alerts");
const peakEl = document.getElementById("peak");

function pct(n) {
  const v = Math.max(0, Math.min(100, Number(n) || 0));
  return Math.round(v);
}

function allowanceText(amount) {
  if (amount === "replit allowance core") return t("replitAllowanceCore");
  if (amount === "replit allowance pro") return t("replitAllowancePro");
  if (amount === "replit allowance") return t("replitAllowance");
  return amount;
}

function bar(window, color) {
  if (window.kind === "meter") {
    return `<div class="amount">${escapeHtml(allowanceText(window.amount || ""))}</div>`;
  }
  const used = pct(window.usedPercent);
  const warn = window.warns || used >= 90;
  const fill = color;
  const forecast = window.forecastText
    ? `<div class="forecast${window.warns ? " warn" : ""}">${escapeHtml(window.forecastRate ? window.forecastRate + " · " : "")}${escapeHtml(window.forecastText)}</div>`
    : "";
  const reset = window.resetsIn ? `<div class="detail">resets in ${escapeHtml(window.resetsIn)}</div>` : "";
  const amount = window.amount ? `<div class="detail">${escapeHtml(window.amount)}</div>` : "";
  return `
    <div class="win">
      <span class="label">${escapeHtml(window.label)}</span>
      <div class="bar"><span style="width:${used}%;background:${fill}"></span></div>
      <span class="pct">${used}%${warn ? " ⚠" : ""}</span>
    </div>
    ${amount}
    ${forecast}
    ${reset}
  `;
}

function escapeHtml(s) {
  return String(s)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function render(model) {
  const gauged = model.rows.flatMap((r) => r.windows.filter((w) => w.gauged));
  const peak = gauged.reduce((m, w) => Math.max(m, w.usedPercent || 0), 0);
  peakEl.textContent = gauged.length ? `Φ ${pct(peak)}%` : "";
  const soonest = gauged
    .filter((w) => typeof w.resetsAt === "number")
    .sort((a, b) => a.resetsAt - b.resetsAt)[0];
  const resetEl = document.getElementById("reset");
  resetEl.textContent = soonest && soonest.resetsIn ? `· ${soonest.resetsIn}` : "";

  if (model.alerts && model.alerts.length) {
    alertsEl.hidden = false;
    alertsEl.textContent = model.alerts.join(" · ");
  } else {
    alertsEl.hidden = true;
  }

  if (!model.rows.length) {
    rowsEl.innerHTML = `<div class="empty">Nothing to show yet.</div>`;
  } else {
    const companyOf = (id) => {
      const base = String(id || "").split("@")[0];
      if (base === "codex" || base === "openai-api") return "OpenAI";
      if (base === "claude" || base === "anthropic-api") return "Claude";
      if (["antigravity", "gemini", "gemini-app", "google-ai-credits", "gemini-api", "vertex"].includes(base)) return "Google AI";
      return "";
    };
    const counts = {};
    for (const row of model.rows) {
      const name = companyOf(row.id);
      if (name) counts[name] = (counts[name] || 0) + 1;
    }
    let lastGroup = "";
    rowsEl.innerHTML = model.rows
      .map((row) => {
        const company = companyOf(row.id);
        const header = company && counts[company] > 1 && company !== lastGroup
          ? `<div class="group">${escapeHtml(company)}</div>` : "";
        lastGroup = company && counts[company] > 1 ? company : "";
        const kind = row.id.startsWith("codex") || row.id.startsWith("claude@") || row.id === "claude"
          ? t("subscription")
          : (row.id.startsWith("openai-api") || row.id.startsWith("anthropic-api")
            ? `${t("adminKey")}, ${t("apiBilling")}`
            : (row.id.startsWith("gemini-api") ? t("apiBilling") : ""));
        const windows = (row.windows || []).map((w) => bar(w, row.color)).join("");
        const message = row.message === "API key needed" ? t("keyNeeded") : row.message;
        const offerConnect = row.message === "API key needed" || SUBSCRIPTIONS.includes(row.id)
          || (CLI_LOGIN[row.id] && row.status !== "ok" && row.status !== "idle");
        const connect = offerConnect
          ? `<button type="button" data-connect="${escapeHtml(row.id)}">${escapeHtml(t("connect"))}</button>`
          : "";
        const msg = message ? `<div class="msg">${escapeHtml(message)}</div>` : "";
        const detail = row.detail ? `<div class="detail">${escapeHtml(row.detail)}</div>` : "";
        const plan = row.plan ? `<span class="plan">${escapeHtml(row.plan)}</span>` : "";
        const note = kind ? ` — ${escapeHtml(kind)}` : "";
        return `
          ${header}
          <section class="row ${escapeHtml(row.status)}">
            <div class="head">
              <span class="badge" style="background:${escapeHtml(row.color)}">${escapeHtml(row.monogram)}</span>
              <span class="title">${escapeHtml(row.name)}${note}</span>
              ${plan}
            </div>
            <div class="facts">${escapeHtml(row.todayText || t("todayUnknown"))} · ${escapeHtml(row.balanceText || t("balanceUnknown"))}</div>
            ${windows}
            ${detail}
            ${msg}
            ${connect}
          </section>
        `;
      })
      .join("");
    rowsEl.querySelectorAll("[data-connect]").forEach((button) => {
      button.addEventListener("click", () => connectService(button.getAttribute("data-connect")));
    });
  }

  const f = model.footer || {};
  const money = f.apiValue ? tf("apiBit", Number(f.apiValue).toFixed(2)) : "";
  const roi = f.roi ? `<div><strong>${escapeHtml(tf("roiLine", Number(f.roi).toFixed(1), f.days))}</strong></div>` : "";
  const monthly = f.monthlyUsd != null ? `<div>${escapeHtml(tf("plansLine", Number(f.monthlyUsd).toFixed(0)))}</div>` : "";
  const dev = f.dev
    ? `<div>${escapeHtml(tf("mergedLine", f.dev.login, f.dev.mergedToday, f.dev.merged7, f.dev.merged30, f.dev.tierLabel))}</div>`
    : model.showDev
      ? `<div>${escapeHtml(t("ghBlank"))}</div>`
      : "";
  const chart = chartHtml(model.chart);
  const rank = `<div class="rank-row"><select id="rank-basis" aria-label="${escapeHtml(t("rankBasis"))}"><option value="world">${escapeHtml(t("world"))}</option><option value="korea">${escapeHtml(t("korea"))}</option></select><div id="rank" class="rank">${escapeHtml(t("rankLoading"))}</div></div>`;
  const update = `<button id="update" type="button">${escapeHtml(t("updateLoading"))}</button>`;
  footEl.innerHTML = `
    ${chart}
    ${rank}
    ${update}
    <div>${escapeHtml(tf("logsLine", f.days || 7, Number(f.tokens || 0).toLocaleString()))}${escapeHtml(money)}</div>
    ${roi}
    ${monthly}
    ${dev}
    <div>${escapeHtml(f.note || "")}</div>
    <div class="toggles">
      <label><input id="demo" type="checkbox" ${model.demo ? "checked" : ""}/> ${escapeHtml(t("demo"))}</label>
      <label><input id="dev" type="checkbox" ${model.showDev ? "checked" : ""}/> ${escapeHtml(t("githubPRs"))}</label>
      <label><input id="phone-sync" type="checkbox"/> ${escapeHtml(t("phone"))}</label>
    </div>
  `;
  document.getElementById("demo").addEventListener("change", async (e) => {
    await invoke("set_demo", { enabled: e.target.checked });
    refresh();
  });
  document.getElementById("dev").addEventListener("change", async (e) => {
    await invoke("set_show_dev", { enabled: e.target.checked });
    refresh();
  });
  document.getElementById("phone-sync").addEventListener("change", async (e) => {
    const view = await invoke("set_phone_sync", { enabled: e.target.checked });
    showPhone(view);
  });
  loadPhone();
  const basis = document.getElementById("rank-basis");
  if (basis) basis.addEventListener("change", () => loadRank(f.publicOpened7));
  loadRank(f.publicOpened7);
  checkUpdate();
}

function chartHtml(points) {
  if (!points || !points.length) return "";
  const max = Math.max(1, ...points.map((p) => Number(p.tokens) || 0));
  const bars = points
    .map((p) => `<i title="${escapeHtml(p.day)}" style="height:${Math.max(2, Math.round(36 * (Number(p.tokens) || 0) / max))}px"></i>`)
    .join("");
  const labels = points
    .map((p) => `<span class="${p.isToday ? "today" : ""}">${escapeHtml(p.label || "")}</span>`)
    .join("");
  return `<section class="chart"><div class="cbars">${bars}</div><div class="clabels">${labels}</div></section>`;
}

function newerVersion(latest, current) {
  const parts = (s) => String(s || "").replace(/^v/i, "").split(".").map((n) => parseInt(n, 10) || 0);
  const a = parts(latest);
  const b = parts(current);
  const n = Math.max(a.length, b.length);
  for (let i = 0; i < n; i++) {
    const x = a[i] || 0;
    const y = b[i] || 0;
    if (x !== y) return x > y;
  }
  return false;
}

async function loadRank(count) {
  const el = document.getElementById("rank");
  if (!el) return;
  try {
    const res = await fetch("https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/rank-data/rank.json");
    if (!res.ok) throw new Error(String(res.status));
    const table = await res.json();
    const asOf = String(table.builtAt || "").replace(/^\d{4}-0?/, "").replace("-0?", "/").replace("-", "/");
    const basis = document.getElementById("rank-basis")?.value || "world";
    if (basis === "korea" && !table.korea?.ready) {
      const k = table.korea || {};
      el.innerHTML = `<span class="rank-label">${escapeHtml(t("koreaPending"))}</span> <span class="asof">${escapeHtml(t("rankAsOf"))} ${escapeHtml(asOf)} · ${escapeHtml(t("lookedUp"))} ${k.lookedUp || 0}/${table.worldAuthors || 0}</span>`;
      return;
    }
    const shares = basis === "korea" ? table.korea.shares : table.shares;
    const line = count == null ? t("personalUnknown") : rankText(count, shares);
    el.innerHTML = `<span class="rank-label">${escapeHtml(line)}</span> <span class="asof">${escapeHtml(t("rankAsOf"))} ${escapeHtml(asOf)}</span>`;
  } catch {
    el.textContent = t("rankUnknown");
  }
}

function rankText(count, shares) {
  if (!count) return t("noPr");
  const row = (shares || []).find((s) => s.n === count);
  if (!row) return `${t("publicCount")} ${count} · ${t("offTable")}`;
  const pct = row.topShare * 100;
  const text = pct >= 10 ? String(Math.round(pct)) : (Math.round(pct * 10) / 10).toFixed(1);
  return `${t("personalTop")} ${text}%`;
}

async function checkUpdate() {
  const el = document.getElementById("update");
  if (!el) return;
  try {
    const current = await invoke("app_version");
    const res = await fetch("https://api.github.com/repos/nirvanasangsara-AI/phosphor-hud/releases/latest", {
      headers: { Accept: "application/vnd.github+json", "User-Agent": "Phosphor" },
    });
    if (!res.ok) throw new Error(String(res.status));
    const body = await res.json();
    const latest = String(body.tag_name || "").replace(/^v/i, "");
    if (newerVersion(latest, current)) {
      el.textContent = `${t("update")} · ${latest} ${t("updateReady")}`;
      el.onclick = () => invoke("open_url", { url: body.html_url });
    } else {
      el.textContent = `${t("update")} · ${current}`;
      el.onclick = null;
    }
  } catch {
    el.textContent = t("updateUnknown");
  }
}

function showPhone(view) {
  const box = document.getElementById("phone-card");
  const toggle = document.getElementById("phone-sync");
  if (toggle) toggle.checked = !!view.enabled;
  if (!view || !view.enabled) {
    box.hidden = true;
    box.innerHTML = "";
    return;
  }
  box.hidden = false;
  box.innerHTML = `
    <div>Same Wi-Fi. The phone keeps a pairing token, not your logins.</div>
    <div class="code">${escapeHtml(view.code || "")}</div>
    <div>${escapeHtml(view.host || "")}:${view.port || ""}</div>
    <div>${view.qrSvg || ""}</div>
    <button id="new-code" type="button">New code</button>
  `;
  document.getElementById("new-code").addEventListener("click", async () => {
    showPhone(await invoke("rotate_phone_code"));
  });
}

async function loadPhone() {
  try {
    showPhone(await invoke("phone_sync_state"));
  } catch (_) {
    /* the card stays hidden until the command exists */
  }
}

async function refresh() {
  try {
    const model = await invoke("hud_state");
    render(model);
  } catch (err) {
    rowsEl.innerHTML = `<div class="empty">Could not read usage. ${escapeHtml(err)}</div>`;
  }
}

document.getElementById("refresh").addEventListener("click", refresh);
document.getElementById("hide").addEventListener("click", () => invoke("hide_hud"));
document.getElementById("pin").addEventListener("click", (event) => {
  event.stopPropagation();
  sendCollapse("pin");
});
document.getElementById("pin").addEventListener("dblclick", (event) => event.stopPropagation());
document.getElementById("collapse-mode").addEventListener("change", (event) => {
  sendCollapse({ choose: event.target.value });
});
document.getElementById("collapse-mode").addEventListener("click", (event) => event.stopPropagation());
document.getElementById("collapse-mode").addEventListener("dblclick", (event) => event.stopPropagation());
document.getElementById("strip").addEventListener("click", () => sendCollapse("click"));
document.getElementById("strip").addEventListener("dblclick", () => sendCollapse("double"));
document.getElementById("panel").addEventListener("mouseenter", () => sendCollapse("enter"));
document.getElementById("panel").addEventListener("mouseleave", () => sendCollapse("leave"));
invoke("collapse_prefs")
  .then((prefs) => {
    collapse = freshCollapse();
    const mode = prefs.mode === "pin" || prefs.mode === "auto" ? prefs.mode : "doubleClick";
    sendCollapse({ choose: mode });
    if (mode === "pin" && prefs.remembered === "auto") collapse.remembered = "auto";
  })
  .catch(() => {})
  .finally(() => {
    collapseReady = true;
  });
invoke("app_version").then((version) => {
  document.querySelector(".name").textContent = `Phosphor ${version}`;
  document.title = `Phosphor ${version}`;
});
const SUBSCRIPTIONS = ["perplexity", "suno", "replit"];
const USAGE_PAGES = {
  perplexity: "https://www.perplexity.ai/settings",
  suno: "https://suno.com/account",
  replit: "https://replit.com/settings/usage",
};
const BILLING_PAGES = {
  replit: "https://replit.com/settings/billing",
};
const KEY_PAGES = {
  devin: "https://app.devin.ai/settings/devin-api",
  elevenlabs: "https://elevenlabs.io/app/settings/api-keys",
  manus: "https://manus.im/app#settings/developers",
  deepseek: "https://platform.deepseek.com/api_keys",
  heygen: "https://platform.heygen.com/api-keys",
  liveavatar: "https://app.liveavatar.com/developers",
  higgsfield: "https://open.higgsfield.ai",
  openrouter: "https://openrouter.ai/keys",
  "openai-api": "https://platform.openai.com/settings/organization/admin-keys",
  "anthropic-api": "https://console.anthropic.com/settings/admin-keys",
  "gemini-api": "https://aistudio.google.com/apikey",
};
const CLI_LOGIN = {
  claude: "claude auth login",
  codex: "codex login",
  gemini: "gemini",
  grok: "grok login",
  antigravity: "agy",
  copilot: "gh auth login --hostname github.com --web --git-protocol https",
  muse: "muse login",
};
function confirmChoice(message) {
  return new Promise((resolve) => {
    const box = document.createElement("div");
    box.style.cssText = "position:fixed;inset:0;background:rgba(0,0,0,.45);display:flex;align-items:center;justify-content:center;z-index:50";
    const card = document.createElement("div");
    card.style.cssText = "max-width:360px;background:#1c1c1c;color:#fff;padding:14px;border-radius:8px;font:12px sans-serif";
    const text = document.createElement("div");
    text.textContent = message;
    text.style.whiteSpace = "pre-wrap";
    const row = document.createElement("div");
    row.style.marginTop = "12px";
    const cancel = document.createElement("button");
    cancel.textContent = t("cancel");
    cancel.type = "button";
    const go = document.createElement("button");
    go.textContent = t("continue");
    go.type = "button";
    go.style.marginLeft = "8px";
    cancel.addEventListener("click", () => { box.remove(); resolve(false); });
    go.addEventListener("click", () => { box.remove(); resolve(true); });
    row.append(cancel, go);
    card.append(text, row);
    box.append(card);
    document.body.append(box);
    cancel.focus();
  });
}
async function connectService(id) {
  if (!id) return;
  if (KEY_PAGES[id]) {
    const ok = await confirmChoice(tf("openPage", KEY_PAGES[id]));
    if (!ok) return;
    await invoke("open_external", { url: KEY_PAGES[id] }).catch(() => {});
  }
  if (CLI_LOGIN[id]) {
    const ok = await confirmChoice(tf("runCommand", CLI_LOGIN[id]));
    if (!ok) return;
    await invoke("open_login", { command: CLI_LOGIN[id] }).catch(() => {});
  }
  if (SUBSCRIPTIONS.includes(id)) {
    if (USAGE_PAGES[id]) {
      const open = await confirmChoice(tf("openPage", USAGE_PAGES[id]));
      if (open) await invoke("open_external", { url: USAGE_PAGES[id] }).catch(() => {});
    }
    if (BILLING_PAGES[id]) {
      const bill = await confirmChoice(tf("openPage", BILLING_PAGES[id]));
      if (bill) await invoke("open_external", { url: BILLING_PAGES[id] }).catch(() => {});
    }
    const plan = window.prompt(id === "replit" ? t("replitPlan") : t("planPrompt"), "") ?? "";
    const renewal = window.prompt(t("renewalPrompt"), "") ?? "";
    await invoke("set_subscription", { id, plan, renewal });
  } else if (KEY_PAGES[id]) {
    const secret = window.prompt(t("secretPrompt"), "");
    if (!secret) return;
    await invoke("set_service_key", { id, secret });
  }
  refresh();
}
document.getElementById("keys")?.addEventListener("click", async () => {
  const id = window.prompt(t("keyPrompt"), "elevenlabs");
  if (!id) return;
  if (SUBSCRIPTIONS.includes(id)) {
    const plan = window.prompt(id === "replit" ? t("replitPlan") : t("planPrompt"), "") ?? "";
    const renewal = window.prompt(t("renewalPrompt"), "") ?? "";
    await invoke("set_subscription", { id, plan, renewal });
  } else {
    const secret = window.prompt(t("secretPrompt"), "");
    if (!secret) return;
    await invoke("set_service_key", { id, secret });
  }
  refresh();
});
document.getElementById("unavailable")?.addEventListener("click", async () => {
  const on = await invoke("show_unavailable_enabled").catch(() => false);
  await invoke("set_show_unavailable", { enabled: !on });
  document.getElementById("unavailable")?.classList.toggle("on", !on);
  refresh();
});
document.getElementById("language")?.addEventListener("change", async (event) => {
  uiLang = event.target.value === "korean" ? "korean" : "english";
  applyChrome();
  await invoke("set_ui_language", { language: uiLang }).catch(() => {});
  refresh();
});
invoke("ui_language").then((language) => {
  uiLang = language === "korean" ? "korean" : "english";
  const select = document.getElementById("language");
  if (select) select.value = uiLang;
  applyChrome();
}).catch(() => applyChrome());
refresh();
setInterval(refresh, 60_000);
