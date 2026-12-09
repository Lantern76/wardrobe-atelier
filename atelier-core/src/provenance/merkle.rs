use chrono::Utc;
use ed25519_dalek::{Signature, VerifyingKey, PUBLIC_KEY_LENGTH, SIGNATURE_LENGTH};

use crate::schema::*;

const DOMAIN_LEAF_IDENTITY: &[u8] = b"atelier:leaf:identity:v2:";
const DOMAIN_LEAF_FINANCIALS: &[u8] = b"atelier:leaf:financials:v2:";
const DOMAIN_LEAF_SHIPMENT: &[u8] = b"atelier:leaf:shipment:v2:";
const DOMAIN_LEAF_MEDIA: &[u8] = b"atelier:leaf:media:v2:";
const DOMAIN_LEAF_EVENT: &[u8] = b"atelier:leaf:event:v2:";
const DOMAIN_INTERNAL_NODE: &[u8] = b"atelier:node:v2:";
const DOMAIN_EMPTY_TREE: &[u8] = b"atelier:collection:empty:v2:";

/// Intermediate result carrying both raw 32-byte and 64-character lowercase hex
/// BLAKE3 Merkle root alongside ordered canonical leaf digests for a single garment.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ComputedItemMerkleChain {
    pub item_id: String,
    pub merkle_root_bytes: [u8; 32],
    pub merkle_root_hex: String,
    pub leaf_hashes: Vec<String>,
}

/// Computes the deterministic domain-separated binary BLAKE3 Merkle chain for a single
/// `ItemRecord` and its associated `WardrobeEventRecord` history.
///
/// Canonical leaf sequence:
/// 1. Identity & material leaf (`id`, `name`, `brand`, `category`, `size_label`,
///    `material.color_name`, `material.fabric_type`, `oklch_primary.fallback_hex`)
/// 2. Financial & acquisition leaf (`currency`, `price_minor`, `retail_price_minor`,
///    `shipping_minor`, `duty_usd_minor`, `computed_landed_minor`)
/// 3. Shipment & maker provenance leaf (`order_ref`, `order_date`, `carrier`, `tracking`, `tracking_url`)
/// 4. Media asset leaves sorted by `(captured_at_ms, blake3_hash)` linking primary photos,
///    cutouts, receipts/invoices, and patina condition photos by exact 64-char BLAKE3 digests
/// 5. Chronological event log leaves for this item sorted by `(timestamp_ms, event_id)`
pub fn compute_item_merkle_chain(
    item: &ItemRecord,
    events: &[WardrobeEventRecord],
) -> ComputedItemMerkleChain {
    let mut leaves: Vec<[u8; 32]> = Vec::with_capacity(3 + item.media.len() + events.len());

    // 1. Identity & material leaf
    leaves.push(hash_identity_leaf(item));

    // 2. Financial & acquisition leaf
    leaves.push(hash_financial_leaf(item));

    // 3. Shipment & maker provenance leaf
    leaves.push(hash_shipment_leaf(item));

    // 4. Media asset leaves sorted deterministically by (captured_at_ms, blake3_hash, role, cutout_hash)
    let mut sorted_media: Vec<&MediaAsset> = item.media.iter().collect();
    sorted_media.sort_by(|a, b| {
        a.captured_at_ms
            .cmp(&b.captured_at_ms)
            .then_with(|| a.blake3_hash.cmp(&b.blake3_hash))
            .then_with(|| media_role_tag(a.role).cmp(media_role_tag(b.role)))
            .then_with(|| a.cutout_hash.cmp(&b.cutout_hash))
    });
    for asset in sorted_media {
        leaves.push(hash_media_leaf(&item.id, asset));
    }

    // 5. Chronological event log leaves filtered to this item and sorted by (timestamp_ms, event_id)
    let mut item_events: Vec<&WardrobeEventRecord> = events
        .iter()
        .filter(|ev| ev.item_id.as_deref() == Some(item.id.as_str()))
        .collect();
    item_events.sort_by(|a, b| {
        a.timestamp_ms
            .cmp(&b.timestamp_ms)
            .then_with(|| a.event_id.cmp(&b.event_id))
            .then_with(|| a.event_kind.cmp(&b.event_kind))
    });
    for ev in item_events {
        leaves.push(hash_event_leaf(ev));
    }

    let leaf_hashes: Vec<String> = leaves.iter().map(hex::encode).collect();
    let merkle_root_bytes = compute_binary_merkle_root(&leaves);
    let merkle_root_hex = hex::encode(merkle_root_bytes);

    ComputedItemMerkleChain {
        item_id: item.id.clone(),
        merkle_root_bytes,
        merkle_root_hex,
        leaf_hashes,
    }
}

/// Computes the master collection BLAKE3 Merkle root bytes and sorted per-item chains.
pub fn compute_collection_merkle_chains(
    items: &[ItemRecord],
    events: &[WardrobeEventRecord],
) -> ([u8; 32], Vec<ComputedItemMerkleChain>) {
    let mut sorted_items: Vec<&ItemRecord> = items.iter().collect();
    sorted_items.sort_by(|a, b| a.id.cmp(&b.id).then_with(|| a.name.cmp(&b.name)));

    let chains: Vec<ComputedItemMerkleChain> = sorted_items
        .into_iter()
        .map(|item| compute_item_merkle_chain(item, events))
        .collect();

    let item_roots: Vec<[u8; 32]> = chains.iter().map(|c| c.merkle_root_bytes).collect();
    let master_root = compute_binary_merkle_root(&item_roots);
    (master_root, chains)
}

/// Combines sorted per-item BLAKE3 Merkle roots into a deterministic 64-char lowercase
/// hex master collection Merkle root.
pub fn compute_collection_merkle_root(
    items: &[ItemRecord],
    events: &[WardrobeEventRecord],
) -> String {
    let (master_root, _) = compute_collection_merkle_chains(items, events);
    hex::encode(master_root)
}

/// Computes a garment's `MerkleProvenanceProof` and optionally verifies a Touch ID / Keychain
/// Ed25519 signature over the 32-byte Merkle root (with ergonomic fallback to 64-byte hex).
pub fn compute_merkle_proof(
    item: &ItemRecord,
    events: &[WardrobeEventRecord],
    signer_pub_hex: Option<&str>,
    signature_hex: Option<&str>,
) -> Result<MerkleProvenanceProof, AtelierError> {
    let chain = compute_item_merkle_chain(item, events);
    let normalized_pub = normalize_optional_hex(signer_pub_hex);
    let normalized_sig = normalize_optional_hex(signature_hex);

    let verified = verify_ed25519_merkle_signature(
        &chain.merkle_root_bytes,
        &chain.merkle_root_hex,
        normalized_pub.as_deref(),
        normalized_sig.as_deref(),
    )?;

    let signed_at_ms = if verified {
        Some(Utc::now().timestamp_millis())
    } else {
        None
    };

    Ok(MerkleProvenanceProof {
        item_id: item.id.clone(),
        merkle_root_blake3: chain.merkle_root_hex,
        leaf_hashes: chain.leaf_hashes,
        signer_public_key_hex: normalized_pub,
        signature_ed25519_hex: normalized_sig,
        verified,
        signed_at_ms,
    })
}

/// Verifies an optional Ed25519 `(signer_pub_hex, signature_hex)` pair against a 32-byte
/// BLAKE3 Merkle root (`verify_strict(&root_32_bytes, &sig)`), with an ergonomic fallback
/// accepting signatures computed over `merkle_root_hex.as_bytes()`.
///
/// - Returns `Ok(false)` when no signature pair is supplied or when cryptographic verification
///   does not match.
/// - Returns `Err(AtelierError::ProvenanceError)` when hex strings are malformed or have invalid
///   byte lengths (must be 64 hex chars -> 32-byte public key, 128 hex chars -> 64-byte signature).
pub fn verify_ed25519_merkle_signature(
    merkle_root_bytes: &[u8; 32],
    merkle_root_hex: &str,
    signer_pub_hex: Option<&str>,
    signature_hex: Option<&str>,
) -> Result<bool, AtelierError> {
    let pub_opt = normalize_optional_hex(signer_pub_hex);
    let sig_opt = normalize_optional_hex(signature_hex);

    match (pub_opt, sig_opt) {
        (None, None) => Ok(false),
        (Some(_), None) | (None, Some(_)) => Err(AtelierError::ProvenanceError {
            reason: "Both signer_pub_hex (64 hex chars) and signature_hex (128 hex chars) must be provided together".to_string(),
        }),
        (Some(pub_hex), Some(sig_hex)) => {
            if pub_hex.len() != PUBLIC_KEY_LENGTH * 2 {
                return Err(AtelierError::ProvenanceError {
                    reason: format!(
                        "Invalid Ed25519 public key hex length: expected 64 hex chars, got {}",
                        pub_hex.len()
                    ),
                });
            }
            if sig_hex.len() != SIGNATURE_LENGTH * 2 {
                return Err(AtelierError::ProvenanceError {
                    reason: format!(
                        "Invalid Ed25519 signature hex length: expected 128 hex chars, got {}",
                        sig_hex.len()
                    ),
                });
            }

            let pub_vec = hex::decode(&pub_hex).map_err(|e| AtelierError::ProvenanceError {
                reason: format!("Malformed Ed25519 public key hex: {e}"),
            })?;
            let sig_vec = hex::decode(&sig_hex).map_err(|e| AtelierError::ProvenanceError {
                reason: format!("Malformed Ed25519 signature hex: {e}"),
            })?;

            let pub_bytes: [u8; PUBLIC_KEY_LENGTH] =
                pub_vec.try_into().map_err(|_| AtelierError::ProvenanceError {
                    reason: "Decoded Ed25519 public key is not 32 bytes".to_string(),
                })?;
            let sig_bytes: [u8; SIGNATURE_LENGTH] =
                sig_vec.try_into().map_err(|_| AtelierError::ProvenanceError {
                    reason: "Decoded Ed25519 signature is not 64 bytes".to_string(),
                })?;

            let Ok(verifying_key) = VerifyingKey::from_bytes(&pub_bytes) else {
                return Ok(false);
            };
            let signature = Signature::from_bytes(&sig_bytes);

            let matches_raw = verifying_key
                .verify_strict(merkle_root_bytes, &signature)
                .is_ok();
            if matches_raw {
                return Ok(true);
            }

            let matches_hex = verifying_key
                .verify_strict(merkle_root_hex.as_bytes(), &signature)
                .is_ok();
            Ok(matches_hex)
        }
    }
}

pub(crate) fn normalize_optional_hex(input: Option<&str>) -> Option<String> {
    input
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
}

/// Binary BLAKE3 Merkle tree reduction with domain-separated internal nodes:
/// `blake3(b"atelier:node:v2:" || left_32_bytes || right_32_bytes)`.
/// Odd trailing nodes at any level are duplicated (`hash_node(last, last)`).
pub fn compute_binary_merkle_root(leaves: &[[u8; 32]]) -> [u8; 32] {
    if leaves.is_empty() {
        return *blake3::hash(DOMAIN_EMPTY_TREE).as_bytes();
    }
    if leaves.len() == 1 {
        return leaves[0];
    }

    let mut current: Vec<[u8; 32]> = leaves.to_vec();
    while current.len() > 1 {
        let mut next = Vec::with_capacity(current.len().div_ceil(2));
        for pair in current.chunks(2) {
            match pair {
                [left, right] => next.push(hash_internal_node(left, right)),
                [only] => next.push(hash_internal_node(only, only)),
                _ => unreachable!(),
            }
        }
        current = next;
    }
    current[0]
}

#[inline]
fn hash_internal_node(left: &[u8; 32], right: &[u8; 32]) -> [u8; 32] {
    let mut hasher = blake3::Hasher::new();
    hasher.update(DOMAIN_INTERNAL_NODE);
    hasher.update(left);
    hasher.update(right);
    *hasher.finalize().as_bytes()
}

fn hash_identity_leaf(item: &ItemRecord) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_LEAF_IDENTITY);
    update_str(&mut h, &item.id);
    update_str(&mut h, &item.name);
    update_str(&mut h, &item.brand);
    update_str(&mut h, category_tag(item.category));
    update_str(&mut h, &item.size_label);
    update_str(&mut h, &item.material.color_name);
    update_str(&mut h, fabric_tag(item.material.fabric_type));
    update_str(
        &mut h,
        &item
            .material
            .oklch_primary
            .fallback_hex
            .trim()
            .to_ascii_uppercase(),
    );
    *h.finalize().as_bytes()
}

fn hash_financial_leaf(item: &ItemRecord) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_LEAF_FINANCIALS);
    update_str(&mut h, item.financials.currency.iso_str());
    update_opt_i64(&mut h, item.financials.price_minor);
    update_opt_i64(&mut h, item.financials.retail_price_minor);
    update_opt_i64(&mut h, item.financials.shipping_minor);
    update_opt_i64(&mut h, item.financials.duty_usd_minor);
    update_opt_i64(&mut h, item.financials.computed_landed_minor);
    *h.finalize().as_bytes()
}

fn hash_shipment_leaf(item: &ItemRecord) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_LEAF_SHIPMENT);
    update_str(&mut h, &item.shipment.order_ref);
    update_str(&mut h, &item.shipment.order_date);
    update_str(&mut h, &item.shipment.carrier);
    update_str(&mut h, &item.shipment.tracking);
    update_opt_str(&mut h, item.shipment.tracking_url.as_deref());
    *h.finalize().as_bytes()
}

fn hash_media_leaf(item_id: &str, asset: &MediaAsset) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_LEAF_MEDIA);
    update_str(&mut h, item_id);
    update_str(&mut h, media_role_tag(asset.role));
    h.update(&asset.captured_at_ms.to_le_bytes());
    update_str(&mut h, &asset.blake3_hash.trim().to_ascii_lowercase());
    let cutout_norm = asset
        .cutout_hash
        .as_deref()
        .map(|c| c.trim().to_ascii_lowercase());
    update_opt_str(&mut h, cutout_norm.as_deref());
    *h.finalize().as_bytes()
}

fn hash_event_leaf(ev: &WardrobeEventRecord) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(DOMAIN_LEAF_EVENT);
    update_str(&mut h, &ev.event_id);
    update_opt_str(&mut h, ev.item_id.as_deref());
    update_opt_str(&mut h, ev.outfit_id.as_deref());
    update_str(&mut h, &ev.event_kind);
    h.update(&ev.timestamp_ms.to_le_bytes());
    update_opt_str(&mut h, ev.weather.map(weather_tag));
    update_str(&mut h, &ev.payload_json);
    *h.finalize().as_bytes()
}

#[inline]
fn update_str(hasher: &mut blake3::Hasher, value: &str) {
    let bytes = value.as_bytes();
    hasher.update(&(bytes.len() as u64).to_le_bytes());
    hasher.update(bytes);
}

#[inline]
fn update_opt_str(hasher: &mut blake3::Hasher, value: Option<&str>) {
    match value {
        Some(v) => {
            hasher.update(&[1u8]);
            update_str(hasher, v);
        }
        None => {
            hasher.update(&[0u8]);
        }
    }
}

#[inline]
fn update_opt_i64(hasher: &mut blake3::Hasher, value: Option<i64>) {
    match value {
        Some(v) => {
            hasher.update(&[1u8]);
            hasher.update(&v.to_le_bytes());
        }
        None => {
            hasher.update(&[0u8]);
        }
    }
}

fn category_tag(cat: GarmentCategory) -> &'static str {
    match cat {
        GarmentCategory::Shirts => "Shirts",
        GarmentCategory::Trousers => "Trousers",
        GarmentCategory::Footwear => "Footwear",
        GarmentCategory::Outerwear => "Outerwear",
        GarmentCategory::Knitwear => "Knitwear",
        GarmentCategory::Tailoring => "Tailoring",
        GarmentCategory::Accessories => "Accessories",
        GarmentCategory::Other => "Other",
    }
}

pub(crate) fn fabric_tag(fab: FabricType) -> &'static str {
    match fab {
        FabricType::PebbleGrainCalf => "Pebble Grain Calf",
        FabricType::BoxCalf => "Box Calf",
        FabricType::Suede => "Suede",
        FabricType::ShellCordovan => "Shell Cordovan",
        FabricType::WaxedCotton => "Waxed Cotton",
        FabricType::WorstedWool => "Worsted Wool",
        FabricType::WoolFlannel => "Wool Flannel",
        FabricType::SelvedgeOxford => "Selvedge Oxford",
        FabricType::TwillChino => "Twill Chino",
        FabricType::Linen => "Linen",
        FabricType::Silk => "Silk",
        FabricType::CashmereKnit => "Cashmere Knit",
        FabricType::Denim => "Denim",
        FabricType::Custom => "Archival Cloth",
    }
}

fn media_role_tag(role: MediaRole) -> &'static str {
    match role {
        MediaRole::Primary => "Primary",
        MediaRole::Cutout => "Cutout",
        MediaRole::Patina => "Patina",
        MediaRole::Receipt => "Receipt",
        MediaRole::Turntable3D => "Turntable3D",
    }
}

fn weather_tag(weather: WeatherExposure) -> &'static str {
    match weather {
        WeatherExposure::Clear => "Clear",
        WeatherExposure::Rain => "Rain",
        WeatherExposure::Snow => "Snow",
        WeatherExposure::Humid => "Humid",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};

    fn sample_garment(id: &str) -> ItemRecord {
        let oklch = OklchColor::from_hex("#4A2C1D");
        ItemRecord {
            id: id.to_string(),
            name: "Galway Country Boot — Dark Oak & Walnut Country Calf".to_string(),
            brand: "Edward Green".to_string(),
            category: GarmentCategory::Footwear,
            category_label: "Footwear".to_string(),
            size_label: "UK 9.5E / 82 Last".to_string(),
            status: GarmentStatus::Owned,
            season: SeasonTag::FallWinter,
            favorite: true,
            notes: "Ridgeway sole, hand-burnished toe".to_string(),
            material: MaterialProfile {
                color_name: "Dark Oak / Walnut".to_string(),
                oklch_primary: oklch.clone(),
                oklch_palette: vec![oklch],
                fabric_type: FabricType::PebbleGrainCalf,
                sheen: 0.58,
                roughness: 0.44,
                fiber_composition: Some("100% French Calfskin".to_string()),
            },
            financials: AcquisitionFinancials {
                price_minor: Some(125_000),
                retail_price_minor: Some(148_000),
                shipping_minor: Some(3_500),
                duty_usd_minor: Some(11_200),
                currency: CurrencyCode::Gbp,
                computed_landed_minor: Some(137_300),
            },
            shipment: ShipmentProvenance {
                order_ref: "EG-JERMYN-2026-8841".to_string(),
                order_date: "2026-10-14".to_string(),
                carrier: "DHL Express".to_string(),
                tracking: "7788990011".to_string(),
                tracking_url: Some("https://www.dhl.com/track?id=7788990011".to_string()),
            },
            care: CareStateSnapshot {
                completed_task_ids: vec!["saphir-renovateur".to_string()],
                last_conditioned_at_ms: Some(1_760_000_000_000),
                cedar_rest_until_ms: None,
                wears_since_conditioning: 2,
                rain_exposures_since_conditioning: 1,
                needs_conditioning_alert: false,
                conditioning_alert_message: None,
            },
            media: vec![
                MediaAsset {
                    blake3_hash: "a1".repeat(32),
                    original_path: "/vault/v2/blobs/a1/primary.jpg".to_string(),
                    cutout_hash: Some("b2".repeat(32)),
                    cutout_path: Some("/vault/v2/blobs/b2/cutout.png".to_string()),
                    mipmaps: vec![],
                    captured_at_ms: 1_760_000_100_000,
                    role: MediaRole::Primary,
                    homography_dx: 0.0,
                    homography_dy: 0.0,
                    homography_rotation_rad: 0.0,
                },
                MediaAsset {
                    blake3_hash: "c3".repeat(32),
                    original_path: "/vault/v2/blobs/c3/receipt.bin".to_string(),
                    cutout_hash: None,
                    cutout_path: None,
                    mipmaps: vec![],
                    captured_at_ms: 1_760_000_050_000,
                    role: MediaRole::Receipt,
                    homography_dx: 0.0,
                    homography_dy: 0.0,
                    homography_rotation_rad: 0.0,
                },
            ],
            wear_count: 5,
            last_worn_ms: Some(1_765_000_000_000),
            last_worn_label: Some("Dec 5, 2026".to_string()),
            embedding_siglip2: None,
            created_at_ms: 1_759_000_000_000,
            updated_at_ms: 1_765_000_000_000,
        }
    }

    fn sample_events(item_id: &str) -> Vec<WardrobeEventRecord> {
        vec![
            WardrobeEventRecord {
                event_id: "ev-wear-2".to_string(),
                item_id: Some(item_id.to_string()),
                outfit_id: None,
                event_kind: "WEAR".to_string(),
                timestamp_ms: 1_765_000_000_000,
                weather: Some(WeatherExposure::Rain),
                payload_json: r#"{"location":"Mayfair"}"#.to_string(),
            },
            WardrobeEventRecord {
                event_id: "ev-wear-1".to_string(),
                item_id: Some(item_id.to_string()),
                outfit_id: None,
                event_kind: "WEAR".to_string(),
                timestamp_ms: 1_761_000_000_000,
                weather: Some(WeatherExposure::Clear),
                payload_json: r#"{"location":"St James"}"#.to_string(),
            },
        ]
    }

    #[test]
    fn deterministic_root_reproducible_regardless_of_media_or_event_input_order() {
        let item_a = sample_garment("eg-galway-01");
        let events_a = sample_events("eg-galway-01");

        let mut item_b = item_a.clone();
        item_b.media.reverse();
        let mut events_b = events_a.clone();
        events_b.reverse();
        // Unrelated event for another item must not pollute eg-galway-01's Merkle root
        events_b.push(WardrobeEventRecord {
            event_id: "ev-other-item".to_string(),
            item_id: Some("drakes-ocbd-99".to_string()),
            outfit_id: None,
            event_kind: "WEAR".to_string(),
            timestamp_ms: 1_762_000_000_000,
            weather: Some(WeatherExposure::Clear),
            payload_json: "{}".to_string(),
        });

        let proof_a = compute_merkle_proof(&item_a, &events_a, None, None).unwrap();
        let proof_b = compute_merkle_proof(&item_b, &events_b, None, None).unwrap();

        assert_eq!(proof_a.merkle_root_blake3.len(), 64);
        assert_eq!(proof_a.leaf_hashes.len(), 3 + 2 + 2);
        assert_eq!(proof_a.merkle_root_blake3, proof_b.merkle_root_blake3);
        assert_eq!(proof_a.leaf_hashes, proof_b.leaf_hashes);
        assert!(!proof_a.verified);
        assert!(proof_a.signed_at_ms.is_none());
    }

    #[test]
    fn tamper_detection_on_price_media_and_event_mutations() {
        let base_item = sample_garment("eg-galway-01");
        let base_events = sample_events("eg-galway-01");
        let baseline = compute_merkle_proof(&base_item, &base_events, None, None).unwrap();

        // 1. Price mutation (1 minor unit = 1 penny)
        let mut tampered_price = base_item.clone();
        tampered_price.financials.price_minor = Some(125_001);
        let price_proof =
            compute_merkle_proof(&tampered_price, &base_events, None, None).unwrap();
        assert_ne!(baseline.merkle_root_blake3, price_proof.merkle_root_blake3);

        // 2. Media receipt BLAKE3 digest mutation
        let mut tampered_media = base_item.clone();
        tampered_media.media[1].blake3_hash = "d4".repeat(32);
        let media_proof =
            compute_merkle_proof(&tampered_media, &base_events, None, None).unwrap();
        assert_ne!(baseline.merkle_root_blake3, media_proof.merkle_root_blake3);

        // 3. Patina photo addition
        let mut added_patina = base_item.clone();
        added_patina.media.push(MediaAsset {
            blake3_hash: "e5".repeat(32),
            original_path: "/vault/v2/blobs/e5/patina.jpg".to_string(),
            cutout_hash: None,
            cutout_path: None,
            mipmaps: vec![],
            captured_at_ms: 1_765_100_000_000,
            role: MediaRole::Patina,
            homography_dx: 0.0,
            homography_dy: 0.0,
            homography_rotation_rad: 0.0,
        });
        let patina_proof =
            compute_merkle_proof(&added_patina, &base_events, None, None).unwrap();
        assert_ne!(baseline.merkle_root_blake3, patina_proof.merkle_root_blake3);

        // 4. Event log mutation
        let mut tampered_events = base_events.clone();
        tampered_events[0].weather = Some(WeatherExposure::Snow);
        let event_proof =
            compute_merkle_proof(&base_item, &tampered_events, None, None).unwrap();
        assert_ne!(baseline.merkle_root_blake3, event_proof.merkle_root_blake3);
    }

    #[test]
    fn collection_merkle_root_is_order_independent_and_tamper_sensitive() {
        let item_1 = sample_garment("item-01");
        let mut item_2 = sample_garment("item-02");
        item_2.name = "Anderson & Sheppard Flannel Trousers".to_string();
        item_2.category = GarmentCategory::Trousers;
        let events = sample_events("item-01");

        let root_12 = compute_collection_merkle_root(&[item_1.clone(), item_2.clone()], &events);
        let root_21 = compute_collection_merkle_root(&[item_2.clone(), item_1.clone()], &events);
        assert_eq!(root_12.len(), 64);
        assert_eq!(root_12, root_21);

        item_2.shipment.tracking = "TAMPERED-TRACKING".to_string();
        let root_tampered = compute_collection_merkle_root(&[item_1, item_2], &events);
        assert_ne!(root_12, root_tampered);
    }

    #[test]
    fn valid_ed25519_verification_over_raw_32_byte_root_and_hex_fallback() {
        let item = sample_garment("eg-galway-01");
        let events = sample_events("eg-galway-01");
        let unsigned = compute_merkle_proof(&item, &events, None, None).unwrap();

        let signing_key = SigningKey::from_bytes(&[0x42u8; 32]);
        let pub_hex = hex::encode(signing_key.verifying_key().to_bytes());

        // Primary path: Touch ID / CryptoKit signs the decoded 32 raw bytes of the BLAKE3 Merkle root
        let root_raw_bytes = hex::decode(&unsigned.merkle_root_blake3).unwrap();
        assert_eq!(root_raw_bytes.len(), 32);
        let sig_raw = signing_key.sign(&root_raw_bytes);
        let sig_raw_hex = hex::encode(sig_raw.to_bytes());

        let verified_raw = compute_merkle_proof(
            &item,
            &events,
            Some(&pub_hex),
            Some(&sig_raw_hex),
        )
        .unwrap();
        assert!(verified_raw.verified);
        assert!(verified_raw.signed_at_ms.is_some());
        assert_eq!(verified_raw.merkle_root_blake3, unsigned.merkle_root_blake3);

        // Ergonomic fallback path: signature over 64-byte ASCII hex string
        let sig_ascii = signing_key.sign(unsigned.merkle_root_blake3.as_bytes());
        let sig_ascii_hex = hex::encode(sig_ascii.to_bytes());
        let verified_ascii = compute_merkle_proof(
            &item,
            &events,
            Some(&pub_hex),
            Some(&sig_ascii_hex),
        )
        .unwrap();
        assert!(verified_ascii.verified);
        assert!(verified_ascii.signed_at_ms.is_some());
    }

    #[test]
    fn rejects_wrong_key_tampered_data_and_malformed_hex() {
        let mut item = sample_garment("eg-galway-01");
        let events = sample_events("eg-galway-01");
        let unsigned = compute_merkle_proof(&item, &events, None, None).unwrap();

        let signing_key = SigningKey::from_bytes(&[0x11u8; 32]);
        let wrong_key = SigningKey::from_bytes(&[0x22u8; 32]);

        let root_bytes = hex::decode(&unsigned.merkle_root_blake3).unwrap();
        let sig_hex = hex::encode(signing_key.sign(&root_bytes).to_bytes());
        let pub_hex = hex::encode(signing_key.verifying_key().to_bytes());
        let wrong_pub_hex = hex::encode(wrong_key.verifying_key().to_bytes());

        // Wrong public key -> verified == false (not an error)
        let wrong_key_proof =
            compute_merkle_proof(&item, &events, Some(&wrong_pub_hex), Some(&sig_hex)).unwrap();
        assert!(!wrong_key_proof.verified);
        assert!(wrong_key_proof.signed_at_ms.is_none());

        // Mutated item after signing -> verified == false
        item.financials.shipping_minor = Some(9_999);
        let mutated_proof =
            compute_merkle_proof(&item, &events, Some(&pub_hex), Some(&sig_hex)).unwrap();
        assert!(!mutated_proof.verified);
        assert!(mutated_proof.signed_at_ms.is_none());

        // Malformed hex lengths -> ProvenanceError
        let bad_pub_err =
            compute_merkle_proof(&item, &events, Some("deadbeef"), Some(&sig_hex)).unwrap_err();
        assert!(matches!(bad_pub_err, AtelierError::ProvenanceError { .. }));

        let bad_sig_err =
            compute_merkle_proof(&item, &events, Some(&pub_hex), Some("cafebabe")).unwrap_err();
        assert!(matches!(bad_sig_err, AtelierError::ProvenanceError { .. }));
    }
}
