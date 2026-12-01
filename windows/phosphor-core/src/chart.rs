//! 14 local days and the date labels. The month is repeated only when it changes.
//! Today is always labeled.

use crate::ledger::{DayTotal, UsageLedger};
use crate::pricing::PriceTable;
use crate::timeutil::day_number;
use chrono::DateTime;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartPoint {
    pub day: String,
    pub label: String,
    pub tokens: i64,
    pub is_today: bool,
}

pub fn slots(now: f64, tz_offset_secs: i32, count: i64) -> Vec<String> {
    let today = day_number(now, tz_offset_secs);
    (0..count)
        .rev()
        .map(|ago| key_of_day(today - ago))
        .collect()
}

fn key_of_day(n: i64) -> String {
    DateTime::from_timestamp(n * 86_400, 0)
        .map(|d| d.format("%Y-%m-%d").to_string())
        .unwrap_or_else(|| "0000-00-00".into())
}

pub fn axis_labels(slots: &[String]) -> Vec<(usize, String, bool)> {
    if slots.is_empty() {
        return Vec::new();
    }
    let last = slots.len() - 1;
    let mut indexes = vec![0usize];
    if slots.len() > 1 {
        let mid = slots.len() / 2;
        if mid >= 4 && last - mid >= 4 {
            indexes.push(mid);
        }
        indexes.push(last);
    }
    let mut previous: Option<u32> = None;
    indexes
        .into_iter()
        .map(|i| {
            let key = &slots[i];
            let month = key.get(5..7).and_then(|s| s.parse().ok());
            let day = key.get(8..10).and_then(|s| s.parse::<u32>().ok()).unwrap_or(0);
            let show_month = previous.is_none() || previous != month;
            previous = month;
            let text = if show_month {
                format!("{}/{}", month.unwrap_or(0), day)
            } else {
                day.to_string()
            };
            (i, text, i == last)
        })
        .collect()
}

pub fn build_chart(
    ledger: &UsageLedger,
    prices: &PriceTable,
    now: f64,
    tz_offset_secs: i32,
) -> Vec<ChartPoint> {
    let keys = slots(now, tz_offset_secs, 14);
    let totals: Vec<DayTotal> = ledger.daily_totals(prices);
    let labels = axis_labels(&keys);
    keys.into_iter()
        .enumerate()
        .map(|(i, day)| {
            let tokens = totals
                .iter()
                .filter(|t| t.day == day)
                .map(|t| t.tokens)
                .sum();
            let label = labels
                .iter()
                .find(|(idx, _, _)| *idx == i)
                .map(|(_, text, _)| text.clone())
                .unwrap_or_default();
            let is_today = labels.iter().any(|(idx, _, today)| *idx == i && *today);
            ChartPoint {
                day,
                label,
                tokens,
                is_today,
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn december_first_keeps_today_and_drops_a_repeated_month() {
        // 2026-12-01 09:00 KST = 2026-12-01 00:00 UTC.
        let now = chrono::NaiveDate::from_ymd_opt(2026, 12, 1)
            .unwrap()
            .and_hms_opt(0, 0, 0)
            .unwrap()
            .and_utc()
            .timestamp() as f64;
        let slots = slots(now, 9 * 3600, 14);
        assert_eq!(slots.last().map(String::as_str), Some("2026-12-01"));
        assert_eq!(slots.first().map(String::as_str), Some("2026-11-18"));
        let labels: Vec<_> = axis_labels(&slots).into_iter().map(|(_, t, _)| t).collect();
        assert_eq!(labels, vec!["11/18".to_string(), "25".to_string(), "12/1".to_string()]);
    }

    #[test]
    fn pointer_bands_stay_on_their_own_day() {
        let width = 140.0;
        let count = 14.0;
        let band = width / count;
        let monday = ((band * 12.0 + 0.5) / width * count) as i32;
        let tuesday = ((band * 13.0 + 0.5) / width * count) as i32;
        assert_eq!(monday, 12);
        assert_eq!(tuesday, 13);
    }
}
