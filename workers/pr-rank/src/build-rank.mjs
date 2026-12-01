// Counts public pull requests opened in the last 7 days from the free GH Archive
// hourly files (https://data.gharchive.org). It does not query BigQuery.
//
// BigQuery is not enabled. A week of githubarchive.day is commonly tens of GB
// per day, and four weekly scans can pass the 1 TiB/month free query tier.
// There is no GCP credential here, so this script never starts a billed query.
//
// Profile locations use the GitHub API and are cached. The default Actions token
// is limited to 1,000 requests per hour, so a run looks up at most 800 new
// logins. A personal token in GH_PROFILE_TOKEN raises that cap to 4,000, still
// under the 5,000/hour user limit. Korea percentages are omitted until cached
// profiles cover at least 80% of this week's authors.

import { createGunzip } from "node:zlib"
import { Readable } from "node:stream"
import readline from "node:readline"
import { readFileSync, writeFileSync, mkdirSync } from "node:fs"
import { isBot } from "./fit.mjs"

export const KOREA_COVERAGE = 0.8
export const KOREA_MIN_AUTHORS = 30

export function lookupCap(hasProfileToken) {
  return hasProfileToken ? 4000 : 800
}

export function isKoreaLocation(raw) {
  const s = String(raw || "").toLowerCase()
  if (!s.trim()) return false
  if (s.includes("north korea") || s.includes("dprk") || s.includes("북한") || s.includes("조선민주주의")) return false
  const needles = [
    "south korea", "republic of korea", "korea", "seoul", "busan", "pusan", "incheon", "daegu", "taegu",
    "daejeon", "gwangju", "ulsan", "jeju", "suwon", "대한민국", "한국", "서울", "부산", "인천", "대구",
    "대전", "광주", "울산", "제주", "수원",
  ]
  return needles.some((n) => s.includes(n))
}

export function sharesFromCounts(values) {
  const authors = values.filter((n) => n > 0)
  const total = authors.length
  const shares = []
  for (let n = 1; n <= 100; n++) {
    const atLeast = authors.reduce((s, c) => s + (c >= n ? 1 : 0), 0)
    shares.push({ n, topShare: total ? atLeast / total : 0 })
  }
  const milestones = [10, 5, 2, 1].map((topPercent) => {
    const row = shares.find((s) => s.topShare <= topPercent / 100 + 1e-12)
    return { topPercent, perWeek: row ? row.n : 100 }
  })
  return { authors: total, shares, milestones }
}

export function koreaSlice(counts, locations) {
  let lookedUp = 0
  let matched = 0
  const matchedCounts = []
  for (const [login, n] of counts) {
    if (!Object.prototype.hasOwnProperty.call(locations, login)) continue
    lookedUp++
    if (isKoreaLocation(locations[login])) {
      matched++
      matchedCounts.push(n)
    }
  }
  const world = counts.size
  const coverage = world ? lookedUp / world : 0
  const built = sharesFromCounts(matchedCounts)
  const ready = coverage >= KOREA_COVERAGE && matched >= KOREA_MIN_AUTHORS
  return {
    authors: matched,
    lookedUp,
    coverage,
    ready,
    shares: ready ? built.shares : null,
    milestones: ready ? built.milestones : null,
  }
}

export function hourStamp(date) {
  const iso = date.toISOString()
  const day = iso.slice(0, 10)
  const hour = String(Number(iso.slice(11, 13)))
  return `${day}-${hour}`
}

function countLine(line, counts) {
  if (!line.includes('"PullRequestEvent"') || !line.includes('"opened"')) return
  let ev
  try { ev = JSON.parse(line) } catch { return }
  if (ev.type !== "PullRequestEvent" || ev.payload?.action !== "opened") return
  const login = ev.actor?.login
  if (!login) return
  counts.set(login, (counts.get(login) || 0) + 1)
}

export async function readHour(response, counts) {
  if (!response.ok || !response.body) return 0
  const gunzip = createGunzip()
  const source = Readable.fromWeb(response.body).pipe(gunzip)
  const lines = readline.createInterface({ input: source, crlfDelay: Infinity })
  let n = 0
  for await (const line of lines) {
    countLine(line, counts)
    n++
  }
  return n
}

async function fetchHour(date, counts) {
  const stamp = hourStamp(date)
  const res = await fetch(`https://data.gharchive.org/${stamp}.json.gz`, { signal: AbortSignal.timeout(60_000) })
  if (!res.ok) {
    console.log(`skip ${stamp} HTTP ${res.status}`)
    return
  }
  const lines = await readHour(res, counts)
  globalThis.__rankHoursRead = (globalThis.__rankHoursRead || 0) + 1
  globalThis.__rankLines = (globalThis.__rankLines || 0) + lines
  console.log(`${stamp} lines ${lines} authors ${counts.size}`)
}

async function lookupLocations(logins, locations, token, cap) {
  if (!token || cap <= 0) return 0
  let added = 0
  for (const login of logins) {
    if (added >= cap) break
    if (Object.prototype.hasOwnProperty.call(locations, login)) continue
    const res = await fetch(`https://api.github.com/users/${encodeURIComponent(login)}`, {
      headers: {
        Authorization: `Bearer ${token}`,
        "User-Agent": "phosphor-pr-rank",
        Accept: "application/vnd.github+json",
      },
      signal: AbortSignal.timeout(15_000),
    })
    const remaining = Number(res.headers.get("x-ratelimit-remaining") || "999")
    if (res.status === 403 || res.status === 429 || remaining < 50) {
      console.log(`stop profile lookups at ${added}; HTTP ${res.status}; remaining ${remaining}`)
      break
    }
    if (res.status === 404) {
      locations[login] = ""
      added++
      continue
    }
    if (!res.ok) {
      console.log(`profile ${login} HTTP ${res.status}`)
      break
    }
    const body = await res.json()
    locations[login] = typeof body.location === "string" ? body.location : ""
    added++
    if (added % 100 === 0) console.log(`profiles ${added}`)
  }
  return added
}

function loadLocations(path) {
  try {
    const parsed = JSON.parse(readFileSync(path, "utf8"))
    return parsed.locations && typeof parsed.locations === "object" ? parsed.locations : {}
  } catch {
    return {}
  }
}

async function main() {
  const hours = Number(process.env.RANK_HOURS || 168)
  const now = new Date()
  const counts = new Map()
  for (let ago = 1; ago <= hours; ago++) {
    await fetchHour(new Date(now.getTime() - ago * 3600 * 1000), counts)
  }
  for (const [login, n] of counts) {
    if (isBot(login, n)) counts.delete(login)
  }
  const world = sharesFromCounts([...counts.values()])
  const status = {
    hoursRequested: hours,
    hoursRead: globalThis.__rankHoursRead || 0,
    lines: globalThis.__rankLines || 0,
    worldAuthors: world.authors,
  }
  const complete = status.hoursRead >= Math.floor(hours * 0.9)
  if (!complete) {
    const outDir = process.env.RANK_OUT || "dist"
    mkdirSync(outDir, { recursive: true })
    writeFileSync(`${outDir}/status.json`, JSON.stringify({ ...status, publish: false,
      reason: "GH Archive did not return a full week. The previous rank.json is left in place." }))
    console.log(JSON.stringify({ ...status, publish: false }))
    return
  }
  const profileToken = process.env.GH_PROFILE_TOKEN || ""
  const token = profileToken || process.env.GH_TOKEN || ""
  const cap = lookupCap(Boolean(profileToken))
  const cachePath = process.env.LOCATIONS_PATH || "locations.json"
  const locations = loadLocations(cachePath)
  const added = await lookupLocations([...counts.keys()].sort(), locations, token, cap)
  const korea = koreaSlice(counts, locations)
  const end = new Date(now.getTime() - 3600 * 1000)
  const start = new Date(now.getTime() - hours * 3600 * 1000)
  const table = {
    window: "7d",
    builtAt: now.toISOString().slice(0, 10),
    period: `${start.toISOString().slice(0, 10)}..${end.toISOString().slice(0, 10)} UTC`,
    bundled: false,
    // Hour files in this period are not a full GitHub firehose (a 2026-11-30 hour
    // had no PushEvent and about 500 pull requests opened). Do not compare these
    // counts with a real weekly total until a complete census sets percentReady.
    percentReady: false,
    source: "GH Archive PullRequestEvent opened, bots removed. Not a BigQuery query. Korea uses cached GitHub profile locations and publishes a percent only after 80% of this week's authors have been looked up.",
    shares: world.shares,
    milestones: world.milestones,
    worldAuthors: world.authors,
    korea,
  }
  const outDir = process.env.RANK_OUT || "dist"
  mkdirSync(outDir, { recursive: true })
  writeFileSync(`${outDir}/rank.json`, JSON.stringify(table))
  writeFileSync(`${outDir}/locations.json`, JSON.stringify({ version: 1, locations }))
  console.log(JSON.stringify({
    worldAuthors: world.authors,
    koreaAuthors: korea.authors,
    lookedUp: korea.lookedUp,
    coverage: Number(korea.coverage.toFixed(4)),
    ready: korea.ready,
    profilesAdded: added,
    hours,
  }))
}

const isMain = process.argv[1] && import.meta.url.endsWith(process.argv[1].split("/").pop())
if (isMain && process.argv[1].endsWith("build-rank.mjs")) {
  main().catch((err) => {
    console.error(err)
    process.exit(1)
  })
}
