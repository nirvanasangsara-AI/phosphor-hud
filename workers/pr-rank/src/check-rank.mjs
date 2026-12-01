// Confirms the measured table is still a 100-row snapshot. It does not invent shares or change builtAt.
import { readFileSync } from "node:fs"

const file = process.argv[2]
  ? new URL(process.argv[2], `file://${process.cwd()}/`)
  : new URL("../snapshot/rank.json", import.meta.url)
const table = JSON.parse(readFileSync(file))
if (!Array.isArray(table.shares) || table.shares.length !== 100) {
  console.error("rank.json must have shares for N=1..100")
  process.exit(1)
}
if (!/^\d{4}-\d{2}-\d{2}$/.test(table.builtAt || "")) {
  console.error("builtAt must be YYYY-MM-DD")
  process.exit(1)
}
const ns = table.shares.map((row) => row.n)
if (ns[0] !== 1 || ns[99] !== 100) {
  console.error("shares must run from N=1 to N=100")
  process.exit(1)
}
console.log(`rank.json builtAt ${table.builtAt}, ${table.shares.length} shares. No new shares were computed.`)
