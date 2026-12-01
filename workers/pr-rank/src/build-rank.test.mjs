import test from "node:test"
import assert from "node:assert/strict"
import { isKoreaLocation, sharesFromCounts, koreaSlice, lookupCap, hourStamp, addOpened, finishCounts, percentAllowed, weekDates, prKey } from "./build-rank.mjs"

test("korea locations match the profile text and skip the north", () => {
  assert.equal(isKoreaLocation("Seoul, South Korea"), true)
  assert.equal(isKoreaLocation("대한민국 서울"), true)
  assert.equal(isKoreaLocation("Busan"), true)
  assert.equal(isKoreaLocation("North Korea"), false)
  assert.equal(isKoreaLocation("북한"), false)
  assert.equal(isKoreaLocation("Berlin"), false)
  assert.equal(isKoreaLocation(""), false)
})

test("shares are the fraction of authors with at least N", () => {
  const values = []
  for (let i = 0; i < 100; i++) values.push(i < 10 ? 20 : 1)
  const built = sharesFromCounts(values)
  assert.equal(built.authors, 100)
  assert.equal(built.shares[0].topShare, 1)
  assert.equal(built.shares[1].n, 2)
  assert.equal(built.shares[1].topShare, 0.1)
  assert.equal(built.milestones.find((m) => m.topPercent === 10).perWeek, 2)
})

test("a thin profile cache does not publish a korea percent", () => {
  const counts = new Map([["a", 2], ["b", 1], ["c", 4], ["d", 1]])
  const locations = { a: "Seoul" }
  const slice = koreaSlice(counts, locations)
  assert.equal(slice.authors, 1)
  assert.equal(slice.lookedUp, 1)
  assert.equal(slice.ready, false)
  assert.equal(slice.shares, null)
})

test("eighty percent coverage with enough matches publishes korea shares", () => {
  const counts = new Map()
  const locations = {}
  for (let i = 0; i < 40; i++) {
    const login = "u" + i
    counts.set(login, 1 + (i % 3))
    locations[login] = i < 32 ? "Seoul, Korea" : "Paris"
  }
  const slice = koreaSlice(counts, locations)
  assert.equal(slice.lookedUp, 40)
  assert.equal(slice.authors, 32)
  assert.equal(slice.ready, true)
  assert.equal(slice.shares.length, 100)
  assert.equal(slice.shares[0].topShare, 1)
})

test("hours before 10 are not zero-padded", () => {
  assert.equal(hourStamp(new Date("2026-11-30T09:00:00Z")), "2026-11-30-9")
  assert.equal(hourStamp(new Date("2026-11-30T00:00:00Z")), "2026-11-30-0")
  assert.equal(hourStamp(new Date("2026-11-30T10:00:00Z")), "2026-11-30-10")
})

test("an opened pull request counts once per author", () => {
  const seen = new Map()
  const opened = (login, id) => ({
    type: "PullRequestEvent",
    actor: { login },
    payload: { action: "opened", pull_request: { id } },
  })
  addOpened(opened("ada", 10), seen)
  addOpened(opened("ada", 10), seen)
  addOpened(opened("ada", 11), seen)
  addOpened(opened("bea", 11), seen)
  addOpened({
    type: "PullRequestEvent",
    actor: { login: "dependabot[bot]" },
    payload: { action: "opened", pull_request: { id: 12 } },
  }, seen)
  addOpened({
    type: "PullRequestEvent",
    actor: { login: "ada" },
    repo: { name: "ada/repo" },
    payload: { action: "opened", pull_request: { number: 4 } },
  }, seen)
  const counts = finishCounts(seen)
  assert.equal(counts.get("ada"), 3)
  assert.equal(counts.get("bea"), 1)
  assert.equal(counts.has("dependabot[bot]"), false)
  assert.equal(prKey(opened("ada", 10)), "10")
})

test("the percent waits for 160 of 168 hours", () => {
  assert.equal(percentAllowed(159), false)
  assert.equal(percentAllowed(160), true)
  assert.equal(percentAllowed(168), true)
  const dates = weekDates(new Date("2026-12-01T12:30:00Z"), 168)
  assert.equal(dates.length, 168)
  assert.equal(hourStamp(dates[0]), "2026-12-01-11")
  assert.equal(hourStamp(dates[167]), "2026-11-24-12")
})

test("the default lookup cap stays under the actions token limit", () => {
  assert.equal(lookupCap(false), 800)
  assert.equal(lookupCap(true), 4000)
})
