use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::{Path, PathBuf};

use loro::{ExportMode, LoroDoc, LoroMap, LoroValue, ValueOrContainer};

use crate::analytics::format_timestamp_label;
use crate::schema::*;
use crate::vault::VaultCoordinator;

pub const DEFAULT_CRDT_FILENAME: &str = "sync_state.loro";

const HOUR_MS: i64 = 3_600_000;
const CEDAR_REST_WINDOW_MS: i64 = 36 * HOUR_MS;

const ROOT_ITEMS_MAP: &str = "items";
const ROOT_EVENTS_MAP: &str = "events";
const ROOT_SIZES_MAP: &str = "sizes";
const ROOT_OUTFITS_MAP: &str = "outfits";

const ITEM_SCALAR_FIELDS: &[&str] = &[
    "name",
    "brand",
    "category",
    "category_label",
    "size_label",
    "status",
    "season",
    "favorite",
    "notes",
    "material_json",
    "financials_json",
    "shipment_json",
    "embedding_json",
    "created_at_ms",
    "baseline_wear_count",
    "baseline_last_worn_ms",
    "baseline_last_conditioned_ms",
    "baseline_cedar_rest_until_ms",
];

/// Returns the canonical `<vault_root>/v2/sync_state.loro` path for a vault root directory.
pub fn crdt_file_path_for_vault(root_dir: &Path) -> PathBuf {
    root_dir.join("v2").join(DEFAULT_CRDT_FILENAME)
}

/// Materialized snapshot of all conflict-resolved wardrobe entities inside [`AtelierCrdtDocument`].
#[derive(Debug, Clone, Default)]
pub struct MaterializedCrdtState {
    pub items: Vec<ItemRecord>,
    pub deleted_item_ids: Vec<String>,
    pub events: Vec<WardrobeEventRecord>,
    pub sizes: Vec<SizingProfile>,
    pub deleted_size_ids: Vec<String>,
    pub outfits: Vec<SpatialOutfit>,
    pub deleted_outfit_ids: Vec<String>,
}

/// Loro (`1.20.0`) conflict-free replicated document backing serverless multi-device wardrobe sync.
///
/// Models four root `LoroMap` containers:
/// - `items`: keyed by `item_id`, using deterministic mergeable child maps (`ensure_mergeable_map`)
///   for field-level LWW `(updated_at_ms, lamport_seq, peer_id)` resolution while computing
///   conflict-free set unions over BLAKE3 `media` assets and `completed_task_ids`.
/// - `events`: keyed by `event_id`, an append-only grow-only union of immutable
///   [`WardrobeEventRecord`] entries so concurrent `+1 Wear` and care logs on multiple Macs
///   all survive and deterministically recompute `wear_count`, `last_worn_ms`, and Care state.
/// - `sizes`: keyed by `size_id`.
/// - `outfits`: keyed by `outfit_id`.
#[derive(Debug)]
pub struct AtelierCrdtDocument {
    doc: LoroDoc,
    sync_file_path: PathBuf,
}

impl AtelierCrdtDocument {
    /// Loads an existing persisted Loro snapshot from `sync_file_path`, or initializes a fresh
    /// auto-committing `LoroDoc` if the file does not exist yet.
    pub fn load_or_init(sync_file_path: &Path) -> Result<Self, AtelierError> {
        let doc = if sync_file_path.is_file() {
            let bytes = std::fs::read(sync_file_path).map_err(|e| AtelierError::SyncError {
                reason: format!(
                    "Failed reading CRDT snapshot {}: {e}",
                    sync_file_path.display()
                ),
            })?;
            if bytes.is_empty() {
                LoroDoc::new()
            } else {
                LoroDoc::from_snapshot(&bytes).map_err(|e| AtelierError::SyncError {
                    reason: format!(
                        "Corrupt Loro CRDT snapshot at {}: {e}",
                        sync_file_path.display()
                    ),
                })?
            }
        } else {
            LoroDoc::new()
        };

        doc.set_record_timestamp(true);
        Ok(Self {
            doc,
            sync_file_path: sync_file_path.to_path_buf(),
        })
    }

    /// Atomically persists the current Loro `ExportMode::Snapshot` bytes to `self.sync_file_path`.
    pub fn save(&self) -> Result<(), AtelierError> {
        let bytes = self.export_snapshot()?;
        write_file_atomic(&self.sync_file_path, &bytes)
    }

    /// Total CRDT operation count recorded in the underlying `LoroDoc` OpLog.
    pub fn op_count(&self) -> u64 {
        self.doc.len_ops() as u64
    }

    /// Exports a full Loro CRDT binary snapshot (`ExportMode::Snapshot`).
    pub fn export_snapshot(&self) -> Result<Vec<u8>, AtelierError> {
        self.doc.commit();
        self.doc
            .export(ExportMode::Snapshot)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed exporting Loro CRDT snapshot: {e}"),
            })
    }

    /// Imports a peer's Loro CRDT snapshot/update bytes conflict-free into this document.
    pub fn import_peer_snapshot(&mut self, bytes: &[u8]) -> Result<(), AtelierError> {
        if bytes.is_empty() {
            return Err(AtelierError::SyncError {
                reason: "Cannot import empty 0-byte Loro CRDT payload".to_string(),
            });
        }
        self.doc
            .import(bytes)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed importing peer Loro CRDT snapshot: {e}"),
            })?;
        self.doc.commit();
        Ok(())
    }

    /// Pulls local items, immutable events, sizing profiles, and spatial outfits from
    /// [`VaultCoordinator`] into the Loro CRDT containers and returns the updated CRDT op count.
    pub async fn sync_from_vault(&mut self, store: &VaultCoordinator) -> Result<u64, AtelierError> {
        let items = store.list_items().await?;
        let events = store.list_events(None).await?;
        let sizes = store.list_sizes().await?;
        let outfits = store.list_outfits().await?;
        self.ingest_records(&items, &events, &sizes, &outfits)
    }

    /// Ingests in-memory slices of vault records into the CRDT containers.
    pub fn ingest_records(
        &mut self,
        items: &[ItemRecord],
        events: &[WardrobeEventRecord],
        sizes: &[SizingProfile],
        outfits: &[SpatialOutfit],
    ) -> Result<u64, AtelierError> {
        let now_ms = chrono::Utc::now().timestamp_millis();
        let peer_key = format!("{:016x}", self.doc.peer_id());

        // 1. Snapshot prior active IDs in this peer's CRDT doc so local deletions of
        //    previously synced records propagate as tombstones without deleting brand-new peer items.
        let prior_state = self.materialize_state()?;

        // Count local WearLogged events per item so baseline_wear_count (pre-event legacy wears)
        // is preserved accurately across concurrent +1 Wear operations.
        let mut local_wear_events_by_item: HashMap<&str, u32> = HashMap::new();
        for ev in events {
            if ev.event_kind == "WearLogged" {
                if let Some(item_id) = ev.item_id.as_deref() {
                    *local_wear_events_by_item.entry(item_id).or_insert(0) += 1;
                }
            }
        }

        // 2. Append-only union of immutable WardrobeEventRecords keyed by event_id.
        let events_root = self.doc.get_map(ROOT_EVENTS_MAP);
        for ev in events {
            let already_present = events_root
                .get(&ev.event_id)
                .and_then(|v| v.into_value().ok())
                .and_then(|v| v.into_string().ok())
                .is_some();
            if !already_present {
                let encoded = serde_json::to_string(ev).map_err(|e| AtelierError::SyncError {
                    reason: format!("Failed serializing event {}: {e}", ev.event_id),
                })?;
                events_root
                    .insert(&ev.event_id, encoded.as_str())
                    .map_err(map_loro_err)?;
            }
        }

        // 3. Upsert items with field-level LWW stamps + unioned media assets & completed care tasks.
        let prior_items_by_id: HashMap<&str, &ItemRecord> = prior_state
            .items
            .iter()
            .map(|it| (it.id.as_str(), it))
            .collect();
        let live_item_ids: BTreeSet<&str> = items.iter().map(|it| it.id.as_str()).collect();

        let items_root = self.doc.get_map(ROOT_ITEMS_MAP);
        for item in items {
            let local_wear_ev_count = local_wear_events_by_item
                .get(item.id.as_str())
                .copied()
                .unwrap_or(0);
            let baseline_wears = item.wear_count.saturating_sub(local_wear_ev_count);
            let prior_item = prior_items_by_id.get(item.id.as_str()).copied();

            self.write_item_to_crdt(
                &items_root,
                item,
                baseline_wears,
                prior_item,
                &peer_key,
            )?;
        }

        for prev in &prior_state.items {
            if !live_item_ids.contains(prev.id.as_str()) {
                let item_map = items_root
                    .ensure_mergeable_map(&prev.id)
                    .map_err(map_loro_err)?;
                let del_ts = now_ms.max(prev.updated_at_ms.saturating_add(1));
                set_map_bool_if_changed(&item_map, "deleted", true)?;
                set_map_i64_if_changed(&item_map, "deleted_at_ms", del_ts)?;
            }
        }

        // 4. Upsert SizingProfiles keyed by size_id.
        let prior_sizes_by_id: HashMap<&str, &SizingProfile> = prior_state
            .sizes
            .iter()
            .map(|s| (s.id.as_str(), s))
            .collect();
        let live_size_ids: BTreeSet<&str> = sizes.iter().map(|s| s.id.as_str()).collect();
        let sizes_root = self.doc.get_map(ROOT_SIZES_MAP);
        for size in sizes {
            if prior_sizes_by_id.get(size.id.as_str()).copied() == Some(size) {
                continue;
            }
            let size_map = sizes_root
                .ensure_mergeable_map(&size.id)
                .map_err(map_loro_err)?;
            let encoded = serde_json::to_string(size).map_err(|e| AtelierError::SyncError {
                reason: format!("Failed serializing size {}: {e}", size.id),
            })?;
            set_map_str_if_changed(&size_map, "id", &size.id)?;
            set_map_str_if_changed(&size_map, "record_json", &encoded)?;
            set_map_bool_if_changed(&size_map, "deleted", false)?;

            let peer_revs = size_map
                .ensure_mergeable_map("peer_revs")
                .map_err(map_loro_err)?;
            let seq = (self.doc.len_ops() as i64).saturating_add(1);
            let stamp = LoroValue::List(
                vec![
                    LoroValue::I64(now_ms),
                    LoroValue::I64(seq),
                    LoroValue::String(encoded.into()),
                ]
                .into(),
            );
            peer_revs.insert(&peer_key, stamp).map_err(map_loro_err)?;
        }
        for prev in &prior_state.sizes {
            if !live_size_ids.contains(prev.id.as_str()) {
                let size_map = sizes_root
                    .ensure_mergeable_map(&prev.id)
                    .map_err(map_loro_err)?;
                set_map_bool_if_changed(&size_map, "deleted", true)?;
                set_map_i64_if_changed(&size_map, "deleted_at_ms", now_ms)?;
            }
        }

        // 5. Upsert SpatialOutfits keyed by outfit_id.
        let prior_outfits_by_id: HashMap<&str, &SpatialOutfit> = prior_state
            .outfits
            .iter()
            .map(|o| (o.id.as_str(), o))
            .collect();
        let live_outfit_ids: BTreeSet<&str> = outfits.iter().map(|o| o.id.as_str()).collect();
        let outfits_root = self.doc.get_map(ROOT_OUTFITS_MAP);
        for outfit in outfits {
            if prior_outfits_by_id.get(outfit.id.as_str()).copied() == Some(outfit) {
                continue;
            }
            let outfit_map = outfits_root
                .ensure_mergeable_map(&outfit.id)
                .map_err(map_loro_err)?;
            let encoded = serde_json::to_string(outfit).map_err(|e| AtelierError::SyncError {
                reason: format!("Failed serializing outfit {}: {e}", outfit.id),
            })?;
            set_map_str_if_changed(&outfit_map, "id", &outfit.id)?;
            set_map_str_if_changed(&outfit_map, "name", &outfit.name)?;
            set_map_i64_if_changed(&outfit_map, "created_at_ms", outfit.created_at_ms)?;
            set_map_i64_if_changed(&outfit_map, "updated_at_ms", outfit.updated_at_ms)?;
            set_map_str_if_changed(&outfit_map, "record_json", &encoded)?;
            set_map_bool_if_changed(&outfit_map, "deleted", false)?;

            let peer_revs = outfit_map
                .ensure_mergeable_map("peer_revs")
                .map_err(map_loro_err)?;
            let seq = (self.doc.len_ops() as i64).saturating_add(1);
            let stamp = LoroValue::List(
                vec![
                    LoroValue::I64(outfit.updated_at_ms),
                    LoroValue::I64(seq),
                    LoroValue::String(encoded.into()),
                ]
                .into(),
            );
            peer_revs.insert(&peer_key, stamp).map_err(map_loro_err)?;
        }
        for prev in &prior_state.outfits {
            if !live_outfit_ids.contains(prev.id.as_str()) {
                let outfit_map = outfits_root
                    .ensure_mergeable_map(&prev.id)
                    .map_err(map_loro_err)?;
                let del_ts = now_ms.max(prev.updated_at_ms.saturating_add(1));
                set_map_bool_if_changed(&outfit_map, "deleted", true)?;
                set_map_i64_if_changed(&outfit_map, "deleted_at_ms", del_ts)?;
            }
        }

        self.doc.commit();
        Ok(self.op_count())
    }

    /// Reconciles all merged CRDT items, events, sizes, and outfits back into [`VaultCoordinator`],
    /// recomputing combined `wear_count`, `last_worn_ms`, and Care State Machine snapshots across
    /// concurrent `WearLogged` / `CareCompleted` events and rebinding local media blob paths.
    pub async fn apply_to_vault(&self, store: &VaultCoordinator) -> Result<u64, AtelierError> {
        let mut state = self.materialize_state()?;

        for item in &mut state.items {
            for asset in &mut item.media {
                if let Some(local_orig) = resolve_exact_hash_path_on_disk(&store.blobs, &asset.blake3_hash) {
                    asset.original_path = local_orig.to_string_lossy().into_owned();
                }
                if let Some(ref c_hash) = asset.cutout_hash {
                    if let Some(local_cutout) = resolve_exact_hash_path_on_disk(&store.blobs, c_hash) {
                        asset.cutout_path = Some(local_cutout.to_string_lossy().into_owned());
                    }
                }
            }
        }

        for del_item_id in &state.deleted_item_ids {
            let _ = store.delete_item(del_item_id).await?;
        }
        for del_size_id in &state.deleted_size_ids {
            let _ = store.delete_size(del_size_id).await?;
        }
        for del_outfit_id in &state.deleted_outfit_ids {
            let _ = store.delete_outfit(del_outfit_id).await?;
        }

        if !state.items.is_empty()
            || !state.events.is_empty()
            || !state.sizes.is_empty()
            || !state.outfits.is_empty()
        {
            store
                .bulk_upsert(state.items, state.events, state.sizes, state.outfits)
                .await?;
        }

        Ok(self.op_count())
    }

    /// Lists all distinct [`MediaAsset`] entries referenced across all active items in the CRDT doc.
    pub fn referenced_media_assets(&self) -> Result<Vec<MediaAsset>, AtelierError> {
        let state = self.materialize_state()?;
        let mut by_hash: BTreeMap<String, MediaAsset> = BTreeMap::new();
        for item in state.items {
            for asset in item.media {
                by_hash
                    .entry(asset.blake3_hash.clone())
                    .and_modify(|existing| {
                        if existing.cutout_hash.is_none() && asset.cutout_hash.is_some() {
                            *existing = asset.clone();
                        }
                    })
                    .or_insert(asset);
            }
        }
        Ok(by_hash.into_values().collect())
    }

    /// Deterministically materializes all items, events, sizes, and outfits from the Loro CRDT state.
    pub fn materialize_state(&self) -> Result<MaterializedCrdtState, AtelierError> {
        let mut out = MaterializedCrdtState::default();

        // 1. Decode append-only union of immutable WardrobeEventRecords.
        let events_root = self.doc.get_map(ROOT_EVENTS_MAP);
        let mut events_by_id: BTreeMap<String, WardrobeEventRecord> = BTreeMap::new();
        events_root.for_each(|key, voc| {
            if let Ok(val) = voc.into_value() {
                if let Ok(json_str) = val.into_string() {
                    if let Ok(ev) = serde_json::from_str::<WardrobeEventRecord>(json_str.as_ref()) {
                        events_by_id.insert(key.to_string(), ev);
                    }
                }
            }
        });
        let mut all_events: Vec<WardrobeEventRecord> = events_by_id.into_values().collect();
        all_events.sort_by(|a, b| {
            a.timestamp_ms
                .cmp(&b.timestamp_ms)
                .then_with(|| a.event_id.cmp(&b.event_id))
        });

        let mut events_by_item: HashMap<String, Vec<WardrobeEventRecord>> = HashMap::new();
        for ev in &all_events {
            if let Some(ref item_id) = ev.item_id {
                events_by_item
                    .entry(item_id.clone())
                    .or_default()
                    .push(ev.clone());
            }
        }

        // 2. Materialize items from their mergeable child maps & reconcile against merged events.
        let items_root = self.doc.get_map(ROOT_ITEMS_MAP);
        let item_keys: Vec<String> = items_root.keys().map(|k| k.to_string()).collect();
        for item_id in item_keys {
            let Some(item_map) = get_child_map(&items_root, &item_id) else {
                continue;
            };
            let deleted = get_map_bool(&item_map, "deleted").unwrap_or(false);
            let deleted_at_ms = get_map_i64(&item_map, "deleted_at_ms").unwrap_or(0);
            let max_updated_ms = resolve_max_item_updated_at(&item_map);
            if deleted && deleted_at_ms >= max_updated_ms {
                out.deleted_item_ids.push(item_id);
                continue;
            }

            if let Some(mut item) = reconstruct_item_from_map(&item_id, &item_map)? {
                let item_events = events_by_item
                    .get(&item_id)
                    .map(Vec::as_slice)
                    .unwrap_or(&[]);
                reconcile_item_with_events(&mut item, item_events);
                out.items.push(item);
            }
        }
        out.items.sort_by(|a, b| a.id.cmp(&b.id));

        // 3. Materialize SizingProfiles.
        let sizes_root = self.doc.get_map(ROOT_SIZES_MAP);
        let size_keys: Vec<String> = sizes_root.keys().map(|k| k.to_string()).collect();
        for size_id in size_keys {
            let Some(size_map) = get_child_map(&sizes_root, &size_id) else {
                continue;
            };
            let (best_ts, best_json) = resolve_winner_record_json(&size_map);
            let deleted = get_map_bool(&size_map, "deleted").unwrap_or(false);
            let deleted_at_ms = get_map_i64(&size_map, "deleted_at_ms").unwrap_or(0);
            if deleted && deleted_at_ms >= best_ts {
                out.deleted_size_ids.push(size_id);
                continue;
            }
            if let Some(json_str) = best_json {
                if let Ok(profile) = serde_json::from_str::<SizingProfile>(&json_str) {
                    out.sizes.push(profile);
                }
            }
        }
        out.sizes.sort_by(|a, b| a.id.cmp(&b.id));

        // 4. Materialize SpatialOutfits.
        let outfits_root = self.doc.get_map(ROOT_OUTFITS_MAP);
        let outfit_keys: Vec<String> = outfits_root.keys().map(|k| k.to_string()).collect();
        for outfit_id in outfit_keys {
            let Some(outfit_map) = get_child_map(&outfits_root, &outfit_id) else {
                continue;
            };
            let (best_ts, best_json) = resolve_winner_record_json(&outfit_map);
            let deleted = get_map_bool(&outfit_map, "deleted").unwrap_or(false);
            let deleted_at_ms = get_map_i64(&outfit_map, "deleted_at_ms").unwrap_or(0);
            if deleted && deleted_at_ms >= best_ts {
                out.deleted_outfit_ids.push(outfit_id);
                continue;
            }
            if let Some(json_str) = best_json {
                if let Ok(outfit) = serde_json::from_str::<SpatialOutfit>(&json_str) {
                    out.outfits.push(outfit);
                }
            }
        }
        out.outfits.sort_by(|a, b| a.id.cmp(&b.id));
        out.events = all_events;

        Ok(out)
    }

    fn write_item_to_crdt(
        &self,
        items_root: &LoroMap,
        item: &ItemRecord,
        baseline_wears: u32,
        prior_item: Option<&ItemRecord>,
        peer_key: &str,
    ) -> Result<(), AtelierError> {
        let item_map = items_root
            .ensure_mergeable_map(&item.id)
            .map_err(map_loro_err)?;

        set_map_str_if_changed(&item_map, "id", &item.id)?;
        set_map_bool_if_changed(&item_map, "deleted", false)?;
        set_map_i64_if_changed(&item_map, "updated_at_ms", item.updated_at_ms)?;

        let encoded_fields = encode_item_scalar_fields(item, baseline_wears)?;
        let prior_fields = if let Some(prev) = prior_item {
            let prev_base = get_map_i64(&item_map, "baseline_wear_count")
                .map(|v| v.max(0) as u32)
                .unwrap_or(baseline_wears);
            Some(encode_item_scalar_fields(prev, prev_base)?)
        } else {
            None
        };

        let field_revs = item_map
            .ensure_mergeable_map("field_revs")
            .map_err(map_loro_err)?;

        for &field_name in ITEM_SCALAR_FIELDS {
            let new_val = encoded_fields
                .get(field_name)
                .cloned()
                .unwrap_or(LoroValue::Null);
            let field_changed = match &prior_fields {
                Some(prev_map) => prev_map.get(field_name) != Some(&new_val),
                None => true,
            };

            if field_changed {
                if item_map.get(field_name).and_then(|v| v.into_value().ok()).as_ref()
                    != Some(&new_val)
                {
                    item_map
                        .insert(field_name, new_val.clone())
                        .map_err(map_loro_err)?;
                }

                let per_field = field_revs
                    .ensure_mergeable_map(field_name)
                    .map_err(map_loro_err)?;
                let seq = (self.doc.len_ops() as i64).saturating_add(1);
                let stamp = LoroValue::List(
                    vec![
                        LoroValue::I64(item.updated_at_ms),
                        LoroValue::I64(seq),
                        new_val,
                    ]
                    .into(),
                );
                per_field.insert(peer_key, stamp).map_err(map_loro_err)?;
            }
        }

        // Union media assets keyed by BLAKE3 digest (preserving cutout enrichment across peers).
        let media_map = item_map
            .ensure_mergeable_map("media")
            .map_err(map_loro_err)?;
        for asset in &item.media {
            let should_write = match media_map
                .get(&asset.blake3_hash)
                .and_then(|v| v.into_value().ok())
                .and_then(|v| v.into_string().ok())
                .and_then(|s| serde_json::from_str::<MediaAsset>(s.as_ref()).ok())
            {
                Some(existing) => {
                    if existing == *asset {
                        false
                    } else if existing.cutout_hash.is_some() && asset.cutout_hash.is_none() {
                        false
                    } else {
                        true
                    }
                }
                None => true,
            };
            if should_write {
                let json_str =
                    serde_json::to_string(asset).map_err(|e| AtelierError::SyncError {
                        reason: format!("Failed serializing media asset {}: {e}", asset.blake3_hash),
                    })?;
                media_map
                    .insert(&asset.blake3_hash, json_str.as_str())
                    .map_err(map_loro_err)?;
            }
        }

        // Union completed care task IDs across peers.
        let tasks_map = item_map
            .ensure_mergeable_map("completed_tasks")
            .map_err(map_loro_err)?;
        for task_id in &item.care.completed_task_ids {
            if !task_id.is_empty() {
                set_map_bool_if_changed(&tasks_map, task_id, true)?;
            }
        }

        Ok(())
    }
}

fn encode_item_scalar_fields(
    item: &ItemRecord,
    baseline_wears: u32,
) -> Result<HashMap<&'static str, LoroValue>, AtelierError> {
    let mut map = HashMap::with_capacity(ITEM_SCALAR_FIELDS.len());
    map.insert("name", LoroValue::String(item.name.clone().into()));
    map.insert("brand", LoroValue::String(item.brand.clone().into()));
    map.insert(
        "category",
        LoroValue::String(
            serde_json::to_string(&item.category)
                .map_err(map_serde_err)?
                .into(),
        ),
    );
    map.insert(
        "category_label",
        LoroValue::String(item.category_label.clone().into()),
    );
    map.insert(
        "size_label",
        LoroValue::String(item.size_label.clone().into()),
    );
    map.insert(
        "status",
        LoroValue::String(
            serde_json::to_string(&item.status)
                .map_err(map_serde_err)?
                .into(),
        ),
    );
    map.insert(
        "season",
        LoroValue::String(
            serde_json::to_string(&item.season)
                .map_err(map_serde_err)?
                .into(),
        ),
    );
    map.insert("favorite", LoroValue::Bool(item.favorite));
    map.insert("notes", LoroValue::String(item.notes.clone().into()));
    map.insert(
        "material_json",
        LoroValue::String(
            serde_json::to_string(&item.material)
                .map_err(map_serde_err)?
                .into(),
        ),
    );
    map.insert(
        "financials_json",
        LoroValue::String(
            serde_json::to_string(&item.financials)
                .map_err(map_serde_err)?
                .into(),
        ),
    );
    map.insert(
        "shipment_json",
        LoroValue::String(
            serde_json::to_string(&item.shipment)
                .map_err(map_serde_err)?
                .into(),
        ),
    );
    map.insert(
        "embedding_json",
        match &item.embedding_siglip2 {
            Some(emb) => LoroValue::String(
                serde_json::to_string(emb)
                    .map_err(map_serde_err)?
                    .into(),
            ),
            None => LoroValue::Null,
        },
    );
    map.insert("created_at_ms", LoroValue::I64(item.created_at_ms));
    map.insert("baseline_wear_count", LoroValue::I64(baseline_wears as i64));
    map.insert(
        "baseline_last_worn_ms",
        match item.last_worn_ms {
            Some(ms) => LoroValue::I64(ms),
            None => LoroValue::Null,
        },
    );
    map.insert(
        "baseline_last_conditioned_ms",
        match item.care.last_conditioned_at_ms {
            Some(ms) => LoroValue::I64(ms),
            None => LoroValue::Null,
        },
    );
    map.insert(
        "baseline_cedar_rest_until_ms",
        match item.care.cedar_rest_until_ms {
            Some(ms) => LoroValue::I64(ms),
            None => LoroValue::Null,
        },
    );
    Ok(map)
}

fn resolve_item_field(item_map: &LoroMap, field_name: &str) -> Option<(i64, LoroValue)> {
    if let Some(field_revs) = get_child_map(item_map, "field_revs") {
        if let Some(per_field) = get_child_map(&field_revs, field_name) {
            let mut best: Option<((i64, i64, String), LoroValue)> = None;
            per_field.for_each(|peer_id, voc| {
                if let Ok(LoroValue::List(list)) = voc.into_value() {
                    if list.len() >= 3 {
                        let ts = as_i64(&list[0]).unwrap_or(0);
                        let seq = as_i64(&list[1]).unwrap_or(0);
                        let val = list[2].clone();
                        let rank = (ts, seq, peer_id.to_string());
                        let take = match &best {
                            Some((best_rank, _)) => &rank > best_rank,
                            None => true,
                        };
                        if take {
                            best = Some((rank, val));
                        }
                    }
                }
            });
            if let Some(((ts, _, _), val)) = best {
                return Some((ts, val));
            }
        }
    }

    let fallback_ts = get_map_i64(item_map, "updated_at_ms").unwrap_or(0);
    item_map
        .get(field_name)
        .and_then(|v| v.into_value().ok())
        .map(|val| (fallback_ts, val))
}

fn resolve_max_item_updated_at(item_map: &LoroMap) -> i64 {
    let mut max_ts = get_map_i64(item_map, "updated_at_ms").unwrap_or(0);
    for &field_name in ITEM_SCALAR_FIELDS {
        if let Some((ts, _)) = resolve_item_field(item_map, field_name) {
            max_ts = max_ts.max(ts);
        }
    }
    max_ts
}

fn reconstruct_item_from_map(
    item_id: &str,
    item_map: &LoroMap,
) -> Result<Option<ItemRecord>, AtelierError> {
    let mut max_ts = get_map_i64(item_map, "updated_at_ms").unwrap_or(0);
    let mut fields: HashMap<&'static str, LoroValue> =
        HashMap::with_capacity(ITEM_SCALAR_FIELDS.len());
    for &field_name in ITEM_SCALAR_FIELDS {
        if let Some((ts, val)) = resolve_item_field(item_map, field_name) {
            max_ts = max_ts.max(ts);
            fields.insert(field_name, val);
        }
    }

    let Some(name) = fields.get("name").and_then(as_str) else {
        return Ok(None);
    };
    let brand = fields.get("brand").and_then(as_str).unwrap_or_default();
    let category: GarmentCategory = fields
        .get("category")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or(GarmentCategory::Other);
    let category_label = fields
        .get("category_label")
        .and_then(as_str)
        .unwrap_or_else(|| category.display_label().to_string());
    let size_label = fields
        .get("size_label")
        .and_then(as_str)
        .unwrap_or_default();
    let status: GarmentStatus = fields
        .get("status")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or(GarmentStatus::Owned);
    let season: SeasonTag = fields
        .get("season")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or(SeasonTag::AllSeason);
    let favorite = fields.get("favorite").and_then(as_bool).unwrap_or(false);
    let notes = fields.get("notes").and_then(as_str).unwrap_or_default();

    let material: MaterialProfile = fields
        .get("material_json")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok())
        .ok_or_else(|| AtelierError::SyncError {
            reason: format!("Missing material_json in CRDT item {item_id}"),
        })?;
    let financials: AcquisitionFinancials = fields
        .get("financials_json")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok())
        .ok_or_else(|| AtelierError::SyncError {
            reason: format!("Missing financials_json in CRDT item {item_id}"),
        })?;
    let shipment: ShipmentProvenance = fields
        .get("shipment_json")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok())
        .ok_or_else(|| AtelierError::SyncError {
            reason: format!("Missing shipment_json in CRDT item {item_id}"),
        })?;
    let embedding_siglip2: Option<Vec<f32>> = fields
        .get("embedding_json")
        .and_then(as_str)
        .and_then(|s| serde_json::from_str(&s).ok());

    let created_at_ms = fields
        .get("created_at_ms")
        .and_then(as_i64)
        .unwrap_or(max_ts);
    let baseline_wears = fields
        .get("baseline_wear_count")
        .and_then(as_i64)
        .unwrap_or(0)
        .max(0) as u32;
    let baseline_last_worn_ms = fields.get("baseline_last_worn_ms").and_then(as_i64);
    let baseline_last_conditioned_ms = fields.get("baseline_last_conditioned_ms").and_then(as_i64);
    let baseline_cedar_rest_until_ms = fields.get("baseline_cedar_rest_until_ms").and_then(as_i64);

    // Union media BLAKE3 assets across peers.
    let mut media: Vec<MediaAsset> = Vec::new();
    if let Some(media_map) = get_child_map(item_map, "media") {
        let mut by_hash: BTreeMap<String, MediaAsset> = BTreeMap::new();
        media_map.for_each(|hash, voc| {
            if let Ok(val) = voc.into_value() {
                if let Ok(s) = val.into_string() {
                    if let Ok(asset) = serde_json::from_str::<MediaAsset>(s.as_ref()) {
                        by_hash.insert(hash.to_string(), asset);
                    }
                }
            }
        });
        media = by_hash.into_values().collect();
        media.sort_by(|a, b| {
            let role_rank = |r: MediaRole| -> u8 {
                match r {
                    MediaRole::Primary => 0,
                    MediaRole::Cutout => 1,
                    MediaRole::Patina => 2,
                    MediaRole::Turntable3D => 3,
                    MediaRole::Receipt => 4,
                }
            };
            role_rank(a.role)
                .cmp(&role_rank(b.role))
                .then_with(|| a.captured_at_ms.cmp(&b.captured_at_ms))
                .then_with(|| a.blake3_hash.cmp(&b.blake3_hash))
        });
    }

    // Union completed care task IDs across peers.
    let mut completed_task_set: BTreeSet<String> = BTreeSet::new();
    if let Some(tasks_map) = get_child_map(item_map, "completed_tasks") {
        tasks_map.for_each(|task_id, voc| {
            if let Ok(LoroValue::Bool(true)) = voc.into_value() {
                if !task_id.is_empty() {
                    completed_task_set.insert(task_id.to_string());
                }
            }
        });
    }

    let eligible_cond = is_conditioning_eligible_fields(category, material.fabric_type);
    let needs_cond = eligible_cond && baseline_wears >= 6;
    let cond_msg = if needs_cond {
        Some(format_conditioning_alert(baseline_wears, 0))
    } else {
        None
    };

    let item = ItemRecord {
        id: item_id.to_string(),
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
        care: CareStateSnapshot {
            completed_task_ids: completed_task_set.into_iter().collect(),
            last_conditioned_at_ms: baseline_last_conditioned_ms,
            cedar_rest_until_ms: baseline_cedar_rest_until_ms,
            wears_since_conditioning: baseline_wears,
            rain_exposures_since_conditioning: 0,
            needs_conditioning_alert: needs_cond,
            conditioning_alert_message: cond_msg,
        },
        media,
        wear_count: baseline_wears,
        last_worn_ms: baseline_last_worn_ms,
        last_worn_label: baseline_last_worn_ms.map(format_timestamp_label),
        embedding_siglip2,
        created_at_ms,
        updated_at_ms: max_ts.max(created_at_ms),
    };

    Ok(Some(item))
}

/// Deterministically replays the chronologically sorted union of `WardrobeEventRecord`s
/// for `item`, recomputing combined `wear_count`, `last_worn_ms`, `last_worn_label`,
/// `cedar_rest_until_ms`, and conditioning alerts across concurrent peer events.
fn reconcile_item_with_events(item: &mut ItemRecord, item_events: &[WardrobeEventRecord]) {
    if item_events.is_empty() {
        return;
    }

    let has_wear_events = item_events.iter().any(|ev| ev.event_kind == "WearLogged");
    let has_care_events = item_events
        .iter()
        .any(|ev| ev.event_kind == "CareCompleted");

    if has_wear_events {
        item.last_worn_ms = None;
        item.last_worn_label = None;
        item.care.cedar_rest_until_ms = None;
    }
    if has_wear_events || has_care_events {
        let base_wears = item.wear_count;
        item.care.wears_since_conditioning = base_wears;
        item.care.rain_exposures_since_conditioning = 0;
        let eligible = is_conditioning_eligible_fields(item.category, item.material.fabric_type);
        item.care.needs_conditioning_alert = eligible && base_wears >= 6;
        item.care.conditioning_alert_message = if item.care.needs_conditioning_alert {
            Some(format_conditioning_alert(base_wears, 0))
        } else {
            None
        };
        if has_care_events {
            item.care.last_conditioned_at_ms = None;
        }
    }

    for ev in item_events {
        match ev.event_kind.as_str() {
            "WearLogged" => {
                let weather = parse_weather_from_event(ev);
                item.wear_count = item.wear_count.saturating_add(1);
                let newest_ms = item
                    .last_worn_ms
                    .map_or(ev.timestamp_ms, |prev| prev.max(ev.timestamp_ms));
                item.last_worn_ms = Some(newest_ms);
                item.updated_at_ms = item.updated_at_ms.max(ev.timestamp_ms);

                if requires_cedar_rest_fields(item.category, item.material.fabric_type) {
                    let candidate_rest = ev.timestamp_ms + CEDAR_REST_WINDOW_MS;
                    item.care.cedar_rest_until_ms = Some(
                        item.care
                            .cedar_rest_until_ms
                            .map_or(candidate_rest, |prev| prev.max(candidate_rest)),
                    );
                }

                item.care.wears_since_conditioning =
                    item.care.wears_since_conditioning.saturating_add(1);
                if matches!(weather, WeatherExposure::Rain | WeatherExposure::Snow) {
                    item.care.rain_exposures_since_conditioning = item
                        .care
                        .rain_exposures_since_conditioning
                        .saturating_add(1);
                }

                if is_conditioning_eligible_fields(item.category, item.material.fabric_type) {
                    let wears = item.care.wears_since_conditioning;
                    let rain = item.care.rain_exposures_since_conditioning;
                    if wears >= 6 || rain >= 2 || (wears >= 4 && rain >= 1) {
                        item.care.needs_conditioning_alert = true;
                        item.care.conditioning_alert_message =
                            Some(format_conditioning_alert(wears, rain));
                    }
                }
            }
            "CareCompleted" => {
                let (task_id, is_cond_flag) =
                    serde_json::from_str::<serde_json::Value>(&ev.payload_json)
                        .ok()
                        .map(|v| {
                            let tid = v
                                .get("task_id")
                                .and_then(|x| x.as_str())
                                .unwrap_or_default()
                                .to_string();
                            let cond = v
                                .get("is_conditioning")
                                .and_then(|x| x.as_bool())
                                .unwrap_or(false);
                            (tid, cond)
                        })
                        .unwrap_or_default();

                if !task_id.is_empty()
                    && !item.care.completed_task_ids.iter().any(|t| t == &task_id)
                {
                    item.care.completed_task_ids.push(task_id.clone());
                    item.care.completed_task_ids.sort();
                }
                item.updated_at_ms = item.updated_at_ms.max(ev.timestamp_ms);

                let lower = task_id.to_ascii_lowercase();
                let is_cond = is_cond_flag
                    || lower.contains("condition")
                    || lower.contains("wax")
                    || lower.contains("renovateur");
                if is_cond {
                    item.care.wears_since_conditioning = 0;
                    item.care.rain_exposures_since_conditioning = 0;
                    item.care.needs_conditioning_alert = false;
                    item.care.conditioning_alert_message = None;
                    item.care.last_conditioned_at_ms = Some(
                        item.care
                            .last_conditioned_at_ms
                            .map_or(ev.timestamp_ms, |prev| prev.max(ev.timestamp_ms)),
                    );
                }
            }
            _ => {}
        }
    }

    if let Some(ms) = item.last_worn_ms {
        item.last_worn_label = Some(format_timestamp_label(ms));
    }
}

fn resolve_winner_record_json(entity_map: &LoroMap) -> (i64, Option<String>) {
    if let Some(peer_revs) = get_child_map(entity_map, "peer_revs") {
        let mut best: Option<((i64, i64, String), String)> = None;
        peer_revs.for_each(|peer_id, voc| {
            if let Ok(LoroValue::List(list)) = voc.into_value() {
                if list.len() >= 3 {
                    let ts = as_i64(&list[0]).unwrap_or(0);
                    let seq = as_i64(&list[1]).unwrap_or(0);
                    if let Some(json_str) = as_str(&list[2]) {
                        let rank = (ts, seq, peer_id.to_string());
                        let take = match &best {
                            Some((best_rank, _)) => &rank > best_rank,
                            None => true,
                        };
                        if take {
                            best = Some((rank, json_str));
                        }
                    }
                }
            }
        });
        if let Some(((ts, _, _), json_str)) = best {
            return (ts, Some(json_str));
        }
    }

    let ts = get_map_i64(entity_map, "updated_at_ms").unwrap_or(0);
    let json_opt = entity_map
        .get("record_json")
        .and_then(|v| v.into_value().ok())
        .and_then(|v| as_str(&v));
    (ts, json_opt)
}

fn resolve_exact_hash_path_on_disk(
    blobs: &crate::vault::media_blob::MediaBlobStore,
    blake3_hash: &str,
) -> Option<PathBuf> {
    if blake3_hash.len() != 64 || !blake3_hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let shard = blobs.blobs_dir.join(&blake3_hash[0..2]);
    let manifest_path = shard.join(format!("{blake3_hash}.json"));
    if let Ok(raw) = std::fs::read(&manifest_path) {
        if let Ok(asset) = serde_json::from_slice::<MediaAsset>(&raw) {
            let direct = PathBuf::from(&asset.original_path);
            if direct.is_file() {
                return Some(direct);
            }
            if let Some(fname) = direct.file_name() {
                let candidate = shard.join(fname);
                if candidate.is_file() {
                    return Some(candidate);
                }
            }
        }
    }
    for ext in ["png", "jpg", "webp", "bin"] {
        let candidate = shard.join(format!("{blake3_hash}.{ext}"));
        if candidate.is_file() {
            return Some(candidate);
        }
    }
    None
}

fn requires_cedar_rest_fields(category: GarmentCategory, fabric: FabricType) -> bool {
    category == GarmentCategory::Footwear
        || matches!(
            fabric,
            FabricType::ShellCordovan
                | FabricType::BoxCalf
                | FabricType::PebbleGrainCalf
                | FabricType::Suede
        )
}

fn is_conditioning_eligible_fields(category: GarmentCategory, fabric: FabricType) -> bool {
    category == GarmentCategory::Footwear
        || matches!(
            fabric,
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

fn get_child_map(parent: &LoroMap, key: &str) -> Option<LoroMap> {
    match parent.get(key)? {
        ValueOrContainer::Container(container) => container.into_map().ok(),
        ValueOrContainer::Value(_) => None,
    }
}

fn get_map_i64(map: &LoroMap, key: &str) -> Option<i64> {
    map.get(key)
        .and_then(|v| v.into_value().ok())
        .and_then(|v| as_i64(&v))
}

fn get_map_bool(map: &LoroMap, key: &str) -> Option<bool> {
    map.get(key)
        .and_then(|v| v.into_value().ok())
        .and_then(|v| as_bool(&v))
}

fn set_map_str_if_changed(map: &LoroMap, key: &str, val: &str) -> Result<(), AtelierError> {
    let unchanged = map
        .get(key)
        .and_then(|v| v.into_value().ok())
        .and_then(|v| as_str(&v))
        .is_some_and(|existing| existing == val);
    if !unchanged {
        map.insert(key, val).map_err(map_loro_err)?;
    }
    Ok(())
}

fn set_map_i64_if_changed(map: &LoroMap, key: &str, val: i64) -> Result<(), AtelierError> {
    if get_map_i64(map, key) != Some(val) {
        map.insert(key, val).map_err(map_loro_err)?;
    }
    Ok(())
}

fn set_map_bool_if_changed(map: &LoroMap, key: &str, val: bool) -> Result<(), AtelierError> {
    if get_map_bool(map, key) != Some(val) {
        map.insert(key, val).map_err(map_loro_err)?;
    }
    Ok(())
}

fn as_i64(val: &LoroValue) -> Option<i64> {
    match val {
        LoroValue::I64(n) => Some(*n),
        LoroValue::Double(f) => Some(*f as i64),
        _ => None,
    }
}

fn as_bool(val: &LoroValue) -> Option<bool> {
    match val {
        LoroValue::Bool(b) => Some(*b),
        _ => None,
    }
}

fn as_str(val: &LoroValue) -> Option<String> {
    match val {
        LoroValue::String(s) => Some(s.to_string()),
        _ => None,
    }
}

fn map_loro_err(e: loro::LoroError) -> AtelierError {
    AtelierError::SyncError {
        reason: format!("Loro CRDT operation failed: {e}"),
    }
}

fn map_serde_err(e: serde_json::Error) -> AtelierError {
    AtelierError::SyncError {
        reason: format!("CRDT JSON encoding error: {e}"),
    }
}

pub(crate) fn write_file_atomic(target: &Path, bytes: &[u8]) -> Result<(), AtelierError> {
    if let Some(parent) = target.parent() {
        std::fs::create_dir_all(parent).map_err(|e| AtelierError::SyncError {
            reason: format!("Failed creating sync directory {}: {e}", parent.display()),
        })?;
    }
    let parent = target.parent().unwrap_or_else(|| Path::new("."));
    let fname = target
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("sync_state");
    let tmp = parent.join(format!(
        ".tmp_sync_{}_{}",
        fname,
        uuid::Uuid::new_v4().simple()
    ));
    std::fs::write(&tmp, bytes).map_err(|e| AtelierError::SyncError {
        reason: format!("Failed writing temporary sync file {}: {e}", tmp.display()),
    })?;
    if let Err(e) = std::fs::rename(&tmp, target) {
        let _ = std::fs::remove_file(&tmp);
        return Err(AtelierError::SyncError {
            reason: format!(
                "Failed committing sync file {} -> {}: {e}",
                tmp.display(),
                target.display()
            ),
        });
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::analytics::{apply_care_completion, apply_wear_event};

    fn sample_boot(id: &str) -> ItemRecord {
        let oklch = OklchColor::from_hex("#4A2E1B");
        ItemRecord {
            id: id.to_string(),
            name: "Indy Boot 403".to_string(),
            brand: "Alden".to_string(),
            category: GarmentCategory::Footwear,
            category_label: "Footwear".to_string(),
            size_label: "9.5D US".to_string(),
            status: GarmentStatus::Owned,
            season: SeasonTag::FallWinter,
            favorite: false,
            notes: "Chromexcel".to_string(),
            material: MaterialProfile {
                color_name: "Brown".to_string(),
                oklch_primary: oklch.clone(),
                oklch_palette: vec![oklch],
                fabric_type: FabricType::BoxCalf,
                sheen: 0.72,
                roughness: 0.26,
                fiber_composition: Some("Horween CXL".to_string()),
            },
            financials: AcquisitionFinancials {
                price_minor: Some(64500),
                retail_price_minor: Some(68500),
                shipping_minor: Some(1500),
                duty_usd_minor: Some(0),
                currency: CurrencyCode::Usd,
                computed_landed_minor: Some(66000),
            },
            shipment: ShipmentProvenance {
                order_ref: "ALD-403".to_string(),
                order_date: "2026-10-01".to_string(),
                carrier: "UPS".to_string(),
                tracking: "1Z999".to_string(),
                tracking_url: None,
            },
            care: CareStateSnapshot {
                completed_task_ids: vec![],
                last_conditioned_at_ms: None,
                cedar_rest_until_ms: None,
                wears_since_conditioning: 0,
                rain_exposures_since_conditioning: 0,
                needs_conditioning_alert: false,
                conditioning_alert_message: None,
            },
            media: vec![],
            wear_count: 0,
            last_worn_ms: None,
            last_worn_label: None,
            embedding_siglip2: None,
            created_at_ms: 1_760_000_000_000,
            updated_at_ms: 1_760_000_000_000,
        }
    }

    #[test]
    fn test_crdt_concurrent_wear_logs_media_and_field_merge() {
        let tmp = tempfile::tempdir().unwrap();
        let mut doc_a =
            AtelierCrdtDocument::load_or_init(&tmp.path().join("a/sync_state.loro")).unwrap();
        let mut doc_b =
            AtelierCrdtDocument::load_or_init(&tmp.path().join("b/sync_state.loro")).unwrap();

        // Seed shared baseline boot into Mac A and sync initial snapshot to Mac B.
        let base_boot = sample_boot("boot-403");
        doc_a
            .ingest_records(std::slice::from_ref(&base_boot), &[], &[], &[])
            .unwrap();
        let init_snap = doc_a.export_snapshot().unwrap();
        doc_b.import_peer_snapshot(&init_snap).unwrap();

        // Concurrently on Mac A: +1 Rain wear, mark favorite = true, attach photo A, complete brush task.
        let mut boot_a = base_boot.clone();
        boot_a.favorite = true;
        boot_a.media.push(MediaAsset {
            blake3_hash: "a".repeat(64),
            original_path: "/mac_a/a.png".to_string(),
            cutout_hash: None,
            cutout_path: None,
            mipmaps: vec![],
            captured_at_ms: 1_760_010_000_000,
            role: MediaRole::Primary,
            homography_dx: 0.0,
            homography_dy: 0.0,
            homography_rotation_rad: 0.0,
        });
        let ev_wear_a = apply_wear_event(
            &mut boot_a,
            None,
            WeatherExposure::Rain,
            1_760_010_000_000,
        );
        let ev_care_a = apply_care_completion(&mut boot_a, "horsehair-brush", false, 1_760_010_500_000);
        doc_a
            .ingest_records(&[boot_a], &[ev_wear_a, ev_care_a], &[], &[])
            .unwrap();

        // Concurrently on Mac B: +1 Rain wear, edit notes, attach patina photo B, complete cedar tree task.
        let mut boot_b = base_boot.clone();
        boot_b.notes = "Patina developing nicely".to_string();
        boot_b.media.push(MediaAsset {
            blake3_hash: "b".repeat(64),
            original_path: "/mac_b/b.png".to_string(),
            cutout_hash: None,
            cutout_path: None,
            mipmaps: vec![],
            captured_at_ms: 1_760_020_000_000,
            role: MediaRole::Patina,
            homography_dx: 0.0,
            homography_dy: 0.0,
            homography_rotation_rad: 0.0,
        });
        let ev_wear_b = apply_wear_event(
            &mut boot_b,
            None,
            WeatherExposure::Rain,
            1_760_020_000_000,
        );
        let ev_care_b = apply_care_completion(&mut boot_b, "insert-cedar-trees", false, 1_760_020_500_000);
        doc_b
            .ingest_records(&[boot_b], &[ev_wear_b, ev_care_b], &[], &[])
            .unwrap();

        // Exchange Loro CRDT snapshots bidirectionally.
        let snap_a = doc_a.export_snapshot().unwrap();
        let snap_b = doc_b.export_snapshot().unwrap();
        doc_a.import_peer_snapshot(&snap_b).unwrap();
        doc_b.import_peer_snapshot(&snap_a).unwrap();

        let state_a = doc_a.materialize_state().unwrap();
        let state_b = doc_b.materialize_state().unwrap();
        assert_eq!(state_a.items, state_b.items);
        assert_eq!(state_a.events.len(), 4);

        let merged = &state_a.items[0];
        assert_eq!(merged.wear_count, 2, "Both concurrent +1 Wear logs must survive");
        assert_eq!(merged.last_worn_ms, Some(1_760_020_000_000));
        assert!(merged.favorite, "Mac A favorite mutation preserved");
        assert_eq!(merged.notes, "Patina developing nicely", "Mac B notes mutation preserved");
        assert_eq!(merged.media.len(), 2, "Media BLAKE3 assets unioned");
        assert_eq!(
            merged.care.completed_task_ids,
            vec!["horsehair-brush".to_string(), "insert-cedar-trees".to_string()]
        );
        // 2 Rain exposures across Mac A + Mac B triggers the conditioning alert on the merged Care State Machine!
        assert_eq!(merged.care.rain_exposures_since_conditioning, 2);
        assert!(merged.care.needs_conditioning_alert);
    }
}
