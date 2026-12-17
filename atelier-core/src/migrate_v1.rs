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

    if !trimmed.starts_with('<') {
        if let Ok(root) = serde_json::from_str::<Value>(trimmed) {
            if is_v2_json_payload(&root) {
                return import_v2_json_root(store, root, backup_path).await;
            }
        }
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
    store.ensure_heritage_directory_seeded().await?;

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

#[derive(Debug, Deserialize)]
struct EmbeddedV2MediaBlob {
    blake3_hash: String,
    role: MediaRole,
    #[serde(default)]
    captured_at_ms: i64,
    data_base64: String,
}

#[derive(Debug, Deserialize)]
struct NativeV2BackupEnvelope {
    #[serde(default)]
    items: Vec<ItemRecord>,
    #[serde(default)]
    events: Vec<WardrobeEventRecord>,
    #[serde(default)]
    sizes: Vec<SizingProfile>,
    #[serde(default)]
    outfits: Vec<SpatialOutfit>,
    #[serde(default)]
    makers: Vec<MakerRecord>,
    #[serde(default)]
    mills: Vec<MaterialMillRecord>,
    #[serde(default)]
    dossiers: Vec<ItemSpatialDossier>,
    #[serde(default)]
    custom_lasts: Vec<LastGeometrySpec>,
    #[serde(default)]
    embedded_blobs: Vec<EmbeddedV2MediaBlob>,
}

fn is_v2_item_object(obj: &serde_json::Map<String, Value>) -> bool {
    (obj.get("material").is_some_and(Value::is_object)
        && obj.get("financials").is_some_and(Value::is_object))
        || obj.contains_key("size_label")
        || obj.contains_key("wear_count")
        || obj.contains_key("category_label")
}

fn is_v2_json_payload(root: &Value) -> bool {
    match root {
        Value::Object(map) => {
            if let Some(sv) = map.get("schema_version").and_then(Value::as_str) {
                if sv.starts_with("2.") || sv.starts_with("3.") {
                    return true;
                }
            }
            if map.contains_key("embedded_blobs")
                || map.contains_key("events")
                || map.contains_key("makers")
                || map.contains_key("mills")
                || map.contains_key("dossiers")
                || map.contains_key("custom_lasts")
            {
                return true;
            }
            if let Some(items) = map.get("items").and_then(Value::as_array) {
                if items
                    .iter()
                    .filter_map(Value::as_object)
                    .any(is_v2_item_object)
                {
                    return true;
                }
            }
            if let Some(outfits) = map.get("outfits").and_then(Value::as_array) {
                if outfits
                    .iter()
                    .filter_map(Value::as_object)
                    .any(|o| o.get("layers").is_some_and(Value::is_array))
                {
                    return true;
                }
            }
            if let Some(sizes) = map.get("sizes").and_then(Value::as_array) {
                if sizes.iter().filter_map(Value::as_object).any(|s| {
                    s.contains_key("chest_mm")
                        || s.contains_key("waist_mm")
                        || s.contains_key("foot_length_mm")
                        || s.contains_key("benchmark_last_id")
                }) {
                    return true;
                }
            }
            !map.contains_key("items") && is_v2_item_object(map)
        }
        Value::Array(arr) => arr
            .iter()
            .filter_map(Value::as_object)
            .any(is_v2_item_object),
        _ => false,
    }
}

async fn import_v2_json_root(
    store: &VaultCoordinator,
    root: Value,
    backup_path: Option<String>,
) -> Result<MigrationReport, AtelierError> {
    let mut envelope: NativeV2BackupEnvelope = match root {
        Value::Object(ref map)
            if map.contains_key("items")
                || map.contains_key("sizes")
                || map.contains_key("outfits")
                || map.contains_key("events")
                || map.contains_key("makers")
                || map.contains_key("mills")
                || map.contains_key("dossiers")
                || map.contains_key("custom_lasts")
                || map.contains_key("schema_version") =>
        {
            serde_json::from_value(root).map_err(|e| AtelierError::MigrationError {
                reason: format!("Failed parsing v2/v3 wardrobe backup envelope: {e}"),
            })?
        }
        Value::Array(_) => {
            let items: Vec<ItemRecord> =
                serde_json::from_value(root).map_err(|e| AtelierError::MigrationError {
                    reason: format!("Failed parsing v2 items array: {e}"),
                })?;
            NativeV2BackupEnvelope {
                items,
                events: Vec::new(),
                sizes: Vec::new(),
                outfits: Vec::new(),
                makers: Vec::new(),
                mills: Vec::new(),
                dossiers: Vec::new(),
                custom_lasts: Vec::new(),
                embedded_blobs: Vec::new(),
            }
        }
        Value::Object(_) => {
            let item: ItemRecord =
                serde_json::from_value(root).map_err(|e| AtelierError::MigrationError {
                    reason: format!("Failed parsing single v2 item record: {e}"),
                })?;
            NativeV2BackupEnvelope {
                items: vec![item],
                events: Vec::new(),
                sizes: Vec::new(),
                outfits: Vec::new(),
                makers: Vec::new(),
                mills: Vec::new(),
                dossiers: Vec::new(),
                custom_lasts: Vec::new(),
                embedded_blobs: Vec::new(),
            }
        }
        _ => {
            return Err(AtelierError::MigrationError {
                reason: "Unsupported v2 JSON root value".to_string(),
            });
        }
    };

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

    // 1. Decode & ingest embedded BLAKE3-verified blobs in parallel (originals first, then cutouts).
    let (cutout_blobs, primary_blobs): (Vec<&EmbeddedV2MediaBlob>, Vec<&EmbeddedV2MediaBlob>) =
        envelope
            .embedded_blobs
            .iter()
            .partition(|b| b.role == MediaRole::Cutout);

    let ingest_batch = |batch: &[&EmbeddedV2MediaBlob]| -> Result<u32, AtelierError> {
        batch
            .par_iter()
            .map(|blob| -> Result<u32, AtelierError> {
                let raw_bytes =
                    decode_v1_image_base64(&blob.data_base64).map_err(|reason| {
                        AtelierError::MigrationError {
                            reason: format!(
                                "Failed decoding embedded media blob {}: {reason}",
                                blob.blake3_hash
                            ),
                        }
                    })?;
                let ingested =
                    store
                        .blobs
                        .ingest_bytes(&raw_bytes, blob.role, blob.captured_at_ms)?;
                if !blob.blake3_hash.is_empty() && ingested.blake3_hash != blob.blake3_hash {
                    return Err(AtelierError::MigrationError {
                        reason: format!(
                            "BLAKE3 integrity mismatch on embedded blob: expected {}, computed {}",
                            blob.blake3_hash, ingested.blake3_hash
                        ),
                    });
                }
                Ok(1)
            })
            .try_reduce(|| 0u32, |a, b| Ok(a + b))
    };

    let mut blobs_extracted = ingest_batch(&primary_blobs)?;
    blobs_extracted += ingest_batch(&cutout_blobs)?;

    // 2. Relink each item's MediaAsset entries to this vault's active MediaBlobStore paths & cutouts.
    let had_embedded_blobs = !envelope.embedded_blobs.is_empty();
    let mut relinked_local_blobs: u32 = 0;
    for item in &mut envelope.items {
        for media in &mut item.media {
            if let Some(rehydrated) = store.blobs.rehydrate_asset_reference(media) {
                *media = rehydrated;
                relinked_local_blobs += 1;
            }
        }
    }
    if !had_embedded_blobs {
        blobs_extracted = relinked_local_blobs;
    }

    let mut expected_item_ids = pre_item_ids;
    for item in &envelope.items {
        expected_item_ids.insert(item.id.clone());
    }
    let mut expected_size_ids = pre_size_ids;
    for sz in &envelope.sizes {
        expected_size_ids.insert(sz.id.clone());
    }
    let mut expected_outfit_ids = pre_outfit_ids;
    for out in &envelope.outfits {
        expected_outfit_ids.insert(out.id.clone());
    }

    let items_migrated = envelope.items.len() as u32;
    let sizes_migrated = envelope.sizes.len() as u32;
    let outfits_migrated = envelope.outfits.len() as u32;

    store
        .bulk_upsert(
            envelope.items,
            envelope.events,
            envelope.sizes,
            envelope.outfits,
        )
        .await?;
    store
        .bulk_upsert_v3_entities(
            envelope.makers,
            envelope.mills,
            envelope.dossiers,
            envelope.custom_lasts,
        )
        .await?;
    store.ensure_heritage_directory_seeded().await?;

    let stored_items = store.list_items().await?;
    let stored_sizes = store.list_sizes().await?;
    let stored_outfits = store.list_outfits().await?;

    if stored_items.len() != expected_item_ids.len() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Item count parity mismatch after v2 backup import: expected {}, found {}",
                expected_item_ids.len(),
                stored_items.len()
            ),
        });
    }
    if stored_sizes.len() != expected_size_ids.len() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Sizing profile count parity mismatch after v2 backup import: expected {}, found {}",
                expected_size_ids.len(),
                stored_sizes.len()
            ),
        });
    }
    if stored_outfits.len() != expected_outfit_ids.len() {
        return Err(AtelierError::MigrationError {
            reason: format!(
                "Outfit count parity mismatch after v2 backup import: expected {}, found {}",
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
    let trimmed = raw.trim();
    if trimmed.starts_with('<') {
        return parse_v1_html_or_js_dashboard(trimmed);
    }

    match serde_json::from_str::<Value>(trimmed) {
        Ok(root) => parse_v1_json_root(root),
        Err(json_err) => {
            if trimmed.contains("DEFAULT_ITEMS") {
                parse_v1_html_or_js_dashboard(trimmed)
            } else {
                Err(AtelierError::MigrationError {
                    reason: format!("Invalid v1 JSON syntax: {json_err}"),
                })
            }
        }
    }
}

fn parse_v1_json_root(root: Value) -> Result<LegacyV1Envelope, AtelierError> {
    match root {
        Value::Object(ref map)
            if map.contains_key("items")
                || map.contains_key("sizes")
                || map.contains_key("outfits") =>
        {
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

/// Deterministically extracts `DEFAULT_ITEMS` (required) and optional `DEFAULT_SIZES`,
/// `DEFAULT_OUTFITS`, and `TODAY_LABEL` from a standalone Wardrobe Atelier `.html` dashboard
/// or JavaScript source snippet in O(N) single-pass byte scanning.
fn parse_v1_html_or_js_dashboard(src: &str) -> Result<LegacyV1Envelope, AtelierError> {
    let scripts = extract_html_script_bodies(src);
    if scripts.is_empty() {
        return Err(AtelierError::MigrationError {
            reason: "HTML document does not contain a Wardrobe Atelier DEFAULT_ITEMS payload"
                .to_string(),
        });
    }

    let mut default_items_val: Option<Vec<Value>> = None;
    let mut default_sizes_val: Option<Vec<Value>> = None;
    let mut default_outfits_val: Option<Vec<Value>> = None;
    let mut today_label: Option<String> = None;

    for js in scripts {
        scan_js_script_for_atelier_payloads(
            js,
            &mut default_items_val,
            &mut default_sizes_val,
            &mut default_outfits_val,
            &mut today_label,
        )?;
    }

    let Some(items_arr) = default_items_val else {
        return Err(AtelierError::MigrationError {
            reason: "Document does not contain a Wardrobe Atelier DEFAULT_ITEMS array payload"
                .to_string(),
        });
    };

    let items: Vec<LegacyV1Item> =
        serde_json::from_value(Value::Array(items_arr)).map_err(|e| {
            AtelierError::MigrationError {
                reason: format!("Failed decoding DEFAULT_ITEMS from HTML dashboard: {e}"),
            }
        })?;

    let sizes: Vec<LegacyV1Size> = match default_sizes_val {
        Some(arr) => {
            serde_json::from_value(Value::Array(arr)).map_err(|e| AtelierError::MigrationError {
                reason: format!("Failed decoding DEFAULT_SIZES from HTML dashboard: {e}"),
            })?
        }
        None => Vec::new(),
    };

    let outfits: Vec<LegacyV1Outfit> = match default_outfits_val {
        Some(arr) => {
            serde_json::from_value(Value::Array(arr)).map_err(|e| AtelierError::MigrationError {
                reason: format!("Failed decoding DEFAULT_OUTFITS from HTML dashboard: {e}"),
            })?
        }
        None => Vec::new(),
    };

    Ok(LegacyV1Envelope {
        updated_at: today_label,
        items,
        sizes,
        outfits,
    })
}

fn starts_with_ascii_icase(bytes: &[u8], prefix_lower: &[u8]) -> bool {
    bytes.len() >= prefix_lower.len()
        && bytes[..prefix_lower.len()]
            .iter()
            .zip(prefix_lower.iter())
            .all(|(&b, &p)| b.to_ascii_lowercase() == p)
}

fn extract_html_script_bodies(src: &str) -> Vec<&str> {
    let bytes = src.as_bytes();
    if !src.trim_start().starts_with('<') {
        return vec![src];
    }

    let mut bodies = Vec::new();
    let mut i = 0usize;
    while i < bytes.len() {
        // Skip HTML comments `<!-- ... -->` so commented-out `<script>` tags are ignored.
        if bytes[i..].starts_with(b"<!--") {
            i += 4;
            while i + 3 <= bytes.len() && &bytes[i..i + 3] != b"-->" {
                i += 1;
            }
            i = (i + 3).min(bytes.len());
            continue;
        }

        if bytes[i] == b'<' && starts_with_ascii_icase(&bytes[i..], b"<script") {
            let after_tag_name = i + 7;
            let valid_boundary = after_tag_name == bytes.len()
                || matches!(
                    bytes[after_tag_name],
                    b'>' | b'/' | b' ' | b'\t' | b'\n' | b'\r' | b'\x0C'
                );
            if valid_boundary {
                // Scan past attributes of `<script ...>` to its closing `>`.
                let mut p = after_tag_name;
                let mut attr_quote: Option<u8> = None;
                while p < bytes.len() {
                    let b = bytes[p];
                    if let Some(q) = attr_quote {
                        if b == q {
                            attr_quote = None;
                        }
                    } else if b == b'"' || b == b'\'' {
                        attr_quote = Some(b);
                    } else if b == b'>' {
                        break;
                    }
                    p += 1;
                }
                if p >= bytes.len() {
                    break;
                }

                // Check for self-closing `<script ... />`.
                let mut back = p;
                while back > after_tag_name && bytes[back - 1].is_ascii_whitespace() {
                    back -= 1;
                }
                if back > after_tag_name && bytes[back - 1] == b'/' {
                    i = p + 1;
                    continue;
                }

                let body_start = p + 1;
                let mut close_pos = body_start;
                let mut found_close = None;
                while close_pos < bytes.len() {
                    if bytes[close_pos] == b'<'
                        && starts_with_ascii_icase(&bytes[close_pos..], b"</script")
                    {
                        let end_name = close_pos + 8;
                        if end_name == bytes.len()
                            || matches!(
                                bytes[end_name],
                                b'>' | b' ' | b'\t' | b'\n' | b'\r' | b'\x0C'
                            )
                        {
                            found_close = Some(close_pos);
                            break;
                        }
                    }
                    close_pos += 1;
                }

                if let Some(body_end) = found_close {
                    bodies.push(&src[body_start..body_end]);
                    let mut end_gt = body_end + 8;
                    while end_gt < bytes.len() && bytes[end_gt] != b'>' {
                        end_gt += 1;
                    }
                    i = (end_gt + 1).min(bytes.len());
                    continue;
                } else {
                    bodies.push(&src[body_start..]);
                    break;
                }
            }
        }
        i += 1;
    }

    bodies
}

fn is_js_ident_start_byte(b: u8) -> bool {
    b.is_ascii_alphabetic() || b == b'_' || b == b'$'
}

fn is_js_ident_continue_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_' || b == b'$'
}

fn utf8_char_width(first_byte: u8) -> usize {
    if first_byte < 0x80 {
        1
    } else if (first_byte & 0xE0) == 0xC0 {
        2
    } else if (first_byte & 0xF0) == 0xE0 {
        3
    } else {
        4
    }
}

fn skip_js_ws_and_comments(bytes: &[u8], mut i: usize) -> Result<usize, String> {
    while i < bytes.len() {
        let b = bytes[i];
        if b.is_ascii_whitespace() {
            i += 1;
            continue;
        }
        // UTF-8 BOM `\u{FEFF}` or NBSP `\u{00A0}`
        if bytes[i..].starts_with(&[0xEF, 0xBB, 0xBF]) {
            i += 3;
            continue;
        }
        if bytes[i..].starts_with(&[0xC2, 0xA0]) {
            i += 2;
            continue;
        }
        if bytes[i..].starts_with(b"//") {
            i += 2;
            while i < bytes.len() && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if bytes[i..].starts_with(b"/*") {
            i += 2;
            let mut closed = false;
            while i + 2 <= bytes.len() {
                if &bytes[i..i + 2] == b"*/" {
                    i += 2;
                    closed = true;
                    break;
                }
                i += 1;
            }
            if !closed {
                return Err("Unterminated JavaScript block comment `/* ... */`".to_string());
            }
            continue;
        }
        break;
    }
    Ok(i)
}

fn skip_js_string_or_template(bytes: &[u8], start_quote_pos: usize) -> usize {
    let quote = bytes[start_quote_pos];
    let mut i = start_quote_pos + 1;
    while i < bytes.len() {
        let b = bytes[i];
        if b == b'\\' {
            i += 1;
            if i < bytes.len() {
                i += utf8_char_width(bytes[i]);
            }
            continue;
        }
        if b == quote {
            return i + 1;
        }
        i += 1;
    }
    bytes.len()
}

fn skip_js_regex_literal(bytes: &[u8], slash_pos: usize) -> usize {
    let mut i = slash_pos + 1;
    let mut in_char_class = false;
    while i < bytes.len() {
        let b = bytes[i];
        if b == b'\\' {
            i += 1;
            if i < bytes.len() {
                i += utf8_char_width(bytes[i]);
            }
            continue;
        }
        if b == b'\n' || b == b'\r' {
            return i;
        }
        if b == b'[' {
            in_char_class = true;
        } else if b == b']' {
            in_char_class = false;
        } else if b == b'/' && !in_char_class {
            i += 1;
            while i < bytes.len() && bytes[i].is_ascii_alphabetic() {
                i += 1;
            }
            return i;
        }
        i += 1;
    }
    bytes.len()
}

fn scan_js_script_for_atelier_payloads(
    js: &str,
    default_items: &mut Option<Vec<Value>>,
    default_sizes: &mut Option<Vec<Value>>,
    default_outfits: &mut Option<Vec<Value>>,
    today_label: &mut Option<String>,
) -> Result<(), AtelierError> {
    // Quick O(N) substring pre-filter so tiny unrelated `<script>` blocks skip immediately.
    if !js.contains("DEFAULT_ITEMS")
        && !js.contains("DEFAULT_SIZES")
        && !js.contains("DEFAULT_OUTFITS")
    {
        return Ok(());
    }

    let bytes = js.as_bytes();
    let mut i = 0usize;
    let mut can_divide = false;

    while i < bytes.len() {
        i = skip_js_ws_and_comments(bytes, i)
            .map_err(|reason| AtelierError::MigrationError { reason })?;
        if i >= bytes.len() {
            break;
        }

        let b = bytes[i];
        if b == b'\'' || b == b'"' || b == b'`' {
            i = skip_js_string_or_template(bytes, i);
            can_divide = true;
            continue;
        }

        if b == b'/' {
            if can_divide {
                i += 1;
                can_divide = false;
            } else {
                i = skip_js_regex_literal(bytes, i);
                can_divide = true;
            }
            continue;
        }

        if is_js_ident_start_byte(b) {
            let start = i;
            i += 1;
            while i < bytes.len() && is_js_ident_continue_byte(bytes[i]) {
                i += 1;
            }
            let ident = &js[start..i];

            if matches!(
                ident,
                "DEFAULT_ITEMS" | "DEFAULT_SIZES" | "DEFAULT_OUTFITS" | "TODAY_LABEL"
            ) {
                let after_ident = skip_js_ws_and_comments(bytes, i)
                    .map_err(|reason| AtelierError::MigrationError { reason })?;
                if after_ident < bytes.len()
                    && bytes[after_ident] == b'='
                    && bytes.get(after_ident + 1) != Some(&b'=')
                    && bytes.get(after_ident + 1) != Some(&b'>')
                {
                    let rhs_pos = skip_js_ws_and_comments(bytes, after_ident + 1)
                        .map_err(|reason| AtelierError::MigrationError { reason })?;
                    if ident == "TODAY_LABEL" {
                        if today_label.is_none()
                            && rhs_pos < bytes.len()
                            && matches!(bytes[rhs_pos], b'\'' | b'"' | b'`')
                        {
                            let mut parser = JsLiteralParser::new(js, rhs_pos);
                            if let Ok(s) = parser.parse_string() {
                                if !s.trim().is_empty() {
                                    *today_label = Some(s);
                                }
                                i = parser.pos;
                                can_divide = true;
                                continue;
                            }
                        }
                    } else if rhs_pos < bytes.len() && bytes[rhs_pos] == b'[' {
                        let mut parser = JsLiteralParser::new(js, rhs_pos);
                        let arr = parser.parse_array().map_err(|reason| {
                            AtelierError::MigrationError {
                                reason: format!("Failed parsing {ident} JS array literal: {reason}"),
                            }
                        })?;
                        match ident {
                            "DEFAULT_ITEMS" if default_items.is_none() => {
                                *default_items = Some(arr);
                            }
                            "DEFAULT_SIZES" if default_sizes.is_none() => {
                                *default_sizes = Some(arr);
                            }
                            "DEFAULT_OUTFITS" if default_outfits.is_none() => {
                                *default_outfits = Some(arr);
                            }
                            _ => {}
                        }
                        i = parser.pos;
                        can_divide = true;
                        continue;
                    }
                }
            }

            can_divide = !matches!(
                ident,
                "return"
                    | "throw"
                    | "case"
                    | "delete"
                    | "void"
                    | "typeof"
                    | "instanceof"
                    | "in"
                    | "of"
                    | "new"
                    | "yield"
                    | "await"
                    | "else"
            );
            continue;
        }

        if b.is_ascii_digit() {
            i += 1;
            while i < bytes.len()
                && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_' || bytes[i] == b'.')
            {
                i += 1;
            }
            can_divide = true;
            continue;
        }

        if b == b')' || b == b']' {
            i += 1;
            can_divide = true;
            continue;
        }

        i += utf8_char_width(b);
        can_divide = false;
    }

    Ok(())
}

/// O(N) single-pass JavaScript object/array literal parser converting JS data literals
/// (unquoted identifier keys, single/double/template strings with `\'` and JS escape sequences,
/// `//` & `/* ... */` comments, trailing commas, `undefined` / `void 0`) directly into `serde_json::Value`.
struct JsLiteralParser<'a> {
    src: &'a str,
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> JsLiteralParser<'a> {
    fn new(src: &'a str, pos: usize) -> Self {
        Self {
            src,
            bytes: src.as_bytes(),
            pos,
        }
    }

    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }

    fn skip_ws(&mut self) -> Result<(), String> {
        self.pos = skip_js_ws_and_comments(self.bytes, self.pos)?;
        Ok(())
    }

    fn parse_value(&mut self) -> Result<Value, String> {
        self.skip_ws()?;
        let Some(b) = self.peek() else {
            return Err("Unexpected end of input while parsing JS value".to_string());
        };

        match b {
            b'{' => Ok(Value::Object(self.parse_object()?)),
            b'[' => Ok(Value::Array(self.parse_array()?)),
            b'\'' | b'"' | b'`' => Ok(Value::String(self.parse_string()?)),
            b'-' | b'+' | b'.' | b'0'..=b'9' => self.parse_number(),
            b'!' => {
                self.pos += 1;
                let inner = self.parse_value()?;
                let truthy = match inner {
                    Value::Bool(v) => v,
                    Value::Null => false,
                    Value::Number(n) => n.as_f64().map(|v| v != 0.0).unwrap_or(false),
                    Value::String(s) => !s.is_empty(),
                    Value::Array(_) | Value::Object(_) => true,
                };
                Ok(Value::Bool(!truthy))
            }
            _ if is_js_ident_start_byte(b) || b >= 0x80 => {
                let ident = self.parse_identifier()?;
                match ident.as_str() {
                    "true" => Ok(Value::Bool(true)),
                    "false" => Ok(Value::Bool(false)),
                    "null" | "undefined" | "NaN" | "Infinity" => Ok(Value::Null),
                    "void" => {
                        let _ = self.parse_value()?;
                        Ok(Value::Null)
                    }
                    other => Err(format!(
                        "Unsupported unquoted JS identifier value `{other}` at byte {}",
                        self.pos
                    )),
                }
            }
            _ => Err(format!(
                "Unexpected byte `{}` (0x{b:02X}) at offset {}",
                b as char, self.pos
            )),
        }
    }

    fn parse_array(&mut self) -> Result<Vec<Value>, String> {
        self.skip_ws()?;
        if self.peek() != Some(b'[') {
            return Err(format!("Expected `[` at byte {}", self.pos));
        }
        self.pos += 1;

        let mut items = Vec::new();
        loop {
            self.skip_ws()?;
            if self.peek() == Some(b']') {
                self.pos += 1;
                return Ok(items);
            }
            // Handle sparse array elision `[,]` as `null`.
            if self.peek() == Some(b',') {
                items.push(Value::Null);
                self.pos += 1;
                continue;
            }

            let val = self.parse_value()?;
            items.push(val);

            self.skip_ws()?;
            match self.peek() {
                Some(b',') => {
                    self.pos += 1;
                }
                Some(b']') => {
                    self.pos += 1;
                    return Ok(items);
                }
                other => {
                    return Err(format!(
                        "Expected `,` or `]` in JS array at byte {}, found {:?}",
                        self.pos,
                        other.map(|c| c as char)
                    ));
                }
            }
        }
    }

    fn parse_object(&mut self) -> Result<serde_json::Map<String, Value>, String> {
        self.skip_ws()?;
        if self.peek() != Some(b'{') {
            return Err(format!("Expected `{{` at byte {}", self.pos));
        }
        self.pos += 1;

        let mut map = serde_json::Map::new();
        loop {
            self.skip_ws()?;
            if self.peek() == Some(b'}') {
                self.pos += 1;
                return Ok(map);
            }

            let Some(b) = self.peek() else {
                return Err("Unterminated JS object literal".to_string());
            };
            let key = match b {
                b'\'' | b'"' | b'`' => self.parse_string()?,
                b'0'..=b'9' => {
                    let start = self.pos;
                    while self.pos < self.bytes.len()
                        && (self.bytes[self.pos].is_ascii_alphanumeric()
                            || self.bytes[self.pos] == b'_')
                    {
                        self.pos += 1;
                    }
                    self.src[start..self.pos].to_string()
                }
                _ if is_js_ident_start_byte(b) || b >= 0x80 => self.parse_identifier()?,
                _ => {
                    return Err(format!(
                        "Expected object property key at byte {}, found `{}`",
                        self.pos, b as char
                    ));
                }
            };

            self.skip_ws()?;
            if self.peek() != Some(b':') {
                return Err(format!(
                    "Expected `:` after object key `{key}` at byte {}",
                    self.pos
                ));
            }
            self.pos += 1;

            let val = self.parse_value()?;
            map.insert(key, val);

            self.skip_ws()?;
            match self.peek() {
                Some(b',') => {
                    self.pos += 1;
                }
                Some(b'}') => {
                    self.pos += 1;
                    return Ok(map);
                }
                other => {
                    return Err(format!(
                        "Expected `,` or `}}` in JS object at byte {}, found {:?}",
                        self.pos,
                        other.map(|c| c as char)
                    ));
                }
            }
        }
    }

    fn parse_identifier(&mut self) -> Result<String, String> {
        let start = self.pos;
        if self.pos < self.bytes.len() && self.bytes[self.pos] < 0x80 {
            if !is_js_ident_start_byte(self.bytes[self.pos]) {
                return Err(format!("Invalid identifier start at byte {}", self.pos));
            }
            self.pos += 1;
            while self.pos < self.bytes.len() && is_js_ident_continue_byte(self.bytes[self.pos]) {
                self.pos += 1;
            }
            // If followed by non-ASCII Unicode identifier continuation chars, consume them cleanly.
            while self.pos < self.bytes.len() && self.bytes[self.pos] >= 0x80 {
                let Some(ch) = self.src[self.pos..].chars().next() else {
                    break;
                };
                if ch.is_alphanumeric() || ch == '_' {
                    self.pos += ch.len_utf8();
                } else {
                    break;
                }
            }
        } else {
            for ch in self.src[self.pos..].chars() {
                if ch.is_alphanumeric() || ch == '_' || ch == '$' {
                    self.pos += ch.len_utf8();
                } else {
                    break;
                }
            }
        }

        if self.pos == start {
            return Err(format!("Empty identifier at byte {}", self.pos));
        }
        Ok(self.src[start..self.pos].to_string())
    }

    fn parse_string(&mut self) -> Result<String, String> {
        let Some(quote) = self.peek() else {
            return Err("Expected string literal opening quote".to_string());
        };
        self.pos += 1;
        let start = self.pos;

        // Fast O(N) unescaped scan — handles multi-megabyte base64 data URIs in a single slice copy!
        while self.pos < self.bytes.len() {
            let b = self.bytes[self.pos];
            if b == quote {
                let s = self.src[start..self.pos].to_string();
                self.pos += 1;
                return Ok(s);
            }
            if b == b'\\' {
                break;
            }
            self.pos += 1;
        }

        if self.pos >= self.bytes.len() {
            return Err("Unterminated JS string literal".to_string());
        }

        // Slow path: string contains at least one backslash escape sequence.
        let mut out = String::from(&self.src[start..self.pos]);
        while self.pos < self.bytes.len() {
            let b = self.bytes[self.pos];
            if b == quote {
                self.pos += 1;
                return Ok(out);
            }
            if b == b'\\' {
                self.pos += 1;
                if self.pos >= self.bytes.len() {
                    return Err("Unterminated escape sequence at end of JS string".to_string());
                }
                let esc = self.bytes[self.pos];
                self.pos += 1;
                match esc {
                    b'\'' => out.push('\''),
                    b'"' => out.push('"'),
                    b'`' => out.push('`'),
                    b'\\' => out.push('\\'),
                    b'/' => out.push('/'),
                    b'n' => out.push('\n'),
                    b'r' => out.push('\r'),
                    b't' => out.push('\t'),
                    b'b' => out.push('\u{0008}'),
                    b'f' => out.push('\u{000C}'),
                    b'v' => out.push('\u{000B}'),
                    b'0' => out.push('\0'),
                    b'\n' => {
                        // Line continuation `\\\n`
                    }
                    b'\r' => {
                        if self.peek() == Some(b'\n') {
                            self.pos += 1;
                        }
                    }
                    b'x' => {
                        let code = self.read_fixed_hex(2)?;
                        if let Some(ch) = char::from_u32(code) {
                            out.push(ch);
                        }
                    }
                    b'u' => {
                        let ch = self.read_unicode_escape()?;
                        out.push(ch);
                    }
                    other => {
                        if other < 0x80 {
                            out.push(other as char);
                        } else {
                            // Step back 1 byte so we decode the full UTF-8 scalar cleanly.
                            self.pos -= 1;
                            if let Some(ch) = self.src[self.pos..].chars().next() {
                                out.push(ch);
                                self.pos += ch.len_utf8();
                            }
                        }
                    }
                }
            } else {
                let chunk_start = self.pos;
                while self.pos < self.bytes.len()
                    && self.bytes[self.pos] != quote
                    && self.bytes[self.pos] != b'\\'
                {
                    self.pos += 1;
                }
                out.push_str(&self.src[chunk_start..self.pos]);
            }
        }

        Err("Unterminated JS string literal".to_string())
    }

    fn read_fixed_hex(&mut self, digits: usize) -> Result<u32, String> {
        if self.pos + digits > self.bytes.len() {
            return Err("Truncated hex escape in JS string".to_string());
        }
        let hex_slice = &self.src[self.pos..self.pos + digits];
        let val = u32::from_str_radix(hex_slice, 16)
            .map_err(|_| format!("Invalid hex escape `{hex_slice}` in JS string"))?;
        self.pos += digits;
        Ok(val)
    }

    fn read_unicode_escape(&mut self) -> Result<char, String> {
        if self.peek() == Some(b'{') {
            self.pos += 1;
            let start = self.pos;
            while self.pos < self.bytes.len() && self.bytes[self.pos] != b'}' {
                self.pos += 1;
            }
            if self.pos >= self.bytes.len() || self.pos == start {
                return Err("Invalid braced Unicode escape `\\u{...}` in JS string".to_string());
            }
            let hex_slice = &self.src[start..self.pos];
            self.pos += 1; // consume `}`
            let code = u32::from_str_radix(hex_slice, 16)
                .map_err(|_| format!("Invalid Unicode hex `{hex_slice}`"))?;
            return char::from_u32(code)
                .ok_or_else(|| format!("Unicode scalar out of range: 0x{code:X}"));
        }

        let hi = self.read_fixed_hex(4)?;
        if (0xD800..=0xDBFF).contains(&hi) {
            if self.bytes[self.pos..].starts_with(b"\\u")
                && self.bytes.get(self.pos + 2) != Some(&b'{')
            {
                let saved = self.pos;
                self.pos += 2;
                if let Ok(lo) = self.read_fixed_hex(4) {
                    if (0xDC00..=0xDFFF).contains(&lo) {
                        let combined = 0x10000 + (((hi - 0xD800) << 10) | (lo - 0xDC00));
                        if let Some(ch) = char::from_u32(combined) {
                            return Ok(ch);
                        }
                    }
                }
                self.pos = saved;
            }
            return Ok('\u{FFFD}');
        }
        char::from_u32(hi).ok_or_else(|| format!("Invalid UTF-16 scalar 0x{hi:04X}"))
    }

    fn parse_number(&mut self) -> Result<Value, String> {
        let mut is_neg = false;
        if self.peek() == Some(b'-') {
            is_neg = true;
            self.pos += 1;
        } else if self.peek() == Some(b'+') {
            self.pos += 1;
        }
        self.skip_ws()?;

        // Support `Infinity` after `-` / `+` as JSON `null`.
        if self.bytes[self.pos..].starts_with(b"Infinity") {
            self.pos += 8;
            return Ok(Value::Null);
        }

        // Support hex integer literals `0x...` / `0X...`.
        if self.bytes[self.pos..].starts_with(b"0x") || self.bytes[self.pos..].starts_with(b"0X") {
            self.pos += 2;
            let start = self.pos;
            while self.pos < self.bytes.len()
                && (self.bytes[self.pos].is_ascii_hexdigit() || self.bytes[self.pos] == b'_')
            {
                self.pos += 1;
            }
            let cleaned: String = self.src[start..self.pos]
                .chars()
                .filter(|&c| c != '_')
                .collect();
            let val = i64::from_str_radix(&cleaned, 16)
                .map_err(|e| format!("Invalid hex number `0x{cleaned}`: {e}"))?;
            let signed = if is_neg { -val } else { val };
            return Ok(Value::Number(serde_json::Number::from(signed)));
        }

        let mut buf = String::with_capacity(24);
        if is_neg {
            buf.push('-');
        }

        let mut has_digits = false;
        let mut has_dot = false;
        let mut has_exp = false;

        if self.peek() == Some(b'.') {
            buf.push('0');
        }

        while matches!(self.peek(), Some(b'0'..=b'9' | b'_')) {
            let b = self.bytes[self.pos];
            if b != b'_' {
                buf.push(b as char);
                has_digits = true;
            }
            self.pos += 1;
        }

        if self.peek() == Some(b'.') {
            has_dot = true;
            buf.push('.');
            self.pos += 1;
            let mut frac_digits = false;
            while self.pos < self.bytes.len()
                && (self.bytes[self.pos].is_ascii_digit() || self.bytes[self.pos] == b'_')
            {
                let b = self.bytes[self.pos];
                if b != b'_' {
                    buf.push(b as char);
                    has_digits = true;
                    frac_digits = true;
                }
                self.pos += 1;
            }
            if !frac_digits {
                buf.push('0');
            }
        }

        if matches!(self.peek(), Some(b'e' | b'E')) {
            has_exp = true;
            buf.push('e');
            self.pos += 1;
            if matches!(self.peek(), Some(b'+' | b'-')) {
                buf.push(self.bytes[self.pos] as char);
                self.pos += 1;
            }
            let mut exp_digits = false;
            while self.pos < self.bytes.len()
                && (self.bytes[self.pos].is_ascii_digit() || self.bytes[self.pos] == b'_')
            {
                let b = self.bytes[self.pos];
                if b != b'_' {
                    buf.push(b as char);
                    exp_digits = true;
                }
                self.pos += 1;
            }
            if !exp_digits {
                return Err(format!("Malformed exponent in JS number `{buf}`"));
            }
        }

        if !has_digits {
            return Err(format!("Expected numeric literal at byte {}", self.pos));
        }

        if !has_dot && !has_exp {
            if let Ok(i) = buf.parse::<i64>() {
                return Ok(Value::Number(serde_json::Number::from(i)));
            }
            if let Ok(u) = buf.parse::<u64>() {
                return Ok(Value::Number(serde_json::Number::from(u)));
            }
        }

        let f = buf
            .parse::<f64>()
            .map_err(|e| format!("Invalid JS float `{buf}`: {e}"))?;
        Ok(serde_json::Number::from_f64(f)
            .map(Value::Number)
            .unwrap_or(Value::Null))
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
        || status == GarmentStatus::Commissioned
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

    #[tokio::test]
    async fn test_standalone_html_dashboard_lossless_migration() {
        let tmp = tempfile::tempdir().unwrap();
        let store = VaultCoordinator::open(&tmp.path().join("vault")).await.unwrap();

        let (raw_png, data_uri) = make_base64_data_uri_png();
        let expected_blob_hash = blake3::hash(&raw_png).to_hex().to_string();

        let synthetic_html = format!(
            r#"<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Wardrobe Atelier — Maker's Synthetic Archive</title>
  <script src="https://cdn.example.invalid/chart.umd.min.js"></script>
  <style>
    body {{ font-family: 'Georgia', serif; }}
  </style>
</head>
<body>
  <h1>Maker's Wardrobe &amp; Footwear</h1>
  <!-- <script>const DEFAULT_ITEMS = [{{ id: 'commented-out' }}];</script> -->
  <script>
    (function () {{
      const STORAGE_KEY = 'wardrobe_atelier_v1';
      const TODAY_LABEL = 'Dec 8, 2026';
      const escAttr = (s) => String(s).replace(/'/g, '&#39;');

      /* Primary synthetic inventory payload with unquoted keys,
         escaped apostrophes, comments, and trailing commas */
      const DEFAULT_ITEMS = [
        {{
          id: 'synth-derby-01',
          name: 'Maker\'s Benchmark Country Derby',
          brand: 'Synthetic Heritage Shoemakers',
          category: 'Footwear',
          size: '9.5 D',
          color: 'Chestnut Grain',
          swatchHex: '#5C3822',
          status: 'In Transit',
          season: 'Fall / Winter',
          price: 380.0,
          retailPrice: 450.0,
          shippingCost: 22.5,
          dutyUsd: 14.0,
          currency: 'USD',
          wears: 2,
          lastWorn: 'Dec 8, 2026',
          favorite: true,
          orderRef: 'SYNTH-ORD-701',
          orderDate: '2026-12-01',
          carrier: 'SampleParcel',
          tracking: 'SYNTH-TRK-9001',
          notes: ' Maker\'s storm welt with cedar trees & "ridgeway" sole. ',
          careChecks: ['shoe-trees', 'condition-leather',], // trailing comma
          image: '{data_uri}',
        }},
        {{
          id: 'synth-oxford-02',
          name: "Selvedge Cloth Button-Down",
          brand: 'Atelier Sample Shirtmakers',
          category: 'Shirts',
          size: '15.5 / 34',
          color: 'Classic Navy',
          status: 'Owned',
          season: 'All-Season',
          price: 140,
          currency: 'USD',
          wears: 4,
          lastWorn: null,
          favorite: false,
          orderRef: '',
          tracking: undefined,
          notes: "Unlined collar roll; tailor's chalk mark cleared.",
          careChecks: ['collar-check'],
          image: null,
        }},
      ];

      const DEFAULT_SIZES = [
        {{
          id: 'synth-sz-trouser',
          label: 'Tailored Trousers',
          value: '34W \xD7 31L',
          note: 'Maker\'s high-rise block',
        }},
        {{
          id: 'synth-sz-footwear',
          label: 'Welted Footwear',
          value: 'US 9.5 D / UK 8.5 E',
          note: 'Standard medium width',
        }},
      ];

      const DEFAULT_OUTFITS = [
        {{
          id: 'synth-outfit-1',
          name: 'Maker\'s Autumn Pairing',
          topId: 'synth-oxford-02',
          bottomId: null,
          shoesId: 'synth-derby-01',
        }},
      ];

      const lookup = (id) => DEFAULT_ITEMS.find((d) => d.id === id);
      window.__atelierLookup = [lookup, escAttr, STORAGE_KEY];
    }})();
  </script>
</body>
</html>"#
        );

        let html_path = tmp.path().join("wardrobe_dashboard_synthetic.html");
        std::fs::write(&html_path, synthetic_html.as_bytes()).unwrap();

        let report = migrate_from_file(&store, &html_path)
            .await
            .expect("migrate standalone HTML dashboard");
        assert!(report.migrated);
        assert_eq!(report.items_migrated, 2);
        assert_eq!(report.sizes_migrated, 2);
        assert_eq!(report.outfits_migrated, 1);
        assert_eq!(report.blobs_extracted, 1);

        let derby = store.get_item("synth-derby-01").await.unwrap();
        assert_eq!(derby.name, "Maker's Benchmark Country Derby");
        assert_eq!(derby.status, GarmentStatus::InTransit);
        assert_eq!(derby.shipment.order_ref, "SYNTH-ORD-701");
        assert_eq!(derby.shipment.tracking, "SYNTH-TRK-9001");
        assert_eq!(
            derby.care.completed_task_ids,
            vec!["shoe-trees".to_string(), "condition-leather".to_string()]
        );
        assert_eq!(derby.financials.price_minor, Some(38_000));
        assert_eq!(derby.financials.shipping_minor, Some(2_250));
        assert_eq!(derby.financials.duty_usd_minor, Some(1_400));
        assert_eq!(derby.financials.computed_landed_minor, Some(41_650));
        assert!(derby.notes.contains("Maker's storm welt"));
        assert!(derby.notes.contains("\"ridgeway\""));
        assert_eq!(derby.media.len(), 1);
        assert_eq!(derby.media[0].blake3_hash, expected_blob_hash);
        assert!(store
            .resolve_blob_path(&expected_blob_hash, 256)
            .unwrap()
            .is_file());

        let shirt = store.get_item("synth-oxford-02").await.unwrap();
        assert_eq!(shirt.name, "Selvedge Cloth Button-Down");
        assert_eq!(shirt.wear_count, 4);
        assert!(shirt.media.is_empty());

        let sizes = store.list_sizes().await.unwrap();
        assert_eq!(sizes.len(), 2);
        let tr = sizes.iter().find(|s| s.id == "synth-sz-trouser").unwrap();
        assert_eq!(tr.value, "34W × 31L");
        assert_eq!(tr.note, "Maker's high-rise block");
        assert!((tr.waist_mm.unwrap() - 863.6).abs() < 0.2);
        assert!((tr.inseam_mm.unwrap() - 787.4).abs() < 0.2);

        let outfits = store.list_outfits().await.unwrap();
        assert_eq!(outfits.len(), 1);
        assert_eq!(outfits[0].name, "Maker's Autumn Pairing");
        assert_eq!(outfits[0].layers.len(), 2);
    }

    #[tokio::test]
    async fn test_non_atelier_html_document_rejected_cleanly() {
        let tmp = tempfile::tempdir().unwrap();
        let store = VaultCoordinator::open(&tmp.path().join("vault")).await.unwrap();

        let plain_html = "<!DOCTYPE html><html><body><h1>Random Bookmark Page</h1></body></html>";
        let err1 = migrate_from_json_str(&store, plain_html)
            .await
            .expect_err("non-atelier HTML without script must error");
        assert!(matches!(err1, AtelierError::MigrationError { .. }));

        let unrelated_js_html = r#"<!DOCTYPE html>
<html><body><script>
  const OTHER_APP_STATE = [{ id: '1', name: 'Not Wardrobe Atelier' }];
</script></body></html>"#;
        let err2 = migrate_from_json_str(&store, unrelated_js_html)
            .await
            .expect_err("non-atelier HTML without DEFAULT_ITEMS must error");
        assert!(matches!(err2, AtelierError::MigrationError { .. }));
        assert!(store.list_items().await.unwrap().is_empty());
    }

    #[tokio::test]
    #[ignore = "Manual local verification hook via ATELIER_VERIFY_HTML_PATH"]
    async fn test_env_html_dashboard_full_ingest_verification() {
        let Ok(path_str) = std::env::var("ATELIER_VERIFY_HTML_PATH") else {
            return;
        };
        let src_path = PathBuf::from(path_str);
        let tmp = tempfile::tempdir().unwrap();
        let staged_input = tmp.path().join("dashboard_input.html");
        std::fs::copy(&src_path, &staged_input).expect("stage input HTML in tempdir");

        let vault_root = tmp.path().join("vault");
        let store = VaultCoordinator::open(&vault_root).await.unwrap();

        let t0 = std::time::Instant::now();
        let report = migrate_from_file(&store, &staged_input)
            .await
            .expect("lossless HTML dashboard migration");
        let elapsed = t0.elapsed();

        assert!(report.migrated);
        assert!(report.items_migrated > 0);

        let items = store.list_items().await.unwrap();
        let sizes = store.list_sizes().await.unwrap();
        let outfits = store.list_outfits().await.unwrap();
        let events = store.list_events(None).await.unwrap();

        assert_eq!(items.len() as u32, report.items_migrated);
        assert_eq!(sizes.len() as u32, report.sizes_migrated);
        assert_eq!(outfits.len() as u32, report.outfits_migrated);

        let mut verified_blobs = 0u32;
        for item in &items {
            for asset in &item.media {
                assert!(store.resolve_blob_path(&asset.blake3_hash, 0).unwrap().is_file());
                assert!(store.resolve_blob_path(&asset.blake3_hash, 256).unwrap().is_file());
                assert!(store.resolve_blob_path(&asset.blake3_hash, 800).unwrap().is_file());
                verified_blobs += 1;
            }
        }
        assert_eq!(verified_blobs, report.blobs_extracted);

        println!(
            "VERIFIED_HTML_MIGRATION: items={} sizes={} outfits={} blobs={} events={} elapsed_ms={}",
            report.items_migrated,
            report.sizes_migrated,
            report.outfits_migrated,
            report.blobs_extracted,
            events.len(),
            elapsed.as_millis()
        );
    }

    #[tokio::test]
    async fn test_v2_backup_export_and_import_roundtrip_preserves_all_fields_blobs_cutouts_and_events() {
        let tmp = tempfile::tempdir().unwrap();
        let vault_a_root = tmp.path().join("vault_a");
        let store_a = VaultCoordinator::open(&vault_a_root).await.unwrap();

        let (raw_png, data_uri) = make_base64_data_uri_png();
        let orig_hash = blake3::hash(&raw_png).to_hex().to_string();

        // Build a distinct RGBA cutout PNG to verify cutout attachment survives cross-vault round-trip.
        let mut cutout_img = image::RgbaImage::new(24, 24);
        for (x, y, px) in cutout_img.enumerate_pixels_mut() {
            *px = if (4..20).contains(&x) && (4..20).contains(&y) {
                image::Rgba([92, 56, 34, 255])
            } else {
                image::Rgba([0, 0, 0, 0])
            };
        }
        let mut cutout_bytes = Vec::new();
        image::DynamicImage::ImageRgba8(cutout_img)
            .write_to(
                &mut std::io::Cursor::new(&mut cutout_bytes),
                image::ImageFormat::Png,
            )
            .unwrap();
        let cutout_file = tmp.path().join("cutout.png");
        std::fs::write(&cutout_file, &cutout_bytes).unwrap();
        let expected_cutout_hash = blake3::hash(&cutout_bytes).to_hex().to_string();

        let seed_v1 = serde_json::json!({
            "version": 2,
            "updatedAt": "2026-12-08T14:00:00Z",
            "items": [
                {
                    "id": "shoe-cj-coniston",
                    "name": "Coniston Tan Scotch Grain",
                    "brand": "Crockett & Jones",
                    "category": "Footwear",
                    "size": "UK 8.5 E (325 Last)",
                    "color": "Tan Scotch Grain",
                    "swatchHex": "#6F4228",
                    "status": "Owned",
                    "season": "Fall / Winter",
                    "price": 560.0,
                    "retailPrice": 650.0,
                    "shippingCost": 25.0,
                    "dutyUsd": 32.5,
                    "currency": "GBP",
                    "wears": 7,
                    "lastWorn": "Dec 8, 2026",
                    "favorite": true,
                    "orderRef": "CJ-325-77",
                    "orderDate": "2026-11-15",
                    "carrier": "DHL Express",
                    "tracking": "9988776655",
                    "notes": "325 last fits spot-on with midweight wool socks.",
                    "careChecks": ["shoe-trees", "horsehair-brush"],
                    "image": data_uri
                }
            ],
            "sizes": [
                {
                    "id": "sz-cj-325",
                    "label": "Crockett & Jones 325 Last",
                    "value": "UK 8.5 E",
                    "note": "Roomy forefoot, snug heel."
                }
            ],
            "outfits": [
                {
                    "id": "out-rain-ready",
                    "name": "Country Grain Rotation",
                    "shoesId": "shoe-cj-coniston"
                }
            ]
        });

        migrate_from_json_str(&store_a, &seed_v1.to_string())
            .await
            .expect("seed v1 into vault A");

        // Enrich with v2-exclusive fields: cutout attachment, patina homography, fiber composition,
        // benchmark_last_id + foot_length_mm, and custom 2.5D spatial layer rotation/scale.
        let mut item_a = store_a.get_item("shoe-cj-coniston").await.unwrap();
        let mut attached = store_a.attach_cutout(&orig_hash, &cutout_file).unwrap();
        attached.homography_dx = 1.75;
        attached.homography_dy = -0.85;
        attached.homography_rotation_rad = 0.024;
        item_a.media[0] = attached;
        item_a.material.fiber_composition = Some("100% Full-Grain Scotch Calfskin".to_string());
        store_a.upsert_item(item_a).await.unwrap();

        let mut size_a = store_a.list_sizes().await.unwrap().remove(0);
        size_a.foot_length_mm = Some(271.5);
        size_a.ball_girth_mm = Some(246.0);
        size_a.benchmark_last_id = Some("cj-325".to_string());
        store_a.upsert_size(size_a).await.unwrap();

        let mut outfit_a = store_a.list_outfits().await.unwrap().remove(0);
        outfit_a.layers[0].x = 0.64;
        outfit_a.layers[0].y = 0.78;
        outfit_a.layers[0].scale = 1.22;
        outfit_a.layers[0].rotation_deg = -4.5;
        store_a.upsert_outfit(outfit_a).await.unwrap();

        let events_a = store_a.list_events(None).await.unwrap();
        assert!(!events_a.is_empty());

        // Export v2 .atelier archive from Vault A
        let backup_file = tmp.path().join("full_backup_v2.atelier");
        store_a.export_json_backup(&backup_file).await.unwrap();
        let backup_payload = std::fs::read_to_string(&backup_file).unwrap();

        // 1. Re-import directly over Vault A (regression test for the P0 v2->v1 silent field wipe!)
        let same_vault_report = migrate_from_json_str(&store_a, &backup_payload)
            .await
            .expect("re-import v2 backup over same vault");
        assert!(same_vault_report.migrated);
        assert_eq!(same_vault_report.items_migrated, 1);
        assert_eq!(same_vault_report.sizes_migrated, 1);
        assert_eq!(same_vault_report.outfits_migrated, 1);
        assert_eq!(same_vault_report.blobs_extracted, 2); // primary + cutout

        let item_after_self_import = store_a.get_item("shoe-cj-coniston").await.unwrap();
        assert_eq!(item_after_self_import.size_label, "UK 8.5 E (325 Last)");
        assert_eq!(item_after_self_import.wear_count, 7);
        assert_eq!(item_after_self_import.financials.currency, CurrencyCode::Gbp);
        assert_eq!(item_after_self_import.financials.price_minor, Some(56_000));
        assert_eq!(item_after_self_import.financials.duty_usd_minor, Some(3_250));

        // 2. Also test legacy v2.0.0 metadata-only JSON (without `embedded_blobs`) re-imported on same machine
        let mut legacy_v200_val: Value = serde_json::from_str(&backup_payload).unwrap();
        legacy_v200_val
            .as_object_mut()
            .unwrap()
            .remove("embedded_blobs");
        legacy_v200_val["schema_version"] = Value::String("2.0.0".to_string());
        let legacy_report = migrate_from_json_str(&store_a, &legacy_v200_val.to_string())
            .await
            .expect("re-import legacy v2.0.0 backup without embedded_blobs");
        assert_eq!(legacy_report.items_migrated, 1);
        let item_after_legacy = store_a.get_item("shoe-cj-coniston").await.unwrap();
        assert_eq!(item_after_legacy.wear_count, 7);
        assert_eq!(item_after_legacy.media.len(), 1);
        assert_eq!(
            item_after_legacy.media[0].cutout_hash.as_deref(),
            Some(expected_cutout_hash.as_str())
        );

        // 3. Delete Vault A completely (simulating restoring onto a brand-new Mac!) and import into Vault B
        drop(store_a);
        std::fs::remove_dir_all(&vault_a_root).unwrap();
        std::fs::remove_file(&cutout_file).unwrap();

        let vault_b_root = tmp.path().join("vault_b");
        let store_b = VaultCoordinator::open(&vault_b_root).await.unwrap();
        let report_b = migrate_from_json_str(&store_b, &backup_payload)
            .await
            .expect("import v2 .atelier archive into clean Vault B");
        assert_eq!(report_b.items_migrated, 1);
        assert_eq!(report_b.sizes_migrated, 1);
        assert_eq!(report_b.outfits_migrated, 1);
        assert_eq!(report_b.blobs_extracted, 2);

        let restored = store_b.get_item("shoe-cj-coniston").await.unwrap();
        assert_eq!(restored.size_label, "UK 8.5 E (325 Last)");
        assert_eq!(restored.wear_count, 7);
        assert!(restored.favorite);
        assert_eq!(restored.financials.currency, CurrencyCode::Gbp);
        assert_eq!(restored.financials.price_minor, Some(56_000));
        assert_eq!(restored.financials.retail_price_minor, Some(65_000));
        assert_eq!(restored.financials.shipping_minor, Some(2_500));
        assert_eq!(restored.financials.duty_usd_minor, Some(3_250));
        assert_eq!(restored.shipment.order_ref, "CJ-325-77");
        assert_eq!(restored.shipment.carrier, "DHL Express");
        assert_eq!(
            restored.material.fiber_composition.as_deref(),
            Some("100% Full-Grain Scotch Calfskin")
        );
        assert_eq!(
            restored.care.completed_task_ids,
            vec!["shoe-trees".to_string(), "horsehair-brush".to_string()]
        );
        assert_eq!(restored.media.len(), 1);
        let media_b = &restored.media[0];
        assert_eq!(media_b.blake3_hash, orig_hash);
        assert_eq!(
            media_b.cutout_hash.as_deref(),
            Some(expected_cutout_hash.as_str())
        );
        assert!((media_b.homography_dx - 1.75).abs() < 1e-4);
        assert!((media_b.homography_dy + 0.85).abs() < 1e-4);
        assert!(Path::new(&media_b.original_path).is_file());
        assert!(media_b.original_path.starts_with(vault_b_root.to_str().unwrap()));
        // Verify resolve_blob_path serves the alpha cutout and regenerated AVIF mipmaps in Vault B!
        let resolved_256 = store_b.resolve_blob_path(&orig_hash, 256).unwrap();
        let resolved_full = store_b.resolve_blob_path(&orig_hash, 2000).unwrap();
        assert!(resolved_256.is_file());
        assert!(resolved_full.is_file());
        assert!(resolved_full
            .to_string_lossy()
            .contains(&expected_cutout_hash));

        let sizes_b = store_b.list_sizes().await.unwrap();
        assert_eq!(sizes_b.len(), 1);
        assert_eq!(sizes_b[0].foot_length_mm, Some(271.5));
        assert_eq!(sizes_b[0].benchmark_last_id.as_deref(), Some("cj-325"));

        let outfits_b = store_b.list_outfits().await.unwrap();
        assert_eq!(outfits_b.len(), 1);
        assert_eq!(outfits_b[0].layers.len(), 1);
        assert!((outfits_b[0].layers[0].scale - 1.22).abs() < 1e-4);
        assert!((outfits_b[0].layers[0].rotation_deg + 4.5).abs() < 1e-4);

        let events_b = store_b.list_events(None).await.unwrap();
        assert_eq!(events_b.len(), events_a.len());
    }
}
