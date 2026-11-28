import { isBot } from "./fit.mjs"
import snapshot from "../snapshot/rank.json" with { type: "json" }

function hourStamp(date) {
  return date.toISOString().slice(0, 13).replace("T", "-")
}

/** About 1% of the hours in the last 7 days, at random positions. */
function randomHours(windowHours = 168, fraction = 0.01) {
  const n = Math.max(1, Math.round(windowHours * fraction))
  const picked = new Set()
  while (picked.size < n) picked.add(Math.floor(Math.random() * windowHours))
  const now = Date.now()
  return [...picked].map((ago) => new Date(now - ago * 3600 * 1000))
}

async function openedLogins(date) {
  const res = await fetch(`https://data.gharchive.org/${hourStamp(date)}.json.gz`)
  if (!res.ok || !res.body) return []
  const len = Number(res.headers.get("content-length") || 0)
  if (len > 20_000_000) return []
  const text = await new Response(res.body.pipeThrough(new DecompressionStream("gzip"))).text()
  const logins = []
  for (const line of text.split("\n")) {
    if (!line.includes('"PullRequestEvent"')) continue
    let ev
    try { ev = JSON.parse(line) } catch { continue }
    if (ev.type !== "PullRequestEvent" || ev.payload?.action !== "opened") continue
    const login = ev.actor?.login
    if (!login || isBot(login, 0)) continue
    logins.push(login)
  }
  return logins
}

async function exactWeeklyCount(login, token) {
  const since = new Date(Date.now() - 7 * 86400 * 1000).toISOString().slice(0, 10)
  const q = encodeURIComponent(`author:${login} type:pr is:public created:>=${since}`)
  const res = await fetch(`https://api.github.com/search/issues?q=${q}`, {
    headers: {
      Authorization: `Bearer ${token}`,
      "User-Agent": "phosphor-pr-rank",
      Accept: "application/vnd.github+json",
    },
  })
  if (!res.ok) return null
  const body = await res.json()
  return body.total_count ?? null
}

export default {
  async scheduled(_event, env) {
    const logins = new Set()
    for (const hour of randomHours()) {
      for (const login of await openedLogins(hour)) logins.add(login)
    }
    const exact = []
    const token = env.GITHUB_TOKEN
    if (token) {
      for (const login of [...logins].slice(0, 40)) {
        const count = await exactWeeklyCount(login, token)
        if (count != null) exact.push({ login, count })
      }
    }
    await env.PR_RANK.put("sample.json", JSON.stringify({
      builtAt: new Date().toISOString().slice(0, 10),
      sampledAuthors: logins.size,
      exact,
      note: "Inputs for an offline log-pmf spline under thinning p=0.0104. This cron does not replace rank.json.",
    }))
  },

  async fetch(request, env) {
    const url = new URL(request.url)
    if (url.pathname !== "/rank.json") return new Response("not found", { status: 404 })
    const published = await env.PR_RANK.get("rank.json")
    const body = published || JSON.stringify(snapshot)
    return new Response(body, {
      headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" },
    })
  },
}
