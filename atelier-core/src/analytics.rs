use std::collections::HashMap;

use chrono::{NaiveDate, TimeZone, Utc};

use crate::schema::*;

const HOUR_MS: i64 = 3_600_000;
const CEDAR_REST_WINDOW_MS: i64 = 36 * HOUR_MS;
const MONTH_MS: f64 = 30.4375 * 86_400_000.0;

/// Formats a UTC millisecond epoch timestamp into an editorial label such as `"Dec 8, 2026"`.
pub fn format_timestamp_label(timestamp_ms: i64) -> String {
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    if let Some(dt) = Utc.timestamp_millis_opt(timestamp_ms).single() {
        use chrono::Datelike;
        let m = MONTHS.get(dt.month0() as usize).copied().unwrap_or("Jan");
        format!("{m} {}, {}", dt.day(), dt.year())
    } else {
        "Unknown".to_string()
    }
}

fn requires_cedar_rest(item: &ItemRecord) -> bool {
    item.category == GarmentCategory::Footwear
        || matches!(
            item.material.fabric_type,
            FabricType::ShellCordovan
                | FabricType::BoxCalf
                | FabricType::PebbleGrainCalf
                | FabricType::Suede
        )
}

fn is_conditioning_eligible(item: &ItemRecord) -> bool {
    item.category == GarmentCategory::Footwear
        || matches!(
            item.material.fabric_type,
            FabricType::ShellCordovan
                | FabricType::BoxCalf
                | FabricType::PebbleGrainCalf
                | FabricType::Suede
                | FabricType::WaxedCotton
        )
}

fn format_conditioning_alert(wears: u32, rain: u32) -> String {
    let wear_word = if wears == 1 { "wear" } else { "wears" };
    if rain > 0 {
        let rain_word = if rain == 1 { "rain day" } else { "rain days" };
        format!("{wears} {wear_word} & {rain} {rain_word} since last conditioning")
    } else {
        format!("{wears} {wear_word} since last conditioning")
    }
}

fn apply_wear_mutation(
    item: &mut ItemRecord,
    weather: WeatherExposure,
    timestamp_ms: i64,
    eager_format_label: bool,
) {
    item.wear_count = item.wear_count.saturating_add(1);
    let newest_ms = item
        .last_worn_ms
        .map_or(timestamp_ms, |prev| prev.max(timestamp_ms));
    item.last_worn_ms = Some(newest_ms);
    if eager_format_label {
        item.last_worn_label = Some(format_timestamp_label(newest_ms));
    }
    item.updated_at_ms = item.updated_at_ms.max(timestamp_ms);

    if requires_cedar_rest(item) {
        let candidate_rest = timestamp_ms + CEDAR_REST_WINDOW_MS;
        item.care.cedar_rest_until_ms = Some(
            item.care
                .cedar_rest_until_ms
                .map_or(candidate_rest, |prev| prev.max(candidate_rest)),
        );
    }

    item.care.wears_since_conditioning = item.care.wears_since_conditioning.saturating_add(1);
    if matches!(weather, WeatherExposure::Rain | WeatherExposure::Snow) {
        item.care.rain_exposures_since_conditioning =
            item.care.rain_exposures_since_conditioning.saturating_add(1);
    }

    if is_conditioning_eligible(item) {
        let wears = item.care.wears_since_conditioning;
        let rain = item.care.rain_exposures_since_conditioning;
        if wears >= 6 || rain >= 2 || (wears >= 4 && rain >= 1) {
            item.care.needs_conditioning_alert = true;
            item.care.conditioning_alert_message = Some(format_conditioning_alert(wears, rain));
        }
    }
}

fn is_conditioning_task(task_id: &str, is_conditioning: bool) -> bool {
    if is_conditioning {
        return true;
    }
    let lower = task_id.to_ascii_lowercase();
    lower.contains("condition") || lower.contains("wax") || lower.contains("renovateur")
}

fn apply_care_mutation(
    item: &mut ItemRecord,
    task_id: &str,
    is_conditioning: bool,
    timestamp_ms: i64,
) -> bool {
    if !task_id.is_empty() && !item.care.completed_task_ids.iter().any(|t| t == task_id) {
        item.care.completed_task_ids.push(task_id.to_string());
    }
    item.updated_at_ms = item.updated_at_ms.max(timestamp_ms);

    let cond = is_conditioning_task(task_id, is_conditioning);
    if cond {
        item.care.wears_since_conditioning = 0;
        item.care.rain_exposures_since_conditioning = 0;
        item.care.needs_conditioning_alert = false;
        item.care.conditioning_alert_message = None;
        item.care.last_conditioned_at_ms = Some(timestamp_ms);
    }
    cond
}

pub fn apply_wear_event(
    item: &mut ItemRecord,
    outfit_id: Option<String>,
    weather: WeatherExposure,
    timestamp_ms: i64,
) -> WardrobeEventRecord {
    item.last_worn_ms = None;
    item.updated_at_ms = timestamp_ms;
    apply_wear_mutation(item, weather, timestamp_ms, true);

    let payload_json = serde_json::json!({
        "wear_number": item.wear_count,
        "weather": weather,
        "outfit_id": outfit_id,
    })
    .to_string();

    WardrobeEventRecord {
        event_id: uuid::Uuid::new_v4().to_string(),
        item_id: Some(item.id.clone()),
        outfit_id,
        event_kind: "WearLogged".to_string(),
        timestamp_ms,
        weather: Some(weather),
        payload_json,
    }
}

pub fn apply_care_completion(
    item: &mut ItemRecord,
    task_id: &str,
    is_conditioning: bool,
    timestamp_ms: i64,
) -> WardrobeEventRecord {
    item.updated_at_ms = timestamp_ms;
    let cond = apply_care_mutation(item, task_id, is_conditioning, timestamp_ms);

    let payload_json = serde_json::json!({
        "task_id": task_id,
        "is_conditioning": cond,
    })
    .to_string();

    WardrobeEventRecord {
        event_id: uuid::Uuid::new_v4().to_string(),
        item_id: Some(item.id.clone()),
        outfit_id: None,
        event_kind: "CareCompleted".to_string(),
        timestamp_ms,
        weather: None,
        payload_json,
    }
}

/// Converts a USD minor-unit amount (cents) into the target currency's native minor units.
pub fn convert_usd_minor_to_currency(usd_minor: i64, target: CurrencyCode) -> i64 {
    if usd_minor == 0 || target == CurrencyCode::Usd {
        return usd_minor;
    }
    let usd_major = (usd_minor as f64) / CurrencyCode::Usd.minor_unit_scale();
    let native_major = usd_major / target.approx_usd_rate();
    (native_major * target.minor_unit_scale()).round() as i64
}

/// Converts a native currency minor-unit amount into approximate USD minor units (cents).
pub fn convert_currency_minor_to_usd(amount_minor: i64, source: CurrencyCode) -> i64 {
    if amount_minor == 0 || source == CurrencyCode::Usd {
        return amount_minor;
    }
    let native_major = (amount_minor as f64) / source.minor_unit_scale();
    let usd_major = native_major * source.approx_usd_rate();
    (usd_major * CurrencyCode::Usd.minor_unit_scale()).round() as i64
}

/// Computes native-currency landed cost (`price_minor + shipping_minor + converted(duty_usd_minor)`).
pub fn effective_landed_cost_minor(fin: &AcquisitionFinancials) -> i64 {
    if fin.price_minor.is_none() && fin.shipping_minor.is_none() && fin.duty_usd_minor.is_none() {
        return fin.computed_landed_minor.unwrap_or(0);
    }
    let price = fin.price_minor.unwrap_or(0);
    let shipping = fin.shipping_minor.unwrap_or(0);
    let duty_native = convert_usd_minor_to_currency(fin.duty_usd_minor.unwrap_or(0), fin.currency);
    price + shipping + duty_native
}

fn parse_status_value(val: &serde_json::Value) -> Option<GarmentStatus> {
    let s = val.as_str()?;
    match s.trim().to_ascii_lowercase().as_str() {
        "owned" => Some(GarmentStatus::Owned),
        "intransit" | "in transit" | "in_transit" | "shipping" => Some(GarmentStatus::InTransit),
        "watchlist" | "wishlist" => Some(GarmentStatus::Watchlist),
        "archived" | "retired" | "sold" => Some(GarmentStatus::Archived),
        _ => Some(GarmentStatus::from_v1_label(s)),
    }
}

fn parse_weather_from_event(ev: &WardrobeEventRecord) -> WeatherExposure {
    if let Some(w) = ev.weather {
        return w;
    }
    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&ev.payload_json) {
        if let Some(ws) = v.get("weather").and_then(|x| x.as_str()) {
            return match ws.to_ascii_lowercase().as_str() {
                "rain" => WeatherExposure::Rain,
                "snow" => WeatherExposure::Snow,
                "humid" => WeatherExposure::Humid,
                _ => WeatherExposure::Clear,
            };
        }
    }
    WeatherExposure::Clear
}

fn extract_json_u32(json: &str, key: &str) -> Option<u32> {
    let idx = json.find(key)?;
    let after = json[idx + key.len()..].trim_start();
    let after_colon = after.strip_prefix(':')?.trim_start();
    let digits_len = after_colon
        .bytes()
        .take_while(|b| b.is_ascii_digit())
        .count();
    if digits_len == 0 {
        return None;
    }
    after_colon[..digits_len].parse().ok()
}

/// Closet Time Scrubber: deterministically reconstructs closet state as of `as_of_timestamp_ms`.
pub fn replay_items_as_of(
    items: &[ItemRecord],
    events: &[WardrobeEventRecord],
    as_of_timestamp_ms: i64,
) -> Vec<ItemRecord> {
    if events.is_empty() {
        return items
            .iter()
            .filter(|item| item.created_at_ms <= as_of_timestamp_ms)
            .cloned()
            .collect();
    }

    let mut events_by_item: HashMap<&str, Vec<(usize, &WardrobeEventRecord)>> =
        HashMap::with_capacity(items.len());
    for (idx, ev) in events.iter().enumerate() {
        if let Some(item_id) = ev.item_id.as_deref() {
            events_by_item.entry(item_id).or_default().push((idx, ev));
        }
    }

    let mut result = Vec::with_capacity(items.len());
    for raw_item in items {
        if raw_item.created_at_ms > as_of_timestamp_ms {
            continue;
        }
        let mut item = raw_item.clone();

        let Some(item_events) = events_by_item.get_mut(item.id.as_str()) else {
            if item.last_worn_ms.is_some_and(|ms| ms > as_of_timestamp_ms) {
                item.last_worn_ms = None;
                item.last_worn_label = None;
            }
            result.push(item);
            continue;
        };

        // Sort all events for this item chronologically (preserving original log order on ties).
        if item_events.len() > 1
            && item_events
                .windows(2)
                .any(|w| (w[0].1.timestamp_ms, w[0].0) > (w[1].1.timestamp_ms, w[1].0))
        {
            item_events.sort_by_key(|(idx, ev)| (ev.timestamp_ms, *idx));
        }

        let mut first_wear_ev: Option<&WardrobeEventRecord> = None;
        let mut wear_event_count = 0u32;
        let mut care_task_ids_from_events = Vec::new();
        let mut has_care_events = false;
        let mut earliest_from_status: Option<GarmentStatus> = None;

        for (_, ev) in item_events.iter() {
            match ev.event_kind.as_str() {
                "WearLogged" => {
                    if first_wear_ev.is_none() {
                        first_wear_ev = Some(*ev);
                    }
                    wear_event_count += 1;
                }
                "CareCompleted" => {
                    has_care_events = true;
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&ev.payload_json) {
                        if let Some(tid) = v.get("task_id").and_then(|x| x.as_str()) {
                            care_task_ids_from_events.push(tid.to_string());
                        }
                    }
                }
                "StatusChanged" => {
                    if earliest_from_status.is_none() {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(&ev.payload_json) {
                            earliest_from_status = v
                                .get("from_status")
                                .or_else(|| v.get("previous_status"))
                                .or_else(|| v.get("old_status"))
                                .and_then(parse_status_value);
                        }
                    }
                }
                _ => {}
            }
        }

        if let Some(initial_status) = earliest_from_status {
            item.status = initial_status;
        }

        let has_wear_or_care = wear_event_count > 0 || has_care_events;
        if has_wear_or_care {
            let baseline_wears = if let Some(first_wear) = first_wear_ev {
                let parsed_wear_num = extract_json_u32(&first_wear.payload_json, "\"wear_number\"");
                match parsed_wear_num {
                    Some(n) if n >= 1 => n - 1,
                    _ => item.wear_count.saturating_sub(wear_event_count),
                }
            } else {
                item.wear_count
            };

            item.wear_count = baseline_wears;
            if wear_event_count > 0 {
                item.last_worn_ms = None;
                item.last_worn_label = None;
            } else if item.last_worn_ms.is_some_and(|ms| ms > as_of_timestamp_ms) {
                item.last_worn_ms = None;
                item.last_worn_label = None;
            }

            let baseline_tasks: Vec<String> = if care_task_ids_from_events.is_empty() {
                item.care.completed_task_ids.clone()
            } else {
                item.care
                    .completed_task_ids
                    .iter()
                    .filter(|tid| !care_task_ids_from_events.iter().any(|ev_t| ev_t == *tid))
                    .cloned()
                    .collect()
            };

            item.care = CareStateSnapshot {
                completed_task_ids: baseline_tasks,
                last_conditioned_at_ms: None,
                cedar_rest_until_ms: None,
                wears_since_conditioning: baseline_wears,
                rain_exposures_since_conditioning: 0,
                needs_conditioning_alert: is_conditioning_eligible(&item) && baseline_wears >= 6,
                conditioning_alert_message: if is_conditioning_eligible(&item)
                    && baseline_wears >= 6
                {
                    Some(format_conditioning_alert(baseline_wears, 0))
                } else {
                    None
                },
            };
            item.updated_at_ms = item.created_at_ms;
        }

        let mut replayed_wear = false;
        for (_, ev) in item_events.iter() {
            if ev.timestamp_ms > as_of_timestamp_ms {
                break;
            }
            match ev.event_kind.as_str() {
                "WearLogged" => {
                    let weather = parse_weather_from_event(ev);
                    apply_wear_mutation(&mut item, weather, ev.timestamp_ms, false);
                    replayed_wear = true;
                }
                "CareCompleted" => {
                    let (task_id, is_cond) =
                        serde_json::from_str::<serde_json::Value>(&ev.payload_json)
                            .ok()
                            .map(|v| {
                                let tid = v
                                    .get("task_id")
                                    .and_then(|x| x.as_str())
                                    .unwrap_or("care_task")
                                    .to_string();
                                let cond = v
                                    .get("is_conditioning")
                                    .and_then(|x| x.as_bool())
                                    .unwrap_or(false);
                                (tid, cond)
                            })
                            .unwrap_or_else(|| ("care_task".to_string(), false));
                    apply_care_mutation(&mut item, &task_id, is_cond, ev.timestamp_ms);
                }
                "StatusChanged" => {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&ev.payload_json) {
                        if let Some(new_status) = v
                            .get("to_status")
                            .or_else(|| v.get("new_status"))
                            .or_else(|| v.get("status"))
                            .and_then(parse_status_value)
                        {
                            item.status = new_status;
                            item.updated_at_ms = item.updated_at_ms.max(ev.timestamp_ms);
                        }
                    }
                }
                _ => {}
            }
        }

        if replayed_wear {
            item.last_worn_label = item.last_worn_ms.map(format_timestamp_label);
        }

        result.push(item);
    }

    result
}

fn parse_order_date_ms(order_date: &str) -> Option<i64> {
    let trimmed = order_date.trim();
    if trimmed.len() < 10 {
        return None;
    }
    let date = NaiveDate::parse_from_str(&trimmed[..10], "%Y-%m-%d").ok()?;
    let dt = date.and_hms_opt(0, 0, 0)?;
    Some(Utc.from_utc_datetime(&dt).timestamp_millis())
}

fn compute_item_wear_velocity(
    item: &ItemRecord,
    earliest_event_ms: Option<i64>,
    as_of_timestamp_ms: i64,
) -> f32 {
    if item.wear_count == 0 {
        return 0.0;
    }
    let mut start_ms = item.created_at_ms;
    if let Some(order_ms) = parse_order_date_ms(&item.shipment.order_date) {
        if order_ms <= as_of_timestamp_ms && order_ms > 0 {
            start_ms = start_ms.min(order_ms);
        }
    }
    if let Some(ev_ms) = earliest_event_ms {
        start_ms = start_ms.min(ev_ms);
    }
    let elapsed_ms = (as_of_timestamp_ms - start_ms).max(0) as f64;
    let months = (elapsed_ms / MONTH_MS).max(1.0);
    let velocity = (item.wear_count as f64) / months;
    ((velocity * 100.0).round() / 100.0) as f32
}

/// Converts perceptual OKLCH `(l, c, h_deg)` back into a clamped `#RRGGBB` hex swatch.
fn oklch_to_hex(l: f32, c: f32, h_deg: f32) -> String {
    let h_rad = h_deg.to_radians();
    let a = c * h_rad.cos();
    let b = c * h_rad.sin();

    let l_ = l + 0.39633778 * a + 0.21580376 * b;
    let m_ = l - 0.105561346 * a - 0.06385417 * b;
    let s_ = l - 0.08948418 * a - 1.2914855 * b;

    let l3 = l_ * l_ * l_;
    let m3 = m_ * m_ * m_;
    let s3 = s_ * s_ * s_;

    let r_lin = 4.0767417 * l3 - 3.3077116 * m3 + 0.23096994 * s3;
    let g_lin = -1.268438 * l3 + 2.6097574 * m3 - 0.34131938 * s3;
    let b_lin = -0.0041960863 * l3 - 0.7034186 * m3 + 1.7076147 * s3;

    fn linear_to_srgb8(v: f32) -> u8 {
        let x = v.clamp(0.0, 1.0);
        let srgb = if x <= 0.0031308 {
            12.92 * x
        } else {
            1.055 * x.powf(1.0 / 2.4) - 0.055
        };
        (srgb.clamp(0.0, 1.0) * 255.0).round() as u8
    }

    format!(
        "#{:02X}{:02X}{:02X}",
        linear_to_srgb8(r_lin),
        linear_to_srgb8(g_lin),
        linear_to_srgb8(b_lin)
    )
}

fn build_chromatic_hue_wheel(items: &[ItemRecord]) -> Vec<HueBinEntry> {
    let mut counts = [0u32; 12];
    let mut best_swatch: [Option<(f32, &str)>; 12] = [None; 12];

    for item in items {
        let h = item.material.oklch_primary.h.rem_euclid(360.0);
        let bin = ((h / 30.0).floor() as usize).min(11);
        counts[bin] += 1;
        let c = item.material.oklch_primary.c;
        match best_swatch[bin] {
            None => best_swatch[bin] = Some((c, item.material.oklch_primary.fallback_hex.as_str())),
            Some((prev_c, _)) if c > prev_c => {
                best_swatch[bin] = Some((c, item.material.oklch_primary.fallback_hex.as_str()));
            }
            _ => {}
        }
    }

    (0..12u32)
        .map(|k| {
            let center_deg = (k as f32) * 30.0 + 15.0;
            let representative_hex = match best_swatch[k as usize] {
                Some((_, hex)) if !hex.is_empty() => hex.to_string(),
                _ => oklch_to_hex(0.58, 0.11, center_deg),
            };
            HueBinEntry {
                bin_index: k,
                hue_center_deg: center_deg,
                count: counts[k as usize],
                representative_hex,
            }
        })
        .collect()
}

fn category_angle_rad(cat: GarmentCategory) -> f32 {
    let deg: f32 = match cat {
        GarmentCategory::Tailoring => 0.0,
        GarmentCategory::Shirts => 45.0,
        GarmentCategory::Knitwear => 90.0,
        GarmentCategory::Outerwear => 135.0,
        GarmentCategory::Trousers => 180.0,
        GarmentCategory::Footwear => 235.0,
        GarmentCategory::Accessories => 290.0,
        GarmentCategory::Other => 330.0,
    };
    deg.to_radians()
}

fn fabric_cluster_coords(fabric: FabricType) -> (f32, f32) {
    match fabric {
        FabricType::ShellCordovan | FabricType::BoxCalf => (0.85, 0.65),
        FabricType::PebbleGrainCalf | FabricType::Suede => (0.75, 0.40),
        FabricType::WorstedWool | FabricType::WoolFlannel => (-0.70, 0.60),
        FabricType::CashmereKnit | FabricType::Silk => (-0.55, 0.80),
        FabricType::SelvedgeOxford | FabricType::Linen => (-0.20, -0.70),
        FabricType::TwillChino | FabricType::Denim => (0.25, -0.75),
        FabricType::WaxedCotton => (0.60, -0.25),
        FabricType::Custom => (0.0, 0.0),
    }
}

fn deterministic_id_jitter(id: &str) -> (f32, f32) {
    let mut h: u64 = 0xcbf29ce484222325;
    for &b in id.as_bytes() {
        h ^= b as u64;
        h = h.wrapping_mul(0x100000001b3);
    }
    h = (h ^ (h >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
    h = (h ^ (h >> 27)).wrapping_mul(0x94d049bb133111eb);
    h ^= h >> 31;
    let u1 = ((h & 0xFFFF) as f32) / 65535.0 - 0.5;
    let u2 = (((h >> 16) & 0xFFFF) as f32) / 65535.0 - 0.5;
    (u1 * 0.04, u2 * 0.04)
}

fn tier0_feature_vector(item: &ItemRecord) -> [f32; 12] {
    let ok = &item.material.oklch_primary;
    let h_rad = ok.h.to_radians();
    let ok_a = ok.c * h_rad.cos();
    let ok_b = ok.c * h_rad.sin();
    let cat_ang = category_angle_rad(item.category);
    let (fab_x, fab_y) = fabric_cluster_coords(item.material.fabric_type);
    let (season_x, season_y) = match item.season {
        SeasonTag::AllSeason => (0.0, 0.0),
        SeasonTag::SpringSummer => (0.5, 0.3),
        SeasonTag::FallWinter => (-0.5, -0.3),
        SeasonTag::Resort => (0.6, -0.2),
    };
    let (jx, jy) = deterministic_id_jitter(&item.id);

    [
        (ok.l - 0.5) * 1.6,
        ok_a * 3.2,
        ok_b * 3.2,
        cat_ang.cos() * 0.85,
        cat_ang.sin() * 0.85,
        fab_x * 0.65,
        fab_y * 0.65,
        (item.material.sheen - 0.4) * 0.7,
        (item.material.roughness - 0.5) * 0.7,
        season_x * 0.45,
        season_y * 0.45 + jx,
        jy,
    ]
}

/// Fast deterministic Top-2 deflated power-iteration spectral PCA on an `N x D` row-major matrix.
/// Runs in `O(iters * N * D)` with zero `D x D` or `N x N` covariance allocation.
fn project_top2_pca(flat_matrix: &[f32], n: usize, d: usize) -> Vec<(f32, f32)> {
    if n == 0 {
        return vec![];
    }
    if n == 1 {
        return vec![(0.0, 0.0)];
    }

    let mut mean = vec![0.0f32; d];
    for row in flat_matrix.chunks_exact(d) {
        for (m, &val) in mean.iter_mut().zip(row.iter()) {
            *m += val;
        }
    }
    let inv_n = 1.0 / (n as f32);
    for m in &mut mean {
        *m *= inv_n;
    }

    let mut centered = vec![0.0f32; n * d];
    for (dst_row, src_row) in centered.chunks_exact_mut(d).zip(flat_matrix.chunks_exact(d)) {
        for (dst, (&src, &mu)) in dst_row.iter_mut().zip(src_row.iter().zip(mean.iter())) {
            *dst = src - mu;
        }
    }

    fn power_axis(centered: &[f32], n: usize, d: usize, ortho_to: Option<&[f32]>) -> Vec<f32> {
        let mut v: Vec<f32> = (0..d)
            .map(|j| {
                let phase = ((j * 7 + 3) % 19) as f32 - 9.0;
                1.0 + 0.11 * phase
            })
            .collect();

        let normalize = |vec: &mut [f32]| -> f32 {
            let norm = vec.iter().map(|x| x * x).sum::<f32>().sqrt();
            if norm > 1e-7 {
                let inv = 1.0 / norm;
                for x in vec.iter_mut() {
                    *x *= inv;
                }
            }
            norm
        };

        if let Some(v1) = ortho_to {
            let dot: f32 = v.iter().zip(v1.iter()).map(|(a, b)| a * b).sum();
            for (x, &b) in v.iter_mut().zip(v1.iter()) {
                *x -= dot * b;
            }
        }
        if normalize(&mut v) <= 1e-7 {
            return vec![0.0; d];
        }

        let mut scores = vec![0.0f32; n];
        let mut next_v = vec![0.0f32; d];

        for _ in 0..6 {
            for (score_dst, row) in scores.iter_mut().zip(centered.chunks_exact(d)) {
                let mut acc = 0.0f32;
                for (&r, &vj) in row.iter().zip(v.iter()) {
                    acc += r * vj;
                }
                *score_dst = acc;
            }
            next_v.fill(0.0);
            for (&s, row) in scores.iter().zip(centered.chunks_exact(d)) {
                for (nv, &r) in next_v.iter_mut().zip(row.iter()) {
                    *nv += s * r;
                }
            }
            if let Some(v1) = ortho_to {
                let dot: f32 = next_v.iter().zip(v1.iter()).map(|(a, b)| a * b).sum();
                for (x, &b) in next_v.iter_mut().zip(v1.iter()) {
                    *x -= dot * b;
                }
            }
            if normalize(&mut next_v) <= 1e-7 {
                break;
            }
            v.copy_from_slice(&next_v);
        }

        if let Some(&first_sig) = v.iter().find(|&&x| x.abs() > 1e-5) {
            if first_sig < 0.0 {
                for x in &mut v {
                    *x = -*x;
                }
            }
        }
        v
    }

    let v1 = power_axis(&centered, n, d, None);
    let v2 = power_axis(&centered, n, d, Some(&v1));

    let mut coords = Vec::with_capacity(n);
    let mut max_abs_x = 0.0f32;
    let mut max_abs_y = 0.0f32;

    for row in centered.chunks_exact(d) {
        let mut x = 0.0f32;
        let mut y = 0.0f32;
        for (&r, (&a1, &a2)) in row.iter().zip(v1.iter().zip(v2.iter())) {
            x += r * a1;
            y += r * a2;
        }
        max_abs_x = max_abs_x.max(x.abs());
        max_abs_y = max_abs_y.max(y.abs());
        coords.push((x, y));
    }

    if max_abs_x <= 1e-6 && max_abs_y <= 1e-6 {
        return (0..n)
            .map(|i| {
                let r = 0.85 * (((i + 1) as f32) / (n as f32)).sqrt();
                let theta = (i as f32) * 2.3999631;
                (r * theta.cos(), r * theta.sin())
            })
            .collect();
    }

    let scale_x = if max_abs_x > 1e-6 { 0.92 / max_abs_x } else { 0.0 };
    let scale_y = if max_abs_y > 1e-6 { 0.92 / max_abs_y } else { 0.0 };

    for (x, y) in &mut coords {
        *x = (*x * scale_x).clamp(-1.0, 1.0);
        *y = (*y * scale_y).clamp(-1.0, 1.0);
    }
    coords
}

fn build_style_constellation(items: &[ItemRecord]) -> Vec<UmapConstellationPoint> {
    use rayon::prelude::*;

    let n = items.len();
    if n == 0 {
        return vec![];
    }

    let mut tier0_flat = Vec::with_capacity(n * 12);
    for item in items {
        tier0_flat.extend_from_slice(&tier0_feature_vector(item));
    }
    let tier0_coords = project_top2_pca(&tier0_flat, n, 12);

    let target_dim = items
        .iter()
        .filter_map(|it| it.embedding_siglip2.as_ref().map(|v| v.len()))
        .find(|&len| len > 0);

    let embedded_indices: Vec<usize> = match target_dim {
        Some(dim) => items
            .iter()
            .enumerate()
            .filter_map(|(i, it)| {
                it.embedding_siglip2
                    .as_ref()
                    .filter(|v| v.len() == dim)
                    .map(|_| i)
            })
            .collect(),
        None => vec![],
    };

    let mut final_coords = tier0_coords.clone();

    if embedded_indices.len() >= 2 {
        let raw_dim = target_dim.unwrap_or(0);
        let sketch_dim = raw_dim.min(32);
        let m = embedded_indices.len();
        let mut sketch_flat = vec![0.0f32; m * sketch_dim];

        let fill_row = |(dst, &item_idx): (&mut [f32], &usize)| {
            let emb = items[item_idx].embedding_siglip2.as_ref().unwrap();
            if raw_dim <= 32 {
                dst.copy_from_slice(emb);
            } else {
                for (block_idx, chunk) in emb.chunks(sketch_dim).enumerate() {
                    let sign = if (block_idx & 1) == 0 { 1.0f32 } else { -1.0f32 };
                    for (d_val, &c_val) in dst.iter_mut().zip(chunk.iter()) {
                        *d_val += sign * c_val;
                    }
                }
            }
        };

        if m >= 64 {
            sketch_flat
                .par_chunks_exact_mut(sketch_dim)
                .zip(embedded_indices.par_iter())
                .for_each(fill_row);
        } else {
            sketch_flat
                .chunks_exact_mut(sketch_dim)
                .zip(embedded_indices.iter())
                .for_each(fill_row);
        }

        let tier1_sub_coords = project_top2_pca(&sketch_flat, m, sketch_dim);
        for (sub_idx, &item_idx) in embedded_indices.iter().enumerate() {
            let (t1x, t1y) = tier1_sub_coords[sub_idx];
            let (t0x, t0y) = tier0_coords[item_idx];
            let (jx, jy) = deterministic_id_jitter(&items[item_idx].id);
            final_coords[item_idx] = (
                (0.82 * t1x + 0.18 * t0x + jx * 0.25).clamp(-1.0, 1.0),
                (0.82 * t1y + 0.18 * t0y + jy * 0.25).clamp(-1.0, 1.0),
            );
        }
    }

    // Local category-neighborhood cohesion pass (UMAP-like local attraction without O(N^2) cost).
    if n >= 4 {
        let mut cat_sums = [(0.0f32, 0.0f32, 0u32); 8];
        let cat_idx = |c: GarmentCategory| -> usize {
            match c {
                GarmentCategory::Shirts => 0,
                GarmentCategory::Trousers => 1,
                GarmentCategory::Footwear => 2,
                GarmentCategory::Outerwear => 3,
                GarmentCategory::Knitwear => 4,
                GarmentCategory::Tailoring => 5,
                GarmentCategory::Accessories => 6,
                GarmentCategory::Other => 7,
            }
        };
        for (i, item) in items.iter().enumerate() {
            let ci = cat_idx(item.category);
            cat_sums[ci].0 += final_coords[i].0;
            cat_sums[ci].1 += final_coords[i].1;
            cat_sums[ci].2 += 1;
        }
        for (i, item) in items.iter().enumerate() {
            let ci = cat_idx(item.category);
            let cnt = cat_sums[ci].2;
            if cnt > 1 {
                let cx = cat_sums[ci].0 / (cnt as f32);
                let cy = cat_sums[ci].1 / (cnt as f32);
                final_coords[i].0 = (0.88 * final_coords[i].0 + 0.12 * cx).clamp(-1.0, 1.0);
                final_coords[i].1 = (0.88 * final_coords[i].1 + 0.12 * cy).clamp(-1.0, 1.0);
            }
        }
    }

    items
        .iter()
        .enumerate()
        .map(|(i, item)| UmapConstellationPoint {
            item_id: item.id.clone(),
            x: final_coords[i].0,
            y: final_coords[i].1,
            oklch: item.material.oklch_primary.clone(),
            category: item.category,
        })
        .collect()
}

pub fn compute_wardrobe_analytics(
    items: &[ItemRecord],
    events: &[WardrobeEventRecord],
    as_of_timestamp_ms: i64,
) -> WardrobeAnalyticsSnapshot {
    let replayed = replay_items_as_of(items, events, as_of_timestamp_ms);

    let mut earliest_wear_by_item: HashMap<&str, i64> = HashMap::new();
    for ev in events {
        if ev.event_kind == "WearLogged" && ev.timestamp_ms <= as_of_timestamp_ms {
            if let Some(id) = ev.item_id.as_deref() {
                earliest_wear_by_item
                    .entry(id)
                    .and_modify(|prev| *prev = (*prev).min(ev.timestamp_ms))
                    .or_insert(ev.timestamp_ms);
            }
        }
    }

    let mut owned_count = 0u32;
    let mut in_transit_count = 0u32;
    let mut watchlist_count = 0u32;
    let mut total_wears = 0u32;
    let mut active_cedar_rest_items = Vec::new();
    let mut conditioning_due_items = Vec::new();

    // (total_price_minor, total_landed_minor, total_retail_savings_minor)
    let mut currency_accum: HashMap<CurrencyCode, (i64, i64, i64)> = HashMap::new();
    let mut approx_total_landed_usd_minor = 0i64;
    let mut owned_landed_usd_minor = 0i64;
    let mut owned_wears = 0u32;

    let mut cpw_entries_with_usd: Vec<(Option<i64>, i64, ItemCpwEntry)> = Vec::new();

    for item in &replayed {
        match item.status {
            GarmentStatus::Owned => owned_count += 1,
            GarmentStatus::InTransit => in_transit_count += 1,
            GarmentStatus::Watchlist => watchlist_count += 1,
            GarmentStatus::Archived => {}
        }

        if item.status != GarmentStatus::Watchlist {
            total_wears = total_wears.saturating_add(item.wear_count);
        }

        if matches!(item.status, GarmentStatus::Owned | GarmentStatus::InTransit) {
            if item
                .care
                .cedar_rest_until_ms
                .is_some_and(|until| until > as_of_timestamp_ms)
            {
                active_cedar_rest_items.push(item.id.clone());
            }
            if item.care.needs_conditioning_alert {
                conditioning_due_items.push(item.id.clone());
            }

            let price_minor = item.financials.price_minor.unwrap_or(0);
            let landed_minor = effective_landed_cost_minor(&item.financials);
            let savings_minor = match (
                item.financials.retail_price_minor,
                item.financials.price_minor,
            ) {
                (Some(retail), Some(paid)) if retail > paid => retail - paid,
                _ => 0,
            };

            let entry = currency_accum
                .entry(item.financials.currency)
                .or_insert((0, 0, 0));
            entry.0 += price_minor;
            entry.1 += landed_minor;
            entry.2 += savings_minor;

            let landed_usd = convert_currency_minor_to_usd(landed_minor, item.financials.currency);
            approx_total_landed_usd_minor += landed_usd;

            if item.status == GarmentStatus::Owned {
                owned_landed_usd_minor += landed_usd;
                owned_wears = owned_wears.saturating_add(item.wear_count);

                let has_cost = item.financials.price_minor.is_some() || landed_minor > 0;
                let cpw_minor = if item.wear_count > 0 && has_cost {
                    Some(((landed_minor as f64) / (item.wear_count as f64)).round() as i64)
                } else {
                    None
                };
                let cpw_usd_sort = cpw_minor
                    .map(|c| convert_currency_minor_to_usd(c, item.financials.currency));
                let earliest_ev = earliest_wear_by_item.get(item.id.as_str()).copied();
                let velocity = compute_item_wear_velocity(item, earliest_ev, as_of_timestamp_ms);

                cpw_entries_with_usd.push((
                    cpw_usd_sort,
                    landed_usd,
                    ItemCpwEntry {
                        item_id: item.id.clone(),
                        item_name: item.name.clone(),
                        brand: item.brand.clone(),
                        category: item.category,
                        currency: item.financials.currency,
                        landed_cost_minor: landed_minor,
                        wear_count: item.wear_count,
                        cpw_minor,
                        wear_velocity_per_month: velocity,
                    },
                ));
            }
        }
    }

    let mut totals_by_currency: Vec<CurrencyTotal> = currency_accum
        .into_iter()
        .map(
            |(currency, (total_price_minor, total_landed_minor, total_retail_savings_minor))| {
                CurrencyTotal {
                    currency,
                    total_price_minor,
                    total_landed_minor,
                    total_retail_savings_minor,
                }
            },
        )
        .collect();
    totals_by_currency.sort_by(|a, b| {
        let usd_a = convert_currency_minor_to_usd(a.total_landed_minor, a.currency);
        let usd_b = convert_currency_minor_to_usd(b.total_landed_minor, b.currency);
        usd_b
            .cmp(&usd_a)
            .then_with(|| a.currency.iso_str().cmp(b.currency.iso_str()))
    });

    // Sort CPW leaderboard: worn items ascending by USD-normalized CPW (best value first),
    // then unworn items descending by USD landed cost.
    cpw_entries_with_usd.sort_by(|a, b| match (a.0, b.0) {
        (Some(cpw_a), Some(cpw_b)) => cpw_a
            .cmp(&cpw_b)
            .then_with(|| b.2.wear_count.cmp(&a.2.wear_count))
            .then_with(|| a.2.item_id.cmp(&b.2.item_id)),
        (Some(_), None) => std::cmp::Ordering::Less,
        (None, Some(_)) => std::cmp::Ordering::Greater,
        (None, None) => b
            .1
            .cmp(&a.1)
            .then_with(|| a.2.item_id.cmp(&b.2.item_id)),
    });
    let cpw_leaderboard: Vec<ItemCpwEntry> = cpw_entries_with_usd
        .into_iter()
        .map(|(_, _, entry)| entry)
        .collect();

    let approx_average_cpw_usd_minor = if owned_wears > 0 && owned_landed_usd_minor > 0 {
        Some(((owned_landed_usd_minor as f64) / (owned_wears as f64)).round() as i64)
    } else {
        None
    };

    let chromatic_hue_wheel = build_chromatic_hue_wheel(&replayed);
    let style_constellation = build_style_constellation(&replayed);

    WardrobeAnalyticsSnapshot {
        as_of_timestamp_ms,
        total_items: replayed.len() as u32,
        owned_count,
        in_transit_count,
        watchlist_count,
        total_wears,
        active_cedar_rest_items,
        conditioning_due_items,
        totals_by_currency,
        approx_total_landed_usd_minor,
        approx_average_cpw_usd_minor,
        cpw_leaderboard,
        chromatic_hue_wheel,
        style_constellation,
    }
}

fn cosine_similarity(a: &[f32], b: &[f32]) -> Option<f32> {
    if a.len() != b.len() || a.is_empty() {
        return None;
    }
    let mut dot = 0.0f32;
    let mut na = 0.0f32;
    let mut nb = 0.0f32;
    for (&x, &y) in a.iter().zip(b.iter()) {
        dot += x * y;
        na += x * x;
        nb += y * y;
    }
    let denom = (na * nb).sqrt();
    if denom <= 1e-8 {
        None
    } else {
        Some((dot / denom).clamp(-1.0, 1.0))
    }
}

fn fabric_similarity(a: FabricType, b: FabricType) -> f32 {
    if a == b {
        return 1.0;
    }
    let family = |f: FabricType| -> u8 {
        match f {
            FabricType::ShellCordovan
            | FabricType::BoxCalf
            | FabricType::PebbleGrainCalf
            | FabricType::Suede => 1,
            FabricType::WorstedWool | FabricType::WoolFlannel => 2,
            FabricType::SelvedgeOxford | FabricType::Linen | FabricType::TwillChino | FabricType::Denim => 3,
            FabricType::CashmereKnit | FabricType::Silk => 4,
            FabricType::WaxedCotton => 5,
            FabricType::Custom => 0,
        }
    };
    let fa = family(a);
    let fb = family(b);
    if fa != 0 && fa == fb {
        0.55
    } else {
        0.15
    }
}

fn season_compatible(a: SeasonTag, b: SeasonTag) -> bool {
    match (a, b) {
        (SeasonTag::AllSeason, _) | (_, SeasonTag::AllSeason) => true,
        (SeasonTag::FallWinter, SeasonTag::SpringSummer | SeasonTag::Resort) => false,
        (SeasonTag::SpringSummer | SeasonTag::Resort, SeasonTag::FallWinter) => false,
        _ => true,
    }
}

fn is_menswear_neutral(c: &OklchColor) -> bool {
    if c.c < 0.058 {
        // White, ecru, pearl grey, charcoal, black
        return true;
    }
    let h = c.h.rem_euclid(360.0);
    // Classic dark navy / midnight blue
    if (225.0..=278.0).contains(&h) && c.l < 0.44 && c.c < 0.13 {
        return true;
    }
    // Classic earth neutrals: espresso, dark oak, cognac, british khaki, olive drab
    if (30.0..=130.0).contains(&h) && c.c < 0.115 {
        return true;
    }
    false
}

fn oklch_pair_harmonious(a: &ItemRecord, b: &ItemRecord) -> bool {
    if !season_compatible(a.season, b.season) {
        return false;
    }
    let c1 = &a.material.oklch_primary;
    let c2 = &b.material.oklch_primary;
    let dl = (c1.l - c2.l).abs();
    let raw_dh = (c1.h - c2.h).abs().rem_euclid(360.0);
    let dh = if raw_dh > 180.0 { 360.0 - raw_dh } else { raw_dh };

    // Guard against mismatched "almost-suit" clash between adjacent top/tailoring and trousers.
    let is_top_bottom_pair = (matches!(
        a.category,
        GarmentCategory::Shirts | GarmentCategory::Knitwear | GarmentCategory::Tailoring | GarmentCategory::Outerwear
    ) && b.category == GarmentCategory::Trousers)
        || (a.category == GarmentCategory::Trousers
            && matches!(
                b.category,
                GarmentCategory::Shirts | GarmentCategory::Knitwear | GarmentCategory::Tailoring | GarmentCategory::Outerwear
            ));
    if is_top_bottom_pair && dh < 18.0 && dl < 0.09 && (c1.c > 0.04 || c2.c > 0.04) {
        return false;
    }

    if is_menswear_neutral(c1) || is_menswear_neutral(c2) {
        return true;
    }
    // Tonal harmony with clear value contrast
    if dh <= 25.0 && dl >= 0.12 {
        return true;
    }
    // Analogous harmony
    if (25.0..=68.0).contains(&dh) && (c1.c + c2.c) <= 0.34 {
        return true;
    }
    // Classic menswear split-complementary / complementary (e.g. blue/navy + rust/tobacco, olive + burgundy)
    if dh >= 132.0 && c1.c.max(c2.c) <= 0.24 {
        return true;
    }
    false
}

fn count_unlocked_outfits(candidate: &ItemRecord, owned: &[&ItemRecord]) -> u32 {
    const CAP: usize = 18;
    let collect_slot = |pred: fn(GarmentCategory) -> bool| -> (Vec<&ItemRecord>, usize) {
        let mut all: Vec<&ItemRecord> = owned
            .iter()
            .copied()
            .filter(|it| pred(it.category))
            .collect();
        let total = all.len();
        all.sort_by(|a, b| b.wear_count.cmp(&a.wear_count).then_with(|| a.id.cmp(&b.id)));
        all.truncate(CAP);
        (all, total)
    };

    let (tops, total_tops) =
        collect_slot(|c| matches!(c, GarmentCategory::Shirts | GarmentCategory::Knitwear));
    let (bottoms, total_bottoms) = collect_slot(|c| c == GarmentCategory::Trousers);
    let (footwear, total_footwear) = collect_slot(|c| c == GarmentCategory::Footwear);
    let (outerwear, total_outer) =
        collect_slot(|c| matches!(c, GarmentCategory::Outerwear | GarmentCategory::Tailoring));

    let scale_for = |sampled: usize, total: usize| -> f64 {
        if sampled == 0 {
            1.0
        } else {
            (total as f64) / (sampled as f64)
        }
    };

    match candidate.category {
        GarmentCategory::Shirts | GarmentCategory::Knitwear => {
            if bottoms.is_empty() && footwear.is_empty() && outerwear.is_empty() {
                return 0;
            }
            if bottoms.is_empty() || footwear.is_empty() {
                // Starter-closet graceful fallback: count direct harmonious pairings across owned non-top items.
                return owned
                    .iter()
                    .filter(|it| {
                        !matches!(it.category, GarmentCategory::Shirts | GarmentCategory::Knitwear)
                            && oklch_pair_harmonious(candidate, it)
                    })
                    .count() as u32;
            }
            let mut count = 0u64;
            for b in &bottoms {
                if !oklch_pair_harmonious(candidate, b) {
                    continue;
                }
                for f in &footwear {
                    if !oklch_pair_harmonious(candidate, f) || !oklch_pair_harmonious(b, f) {
                        continue;
                    }
                    // Base 3-piece outfit (no outerwear) + each harmonious outerwear layer.
                    let mut layers = 1u64;
                    for o in &outerwear {
                        if oklch_pair_harmonious(candidate, o)
                            && oklch_pair_harmonious(b, o)
                            && oklch_pair_harmonious(f, o)
                        {
                            layers += 1;
                        }
                    }
                    count += layers;
                }
            }
            let factor = scale_for(bottoms.len(), total_bottoms)
                * scale_for(footwear.len(), total_footwear)
                * scale_for(outerwear.len().max(1), total_outer.max(1));
            ((count as f64) * factor).round() as u32
        }
        GarmentCategory::Trousers => {
            if tops.is_empty() || footwear.is_empty() {
                return owned
                    .iter()
                    .filter(|it| {
                        it.category != GarmentCategory::Trousers
                            && oklch_pair_harmonious(candidate, it)
                    })
                    .count() as u32;
            }
            let mut count = 0u64;
            for t in &tops {
                if !oklch_pair_harmonious(t, candidate) {
                    continue;
                }
                for f in &footwear {
                    if !oklch_pair_harmonious(candidate, f) || !oklch_pair_harmonious(t, f) {
                        continue;
                    }
                    let mut layers = 1u64;
                    for o in &outerwear {
                        if oklch_pair_harmonious(t, o)
                            && oklch_pair_harmonious(candidate, o)
                            && oklch_pair_harmonious(f, o)
                        {
                            layers += 1;
                        }
                    }
                    count += layers;
                }
            }
            let factor = scale_for(tops.len(), total_tops)
                * scale_for(footwear.len(), total_footwear)
                * scale_for(outerwear.len().max(1), total_outer.max(1));
            ((count as f64) * factor).round() as u32
        }
        GarmentCategory::Footwear => {
            if tops.is_empty() || bottoms.is_empty() {
                return owned
                    .iter()
                    .filter(|it| {
                        it.category != GarmentCategory::Footwear
                            && oklch_pair_harmonious(candidate, it)
                    })
                    .count() as u32;
            }
            let mut count = 0u64;
            for t in &tops {
                if !oklch_pair_harmonious(t, candidate) {
                    continue;
                }
                for b in &bottoms {
                    if !oklch_pair_harmonious(b, candidate) || !oklch_pair_harmonious(t, b) {
                        continue;
                    }
                    let mut layers = 1u64;
                    for o in &outerwear {
                        if oklch_pair_harmonious(t, o)
                            && oklch_pair_harmonious(b, o)
                            && oklch_pair_harmonious(candidate, o)
                        {
                            layers += 1;
                        }
                    }
                    count += layers;
                }
            }
            let factor = scale_for(tops.len(), total_tops)
                * scale_for(bottoms.len(), total_bottoms)
                * scale_for(outerwear.len().max(1), total_outer.max(1));
            ((count as f64) * factor).round() as u32
        }
        GarmentCategory::Outerwear | GarmentCategory::Tailoring => {
            if tops.is_empty() || bottoms.is_empty() || footwear.is_empty() {
                return owned
                    .iter()
                    .filter(|it| {
                        !matches!(
                            it.category,
                            GarmentCategory::Outerwear | GarmentCategory::Tailoring
                        ) && oklch_pair_harmonious(candidate, it)
                    })
                    .count() as u32;
            }
            let mut count = 0u64;
            for t in &tops {
                if !oklch_pair_harmonious(candidate, t) {
                    continue;
                }
                for b in &bottoms {
                    if !oklch_pair_harmonious(candidate, b) || !oklch_pair_harmonious(t, b) {
                        continue;
                    }
                    for f in &footwear {
                        if oklch_pair_harmonious(candidate, f)
                            && oklch_pair_harmonious(t, f)
                            && oklch_pair_harmonious(b, f)
                        {
                            count += 1;
                        }
                    }
                }
            }
            let factor = scale_for(tops.len(), total_tops)
                * scale_for(bottoms.len(), total_bottoms)
                * scale_for(footwear.len(), total_footwear);
            ((count as f64) * factor).round() as u32
        }
        GarmentCategory::Accessories | GarmentCategory::Other => {
            if tops.is_empty() || bottoms.is_empty() {
                return owned
                    .iter()
                    .filter(|it| oklch_pair_harmonious(candidate, it))
                    .count() as u32;
            }
            let mut count = 0u64;
            for t in &tops {
                if !oklch_pair_harmonious(candidate, t) {
                    continue;
                }
                for b in &bottoms {
                    if !oklch_pair_harmonious(candidate, b) || !oklch_pair_harmonious(t, b) {
                        continue;
                    }
                    if footwear.is_empty() {
                        count += 1;
                    } else {
                        for f in &footwear {
                            if oklch_pair_harmonious(candidate, f) && oklch_pair_harmonious(b, f) {
                                count += 1;
                            }
                        }
                    }
                }
            }
            let factor = scale_for(tops.len(), total_tops)
                * scale_for(bottoms.len(), total_bottoms)
                * scale_for(footwear.len().max(1), total_footwear.max(1));
            ((count as f64) * factor).round() as u32
        }
    }
}

fn format_currency_minor(amount_minor: i64, currency: CurrencyCode) -> String {
    let major = (amount_minor as f64) / currency.minor_unit_scale();
    match currency {
        CurrencyCode::Usd => format!("${major:.2}"),
        CurrencyCode::Gbp => format!("£{major:.2}"),
        CurrencyCode::Eur => format!("€{major:.2}"),
        CurrencyCode::Jpy => format!("¥{}", amount_minor),
        CurrencyCode::Cad => format!("CA${major:.2}"),
        CurrencyCode::Chf => format!("CHF {major:.2}"),
        CurrencyCode::Aud => format!("A${major:.2}"),
    }
}

pub fn simulate_watchlist_candidate(
    items: &[ItemRecord],
    events: &[WardrobeEventRecord],
    candidate_item_id: &str,
) -> Result<WatchlistSimulationReport, AtelierError> {
    let candidate = items
        .iter()
        .find(|it| it.id == candidate_item_id)
        .ok_or_else(|| AtelierError::NotFound {
            item_id: candidate_item_id.to_string(),
        })?;

    let now_ms = items
        .iter()
        .map(|it| it.updated_at_ms.max(it.created_at_ms))
        .chain(events.iter().map(|ev| ev.timestamp_ms))
        .max()
        .unwrap_or_else(|| Utc::now().timestamp_millis())
        .max(Utc::now().timestamp_millis());

    let replayed = replay_items_as_of(items, events, now_ms);
    let owned: Vec<&ItemRecord> = replayed
        .iter()
        .filter(|it| it.id != candidate.id && it.status == GarmentStatus::Owned)
        .collect();

    let mut scored_neighbors: Vec<(f32, bool, &ItemRecord)> = Vec::with_capacity(owned.len());
    for existing in &owned {
        let d_oklab = candidate
            .material
            .oklch_primary
            .delta_oklab(&existing.material.oklch_primary);
        let color_sim = (-4.5 * d_oklab).exp().clamp(0.0, 1.0);
        let fab_sim = fabric_similarity(
            candidate.material.fabric_type,
            existing.material.fabric_type,
        );
        let seas_sim = if candidate.season == existing.season {
            1.0
        } else if candidate.season == SeasonTag::AllSeason
            || existing.season == SeasonTag::AllSeason
        {
            0.70
        } else {
            0.20
        };

        let same_cat = candidate.category == existing.category;
        let cat_factor = if same_cat {
            1.0
        } else if (matches!(
            candidate.category,
            GarmentCategory::Outerwear | GarmentCategory::Tailoring
        ) && matches!(
            existing.category,
            GarmentCategory::Outerwear | GarmentCategory::Tailoring
        )) || (matches!(
            candidate.category,
            GarmentCategory::Shirts | GarmentCategory::Knitwear
        ) && matches!(
            existing.category,
            GarmentCategory::Shirts | GarmentCategory::Knitwear
        )) {
            0.35
        } else {
            0.12
        };

        let tier0_sim = cat_factor * (0.55 * color_sim + 0.30 * fab_sim + 0.15 * seas_sim);

        let sim = match (
            candidate.embedding_siglip2.as_deref(),
            existing.embedding_siglip2.as_deref(),
        ) {
            (Some(a), Some(b)) => {
                if let Some(cos) = cosine_similarity(a, b) {
                    let cos_pos = cos.clamp(0.0, 1.0);
                    if same_cat {
                        0.60 * cos_pos + 0.40 * tier0_sim
                    } else {
                        (0.20 * cos_pos + 0.80 * tier0_sim) * 0.45
                    }
                } else {
                    tier0_sim
                }
            }
            _ => tier0_sim,
        };

        scored_neighbors.push((sim.clamp(0.0, 1.0), same_cat, *existing));
    }

    scored_neighbors.sort_by(|a, b| {
        b.0.partial_cmp(&a.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.2.id.cmp(&b.2.id))
    });

    let closest_existing_item_ids: Vec<String> = scored_neighbors
        .iter()
        .take(3)
        .map(|(_, _, it)| it.id.clone())
        .collect();

    let visual_redundancy_pct = if scored_neighbors.is_empty() {
        0.0
    } else {
        let s1 = scored_neighbors[0].0;
        let raw_pct = if let Some(second_same_cat) =
            scored_neighbors.iter().skip(1).find(|(_, same, _)| *same)
        {
            (0.82 * s1 + 0.18 * second_same_cat.0) * 100.0
        } else {
            s1 * 100.0
        };
        ((raw_pct * 10.0).round() / 10.0).clamp(0.0, 100.0)
    };

    let unlocked_outfit_count = count_unlocked_outfits(candidate, &owned);

    // Derive projected monthly wears from historical category wear velocity.
    let mut earliest_wear_by_item: HashMap<&str, i64> = HashMap::new();
    for ev in events {
        if ev.event_kind == "WearLogged" {
            if let Some(id) = ev.item_id.as_deref() {
                earliest_wear_by_item
                    .entry(id)
                    .and_modify(|prev| *prev = (*prev).min(ev.timestamp_ms))
                    .or_insert(ev.timestamp_ms);
            }
        }
    }

    let same_cat_velocities: Vec<f32> = owned
        .iter()
        .filter(|it| it.category == candidate.category && it.wear_count > 0)
        .map(|it| {
            let earliest = earliest_wear_by_item.get(it.id.as_str()).copied();
            compute_item_wear_velocity(it, earliest, now_ms)
        })
        .filter(|&v| v > 0.0)
        .collect();

    let base_monthly_wears = if !same_cat_velocities.is_empty() {
        same_cat_velocities.iter().sum::<f32>() / (same_cat_velocities.len() as f32)
    } else {
        let default_cat = match candidate.category {
            GarmentCategory::Footwear => 4.5,
            GarmentCategory::Trousers => 5.0,
            GarmentCategory::Shirts => 3.6,
            GarmentCategory::Outerwear => 4.0,
            GarmentCategory::Knitwear => 3.2,
            GarmentCategory::Tailoring => 2.5,
            GarmentCategory::Accessories => 4.0,
            GarmentCategory::Other => 3.0,
        };
        let season_mult = match candidate.season {
            SeasonTag::AllSeason => 1.0,
            SeasonTag::SpringSummer | SeasonTag::FallWinter => 0.75,
            SeasonTag::Resort => 0.50,
        };
        default_cat * season_mult
    };

    let redundancy_dampener = if visual_redundancy_pct > 60.0 {
        1.0 - 0.35 * ((visual_redundancy_pct - 60.0) / 40.0)
    } else {
        1.0
    };
    let projected_monthly_wears =
        ((base_monthly_wears * redundancy_dampener).max(0.5) * 100.0).round() / 100.0;

    let landed_minor = effective_landed_cost_minor(&candidate.financials);
    let cpw_curve_24m: Vec<CpwProjectionPoint> = (1..=24u32)
        .map(|month_offset| {
            let projected_wears =
                ((projected_monthly_wears * (month_offset as f32)) * 100.0).round() / 100.0;
            let projected_cpw_minor = if projected_wears > 0.0 {
                ((landed_minor as f64) / (projected_wears as f64)).round() as i64
            } else {
                landed_minor
            };
            CpwProjectionPoint {
                month_offset,
                projected_wears,
                projected_cpw_minor,
            }
        })
        .collect();

    let cpw_24m_label = cpw_curve_24m
        .last()
        .map(|pt| format_currency_minor(pt.projected_cpw_minor, candidate.financials.currency))
        .unwrap_or_else(|| format_currency_minor(landed_minor, candidate.financials.currency));

    let recommendation_summary = if visual_redundancy_pct >= 70.0 {
        let closest_name = scored_neighbors
            .first()
            .map(|(_, _, it)| format!("{} {}", it.brand, it.name))
            .unwrap_or_else(|| "existing staple".to_string());
        format!(
            "High archive overlap ({visual_redundancy_pct:.0}% redundancy with {closest_name}) — unlocks {unlocked_outfit_count} harmonious ensembles and projects to {cpw_24m_label}/wear at 24 months. Consider passing unless retiring an existing piece."
        )
    } else if visual_redundancy_pct <= 35.0 && unlocked_outfit_count >= 3 {
        format!(
            "High-leverage rotation gap filler ({visual_redundancy_pct:.0}% redundancy) — unlocks {unlocked_outfit_count} OKLCH-harmonious ensembles at ~{projected_monthly_wears:.1} wears/month, reaching {cpw_24m_label}/wear by month 24."
        )
    } else {
        format!(
            "Balanced wardrobe addition ({visual_redundancy_pct:.0}% visual overlap) — pairs into {unlocked_outfit_count} harmonious ensembles with a projected 24-month cost-per-wear of {cpw_24m_label}."
        )
    };

    Ok(WatchlistSimulationReport {
        candidate_item_id: candidate.id.clone(),
        visual_redundancy_pct,
        closest_existing_item_ids,
        unlocked_outfit_count,
        projected_monthly_wears,
        cpw_curve_24m,
        recommendation_summary,
    })
}
