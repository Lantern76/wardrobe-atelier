use std::collections::HashSet;
use std::path::{Path, PathBuf};

use base64::Engine as _;
use chrono::{NaiveDate, NaiveDateTime, TimeZone, Utc};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::schema::*;
use crate::vault::VaultCoordinator;
use crate::vault::apfs_snapshot;

const V1_MIGRATED_MARKER_FILENAME: &str = ".v1_migrated_marker";

/// Exact canonical demo dataset mirroring `src/demo-data.js` (`DEMO_ITEMS`, `DEMO_SIZES`, `DEMO_OUTFITS`).
const DEMO_CLOSET_V1_JSON: &str = r##"{
  "version": 2,
  "items": [
    {
      "id": "demo-oxford-shirt",
      "name": "Heavyweight Selvedge Oxford Button-Down",
      "brand": "Atelier Mercer (Sample)",
      "category": "Shirts",
      "size": "M Regular",
      "color": "Classic Navy",
      "swatchHex": "#1F3352",
      "status": "Owned",
      "season": "All-Season",
      "price": 95.0,
      "retailPrice": 120.0,
      "currency": "USD",
      "wears": 6,
      "lastWorn": "Sample Entry",
      "favorite": true,
      "notes": "Sample piece illustrating cost-per-wear and retail discount tracking.",
      "careChecks": ["collar-check", "hang-dry"],
      "image": null
    },
    {
      "id": "demo-flannel-trousers",
      "name": "High-Rise Pleated Flannel Trousers",
      "brand": "Cotswold Tailors (Sample)",
      "category": "Trousers",
      "size": "34 Regular",
      "color": "Charcoal Wool",
      "swatchHex": "#34363A",
      "status": "Owned",
      "season": "Fall / Winter",
      "price": 185.0,
      "retailPrice": 220.0,
      "currency": "USD",
      "wears": 4,
      "lastWorn": "Sample Entry",
      "favorite": false,
      "notes": "Cuffed to 1.75 inches with side adjusters.",
      "careChecks": ["hang-clips"],
      "image": null
    },
    {
      "id": "demo-derby-boots",
      "name": "Goodyear-Welted Country Grain Boots",
      "brand": "Benchmade Heritage (Sample)",
      "category": "Footwear",
      "size": "9.5 D",
      "color": "Chestnut Pebble Grain",
      "swatchHex": "#5C3822",
      "status": "In Transit",
      "season": "Fall / Winter",
      "price": 420.0,
      "shippingCost": 25.0,
      "dutyUsd": 18.5,
      "currency": "USD",
      "wears": 0,
      "lastWorn": null,
      "favorite": true,
      "orderRef": "Sample Order #DEMO-104",
      "orderDate": "2026-12-01",
      "carrier": "Express Courier",
      "tracking": "DEMO-TRACK-104",
      "notes": "Sample incoming shipment demonstrating landed cost & delivery tracking.",
      "careChecks": [],
      "image": null
    },
    {
      "id": "demo-chore-coat",
      "name": "Waxed Cotton Field Jacket",
      "brand": "Harbor Outerwear (Sample)",
      "category": "Outerwear",
      "size": "40R",
      "color": "Olive Drab",
      "swatchHex": "#3E523F",
      "status": "Watchlist",
      "season": "Fall / Winter",
      "price": 290.0,
      "currency": "USD",
      "wears": 0,
      "lastWorn": null,
      "favorite": false,
      "notes": "Sample watchlist item for seasonal wardrobe planning.",
      "careChecks": [],
      "image": null
    }
  ],
  "sizes": [
    {
      "id": "demo-sz-shirt",
      "label": "Dress & Casual Shirts",
      "value": "15.5 / 34 (Sample)",
      "note": "Click any card to customize or delete sample measurements"
    },
    {
      "id": "demo-sz-trouser",
      "label": "Tailored Trousers",
      "value": "34W × 31L (Sample)",
      "note": "Standard mid-to-high rise tailored cut"
    },
    {
      "id": "demo-sz-footwear",
      "label": "Welted Footwear",
      "value": "US 9.5 D / UK 8.5 E (Sample)",
      "note": "Standard medium width dress & boot last"
    }
  ],
  "outfits": [
    {
      "id": "demo-outfit-1",
      "name": "Autumn Flannel & Grain Boot Pairing (Sample)",
      "topId": "demo-oxford-shirt",
      "bottomId": "demo-flannel-trousers",
      "shoesId": "demo-derby-boots"
    }
  ]
}"##;

#[derive(Debug, Serialize, Deserialize)]
struct MigrationMarkerRecord {
    migrated_at_ms: i64,
    source_blake3: String,
    backup_path: Option<String>,
    items_migrated: u32,
    sizes_migrated: u32,
    outfits_migrated: u32,
    blobs_extracted: u32,
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LegacyV1Envelope {
    #[serde(default)]
    updated_at: Option<String>,
    #[serde(default)]
    items: Vec<LegacyV1Item>,
    #[serde(default)]
    sizes: Vec<LegacyV1Size>,
    #[serde(default)]
    outfits: Vec<LegacyV1Outfit>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LegacyV1Item {
    #[serde(default)]
    id: Option<Value>,
    #[serde(default)]
    name: Option<Value>,
    #[serde(default)]
    brand: Option<Value>,
    #[serde(default)]
    category: Option<Value>,
    #[serde(default)]
    size: Option<Value>,
    #[serde(default)]
    color: Option<Value>,
    #[serde(default)]
    swatch_hex: Option<Value>,
    #[serde(default)]
    status: Option<Value>,
    #[serde(default)]
    season: Option<Value>,
    #[serde(default)]
    price: Option<Value>,
    #[serde(default)]
    retail_price: Option<Value>,
    #[serde(default)]
    shipping_cost: Option<Value>,
    #[serde(default)]
    duty_usd: Option<Value>,
    #[serde(default)]
    currency: Option<Value>,
    #[serde(default)]
    wears: Option<Value>,
    #[serde(default)]
    last_worn: Option<Value>,
    #[serde(default)]
    favorite: Option<Value>,
    #[serde(default)]
    order_ref: Option<Value>,
    #[serde(default)]
    order_date: Option<Value>,
    #[serde(default)]
    carrier: Option<Value>,
    #[serde(default)]
    tracking: Option<Value>,
    #[serde(default)]
    tracking_url: Option<Value>,
    #[serde(default)]
    notes: Option<Value>,
    #[serde(default)]
    care_checks: Option<Vec<Value>>,
    #[serde(default)]
    image: Option<Value>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LegacyV1Size {
    #[serde(default)]
    id: Option<Value>,
    #[serde(default)]
    label: Option<Value>,
    #[serde(default)]
    value: Option<Value>,
    #[serde(default)]
    note: Option<Value>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LegacyV1Outfit {
    #[serde(default)]
    id: Option<Value>,
    #[serde(default)]
    name: Option<Value>,
    #[serde(default)]
    top_id: Option<Value>,
    #[serde(default)]
    bottom_id: Option<Value>,
    #[serde(default)]
    shoes_id: Option<Value>,
}

/// Losslessly migrates a legacy v1.0 `wardrobe.json` file into the v2.0 LanceDB + BLAKE3 vault.
///
/// Safety protocol:
/// 1. Returns `migrated: false` if `legacy_path` does not exist or if `.v1_migrated_marker`
///    already exists on a non-empty vault.
/// 2. FIRST CoW-clones `legacy_path` via [`apfs_snapshot::clone_file`] to
///    `wardrobe.v1.backup.<timestamp>.json` and verifies identical byte size & BLAKE3 digest
///    before parsing or writing any v2 data, leaving `legacy_path` 100% untouched.
/// 3. Verifies exact item, size, and outfit count parity in `store` before writing
///    `<vault_root>/v2/.v1_migrated_marker`.
pub async fn migrate_from_file(
    store: &VaultCoordinator,
    legacy_path: &Path,
) -> Result<MigrationReport, AtelierError> {
    if !legacy_path.exists() {
        return Ok(MigrationReport {
            migrated: false,
            backup_path: None,
            items_migrated: 0,
            sizes_migrated: 0,
            outfits_migrated: 0,
            blobs_extracted: 0,
        });
    }

    let marker_path = store.root_dir.join("v2").join(V1_MIGRATED_MARKER_FILENAME);
    if marker_path.is_file() {
        let has_data = !store.list_items().await?.is_empty()
            || !store.list_sizes().await?.is_empty()
            || !store.list_outfits().await?.is_empty();
        if has_data {
            let prev_backup = std::fs::read(&marker_path)
                .ok()
                .and_then(|b| serde_json::from_slice::<MigrationMarkerRecord>(&b).ok())
                .and_then(|m| m.backup_path);
            return Ok(MigrationReport {
                migrated: false,
                backup_path: prev_backup,
                items_migrated: 0,
                sizes_migrated: 0,
                outfits_migrated: 0,
                blobs_extracted: 0,
            });
        }
    }

    // SAFETY RULE: Clone backup FIRST via CoW before reading/parsing JSON or writing to vault.
    let backup_parent = legacy_path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(&store.root_dir);
    let mut ts_ms = Utc::now().timestamp_millis();
    let backup_path: PathBuf = loop {
        let candidate = backup_parent.join(format!("wardrobe.v1.backup.{ts_ms}.json"));
        if !candidate.exists() {
            break candidate;
        }
        ts_ms += 1;
    };

    apfs_snapshot::clone_file(legacy_path, &backup_path).map_err(|e| {
        AtelierError::MigrationError {
            reason: format!(
                "Safety backup clone failed ({} -> {}): {e}",
                legacy_path.display(),
                backup_path.display()
            ),
        }
    })?;

    if !backup_path.is_file() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Backup file missing after clone_file: {}",
                backup_path.display()
            ),
        });
    }

    let orig_bytes = std::fs::read(legacy_path).map_err(|e| AtelierError::MigrationError {
        reason: format!("Failed reading legacy v1 JSON {}: {e}", legacy_path.display()),
    })?;
    let backup_bytes = std::fs::read(&backup_path).map_err(|e| AtelierError::MigrationError {
        reason: format!("Failed reading backup clone {}: {e}", backup_path.display()),
    })?;

    let orig_hash = blake3::hash(&orig_bytes);
    let backup_hash = blake3::hash(&backup_bytes);
    if orig_bytes.len() != backup_bytes.len() || orig_hash != backup_hash {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Safety backup verification failed: byte size or BLAKE3 mismatch ({} vs {})",
                legacy_path.display(),
                backup_path.display()
            ),
        });
    }

    let json_payload =
        std::str::from_utf8(&orig_bytes).map_err(|e| AtelierError::MigrationError {
            reason: format!("Legacy wardrobe.json is not valid UTF-8: {e}"),
        })?;

    let backup_path_str = backup_path.to_string_lossy().into_owned();
    let report = migrate_json_internal(store, json_payload, Some(backup_path_str.clone())).await?;

    // Double-check original legacy file remained 100% untouched byte-for-byte.
    let post_orig_bytes = std::fs::read(legacy_path).map_err(|e| AtelierError::MigrationError {
        reason: format!("Legacy wardrobe.json unreadable post-migration: {e}"),
    })?;
    if blake3::hash(&post_orig_bytes) != orig_hash {
        return Err(AtelierError::MigrationError {
            reason: "Safety invariant violated: legacy wardrobe.json changed during migration"
                .to_string(),
        });
    }

    // Write idempotency marker only AFTER parity verification succeeded.
    if let Some(parent) = marker_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| AtelierError::MigrationError {
            reason: format!("Failed creating marker directory {}: {e}", parent.display()),
        })?;
    }
    let marker = MigrationMarkerRecord {
        migrated_at_ms: Utc::now().timestamp_millis(),
        source_blake3: orig_hash.to_hex().to_string(),
        backup_path: Some(backup_path_str),
        items_migrated: report.items_migrated,
        sizes_migrated: report.sizes_migrated,
        outfits_migrated: report.outfits_migrated,
        blobs_extracted: report.blobs_extracted,
    };
    let marker_bytes =
        serde_json::to_vec_pretty(&marker).map_err(|e| AtelierError::MigrationError {
            reason: format!("Failed serializing v1 migration marker: {e}"),
        })?;
    std::fs::write(&marker_path, marker_bytes).map_err(|e| AtelierError::MigrationError {
        reason: format!(
            "Failed writing v1 migration marker {}: {e}",
            marker_path.display()
        ),
    })?;

    Ok(report)
}

pub async fn migrate_from_json_str(
    store: &VaultCoordinator,
    json_payload: &str,
) -> Result<MigrationReport, AtelierError> {
    migrate_json_internal(store, json_payload, None).await
}

pub async fn seed_demo_if_empty(store: &VaultCoordinator) -> Result<u32, AtelierError> {
    if !store.list_items().await?.is_empty() {
        return Ok(0);
    }
    let report = migrate_json_internal(store, DEMO_CLOSET_V1_JSON, None).await?;
    Ok(report.items_migrated)
}

async fn migrate_json_internal(
    store: &VaultCoordinator,
    json_payload: &str,
    backup_path: Option<String>,
) -> Result<MigrationReport, AtelierError> {
    let trimmed = json_payload.trim();
    if trimmed.is_empty() {
        return Err(AtelierError::MigrationError {
            reason: "Empty JSON payload supplied for v1 migration".to_string(),
        });
    }

    let envelope = parse_v1_envelope(trimmed)?;
    let anchor_ms = envelope
        .updated_at
        .as_deref()
        .and_then(parse_tolerant_v1_date_ms)
        .unwrap_or_else(|| Utc::now().timestamp_millis());

    // Pre-snapshot existing vault IDs so parity verification works both on empty and non-empty vaults.
    let pre_item_ids: HashSet<String> = store
        .list_items()
        .await?
        .into_iter()
        .map(|i| i.id)
        .collect();
    let pre_size_ids: HashSet<String> = store
        .list_sizes()
        .await?
        .into_iter()
        .map(|s| s.id)
        .collect();
    let pre_outfit_ids: HashSet<String> = store
        .list_outfits()
        .await?
        .into_iter()
        .map(|o| o.id)
        .collect();

    // Extract and encode any base64-embedded garment photos in parallel across CPU cores via Rayon!
    let extracted_media: Vec<Option<MediaAsset>> = envelope
        .items
        .par_iter()
        .enumerate()
        .map(|(idx, raw_item)| -> Result<Option<MediaAsset>, AtelierError> {
            let Some(img_str) = val_to_non_empty_string(&raw_item.image) else {
                return Ok(None);
            };
            let decoded_bytes = decode_v1_image_base64(&img_str).map_err(|reason| {
                AtelierError::MigrationError {
                    reason: format!("Failed decoding base64 image on item index {idx}: {reason}"),
                }
            })?;
            let item_ts = val_to_non_empty_string(&raw_item.order_date)
                .as_deref()
                .and_then(parse_tolerant_v1_date_ms)
                .unwrap_or(anchor_ms);
            let asset = store
                .blobs
                .ingest_bytes(&decoded_bytes, MediaRole::Primary, item_ts)?;
            Ok(Some(asset))
        })
        .collect::<Result<Vec<_>, _>>()?;

    let mut migrated_items = Vec::with_capacity(envelope.items.len());
    let mut seeded_events = Vec::new();
    let mut expected_item_ids = pre_item_ids;
    let mut blobs_extracted: u32 = 0;

    for (idx, (raw_item, media_opt)) in envelope
        .items
        .into_iter()
        .zip(extracted_media.into_iter())
        .enumerate()
    {
        if media_opt.is_some() {
            blobs_extracted += 1;
        }
        let (item_record, mut item_events) =
            convert_v1_item(raw_item, idx, media_opt, anchor_ms);
        expected_item_ids.insert(item_record.id.clone());
        migrated_items.push(item_record);
        seeded_events.append(&mut item_events);
    }

    let mut migrated_sizes = Vec::with_capacity(envelope.sizes.len());
    let mut expected_size_ids = pre_size_ids;
    for (idx, raw_sz) in envelope.sizes.into_iter().enumerate() {
        if let Some(sz) = convert_v1_size(raw_sz, idx) {
            expected_size_ids.insert(sz.id.clone());
            migrated_sizes.push(sz);
        }
    }

    let mut migrated_outfits = Vec::with_capacity(envelope.outfits.len());
    let mut expected_outfit_ids = pre_outfit_ids;
    for (idx, raw_outfit) in envelope.outfits.into_iter().enumerate() {
        if let Some(outfit) = convert_v1_outfit(raw_outfit, idx, anchor_ms) {
            expected_outfit_ids.insert(outfit.id.clone());
            migrated_outfits.push(outfit);
        }
    }

    let items_migrated = migrated_items.len() as u32;
    let sizes_migrated = migrated_sizes.len() as u32;
    let outfits_migrated = migrated_outfits.len() as u32;

    store
        .bulk_upsert(
            migrated_items,
            seeded_events,
            migrated_sizes,
            migrated_outfits,
        )
        .await?;

    // Strict post-commit count & ID parity verification against the live store.
    let stored_items = store.list_items().await?;
    let stored_sizes = store.list_sizes().await?;
    let stored_outfits = store.list_outfits().await?;

    if stored_items.len() != expected_item_ids.len() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Item count parity mismatch after migration: expected {}, found {}",
                expected_item_ids.len(),
                stored_items.len()
            ),
        });
    }
    if stored_sizes.len() != expected_size_ids.len() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Sizing profile count parity mismatch after migration: expected {}, found {}",
                expected_size_ids.len(),
                stored_sizes.len()
            ),
        });
    }
    if stored_outfits.len() != expected_outfit_ids.len() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Outfit count parity mismatch after migration: expected {}, found {}",
                expected_outfit_ids.len(),
                stored_outfits.len()
            ),
        });
    }

    Ok(MigrationReport {
        migrated: true,
        backup_path,
        items_migrated,
        sizes_migrated,
        outfits_migrated,
        blobs_extracted,
    })
}

fn parse_v1_envelope(raw: &str) -> Result<LegacyV1Envelope, AtelierError> {
    let root: Value = serde_json::from_str(raw).map_err(|e| AtelierError::MigrationError {
        reason: format!("Invalid v1 JSON syntax: {e}"),
    })?;

    match root {
        Value::Object(ref map) if map.contains_key("items") || map.contains_key("sizes") || map.contains_key("outfits") => {
            serde_json::from_value(root).map_err(|e| AtelierError::MigrationError {
                reason: format!("Failed parsing v1 wardrobe envelope: {e}"),
            })
        }
        Value::Array(_) => {
            let items: Vec<LegacyV1Item> =
                serde_json::from_value(root).map_err(|e| AtelierError::MigrationError {
                    reason: format!("Failed parsing v1 items array: {e}"),
                })?;
            Ok(LegacyV1Envelope {
                updated_at: None,
                items,
                sizes: Vec::new(),
                outfits: Vec::new(),
            })
        }
        Value::Object(_) => {
            let single: LegacyV1Item =
                serde_json::from_value(root).map_err(|e| AtelierError::MigrationError {
                    reason: format!("Failed parsing single v1 item object: {e}"),
                })?;
            Ok(LegacyV1Envelope {
                updated_at: None,
                items: vec![single],
                sizes: Vec::new(),
                outfits: Vec::new(),
            })
        }
        _ => Err(AtelierError::MigrationError {
            reason: "Unsupported v1 JSON root value (expected object or array)".to_string(),
        }),
    }
}

fn convert_v1_item(
    raw: LegacyV1Item,
    idx: usize,
    media_asset: Option<MediaAsset>,
    anchor_ms: i64,
) -> (ItemRecord, Vec<WardrobeEventRecord>) {
    let id = val_to_non_empty_string(&raw.id)
        .unwrap_or_else(|| format!("v1-item-{idx}-{}", uuid::Uuid::new_v4().simple()));
    let name = val_to_non_empty_string(&raw.name).unwrap_or_else(|| "Untitled Piece".to_string());
    let brand = val_to_non_empty_string(&raw.brand).unwrap_or_else(|| "Unbranded".to_string());
    let category_label =
        val_to_non_empty_string(&raw.category).unwrap_or_else(|| "Shirts".to_string());
    let category = GarmentCategory::from_v1_label(&category_label);
    let size_label = val_to_string_or_empty(&raw.size);
    let color_name = val_to_string_or_empty(&raw.color);
    let status = val_to_non_empty_string(&raw.status)
        .map(|s| GarmentStatus::from_v1_label(&s))
        .unwrap_or(GarmentStatus::Owned);
    let season = val_to_non_empty_string(&raw.season)
        .map(|s| SeasonTag::from_v1_label(&s))
        .unwrap_or(SeasonTag::AllSeason);
    let favorite = val_to_bool(&raw.favorite);
    let notes = val_to_string_or_empty(&raw.notes);

    let swatch_hex = val_to_non_empty_string(&raw.swatch_hex)
        .and_then(|s| normalize_hex_color(&s))
        .unwrap_or_else(|| infer_v1_swatch_hex(&color_name, &category_label).to_string());
    let oklch = OklchColor::from_hex(&swatch_hex);
    let fabric_context = format!("{name} {color_name} {notes}");
    let (fabric_type, sheen, roughness) = FabricType::infer_from_text(&fabric_context, category);

    let material = MaterialProfile {
        color_name,
        oklch_primary: oklch.clone(),
        oklch_palette: vec![oklch],
        fabric_type,
        sheen,
        roughness,
        fiber_composition: None,
    };

    let currency = val_to_non_empty_string(&raw.currency)
        .map(|c| CurrencyCode::from_iso(&c))
        .unwrap_or(CurrencyCode::Usd);
    let scale = currency.minor_unit_scale();

    let price_minor = val_to_f64(&raw.price).map(|v| (v * scale).round() as i64);
    let retail_price_minor = val_to_f64(&raw.retail_price).map(|v| (v * scale).round() as i64);
    let shipping_minor = val_to_f64(&raw.shipping_cost).map(|v| (v * scale).round() as i64);
    let duty_usd_minor = val_to_f64(&raw.duty_usd).map(|v| (v * 100.0).round() as i64);

    let computed_landed_minor =
        if price_minor.is_some() || shipping_minor.is_some() || duty_usd_minor.is_some() {
            let base_minor = price_minor.unwrap_or(0) + shipping_minor.unwrap_or(0);
            let duty_in_currency_minor = match duty_usd_minor {
                Some(d_usd) if currency == CurrencyCode::Usd => d_usd,
                Some(d_usd) => {
                    (((d_usd as f64 / 100.0) / currency.approx_usd_rate()) * scale).round() as i64
                }
                None => 0,
            };
            Some(base_minor + duty_in_currency_minor)
        } else {
            None
        };

    let financials = AcquisitionFinancials {
        price_minor,
        retail_price_minor,
        shipping_minor,
        duty_usd_minor,
        currency,
        computed_landed_minor,
    };

    let order_ref = val_to_string_or_empty(&raw.order_ref);
    let order_date = val_to_string_or_empty(&raw.order_date);
    let carrier = val_to_string_or_empty(&raw.carrier);
    let tracking = val_to_string_or_empty(&raw.tracking);
    let tracking_url = val_to_non_empty_string(&raw.tracking_url);

    let shipment = ShipmentProvenance {
        order_ref: order_ref.clone(),
        order_date: order_date.clone(),
        carrier,
        tracking,
        tracking_url,
    };

    let created_at_ms = (!order_date.is_empty())
        .then(|| parse_tolerant_v1_date_ms(&order_date))
        .flatten()
        .unwrap_or(anchor_ms);

    let wear_count = val_to_u32(&raw.wears);
    let last_worn_label = val_to_non_empty_string(&raw.last_worn);
    let last_worn_ms = last_worn_label
        .as_deref()
        .and_then(parse_tolerant_v1_date_ms);

    let mut completed_task_ids = Vec::new();
    let mut seen_tasks = HashSet::new();
    if let Some(checks) = raw.care_checks {
        for check_val in checks {
            if let Some(task_id) = val_to_non_empty_string(&Some(check_val)) {
                if seen_tasks.insert(task_id.clone()) {
                    completed_task_ids.push(task_id);
                }
            }
        }
    }

    let is_conditioned = completed_task_ids.iter().any(|t| t == "condition-leather");
    let wears_since_conditioning = if is_conditioned { 0 } else { wear_count };
    let needs_conditioning_alert = !is_conditioned
        && category == GarmentCategory::Footwear
        && fabric_type != FabricType::Suede
        && wears_since_conditioning >= 15;
    let conditioning_alert_message = needs_conditioning_alert.then(|| {
        format!(
            "{wears_since_conditioning} wears since last leather conditioning — schedule cream & brush care."
        )
    });

    let care = CareStateSnapshot {
        completed_task_ids: completed_task_ids.clone(),
        last_conditioned_at_ms: is_conditioned.then_some(anchor_ms),
        cedar_rest_until_ms: None,
        wears_since_conditioning,
        rain_exposures_since_conditioning: 0,
        needs_conditioning_alert,
        conditioning_alert_message,
    };

    let mut events = Vec::new();

    // Seed AcquisitionRecorded event for provenance & financial ledger replay.
    if financials.computed_landed_minor.is_some()
        || financials.retail_price_minor.is_some()
        || !order_ref.is_empty()
        || status == GarmentStatus::Owned
        || status == GarmentStatus::InTransit
    {
        let payload = serde_json::json!({
            "source": "v1_migration",
            "status": status.display_label(),
            "currency": currency.iso_str(),
            "price_minor": financials.price_minor,
            "retail_price_minor": financials.retail_price_minor,
            "shipping_minor": financials.shipping_minor,
            "duty_usd_minor": financials.duty_usd_minor,
            "computed_landed_minor": financials.computed_landed_minor,
            "order_ref": shipment.order_ref,
        });
        events.push(WardrobeEventRecord {
            event_id: deterministic_v1_event_id(&id, "acq", 0),
            item_id: Some(id.clone()),
            outfit_id: None,
            event_kind: "AcquisitionRecorded".to_string(),
            timestamp_ms: created_at_ms,
            weather: None,
            payload_json: payload.to_string(),
        });
    }

    // Seed historical WearLogged events matching v1 wear_count.
    let wear_anchor_ms = last_worn_ms.unwrap_or(anchor_ms);
    let wears_to_seed = wear_count.min(500);
    let day_ms: i64 = 86_400_000;
    for w_idx in 0..wears_to_seed {
        let reverse_offset = (wears_to_seed - 1 - w_idx) as i64;
        let ev_ts = wear_anchor_ms - reverse_offset * (7 * day_ms);
        let payload = serde_json::json!({
            "source": "v1_migration",
            "sequence": w_idx + 1,
            "last_worn_label": last_worn_label,
        });
        events.push(WardrobeEventRecord {
            event_id: deterministic_v1_event_id(&id, "wear", w_idx),
            item_id: Some(id.clone()),
            outfit_id: None,
            event_kind: "WearLogged".to_string(),
            timestamp_ms: ev_ts,
            weather: Some(WeatherExposure::Clear),
            payload_json: payload.to_string(),
        });
    }

    // Seed initial CareCompleted events for checked v1 care tasks.
    for (c_idx, task_id) in completed_task_ids.iter().enumerate() {
        let payload = serde_json::json!({
            "source": "v1_migration",
            "task_id": task_id,
            "is_conditioning": task_id == "condition-leather",
        });
        events.push(WardrobeEventRecord {
            event_id: deterministic_v1_event_id(&id, &format!("care_{task_id}"), c_idx as u32),
            item_id: Some(id.clone()),
            outfit_id: None,
            event_kind: "CareCompleted".to_string(),
            timestamp_ms: anchor_ms,
            weather: None,
            payload_json: payload.to_string(),
        });
    }

    let updated_at_ms = last_worn_ms.unwrap_or(anchor_ms).max(created_at_ms);
    let item = ItemRecord {
        id,
        name,
        brand,
        category,
        category_label,
        size_label,
        status,
        season,
        favorite,
        notes,
        material,
        financials,
        shipment,
        care,
        media: media_asset.into_iter().collect(),
        wear_count,
        last_worn_ms,
        last_worn_label,
        embedding_siglip2: None,
        created_at_ms,
        updated_at_ms,
    };

    (item, events)
}

fn convert_v1_size(raw: LegacyV1Size, idx: usize) -> Option<SizingProfile> {
    let label = val_to_non_empty_string(&raw.label)?;
    let value = val_to_non_empty_string(&raw.value)?;
    let id = val_to_non_empty_string(&raw.id)
        .unwrap_or_else(|| format!("v1-sz-{idx}-{}", uuid::Uuid::new_v4().simple()));
    let note = val_to_string_or_empty(&raw.note);

    let category = infer_size_category(&label, &value);
    let mut profile = SizingProfile {
        id,
        label,
        value: value.clone(),
        note,
        category,
        chest_mm: None,
        shoulder_mm: None,
        sleeve_mm: None,
        length_mm: None,
        waist_mm: None,
        rise_mm: None,
        thigh_mm: None,
        inseam_mm: None,
        hem_mm: None,
        foot_length_mm: None,
        ball_girth_mm: None,
        instep_girth_mm: None,
        heel_width_mm: None,
        benchmark_last_id: None,
    };

    populate_opportunistic_geometry(&mut profile, &value);
    Some(profile)
}

fn convert_v1_outfit(raw: LegacyV1Outfit, idx: usize, anchor_ms: i64) -> Option<SpatialOutfit> {
    let name = val_to_non_empty_string(&raw.name)?;
    let id = val_to_non_empty_string(&raw.id)
        .unwrap_or_else(|| format!("v1-outfit-{idx}-{}", uuid::Uuid::new_v4().simple()));

    let top_id = val_to_non_empty_string(&raw.top_id);
    let bottom_id = val_to_non_empty_string(&raw.bottom_id);
    let shoes_id = val_to_non_empty_string(&raw.shoes_id);

    // Editorial flat-lay coordinates for the 3-slot v1 outfit studio (top, trousers, footwear).
    let slot_specs: [(Option<String>, f32, f32, f32, f32); 3] = [
        (top_id, 0.50, 0.24, 1.00, -1.5),
        (bottom_id, 0.50, 0.58, 1.00, 1.0),
        (shoes_id, 0.54, 0.86, 0.88, -4.0),
    ];

    let mut layers = Vec::with_capacity(3);
    for (item_opt, x, y, scale, rotation_deg) in slot_specs {
        if let Some(item_id) = item_opt {
            let z_index = layers.len() as i32;
            layers.push(SpatialCanvasLayer {
                item_id,
                z_index,
                x,
                y,
                scale,
                rotation_deg,
                relit_asset_hash: None,
            });
        }
    }

    Some(SpatialOutfit {
        id,
        name,
        layers,
        created_at_ms: anchor_ms,
        updated_at_ms: anchor_ms,
    })
}

fn deterministic_v1_event_id(item_id: &str, kind_slug: &str, seq: u32) -> String {
    let seed = format!("v1_mig:{item_id}:{kind_slug}:{seq}");
    let hex = blake3::hash(seed.as_bytes()).to_hex();
    format!("ev-v1-{}", &hex[0..20])
}

/// Exact port of v1 `inferSwatchHex(colorStr, category)` from `src/main.js`.
pub fn infer_v1_swatch_hex(color_str: &str, category_label: &str) -> &'static str {
    let c = color_str.to_ascii_lowercase();
    if c.contains("navy") || c.contains("blue") {
        "#1F3352"
    } else if c.contains("charcoal") || c.contains("slate") || c.contains("black") {
        "#34363A"
    } else if c.contains("gray") || c.contains("grey") {
        "#7E8287"
    } else if c.contains("tan")
        || c.contains("camel")
        || c.contains("oak")
        || c.contains("chestnut")
    {
        "#8C5832"
    } else if c.contains("brown")
        || c.contains("espresso")
        || c.contains("grain")
        || c.contains("leather")
    {
        "#4E311F"
    } else if c.contains("olive") || c.contains("green") {
        "#3E523F"
    } else if c.contains("burgundy") || c.contains("oxblood") {
        "#5E232B"
    } else if category_label.trim().eq_ignore_ascii_case("Footwear")
        || GarmentCategory::from_v1_label(category_label) == GarmentCategory::Footwear
    {
        "#523A28"
    } else {
        "#2C3E50"
    }
}

fn normalize_hex_color(raw: &str) -> Option<String> {
    let trimmed = raw.trim().trim_start_matches('#');
    if trimmed.len() == 6 && trimmed.bytes().all(|b| b.is_ascii_hexdigit()) {
        Some(format!("#{}", trimmed.to_ascii_uppercase()))
    } else if trimmed.len() == 3 && trimmed.bytes().all(|b| b.is_ascii_hexdigit()) {
        let chars: Vec<char> = trimmed.chars().collect();
        Some(
            format!(
                "#{0}{0}{1}{1}{2}{2}",
                chars[0], chars[1], chars[2]
            )
            .to_ascii_uppercase(),
        )
    } else {
        None
    }
}

/// Tolerant date parser supporting v1 human locale strings (`"Dec 8, 2026"`), ISO dates
/// (`"2026-12-01"`), RFC3339 timestamps, slash dates, and returning `None` for non-date
/// sentinels like `"Sample Entry"`.
pub fn parse_tolerant_v1_date_ms(raw: &str) -> Option<i64> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed == "—" || trimmed.eq_ignore_ascii_case("null") {
        return None;
    }

    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(trimmed) {
        return Some(dt.timestamp_millis());
    }

    // Collapse duplicate spaces ("Dec  8, 2026" -> "Dec 8, 2026") and normalize "Sept" -> "Sep".
    let collapsed = trimmed
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .replace("Sept ", "Sep ")
        .replace("Sept. ", "Sep ");

    // Strip English ordinal suffixes on day tokens (e.g. "Dec 8th, 2026" -> "Dec 8, 2026").
    let cleaned = strip_day_ordinals(&collapsed);

    let datetime_formats = [
        "%Y-%m-%dT%H:%M:%S",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%dT%H:%M:%S%.f",
    ];
    for fmt in datetime_formats {
        if let Ok(ndt) = NaiveDateTime::parse_from_str(&cleaned, fmt) {
            return Some(Utc.from_utc_datetime(&ndt).timestamp_millis());
        }
    }

    let date_formats = [
        "%Y-%m-%d",
        "%b %d, %Y",
        "%B %d, %Y",
        "%b %d %Y",
        "%B %d %Y",
        "%d %b %Y",
        "%d %B %Y",
        "%Y/%m/%d",
        "%m/%d/%Y",
    ];
    for fmt in date_formats {
        if let Ok(nd) = NaiveDate::parse_from_str(&cleaned, fmt) {
            let noon_utc = nd.and_hms_opt(12, 0, 0)?;
            return Some(Utc.from_utc_datetime(&noon_utc).timestamp_millis());
        }
    }

    None
}

fn strip_day_ordinals(s: &str) -> String {
    let mut tokens = Vec::new();
    for tok in s.split(' ') {
        let (core, trailing_comma) = match tok.strip_suffix(',') {
            Some(c) => (c, true),
            None => (tok, false),
        };
        let stripped = ["st", "nd", "rd", "th"]
            .iter()
            .find_map(|suf| {
                core.strip_suffix(suf)
                    .filter(| num_part| !num_part.is_empty() && num_part.bytes().all(|b| b.is_ascii_digit()))
            })
            .unwrap_or(core);
        if trailing_comma {
            tokens.push(format!("{stripped},"));
        } else {
            tokens.push(stripped.to_string());
        }
    }
    tokens.join(" ")
}

fn decode_v1_image_base64(raw_img: &str) -> Result<Vec<u8>, String> {
    let payload = if let Some((header, b64)) = raw_img.split_once(',') {
        if header.trim_start().starts_with("data:") {
            b64
        } else {
            raw_img
        }
    } else {
        raw_img
    };

    let clean: String = payload.chars().filter(|c| !c.is_ascii_whitespace()).collect();
    if clean.is_empty() {
        return Err("Empty base64 payload".to_string());
    }

    base64::engine::general_purpose::STANDARD
        .decode(&clean)
        .or_else(|_| base64::engine::general_purpose::STANDARD_NO_PAD.decode(&clean))
        .or_else(|_| base64::engine::general_purpose::URL_SAFE.decode(&clean))
        .or_else(|_| base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(&clean))
        .map_err(|e| format!("Base64 decode error: {e}"))
}

fn infer_size_category(label: &str, value: &str) -> GarmentCategory {
    let combined = format!("{} {}", label.to_ascii_lowercase(), value.to_ascii_lowercase());
    if combined.contains("shirt") || combined.contains("collar") || combined.contains("neck") {
        GarmentCategory::Shirts
    } else if combined.contains("trouser")
        || combined.contains("pant")
        || combined.contains("chino")
        || combined.contains("denim")
        || combined.contains("waist")
    {
        GarmentCategory::Trousers
    } else if combined.contains("footwear")
        || combined.contains("shoe")
        || combined.contains("boot")
        || combined.contains("welted")
        || combined.contains("last")
    {
        GarmentCategory::Footwear
    } else if combined.contains("coat")
        || combined.contains("jacket")
        || combined.contains("outerwear")
    {
        GarmentCategory::Outerwear
    } else if combined.contains("suit")
        || combined.contains("blazer")
        || combined.contains("tailor")
    {
        GarmentCategory::Tailoring
    } else if combined.contains("knit") || combined.contains("sweater") {
        GarmentCategory::Knitwear
    } else {
        GarmentCategory::from_v1_label(label)
    }
}

fn extract_numeric_tokens(text: &str) -> Vec<(f32, String)> {
    let mut results = Vec::new();
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i].is_ascii_digit() {
            let start = i;
            let mut has_dot = false;
            while i < chars.len()
                && (chars[i].is_ascii_digit() || (chars[i] == '.' && !has_dot))
            {
                if chars[i] == '.' {
                    has_dot = true;
                }
                i += 1;
            }
            let num_str: String = chars[start..i].iter().collect();
            let suffix_start = i;
            while i < chars.len() && chars[i].is_ascii_alphabetic() {
                i += 1;
            }
            let suffix: String = chars[suffix_start..i]
                .iter()
                .collect::<String>()
                .to_ascii_uppercase();
            if let Ok(val) = num_str.parse::<f32>() {
                results.push((val, suffix));
            }
        } else {
            i += 1;
        }
    }
    results
}

fn populate_opportunistic_geometry(profile: &mut SizingProfile, value: &str) {
    const INCH_TO_MM: f32 = 25.4;
    let tokens = extract_numeric_tokens(value);
    if tokens.is_empty() {
        return;
    }

    match profile.category {
        GarmentCategory::Shirts => {
            // e.g. "15.5 / 34" -> neck 15.5", sleeve 34"
            if tokens.len() >= 2 {
                let (n1, _) = tokens[0];
                let (n2, _) = tokens[1];
                if (13.0..=20.0).contains(&n1) && (30.0..=39.0).contains(&n2) {
                    profile.sleeve_mm = Some((n2 * INCH_TO_MM * 10.0).round() / 10.0);
                    profile.chest_mm = Some((n1 * 2.5 * INCH_TO_MM * 10.0).round() / 10.0);
                }
            }
        }
        GarmentCategory::Trousers => {
            // e.g. "34W × 31L" or "34 / 31"
            let explicit_w = tokens
                .iter()
                .find(|(v, s)| s == "W" && (24.0..=52.0).contains(v))
                .map(|(v, _)| *v);
            let explicit_l = tokens
                .iter()
                .find(|(v, s)| s == "L" && (24.0..=38.0).contains(v))
                .map(|(v, _)| *v);

            let (waist_in, inseam_in) = match (explicit_w, explicit_l) {
                (Some(w), l) => (Some(w), l),
                (None, Some(l)) => (None, Some(l)),
                (None, None) if tokens.len() >= 2 => {
                    let (v1, _) = tokens[0];
                    let (v2, _) = tokens[1];
                    (
                        (24.0..=52.0).contains(&v1).then_some(v1),
                        (24.0..=38.0).contains(&v2).then_some(v2),
                    )
                }
                (None, None) => {
                    let (v1, _) = tokens[0];
                    ((24.0..=52.0).contains(&v1).then_some(v1), None)
                }
            };

            if let Some(w) = waist_in {
                profile.waist_mm = Some((w * INCH_TO_MM * 10.0).round() / 10.0);
            }
            if let Some(l) = inseam_in {
                profile.inseam_mm = Some((l * INCH_TO_MM * 10.0).round() / 10.0);
            }
        }
        GarmentCategory::Footwear => {
            // e.g. "US 9.5 D / UK 8.5 E" or "UK 8.5" or "9.5 D"
            let upper = value.to_ascii_uppercase();
            let us_size = extract_prefixed_shoe_size(&upper, "US")
                .or_else(|| extract_prefixed_shoe_size(&upper, "UK").map(|uk| uk + 1.0))
                .or_else(|| {
                    tokens
                        .first()
                        .map(|(v, _)| *v)
                        .filter(|v| (5.0..=16.0).contains(v))
                });

            if let Some(us) = us_size {
                // Brannock / Mondopoint approximation: US 9.5 -> ~266.6 mm foot length
                let foot_mm = 186.13 + us * 8.4667;
                profile.foot_length_mm = Some((foot_mm * 10.0).round() / 10.0);
                // Medium D width ball girth baseline (~244.1 mm at US 9.5)
                let mut girth_mm = 242.0 + (us - 9.0) * 4.2;
                if upper.contains("EE") || upper.contains("US 9.5 E") || upper.contains("WIDE") {
                    girth_mm += 5.0;
                } else if upper.contains("NARROW") {
                    girth_mm -= 5.0;
                }
                profile.ball_girth_mm = Some((girth_mm * 10.0).round() / 10.0);
            }
        }
        _ => {}
    }
}

fn extract_prefixed_shoe_size(upper_text: &str, prefix: &str) -> Option<f32> {
    let idx = upper_text.find(prefix)?;
    let rest = &upper_text[idx + prefix.len()..];
    let tokens = extract_numeric_tokens(rest);
    let (val, _) = tokens.first()?;
    (4.0..=17.0).contains(val).then_some(*val)
}

fn val_to_non_empty_string(opt: &Option<Value>) -> Option<String> {
    let s = val_to_string_or_empty(opt);
    let trimmed = s.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

fn val_to_string_or_empty(opt: &Option<Value>) -> String {
    match opt {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.to_string(),
        Some(Value::Bool(b)) => b.to_string(),
        _ => String::new(),
    }
}

fn val_to_f64(opt: &Option<Value>) -> Option<f64> {
    match opt {
        Some(Value::Number(n)) => n.as_f64().filter(|v| v.is_finite()),
        Some(Value::String(s)) => {
            let cleaned = s
                .trim()
                .trim_start_matches(['$', '£', '€'])
                .replace(',', "");
            if cleaned.is_empty() {
                None
            } else {
                cleaned.parse::<f64>().ok().filter(|v| v.is_finite())
            }
        }
        _ => None,
    }
}

fn val_to_u32(opt: &Option<Value>) -> u32 {
    match opt {
        Some(Value::Number(n)) => n
            .as_u64()
            .map(|v| v.min(u32::MAX as u64) as u32)
            .or_else(|| n.as_f64().map(|v| v.max(0.0) as u32))
            .unwrap_or(0),
        Some(Value::String(s)) => s.trim().parse::<u32>().unwrap_or(0),
        _ => 0,
    }
}

fn val_to_bool(opt: &Option<Value>) -> bool {
    match opt {
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_i64().unwrap_or(0) != 0,
        Some(Value::String(s)) => matches!(
            s.trim().to_ascii_lowercase().as_str(),
            "true" | "1" | "yes"
        ),
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use std::io::Cursor;

    use chrono::Datelike;

    use super::*;

    fn make_base64_data_uri_png() -> (Vec<u8>, String) {
        let img = image::RgbImage::from_fn(64, 48, |x, y| {
            image::Rgb([(x * 3) as u8, (y * 4) as u8, 120])
        });
        let mut png_bytes = Vec::new();
        image::DynamicImage::ImageRgb8(img)
            .write_to(&mut Cursor::new(&mut png_bytes), image::ImageFormat::Png)
            .unwrap();
        let b64 = base64::engine::general_purpose::STANDARD.encode(&png_bytes);
        (png_bytes, format!("data:image/png;base64,{b64}"))
    }

    #[test]
    fn test_tolerant_date_parser_variants() {
        let dec8 = parse_tolerant_v1_date_ms("Dec 8, 2026").expect("parse Dec 8, 2026");
        let dt = Utc.timestamp_millis_opt(dec8).single().unwrap();
        assert_eq!((dt.year(), dt.month(), dt.day()), (2026, 12, 8));

        let dec8_padded = parse_tolerant_v1_date_ms("Dec  08, 2026").expect("parse padded");
        assert_eq!(dec8, dec8_padded);

        let iso = parse_tolerant_v1_date_ms("2026-12-01").expect("parse ISO date");
        let dt_iso = Utc.timestamp_millis_opt(iso).single().unwrap();
        assert_eq!((dt_iso.year(), dt_iso.month(), dt_iso.day()), (2026, 12, 1));

        assert!(parse_tolerant_v1_date_ms("2026-12-08T14:28:07Z").is_some());
        assert_eq!(parse_tolerant_v1_date_ms("Sample Entry"), None);
        assert_eq!(parse_tolerant_v1_date_ms(""), None);
    }

    #[tokio::test]
    async fn test_lossless_v1_file_migration_backup_safety_and_idempotency() {
        let tmp = tempfile::tempdir().unwrap();
        let vault_root = tmp.path().join("vault");
        let store = VaultCoordinator::open(&vault_root).await.unwrap();

        let (raw_png, data_uri) = make_base64_data_uri_png();
        let expected_blob_hash = blake3::hash(&raw_png).to_hex().to_string();

        let legacy_json = serde_json::json!({
            "version": 2,
            "updatedAt": "2026-12-08T14:00:00Z",
            "items": [
                {
                    "id": "v1-boots-1",
                    "name": "Islay Country Grain Boots",
                    "brand": "Crockett & Jones",
                    "category": "Footwear",
                    "size": "UK 8.5 E",
                    "color": "Dark Brown Scotch Grain",
                    "swatchHex": "#5C3822",
                    "status": "In Transit",
                    "season": "Fall / Winter",
                    "price": 420.0,
                    "retailPrice": 560.0,
                    "shippingCost": 25.0,
                    "dutyUsd": 18.5,
                    "currency": "USD",
                    "wears": 3,
                    "lastWorn": "Dec 8, 2026",
                    "favorite": true,
                    "orderRef": "CJ-9910",
                    "orderDate": "2026-12-01",
                    "carrier": "DHL Express",
                    "tracking": "1234567890",
                    "trackingUrl": "https://www.dhl.com/us-en/home/tracking.html?tracking-id=1234567890",
                    "notes": "Storm welt with Dainite sole.",
                    "careChecks": ["shoe-trees", "condition-leather"],
                    "image": data_uri,
                },
                {
                    "id": "v1-shirt-2",
                    "name": "Mercer OCBD",
                    "brand": "Mercer & Sons",
                    "category": "Shirts",
                    "size": "15.5 / 34",
                    "color": "Classic Navy",
                    "status": "Owned",
                    "season": "All-Season",
                    "price": 165.0,
                    "currency": "USD",
                    "wears": 5,
                    "lastWorn": "Sample Entry",
                    "favorite": false,
                    "notes": "Unlined collar roll.",
                    "careChecks": ["collar-check"],
                    "image": null
                },
                {
                    "id": "v1-trouser-3",
                    "name": "Fox Flannel Pleated Trousers",
                    "brand": "Anglo-Italian",
                    "category": "Trousers",
                    "size": "34 Regular",
                    "color": "Charcoal",
                    "status": "Owned",
                    "season": "Fall / Winter",
                    "price": 250.0,
                    "currency": "GBP",
                    "wears": 1,
                    "lastWorn": "2026-12-01",
                    "favorite": true,
                    "notes": "2-inch turn-ups.",
                    "careChecks": [],
                    "image": null
                }
            ],
            "sizes": [
                { "id": "sz-shirt", "label": "Dress Shirts", "value": "15.5 / 34", "note": "Standard" },
                { "id": "sz-trouser", "label": "Tailored Trousers", "value": "34W × 31L", "note": "High rise" },
                { "id": "sz-shoe", "label": "Welted Footwear", "value": "US 9.5 D / UK 8.5 E", "note": "325 last" }
            ],
            "outfits": [
                {
                    "id": "outfit-winter-1",
                    "name": "Winter Flannel & Islay",
                    "topId": "v1-shirt-2",
                    "bottomId": "v1-trouser-3",
                    "shoesId": "v1-boots-1"
                }
            ]
        });

        let legacy_path = tmp.path().join("wardrobe.json");
        let raw_file_bytes = serde_json::to_vec_pretty(&legacy_json).unwrap();
        let orig_hash = blake3::hash(&raw_file_bytes);
        std::fs::write(&legacy_path, &raw_file_bytes).unwrap();

        let report = migrate_from_file(&store, &legacy_path)
            .await
            .expect("migrate_from_file");
        assert!(report.migrated);
        assert_eq!(report.items_migrated, 3);
        assert_eq!(report.sizes_migrated, 3);
        assert_eq!(report.outfits_migrated, 1);
        assert_eq!(report.blobs_extracted, 1);

        // Verify CoW backup exists with identical byte size & BLAKE3 hash and original is untouched.
        let backup_path = PathBuf::from(report.backup_path.as_ref().expect("backup_path"));
        assert!(backup_path.is_file());
        assert!(backup_path
            .file_name()
            .unwrap()
            .to_string_lossy()
            .starts_with("wardrobe.v1.backup."));
        assert_eq!(std::fs::read(&backup_path).unwrap().len(), raw_file_bytes.len());
        assert_eq!(blake3::hash(&std::fs::read(&backup_path).unwrap()), orig_hash);
        assert_eq!(blake3::hash(&std::fs::read(&legacy_path).unwrap()), orig_hash);

        // Verify lossless item fields, trackingUrl, landed minor units, base64 extraction, and OKLCH.
        let boots = store.get_item("v1-boots-1").await.unwrap();
        assert_eq!(boots.status, GarmentStatus::InTransit);
        assert_eq!(boots.financials.price_minor, Some(42_000));
        assert_eq!(boots.financials.retail_price_minor, Some(56_000));
        assert_eq!(boots.financials.shipping_minor, Some(2_500));
        assert_eq!(boots.financials.duty_usd_minor, Some(1_850));
        assert_eq!(boots.financials.computed_landed_minor, Some(46_350));
        assert_eq!(
            boots.shipment.tracking_url.as_deref(),
            Some("https://www.dhl.com/us-en/home/tracking.html?tracking-id=1234567890")
        );
        assert!(boots.last_worn_ms.is_some());
        assert_eq!(boots.last_worn_label.as_deref(), Some("Dec 8, 2026"));
        assert_eq!(boots.media.len(), 1);
        assert_eq!(boots.media[0].blake3_hash, expected_blob_hash);
        assert_eq!(boots.media[0].mipmaps.len(), 2);
        assert!(store.resolve_blob_path(&expected_blob_hash, 256).unwrap().is_file());
        assert!(store.resolve_blob_path(&expected_blob_hash, 800).unwrap().is_file());

        // Ensure zero base64 data URIs leaked into LanceDB / JSON backup.
        let exported_backup = tmp.path().join("v2_export.json");
        store.export_json_backup(&exported_backup).await.unwrap();
        let exported_str = std::fs::read_to_string(&exported_backup).unwrap();
        assert!(!exported_str.contains("data:image/png;base64"));

        // Verify sentinel `Sample Entry` and fallback `inferSwatchHex` -> OKLCH on shirt.
        let shirt = store.get_item("v1-shirt-2").await.unwrap();
        assert_eq!(shirt.last_worn_ms, None);
        assert_eq!(shirt.last_worn_label.as_deref(), Some("Sample Entry"));
        assert_eq!(shirt.material.oklch_primary.fallback_hex, "#1F3352");
        assert_eq!(shirt.material.fabric_type, FabricType::SelvedgeOxford);

        // Verify seeded events (`AcquisitionRecorded`, `WearLogged`, `CareCompleted`).
        let boot_events = store.list_events(Some("v1-boots-1")).await.unwrap();
        assert_eq!(
            boot_events.iter().filter(|e| e.event_kind == "WearLogged").count(),
            3
        );
        assert_eq!(
            boot_events.iter().filter(|e| e.event_kind == "CareCompleted").count(),
            2
        );
        assert_eq!(
            boot_events
                .iter()
                .filter(|e| e.event_kind == "AcquisitionRecorded")
                .count(),
            1
        );

        // Verify sizing geometry extraction and 3-layer SpatialOutfit mapping.
        let sizes = store.list_sizes().await.unwrap();
        assert_eq!(sizes.len(), 3);
        let trouser_sz = sizes.iter().find(|s| s.id == "sz-trouser").unwrap();
        assert!((trouser_sz.waist_mm.unwrap() - 863.6).abs() < 0.2);
        assert!((trouser_sz.inseam_mm.unwrap() - 787.4).abs() < 0.2);
        let shoe_sz = sizes.iter().find(|s| s.id == "sz-shoe").unwrap();
        assert!(shoe_sz.foot_length_mm.unwrap() > 260.0);

        let outfits = store.list_outfits().await.unwrap();
        assert_eq!(outfits.len(), 1);
        assert_eq!(outfits[0].layers.len(), 3);
        assert_eq!(outfits[0].layers[0].z_index, 0);
        assert_eq!(outfits[0].layers[1].z_index, 1);
        assert_eq!(outfits[0].layers[2].z_index, 2);

        // Second call must be strictly idempotent without duplicating items or creating extra backups.
        let report_again = migrate_from_file(&store, &legacy_path).await.unwrap();
        assert!(!report_again.migrated);
        assert_eq!(store.list_items().await.unwrap().len(), 3);
    }

    #[tokio::test]
    async fn test_seed_demo_if_empty_and_missing_file_behavior() {
        let tmp = tempfile::tempdir().unwrap();
        let store = VaultCoordinator::open(&tmp.path().join("vault")).await.unwrap();

        let missing_report = migrate_from_file(&store, &tmp.path().join("nonexistent.json"))
            .await
            .unwrap();
        assert!(!missing_report.migrated);
        assert!(missing_report.backup_path.is_none());

        let seeded = seed_demo_if_empty(&store).await.unwrap();
        assert_eq!(seeded, 4);
        assert_eq!(store.list_items().await.unwrap().len(), 4);
        assert_eq!(store.list_sizes().await.unwrap().len(), 3);
        assert_eq!(store.list_outfits().await.unwrap().len(), 1);

        // Calling seed_demo_if_empty again on non-empty vault is a no-op returning 0.
        assert_eq!(seed_demo_if_empty(&store).await.unwrap(), 0);
    }
}
