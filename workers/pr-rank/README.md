# Public PR rank table

`GET /rank.json` is one top share per public-PR count, not a low/high band.

The file Phosphor ships, `snapshot/rank.json`, was built on 2026-11-28. The window is 2026-11-21 through 2026-11-27 UTC. It uses GH Archive counts for 55,265 human accounts plus 455 exact per-author weekly counts from GitHub search, fitted with a log-pmf spline under binomial thinning `p=0.0104`. The denominator is human accounts with at least one public pull request opened in those seven days. `topShare(N)` is the share with at least N. Bots are already out of that fit.

Display rules live in the app, not in this file: a whole number at 10% or more, one decimal under 10%, "상위 1% 안팎" from 101 to 117, and "상위 1% 이내" from 118. Milestones are 10% at 17/week, 5% at 35, 2% at 72, and 1% at 118.

## What the weekly cron does

It draws about 1% of the hours in the last seven days at random from `https://data.gharchive.org/`, keeps `PullRequestEvent` `opened` rows, and drops bot logins. If the `GITHUB_TOKEN` secret is set, it asks GitHub search for the exact public pull-request count of up to 40 of those authors. That sample is stored as `sample.json`.

The cron does not fit a new spline and does not overwrite `rank.json`. A new table is the same offline fit: a log-pmf spline under thinning `p=0.0104` on archive counts plus exact search counts. The weekly GitHub Action uploads `snapshot/rank.json` to the `rank-data` release. It does not invent shares. The app fetches that file and, if the fetch fails, keeps the copy shipped in the app and still shows `순위 기준일`.

An hour file larger than 20 MB is skipped. GitHub search `total_count` caps at 1,000, so exact counts above that cap are not exact.

## Deploy

CI does not deploy this worker.

```bash
cd workers/pr-rank
npm test
npx wrangler kv namespace create PR_RANK
```

Paste the namespace id into `wrangler.toml` in place of `REPLACE_WITH_KV_NAMESPACE_ID`.

```bash
npx wrangler secret put GITHUB_TOKEN
npx wrangler kv key put rank.json --path snapshot/rank.json --binding PR_RANK
npx wrangler deploy
```

The app's empty rank URL is `https://github.com/nirvanasangsara-AI/phosphor-hud/releases/download/rank-data/rank.json`. If that fetch fails, the rank line stays on the snapshot dated 2026-11-28 and the date is labeled `순위 기준일`.
