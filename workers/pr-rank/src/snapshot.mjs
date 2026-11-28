// Writes workers/pr-rank/snapshot/rank.json and Sources/PhosphorCore/PRRankSnapshot.json.
// The rows are the measured 7-day log-pmf spline (2026-11-21..27 UTC, built 2026-11-28).
// This script does not refit the old two-model band. Running it keeps the shares schema.

import { writeFileSync } from "node:fs"

const rows =
  "1:1,2:0.5895,3:0.4035,4:0.3293,5:0.2776,6:0.2384,7:0.2104,8:0.1894,9:0.1729,10:0.159,11:0.147,12:0.1365,13:0.1273,14:0.119,15:0.1117,16:0.1051,17:0.0992,18:0.0939,19:0.089,20:0.0845,21:0.0804,22:0.0766,23:0.0731,24:0.07,25:0.0672,26:0.0646,27:0.0623,28:0.0601,29:0.0581,30:0.0562,31:0.0545,32:0.0529,33:0.0514,34:0.05,35:0.0487,36:0.0475,37:0.0463,38:0.0451,39:0.0439,40:0.0428,41:0.0417,42:0.0407,43:0.0397,44:0.0387,45:0.0377,46:0.0368,47:0.0358,48:0.035,49:0.0341,50:0.0332,51:0.0324,52:0.0316,53:0.0308,54:0.03,55:0.0292,56:0.0285,57:0.0277,58:0.0271,59:0.0264,60:0.0258,61:0.0252,62:0.0246,63:0.024,64:0.0235,65:0.023,66:0.0225,67:0.022,68:0.0216,69:0.0211,70:0.0207,71:0.0203,72:0.0199,73:0.0195,74:0.0191,75:0.0188,76:0.0184,77:0.0181,78:0.0178,79:0.0174,80:0.0171,81:0.0168,82:0.0165,83:0.0163,84:0.016,85:0.0157,86:0.0155,87:0.0152,88:0.015,89:0.0148,90:0.0145,91:0.0143,92:0.0141,93:0.0139,94:0.0137,95:0.0135,96:0.0133,97:0.0131,98:0.0129,99:0.0127,100:0.0126"

const shares = rows.split(",").map((part) => {
  const [n, topShare] = part.split(":")
  return { n: Number(n), topShare: Number(topShare) }
})

if (shares.length !== 100 || shares[0].n !== 1 || shares[99].n !== 100) {
  throw new Error("measured table must be N=1..100")
}

const table = {
  window: "7d",
  builtAt: "2026-11-28",
  period: "2026-11-21..27 UTC",
  bundled: true,
  source:
    "GH Archive counts for 55,265 human accounts plus 455 exact per-author weekly counts from GitHub search. Log-pmf spline under binomial thinning p=0.0104. Window 2026-11-21..27 UTC. Denominator: human accounts with at least 1 public PR opened in those 7 days. topShare(N) is the share with at least N. The weekly worker replaces this file when it publishes the same shape.",
  shares,
  milestones: [
    { topPercent: 10, perWeek: 17 },
    { topPercent: 5, perWeek: 35 },
    { topPercent: 2, perWeek: 72 },
    { topPercent: 1, perWeek: 118 },
  ],
}

const text = JSON.stringify(table)
writeFileSync(new URL("../snapshot/rank.json", import.meta.url), text)
writeFileSync(new URL("../../../Sources/PhosphorCore/PRRankSnapshot.json", import.meta.url), text)

const at = (n) => shares.find((row) => row.n === n).topShare
console.log("N=11", at(11))
console.log("N=20", at(20))
console.log("schema", "shares", shares.length, "milestones", table.milestones.map((m) => m.perWeek).join(","))
