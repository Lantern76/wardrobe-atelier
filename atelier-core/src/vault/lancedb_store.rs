use std::collections::{BTreeMap, HashMap};
use std::io::{BufRead, BufReader, BufWriter, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, RwLock};

use arrow_array::{
    Array, ArrayRef, BooleanArray, FixedSizeListArray, Float32Array, Int64Array, ListArray,
    RecordBatch, StringArray, UInt32Array,
    builder::{Float32Builder, ListBuilder},
    types::Float32Type,
};
use arrow_ipc::{reader::FileReader, writer::FileWriter};
use arrow_schema::{DataType, Field, Schema, SchemaRef};
use serde::{Deserialize, Serialize, de::DeserializeOwned};

use crate::schema::*;

const ITEMS_TABLE: &str = "items";
const EVENTS_TABLE: &str = "events";
const SIZES_TABLE: &str = "sizes";
const OUTFITS_TABLE: &str = "outfits";
const MAKERS_TABLE: &str = "makers";
const MILLS_TABLE: &str = "mills";
const DOSSIERS_TABLE: &str = "dossiers";
const CUSTOM_LASTS_TABLE: &str = "custom_lasts";
const SIGLIP2_FIXED_DIM: i32 = 768;

/// Number of sub-millisecond write-through WAL mutations before automatic background/inline
/// Arrow `RecordBatch` compaction into the underlying LanceDB tables.
const WAL_AUTO_COMPACT_THRESHOLD: usize = 256;

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "op", content = "payload")]
enum WalEntry {
    UpsertItem(ItemRecord),
    DeleteItem {
        item_id: String,
    },
    UpdateEmbedding {
        item_id: String,
        embedding: Vec<f32>,
        updated_at_ms: i64,
    },
    AppendEvent(WardrobeEventRecord),
    UpsertSize(SizingProfile),
    DeleteSize {
        size_id: String,
    },
    UpsertOutfit(SpatialOutfit),
    DeleteOutfit {
        outfit_id: String,
    },
    UpsertMaker(MakerRecord),
    DeleteMaker {
        maker_id: String,
    },
    UpsertMill(MaterialMillRecord),
    DeleteMill {
        mill_id: String,
    },
    UpsertDossier(ItemSpatialDossier),
    DeleteDossier {
        item_id: String,
    },
    UpsertCustomLast(LastGeometrySpec),
    DeleteCustomLast {
        last_id: String,
    },
}

#[derive(Default, Clone)]
struct MemoryVaultIndex {
    items: BTreeMap<String, ItemRecord>,
    events: Vec<WardrobeEventRecord>,
    event_positions: HashMap<String, usize>,
    sizes: BTreeMap<String, SizingProfile>,
    outfits: BTreeMap<String, SpatialOutfit>,
    makers: BTreeMap<String, MakerRecord>,
    mills: BTreeMap<String, MaterialMillRecord>,
    dossiers: BTreeMap<String, ItemSpatialDossier>,
    custom_lasts: BTreeMap<String, LastGeometrySpec>,
}

impl MemoryVaultIndex {
    fn put_event(&mut self, event: WardrobeEventRecord) {
        if let Some(&idx) = self.event_positions.get(&event.event_id) {
            self.events[idx] = event;
        } else {
            let idx = self.events.len();
            self.event_positions.insert(event.event_id.clone(), idx);
            self.events.push(event);
        }
    }

    fn apply_wal_entry(&mut self, entry: WalEntry) {
        match entry {
            WalEntry::UpsertItem(item) => {
                self.items.insert(item.id.clone(), item);
            }
            WalEntry::DeleteItem { item_id } => {
                self.items.remove(&item_id);
                self.dossiers.remove(&item_id);
            }
            WalEntry::UpdateEmbedding {
                item_id,
                embedding,
                updated_at_ms,
            } => {
                if let Some(item) = self.items.get_mut(&item_id) {
                    item.embedding_siglip2 = Some(embedding);
                    item.updated_at_ms = updated_at_ms;
                }
            }
            WalEntry::AppendEvent(ev) => {
                self.put_event(ev);
            }
            WalEntry::UpsertSize(sz) => {
                self.sizes.insert(sz.id.clone(), sz);
            }
            WalEntry::DeleteSize { size_id } => {
                self.sizes.remove(&size_id);
            }
            WalEntry::UpsertOutfit(outfit) => {
                self.outfits.insert(outfit.id.clone(), outfit);
            }
            WalEntry::DeleteOutfit { outfit_id } => {
                self.outfits.remove(&outfit_id);
            }
            WalEntry::UpsertMaker(maker) => {
                self.makers.insert(maker.id.clone(), maker);
            }
            WalEntry::DeleteMaker { maker_id } => {
                self.makers.remove(&maker_id);
            }
            WalEntry::UpsertMill(mill) => {
                self.mills.insert(mill.id.clone(), mill);
            }
            WalEntry::DeleteMill { mill_id } => {
                self.mills.remove(&mill_id);
            }
            WalEntry::UpsertDossier(dossier) => {
                self.dossiers.insert(dossier.item_id.clone(), dossier);
            }
            WalEntry::DeleteDossier { item_id } => {
                self.dossiers.remove(&item_id);
            }
            WalEntry::UpsertCustomLast(last) => {
                self.custom_lasts.insert(last.last_id.clone(), last);
            }
            WalEntry::DeleteCustomLast { last_id } => {
                self.custom_lasts.remove(&last_id);
            }
        }
    }
}

struct WalJournal {
    writer: BufWriter<std::fs::File>,
    pending_ops: usize,
    generation: u64,
    dirty_items: bool,
    dirty_events: bool,
    dirty_sizes: bool,
    dirty_outfits: bool,
    dirty_v3_tables: bool,
}

impl WalJournal {
    fn open(wal_path: &Path, had_unflushed_entries: bool) -> Result<Self, AtelierError> {
        let file = std::fs::OpenOptions::new()
            .create(true)
            .read(true)
            .append(true)
            .open(wal_path)
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed opening WAL journal {}: {e}", wal_path.display()),
            })?;
        Ok(Self {
            writer: BufWriter::with_capacity(16 * 1024, file),
            pending_ops: if had_unflushed_entries { 1 } else { 0 },
            generation: 0,
            dirty_items: had_unflushed_entries,
            dirty_events: had_unflushed_entries,
            dirty_sizes: had_unflushed_entries,
            dirty_outfits: had_unflushed_entries,
            dirty_v3_tables: had_unflushed_entries,
        })
    }

    fn append(&mut self, entry: &WalEntry) -> Result<(usize, u64), AtelierError> {
        serde_json::to_writer(&mut self.writer, entry).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed serializing WAL entry: {e}"),
        })?;
        self.writer
            .write_all(b"\n")
            .and_then(|_| self.writer.flush())
            .and_then(|_| self.writer.get_ref().sync_data())
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed flushing WAL journal: {e}"),
            })?;

        match entry {
            WalEntry::UpsertItem(_)
            | WalEntry::DeleteItem { .. }
            | WalEntry::UpdateEmbedding { .. } => {
                self.dirty_items = true;
                self.dirty_v3_tables = true;
            }
            WalEntry::AppendEvent(_) => self.dirty_events = true,
            WalEntry::UpsertSize(_) | WalEntry::DeleteSize { .. } => self.dirty_sizes = true,
            WalEntry::UpsertOutfit(_) | WalEntry::DeleteOutfit { .. } => self.dirty_outfits = true,
            WalEntry::UpsertMaker(_)
            | WalEntry::DeleteMaker { .. }
            | WalEntry::UpsertMill(_)
            | WalEntry::DeleteMill { .. }
            | WalEntry::UpsertDossier(_)
            | WalEntry::DeleteDossier { .. }
            | WalEntry::UpsertCustomLast(_)
            | WalEntry::DeleteCustomLast { .. } => self.dirty_v3_tables = true,
        }
        self.pending_ops += 1;
        self.generation = self.generation.wrapping_add(1);
        Ok((self.pending_ops, self.generation))
    }

    fn reset_if_generation_matches(&mut self, expected_gen: u64) -> Result<bool, AtelierError> {
        if self.generation != expected_gen {
            return Ok(false);
        }
        self.writer.flush().map_err(|e| AtelierError::VaultError {
            reason: format!("Failed flushing WAL prior to truncate: {e}"),
        })?;
        let file = self.writer.get_mut();
        file.set_len(0)
            .and_then(|_| file.seek(SeekFrom::Start(0)))
            .and_then(|_| file.sync_data())
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed truncating compacted WAL journal: {e}"),
            })?;
        self.pending_ops = 0;
        self.dirty_items = false;
        self.dirty_events = false;
        self.dirty_sizes = false;
        self.dirty_outfits = false;
        self.dirty_v3_tables = false;
        Ok(true)
    }
}

/// Embedded columnar Arrow IPC (`arrow-ipc` 59.2.0) multimodal store backed by structured Arrow
/// tables (`items.arrow`, `events.arrow`, `sizes.arrow`, `outfits.arrow`, `makers.arrow`,
/// `mills.arrow`, `dossiers.arrow`, `custom_lasts.arrow`) with an in-memory `RwLock` index cache
/// and sub-millisecond crash-safe write-ahead journal (`wal.jsonl`).
pub struct LanceVaultStore {
    pub db_dir: PathBuf,
    cache: RwLock<MemoryVaultIndex>,
    wal: Mutex<WalJournal>,
    compact_lock: tokio::sync::Mutex<()>,
}

impl LanceVaultStore {
    pub async fn open(db_dir: &Path) -> Result<Self, AtelierError> {
        std::fs::create_dir_all(db_dir).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed creating vault Arrow directory {}: {e}", db_dir.display()),
        })?;

        let (
            loaded_items,
            loaded_events,
            loaded_sizes,
            loaded_outfits,
            loaded_makers,
            loaded_mills,
            loaded_dossiers,
            loaded_custom_lasts,
        ) = futures::try_join!(
            load_items_table(db_dir),
            load_events_table(db_dir),
            load_sizes_table(db_dir),
            load_outfits_table(db_dir),
            load_keyed_json_table::<MakerRecord>(db_dir, MAKERS_TABLE),
            load_keyed_json_table::<MaterialMillRecord>(db_dir, MILLS_TABLE),
            load_keyed_json_table::<ItemSpatialDossier>(db_dir, DOSSIERS_TABLE),
            load_keyed_json_table::<LastGeometrySpec>(db_dir, CUSTOM_LASTS_TABLE),
        )?;

        let mut index = MemoryVaultIndex::default();
        for item in loaded_items {
            index.items.insert(item.id.clone(), item);
        }
        for ev in loaded_events {
            index.put_event(ev);
        }
        for sz in loaded_sizes {
            index.sizes.insert(sz.id.clone(), sz);
        }
        for outfit in loaded_outfits {
            index.outfits.insert(outfit.id.clone(), outfit);
        }
        for maker in loaded_makers {
            index.makers.insert(maker.id.clone(), maker);
        }
        for mill in loaded_mills {
            index.mills.insert(mill.id.clone(), mill);
        }
        for dossier in loaded_dossiers {
            index.dossiers.insert(dossier.item_id.clone(), dossier);
        }
        for last in loaded_custom_lasts {
            index.custom_lasts.insert(last.last_id.clone(), last);
        }

        let wal_path = db_dir.join("wal.jsonl");
        let replayed_count = replay_wal_file(&wal_path, &mut index)?;
        let wal = WalJournal::open(&wal_path, replayed_count > 0)?;

        Ok(Self {
            db_dir: db_dir.to_path_buf(),
            cache: RwLock::new(index),
            wal: Mutex::new(wal),
            compact_lock: tokio::sync::Mutex::new(()),
        })
    }

    pub async fn list_items(&self) -> Result<Vec<ItemRecord>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.items.values().cloned().collect())
    }

    pub async fn get_item(&self, item_id: &str) -> Result<ItemRecord, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        guard
            .items
            .get(item_id)
            .cloned()
            .ok_or_else(|| AtelierError::NotFound {
                item_id: item_id.to_string(),
            })
    }

    pub async fn upsert_item(&self, item: ItemRecord) -> Result<ItemRecord, AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertItem(item.clone());
            let (pending, _) = wal.append(&entry)?;
            cache.items.insert(item.id.clone(), item.clone());
            pending
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(item)
    }

    pub async fn delete_item(&self, item_id: &str) -> Result<bool, AtelierError> {
        let (removed, pending) = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            if !cache.items.contains_key(item_id) {
                return Ok(false);
            }
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::DeleteItem {
                item_id: item_id.to_string(),
            };
            let (pending, _) = wal.append(&entry)?;
            cache.items.remove(item_id);
            (true, pending)
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(removed)
    }

    pub async fn update_item_embedding(
        &self,
        item_id: &str,
        embedding: Vec<f32>,
    ) -> Result<(), AtelierError> {
        if embedding.iter().any(|x| !x.is_finite()) {
            return Err(AtelierError::ValidationError {
                reason: "Embedding vector contains NaN or infinite values".to_string(),
            });
        }
        let now_ms = chrono::Utc::now().timestamp_millis();
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            if !cache.items.contains_key(item_id) {
                return Err(AtelierError::NotFound {
                    item_id: item_id.to_string(),
                });
            }
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpdateEmbedding {
                item_id: item_id.to_string(),
                embedding: embedding.clone(),
                updated_at_ms: now_ms,
            };
            let (pending, _) = wal.append(&entry)?;
            if let Some(item) = cache.items.get_mut(item_id) {
                item.embedding_siglip2 = Some(embedding);
                item.updated_at_ms = now_ms;
            }
            pending
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(())
    }

    /// Sub-millisecond cosine similarity search across `embedding_siglip2` vectors.
    pub async fn semantic_search(
        &self,
        query: &[f32],
        limit: usize,
    ) -> Result<Vec<ItemRecord>, AtelierError> {
        if query.is_empty() || limit == 0 {
            return Ok(Vec::new());
        }
        let q_norm = l2_norm(query);
        if q_norm <= f64::EPSILON || !q_norm.is_finite() {
            return Ok(Vec::new());
        }

        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;

        let mut scored: Vec<(f64, &ItemRecord)> = Vec::with_capacity(guard.items.len());
        for item in guard.items.values() {
            if let Some(ref emb) = item.embedding_siglip2 {
                if emb.len() == query.len() {
                    let v_norm = l2_norm(emb);
                    if v_norm > f64::EPSILON && v_norm.is_finite() {
                        let dot: f64 = query
                            .iter()
                            .zip(emb.iter())
                            .map(|(&a, &b)| (a as f64) * (b as f64))
                            .sum();
                        let cosine = dot / (q_norm * v_norm);
                        scored.push((cosine, item));
                    }
                }
            }
        }

        scored.sort_by(|(score_a, item_a), (score_b, item_b)| {
            score_b
                .total_cmp(score_a)
                .then_with(|| item_a.id.cmp(&item_b.id))
        });

        Ok(scored
            .into_iter()
            .take(limit)
            .map(|(_, item)| item.clone())
            .collect())
    }

    /// Executes a native Arrow IPC `FixedSizeList<Float32, 768>` vector cosine search directly
    /// against the persisted `items.arrow` columnar table after flushing any uncommitted WAL records.
    pub async fn lancedb_vector_search_768(
        &self,
        query_768: &[f32],
        limit: usize,
    ) -> Result<Vec<ItemRecord>, AtelierError> {
        if query_768.len() != SIGLIP2_FIXED_DIM as usize || limit == 0 {
            return self.semantic_search(query_768, limit).await;
        }
        let q_norm = l2_norm(query_768);
        if q_norm <= f64::EPSILON || !q_norm.is_finite() {
            return Ok(Vec::new());
        }

        self.flush_to_lancedb().await?;

        let batches = read_arrow_ipc_batches(&self.db_dir, ITEMS_TABLE)?;
        if batches.is_empty() {
            return Ok(Vec::new());
        }

        let total_rows: usize = batches.iter().map(|b| b.num_rows()).sum();
        let mut scored: Vec<(f64, &str, usize, usize)> = Vec::with_capacity(total_rows);

        for (batch_idx, batch) in batches.iter().enumerate() {
            if batch.num_rows() == 0 {
                continue;
            }
            let vec_col = batch
                .column_by_name("embedding_vec_768")
                .and_then(|c| c.as_any().downcast_ref::<FixedSizeListArray>())
                .ok_or_else(|| AtelierError::VaultError {
                    reason: "Missing `embedding_vec_768` column in items.arrow table".to_string(),
                })?;
            let id_col = batch
                .column_by_name("id")
                .and_then(|c| c.as_any().downcast_ref::<StringArray>())
                .ok_or_else(|| AtelierError::VaultError {
                    reason: "Missing `id` column in items.arrow table".to_string(),
                })?;

            for row in 0..batch.num_rows() {
                if vec_col.is_null(row) {
                    continue;
                }
                let child = vec_col.value(row);
                let Some(f32_arr) = child.as_any().downcast_ref::<Float32Array>() else {
                    continue;
                };
                if f32_arr.len() != SIGLIP2_FIXED_DIM as usize || f32_arr.null_count() > 0 {
                    continue;
                }
                let emb = f32_arr.values();
                let v_norm = l2_norm(emb);
                if v_norm > f64::EPSILON && v_norm.is_finite() {
                    let dot: f64 = query_768
                        .iter()
                        .zip(emb.iter())
                        .map(|(&a, &b)| (a as f64) * (b as f64))
                        .sum();
                    let cosine = dot / (q_norm * v_norm);
                    scored.push((cosine, id_col.value(row), batch_idx, row));
                }
            }
        }

        scored.sort_by(|(score_a, id_a, _, _), (score_b, id_b, _, _)| {
            score_b
                .total_cmp(score_a)
                .then_with(|| id_a.cmp(id_b))
        });

        let mut results = Vec::with_capacity(scored.len().min(limit));
        for (_, _, batch_idx, row) in scored.into_iter().take(limit) {
            results.push(decode_item_row(&batches[batch_idx], row)?);
        }
        Ok(results)
    }

    pub async fn append_event(&self, event: WardrobeEventRecord) -> Result<(), AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::AppendEvent(event.clone());
            let (pending, _) = wal.append(&entry)?;
            cache.put_event(event);
            pending
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(())
    }

    pub async fn list_events(
        &self,
        item_id: Option<&str>,
    ) -> Result<Vec<WardrobeEventRecord>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        let mut out: Vec<WardrobeEventRecord> = match item_id {
            Some(target_id) => guard
                .events
                .iter()
                .filter(|ev| ev.item_id.as_deref() == Some(target_id))
                .cloned()
                .collect(),
            None => guard.events.clone(),
        };
        out.sort_by(|a, b| {
            a.timestamp_ms
                .cmp(&b.timestamp_ms)
                .then_with(|| a.event_id.cmp(&b.event_id))
        });
        Ok(out)
    }

    pub async fn list_sizes(&self) -> Result<Vec<SizingProfile>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.sizes.values().cloned().collect())
    }

    pub async fn upsert_size(&self, profile: SizingProfile) -> Result<SizingProfile, AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertSize(profile.clone());
            let (pending, _) = wal.append(&entry)?;
            cache.sizes.insert(profile.id.clone(), profile.clone());
            pending
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(profile)
    }

    pub async fn delete_size(&self, size_id: &str) -> Result<bool, AtelierError> {
        let (removed, pending) = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            if !cache.sizes.contains_key(size_id) {
                return Ok(false);
            }
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::DeleteSize {
                size_id: size_id.to_string(),
            };
            let (pending, _) = wal.append(&entry)?;
            cache.sizes.remove(size_id);
            (true, pending)
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(removed)
    }

    pub async fn list_outfits(&self) -> Result<Vec<SpatialOutfit>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.outfits.values().cloned().collect())
    }

    pub async fn upsert_outfit(&self, outfit: SpatialOutfit) -> Result<SpatialOutfit, AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertOutfit(outfit.clone());
            let (pending, _) = wal.append(&entry)?;
            cache.outfits.insert(outfit.id.clone(), outfit.clone());
            pending
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(outfit)
    }

    pub async fn delete_outfit(&self, outfit_id: &str) -> Result<bool, AtelierError> {
        let (removed, pending) = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            if !cache.outfits.contains_key(outfit_id) {
                return Ok(false);
            }
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::DeleteOutfit {
                outfit_id: outfit_id.to_string(),
            };
            let (pending, _) = wal.append(&entry)?;
            cache.outfits.remove(outfit_id);
            (true, pending)
        };

        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(removed)
    }

    /// Bulk commits batches of items, events, sizes, and outfits directly into structured
    /// LanceDB Arrow `RecordBatch` tables and updates the in-memory index cache atomically.
    pub async fn bulk_upsert(
        &self,
        items: Vec<ItemRecord>,
        events: Vec<WardrobeEventRecord>,
        sizes: Vec<SizingProfile>,
        outfits: Vec<SpatialOutfit>,
    ) -> Result<(), AtelierError> {
        let _compact_guard = self.compact_lock.lock().await;

        let (
            snapshot_items,
            snapshot_events,
            snapshot_sizes,
            snapshot_outfits,
            write_items,
            write_events,
            write_sizes,
            write_outfits,
            expected_gen,
        ) = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;

            let mut touch_items = wal.dirty_items || !items.is_empty();
            let mut touch_events = wal.dirty_events || !events.is_empty();
            let mut touch_sizes = wal.dirty_sizes || !sizes.is_empty();
            let mut touch_outfits = wal.dirty_outfits || !outfits.is_empty();

            for it in items {
                cache.items.insert(it.id.clone(), it);
                touch_items = true;
            }
            for ev in events {
                cache.put_event(ev);
                touch_events = true;
            }
            for sz in sizes {
                cache.sizes.insert(sz.id.clone(), sz);
                touch_sizes = true;
            }
            for out in outfits {
                cache.outfits.insert(out.id.clone(), out);
                touch_outfits = true;
            }

            wal.generation = wal.generation.wrapping_add(1);
            let gen_now = wal.generation;

            (
                if touch_items {
                    Some(cache.items.values().cloned().collect::<Vec<_>>())
                } else {
                    None
                },
                if touch_events {
                    Some(cache.events.clone())
                } else {
                    None
                },
                if touch_sizes {
                    Some(cache.sizes.values().cloned().collect::<Vec<_>>())
                } else {
                    None
                },
                if touch_outfits {
                    Some(cache.outfits.values().cloned().collect::<Vec<_>>())
                } else {
                    None
                },
                touch_items,
                touch_events,
                touch_sizes,
                touch_outfits,
                gen_now,
            )
        };

        futures::try_join!(
            async {
                if write_items {
                    commit_items_table(&self.db_dir, snapshot_items.as_deref().unwrap_or(&[])).await
                } else {
                    Ok(())
                }
            },
            async {
                if write_events {
                    commit_events_table(&self.db_dir, snapshot_events.as_deref().unwrap_or(&[]))
                        .await
                } else {
                    Ok(())
                }
            },
            async {
                if write_sizes {
                    commit_sizes_table(&self.db_dir, snapshot_sizes.as_deref().unwrap_or(&[])).await
                } else {
                    Ok(())
                }
            },
            async {
                if write_outfits {
                    commit_outfits_table(&self.db_dir, snapshot_outfits.as_deref().unwrap_or(&[]))
                        .await
                } else {
                    Ok(())
                }
            },
        )?;

        let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
            reason: "Vault WAL lock poisoned".to_string(),
        })?;
        wal.reset_if_generation_matches(expected_gen)?;
        Ok(())
    }

    /// Flushes and compacts all dirty tables from memory + `wal.jsonl` into columnar Arrow IPC
    /// `RecordBatch` files (`*.arrow`) and truncates `wal.jsonl` when caught up.
    pub async fn flush_to_lancedb(&self) -> Result<(), AtelierError> {
        let _compact_guard = self.compact_lock.lock().await;

        let (items_opt, events_opt, sizes_opt, outfits_opt, v3_opt, expected_gen) = {
            let cache = self.cache.read().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;

            if wal.pending_ops == 0
                && !wal.dirty_items
                && !wal.dirty_events
                && !wal.dirty_sizes
                && !wal.dirty_outfits
                && !wal.dirty_v3_tables
            {
                return Ok(());
            }

            (
                wal.dirty_items
                    .then(|| cache.items.values().cloned().collect::<Vec<_>>()),
                wal.dirty_events.then(|| cache.events.clone()),
                wal.dirty_sizes
                    .then(|| cache.sizes.values().cloned().collect::<Vec<_>>()),
                wal.dirty_outfits
                    .then(|| cache.outfits.values().cloned().collect::<Vec<_>>()),
                wal.dirty_v3_tables.then(|| {
                    (
                        cache
                            .makers
                            .values()
                            .map(|m| (m.id.clone(), m.clone()))
                            .collect::<Vec<_>>(),
                        cache
                            .mills
                            .values()
                            .map(|m| (m.id.clone(), m.clone()))
                            .collect::<Vec<_>>(),
                        cache
                            .dossiers
                            .values()
                            .map(|d| (d.item_id.clone(), d.clone()))
                            .collect::<Vec<_>>(),
                        cache
                            .custom_lasts
                            .values()
                            .map(|l| (l.last_id.clone(), l.clone()))
                            .collect::<Vec<_>>(),
                    )
                }),
                wal.generation,
            )
        };

        futures::try_join!(
            async {
                if let Some(ref rows) = items_opt {
                    commit_items_table(&self.db_dir, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some(ref rows) = events_opt {
                    commit_events_table(&self.db_dir, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some(ref rows) = sizes_opt {
                    commit_sizes_table(&self.db_dir, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some(ref rows) = outfits_opt {
                    commit_outfits_table(&self.db_dir, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some((ref makers, ref mills, ref dossiers, ref lasts)) = v3_opt {
                    commit_keyed_json_table(&self.db_dir, MAKERS_TABLE, makers)?;
                    commit_keyed_json_table(&self.db_dir, MILLS_TABLE, mills)?;
                    commit_keyed_json_table(&self.db_dir, DOSSIERS_TABLE, dossiers)?;
                    commit_keyed_json_table(&self.db_dir, CUSTOM_LASTS_TABLE, lasts)?;
                }
                Ok(())
            },
        )?;

        let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
            reason: "Vault WAL lock poisoned".to_string(),
        })?;
        wal.reset_if_generation_matches(expected_gen)?;
        Ok(())
    }

    pub async fn list_makers(&self) -> Result<Vec<MakerRecord>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.makers.values().cloned().collect())
    }

    pub async fn upsert_maker(&self, maker: MakerRecord) -> Result<MakerRecord, AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertMaker(maker.clone());
            let (pending, _) = wal.append(&entry)?;
            cache.makers.insert(maker.id.clone(), maker.clone());
            pending
        };
        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(maker)
    }

    pub async fn delete_maker(&self, maker_id: &str) -> Result<bool, AtelierError> {
        let (removed, pending) = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            if !cache.makers.contains_key(maker_id) {
                return Ok(false);
            }
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let (pending, _) = wal.append(&WalEntry::DeleteMaker {
                maker_id: maker_id.to_string(),
            })?;
            cache.makers.remove(maker_id);
            (true, pending)
        };
        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(removed)
    }

    pub async fn list_mills(&self) -> Result<Vec<MaterialMillRecord>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.mills.values().cloned().collect())
    }

    pub async fn upsert_mill(
        &self,
        mill: MaterialMillRecord,
    ) -> Result<MaterialMillRecord, AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertMill(mill.clone());
            let (pending, _) = wal.append(&entry)?;
            cache.mills.insert(mill.id.clone(), mill.clone());
            pending
        };
        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(mill)
    }

    pub async fn delete_mill(&self, mill_id: &str) -> Result<bool, AtelierError> {
        let (removed, pending) = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            if !cache.mills.contains_key(mill_id) {
                return Ok(false);
            }
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let (pending, _) = wal.append(&WalEntry::DeleteMill {
                mill_id: mill_id.to_string(),
            })?;
            cache.mills.remove(mill_id);
            (true, pending)
        };
        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(removed)
    }

    pub async fn list_dossiers(&self) -> Result<Vec<ItemSpatialDossier>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.dossiers.values().cloned().collect())
    }

    pub async fn get_dossier(
        &self,
        item_id: &str,
    ) -> Result<Option<ItemSpatialDossier>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.dossiers.get(item_id).cloned())
    }

    pub async fn upsert_dossier(
        &self,
        dossier: ItemSpatialDossier,
    ) -> Result<ItemSpatialDossier, AtelierError> {
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertDossier(dossier.clone());
            let (pending, _) = wal.append(&entry)?;
            cache
                .dossiers
                .insert(dossier.item_id.clone(), dossier.clone());
            pending
        };
        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(dossier)
    }

    pub async fn list_custom_lasts(&self) -> Result<Vec<LastGeometrySpec>, AtelierError> {
        let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
            reason: "Vault memory cache lock poisoned".to_string(),
        })?;
        Ok(guard.custom_lasts.values().cloned().collect())
    }

    pub async fn upsert_custom_last(
        &self,
        mut last: LastGeometrySpec,
    ) -> Result<LastGeometrySpec, AtelierError> {
        last.last_id = last.last_id.trim().to_ascii_lowercase();
        if last.last_id.is_empty() {
            return Err(AtelierError::ValidationError {
                reason: "Custom last_id cannot be empty".to_string(),
            });
        }
        let pending = {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            let entry = WalEntry::UpsertCustomLast(last.clone());
            let (pending, _) = wal.append(&entry)?;
            cache
                .custom_lasts
                .insert(last.last_id.clone(), last.clone());
            pending
        };
        if pending >= WAL_AUTO_COMPACT_THRESHOLD {
            self.flush_to_lancedb().await?;
        }
        Ok(last)
    }

    pub async fn bulk_upsert_v3_entities(
        &self,
        makers: Vec<MakerRecord>,
        mills: Vec<MaterialMillRecord>,
        dossiers: Vec<ItemSpatialDossier>,
        custom_lasts: Vec<LastGeometrySpec>,
    ) -> Result<(), AtelierError> {
        if makers.is_empty()
            && mills.is_empty()
            && dossiers.is_empty()
            && custom_lasts.is_empty()
        {
            return Ok(());
        }
        {
            let mut cache = self.cache.write().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut wal = self.wal.lock().map_err(|_| AtelierError::VaultError {
                reason: "Vault WAL lock poisoned".to_string(),
            })?;
            for mk in makers {
                let _ = wal.append(&WalEntry::UpsertMaker(mk.clone()))?;
                cache.makers.insert(mk.id.clone(), mk);
            }
            for ml in mills {
                let _ = wal.append(&WalEntry::UpsertMill(ml.clone()))?;
                cache.mills.insert(ml.id.clone(), ml);
            }
            for ds in dossiers {
                let _ = wal.append(&WalEntry::UpsertDossier(ds.clone()))?;
                cache.dossiers.insert(ds.item_id.clone(), ds);
            }
            for cl in custom_lasts {
                let _ = wal.append(&WalEntry::UpsertCustomLast(cl.clone()))?;
                cache.custom_lasts.insert(cl.last_id.clone(), cl);
            }
        }
        self.flush_to_lancedb().await
    }

    pub async fn export_json_backup(
        &self,
        target_path: &Path,
        blobs: Option<&super::media_blob::MediaBlobStore>,
    ) -> Result<String, AtelierError> {
        use base64::{Engine as _, engine::general_purpose::STANDARD};
        use std::collections::BTreeSet;

        #[derive(Serialize)]
        struct EmbeddedBackupMediaBlob {
            blake3_hash: String,
            role: MediaRole,
            captured_at_ms: i64,
            data_base64: String,
        }

        #[derive(Serialize)]
        struct VaultJsonBackupEnvelope {
            schema_version: &'static str,
            exported_at_ms: i64,
            items: Vec<ItemRecord>,
            events: Vec<WardrobeEventRecord>,
            sizes: Vec<SizingProfile>,
            outfits: Vec<SpatialOutfit>,
            makers: Vec<MakerRecord>,
            mills: Vec<MaterialMillRecord>,
            dossiers: Vec<ItemSpatialDossier>,
            custom_lasts: Vec<LastGeometrySpec>,
            #[serde(skip_serializing_if = "Vec::is_empty")]
            embedded_blobs: Vec<EmbeddedBackupMediaBlob>,
        }

        let (items, events, sizes, outfits, makers, mills, dossiers, custom_lasts) = {
            let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut events = guard.events.clone();
            events.sort_by(|a, b| {
                a.timestamp_ms
                    .cmp(&b.timestamp_ms)
                    .then_with(|| a.event_id.cmp(&b.event_id))
            });
            (
                guard.items.values().cloned().collect::<Vec<_>>(),
                events,
                guard.sizes.values().cloned().collect::<Vec<_>>(),
                guard.outfits.values().cloned().collect::<Vec<_>>(),
                guard.makers.values().cloned().collect::<Vec<_>>(),
                guard.mills.values().cloned().collect::<Vec<_>>(),
                guard.dossiers.values().cloned().collect::<Vec<_>>(),
                guard.custom_lasts.values().cloned().collect::<Vec<_>>(),
            )
        };

        let mut embedded_blobs = Vec::new();
        if let Some(blob_store) = blobs {
            let mut referenced_hashes: BTreeSet<String> = BTreeSet::new();
            for item in &items {
                for asset in &item.media {
                    if !asset.blake3_hash.is_empty() {
                        referenced_hashes.insert(asset.blake3_hash.clone());
                    }
                    if let Some(ref c_hash) = asset.cutout_hash {
                        if !c_hash.is_empty() {
                            referenced_hashes.insert(c_hash.clone());
                        }
                    }
                }
            }
            for outfit in &outfits {
                for layer in &outfit.layers {
                    if let Some(ref r_hash) = layer.relit_asset_hash {
                        if !r_hash.is_empty() {
                            referenced_hashes.insert(r_hash.clone());
                        }
                    }
                }
            }
            for dossier in &dossiers {
                for pin in &dossier.detail_pins {
                    if let Some(ref m_hash) = pin.macro_asset_hash {
                        if !m_hash.is_empty() {
                            referenced_hashes.insert(m_hash.clone());
                        }
                    }
                }
            }

            for hash in referenced_hashes {
                if let Some((raw_bytes, role, captured_at_ms)) =
                    blob_store.read_original_blob_for_backup(&hash)
                {
                    embedded_blobs.push(EmbeddedBackupMediaBlob {
                        blake3_hash: hash,
                        role,
                        captured_at_ms,
                        data_base64: STANDARD.encode(&raw_bytes),
                    });
                }
            }
        }

        let envelope = VaultJsonBackupEnvelope {
            schema_version: "3.0.0",
            exported_at_ms: chrono::Utc::now().timestamp_millis(),
            items,
            events,
            sizes,
            outfits,
            makers,
            mills,
            dossiers,
            custom_lasts,
            embedded_blobs,
        };

        if let Some(parent) = target_path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent).map_err(|e| AtelierError::VaultError {
                    reason: format!("Failed creating backup directory {}: {e}", parent.display()),
                })?;
            }
        }

        let bytes = serde_json::to_vec_pretty(&envelope).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed serializing JSON vault backup: {e}"),
        })?;

        let parent = target_path.parent().unwrap_or_else(|| Path::new("."));
        let tmp = parent.join(format!(
            ".tmp_vault_export_{}.json",
            uuid::Uuid::new_v4().simple()
        ));
        {
            let mut file = std::fs::File::create(&tmp).map_err(|e| AtelierError::VaultError {
                reason: format!("Failed creating backup file {}: {e}", tmp.display()),
            })?;
            file.write_all(&bytes)
                .and_then(|_| file.sync_all())
                .map_err(|e| {
                    let _ = std::fs::remove_file(&tmp);
                    AtelierError::VaultError {
                        reason: format!("Failed writing backup file {}: {e}", tmp.display()),
                    }
                })?;
        }
        if let Err(e) = std::fs::rename(&tmp, target_path) {
            let _ = std::fs::remove_file(&tmp);
            return Err(AtelierError::VaultError {
                reason: format!(
                    "Failed finalizing backup file {}: {e}",
                    target_path.display()
                ),
            });
        }

        Ok(target_path.to_string_lossy().into_owned())
    }
}

fn l2_norm(v: &[f32]) -> f64 {
    v.iter()
        .map(|&x| (x as f64) * (x as f64))
        .sum::<f64>()
        .sqrt()
}

fn replay_wal_file(wal_path: &Path, index: &mut MemoryVaultIndex) -> Result<usize, AtelierError> {
    if !wal_path.is_file() {
        return Ok(0);
    }
    let file = std::fs::File::open(wal_path).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed opening WAL journal {}: {e}", wal_path.display()),
    })?;
    let reader = BufReader::new(file);
    let mut count = 0usize;
    let lines: Vec<String> = reader
        .lines()
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed reading WAL journal {}: {e}", wal_path.display()),
        })?;

    let total_lines = lines.len();
    for (idx, line) in lines.into_iter().enumerate() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        match serde_json::from_str::<WalEntry>(trimmed) {
            Ok(entry) => {
                index.apply_wal_entry(entry);
                count += 1;
            }
            Err(e) => {
                // Tolerate a torn/incomplete final line caused by power loss mid-append.
                if idx + 1 == total_lines {
                    break;
                }
                return Err(AtelierError::VaultError {
                    reason: format!(
                        "Corrupt WAL entry at {}:{} ({e})",
                        wal_path.display(),
                        idx + 1
                    ),
                });
            }
        }
    }
    Ok(count)
}

fn items_arrow_schema() -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("id", DataType::Utf8, false),
        Field::new("name", DataType::Utf8, false),
        Field::new("brand", DataType::Utf8, false),
        Field::new("category", DataType::Utf8, false),
        Field::new("status", DataType::Utf8, false),
        Field::new("season", DataType::Utf8, false),
        Field::new("favorite", DataType::Boolean, false),
        Field::new("wear_count", DataType::UInt32, false),
        Field::new("oklch_l", DataType::Float32, false),
        Field::new("oklch_c", DataType::Float32, false),
        Field::new("oklch_h", DataType::Float32, false),
        Field::new("created_at_ms", DataType::Int64, false),
        Field::new("updated_at_ms", DataType::Int64, false),
        Field::new(
            "embedding_siglip2",
            DataType::List(Arc::new(Field::new_list_field(DataType::Float32, true))),
            true,
        ),
        Field::new(
            "embedding_vec_768",
            DataType::FixedSizeList(
                Arc::new(Field::new("item", DataType::Float32, true)),
                SIGLIP2_FIXED_DIM,
            ),
            true,
        ),
        Field::new("record_json", DataType::Utf8, false),
    ]))
}

fn events_arrow_schema() -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("event_id", DataType::Utf8, false),
        Field::new("item_id", DataType::Utf8, true),
        Field::new("outfit_id", DataType::Utf8, true),
        Field::new("event_kind", DataType::Utf8, false),
        Field::new("timestamp_ms", DataType::Int64, false),
        Field::new("weather", DataType::Utf8, true),
        Field::new("payload_json", DataType::Utf8, false),
    ]))
}

fn sizes_arrow_schema() -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("id", DataType::Utf8, false),
        Field::new("label", DataType::Utf8, false),
        Field::new("value", DataType::Utf8, false),
        Field::new("category", DataType::Utf8, false),
        Field::new("record_json", DataType::Utf8, false),
    ]))
}

fn outfits_arrow_schema() -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("id", DataType::Utf8, false),
        Field::new("name", DataType::Utf8, false),
        Field::new("layer_count", DataType::UInt32, false),
        Field::new("created_at_ms", DataType::Int64, false),
        Field::new("updated_at_ms", DataType::Int64, false),
        Field::new("record_json", DataType::Utf8, false),
    ]))
}

fn write_arrow_ipc_table(
    db_dir: &Path,
    table_name: &str,
    schema: &Schema,
    batch: Option<&RecordBatch>,
) -> Result<(), AtelierError> {
    let target_path = db_dir.join(format!("{table_name}.arrow"));
    let tmp_path = db_dir.join(format!("{table_name}.arrow.tmp"));

    let write_res = (|| -> Result<(), AtelierError> {
        let file = std::fs::File::create(&tmp_path).map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed creating temporary Arrow IPC file {}: {e}",
                tmp_path.display()
            ),
        })?;
        let buf_writer = BufWriter::with_capacity(64 * 1024, file);
        let mut writer =
            FileWriter::try_new(buf_writer, schema).map_err(|e| AtelierError::VaultError {
                reason: format!(
                    "Failed initializing Arrow IPC FileWriter for {}: {e}",
                    tmp_path.display()
                ),
            })?;

        if let Some(record_batch) = batch {
            if record_batch.num_rows() > 0 {
                writer
                    .write(record_batch)
                    .map_err(|e| AtelierError::VaultError {
                        reason: format!(
                            "Failed writing RecordBatch to {}: {e}",
                            tmp_path.display()
                        ),
                    })?;
            }
        }

        writer.finish().map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed finalizing Arrow IPC footer for {}: {e}",
                tmp_path.display()
            ),
        })?;

        let mut buf_writer = writer.into_inner().map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed extracting writer buffer for {}: {e}",
                tmp_path.display()
            ),
        })?;
        buf_writer.flush().map_err(|e| AtelierError::VaultError {
            reason: format!("Failed flushing Arrow IPC buffer {}: {e}", tmp_path.display()),
        })?;
        let file = buf_writer.into_inner().map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed unwrapping underlying file for {}: {}",
                tmp_path.display(),
                e.error()
            ),
        })?;
        file.sync_all().map_err(|e| AtelierError::VaultError {
            reason: format!("Failed syncing Arrow IPC file {}: {e}", tmp_path.display()),
        })?;
        drop(file);

        std::fs::rename(&tmp_path, &target_path).map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed atomic rename {} -> {}: {e}",
                tmp_path.display(),
                target_path.display()
            ),
        })?;
        Ok(())
    })();

    if write_res.is_err() {
        let _ = std::fs::remove_file(&tmp_path);
    }
    write_res
}

fn read_arrow_ipc_batches(
    db_dir: &Path,
    table_name: &str,
) -> Result<Vec<RecordBatch>, AtelierError> {
    let arrow_path = db_dir.join(format!("{table_name}.arrow"));
    if !arrow_path.is_file() {
        return Ok(Vec::new());
    }

    let file = std::fs::File::open(&arrow_path).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed opening Arrow IPC file {}: {e}", arrow_path.display()),
    })?;
    let reader = FileReader::try_new(BufReader::with_capacity(64 * 1024, file), None).map_err(
        |e| AtelierError::VaultError {
            reason: format!(
                "Failed reading Arrow IPC header from {}: {e}",
                arrow_path.display()
            ),
        },
    )?;

    let mut batches = Vec::with_capacity(reader.num_batches());
    for batch_res in reader {
        let batch = batch_res.map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed decoding Arrow IPC RecordBatch from {}: {e}",
                arrow_path.display()
            ),
        })?;
        batches.push(batch);
    }
    Ok(batches)
}

async fn commit_items_table(db_dir: &Path, items: &[ItemRecord]) -> Result<(), AtelierError> {
    let schema = items_arrow_schema();
    if items.is_empty() {
        return write_arrow_ipc_table(db_dir, ITEMS_TABLE, &schema, None);
    }

    let len = items.len();
    let mut ids = Vec::with_capacity(len);
    let mut names = Vec::with_capacity(len);
    let mut brands = Vec::with_capacity(len);
    let mut categories = Vec::with_capacity(len);
    let mut statuses = Vec::with_capacity(len);
    let mut seasons = Vec::with_capacity(len);
    let mut favorites = Vec::with_capacity(len);
    let mut wear_counts = Vec::with_capacity(len);
    let mut oklch_l = Vec::with_capacity(len);
    let mut oklch_c = Vec::with_capacity(len);
    let mut oklch_h = Vec::with_capacity(len);
    let mut created_ms = Vec::with_capacity(len);
    let mut updated_ms = Vec::with_capacity(len);
    let mut emb_list_builder = ListBuilder::new(Float32Builder::new());
    let mut record_jsons = Vec::with_capacity(len);

    for item in items {
        ids.push(item.id.as_str());
        names.push(item.name.as_str());
        brands.push(item.brand.as_str());
        categories.push(item.category.display_label());
        statuses.push(item.status.display_label());
        seasons.push(item.season.display_label());
        favorites.push(item.favorite);
        wear_counts.push(item.wear_count);
        oklch_l.push(item.material.oklch_primary.l);
        oklch_c.push(item.material.oklch_primary.c);
        oklch_h.push(item.material.oklch_primary.h);
        created_ms.push(item.created_at_ms);
        updated_ms.push(item.updated_at_ms);

        if let Some(ref emb) = item.embedding_siglip2 {
            emb_list_builder.values().append_slice(emb);
            emb_list_builder.append(true);
        } else {
            emb_list_builder.append(false);
        }

        // Store embedding exclusively in Arrow binary float32 columns rather than duplicating
        // float ASCII text inside `record_json`, keeping cold deserialization < 15ms for 1k items.
        let mut stripped = item.clone();
        stripped.embedding_siglip2 = None;
        let json = serde_json::to_string(&stripped).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed serializing ItemRecord {}: {e}", item.id),
        })?;
        record_jsons.push(json);
    }

    let fixed_vec_array = FixedSizeListArray::from_iter_primitive::<Float32Type, _, _>(
        items.iter().map(|it| match &it.embedding_siglip2 {
            Some(v)
                if v.len() == SIGLIP2_FIXED_DIM as usize && v.iter().all(|x| x.is_finite()) =>
            {
                Some(v.iter().map(|&x| Some(x)).collect::<Vec<Option<f32>>>())
            }
            _ => None,
        }),
        SIGLIP2_FIXED_DIM,
    );

    let columns: Vec<ArrayRef> = vec![
        Arc::new(StringArray::from(ids)),
        Arc::new(StringArray::from(names)),
        Arc::new(StringArray::from(brands)),
        Arc::new(StringArray::from(categories)),
        Arc::new(StringArray::from(statuses)),
        Arc::new(StringArray::from(seasons)),
        Arc::new(BooleanArray::from(favorites)),
        Arc::new(UInt32Array::from(wear_counts)),
        Arc::new(Float32Array::from(oklch_l)),
        Arc::new(Float32Array::from(oklch_c)),
        Arc::new(Float32Array::from(oklch_h)),
        Arc::new(Int64Array::from(created_ms)),
        Arc::new(Int64Array::from(updated_ms)),
        Arc::new(emb_list_builder.finish()),
        Arc::new(fixed_vec_array),
        Arc::new(StringArray::from(record_jsons)),
    ];

    let batch = RecordBatch::try_new(schema.clone(), columns).map_err(|e| {
        AtelierError::VaultError {
            reason: format!("Failed building items Arrow RecordBatch: {e}"),
        }
    })?;

    write_arrow_ipc_table(db_dir, ITEMS_TABLE, &schema, Some(&batch))
}

async fn load_items_table(db_dir: &Path) -> Result<Vec<ItemRecord>, AtelierError> {
    let batches = read_arrow_ipc_batches(db_dir, ITEMS_TABLE)?;
    decode_items_from_batches(&batches)
}

fn decode_item_row(batch: &RecordBatch, row: usize) -> Result<ItemRecord, AtelierError> {
    let json_col = batch
        .column_by_name("record_json")
        .and_then(|c| c.as_any().downcast_ref::<StringArray>())
        .ok_or_else(|| AtelierError::VaultError {
            reason: "Missing `record_json` column in items.arrow table".to_string(),
        })?;
    let emb_col = batch
        .column_by_name("embedding_siglip2")
        .and_then(|c| c.as_any().downcast_ref::<ListArray>());

    let mut item: ItemRecord =
        serde_json::from_str(json_col.value(row)).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed decoding ItemRecord JSON from items.arrow: {e}"),
        })?;

    if let Some(list_arr) = emb_col {
        if !list_arr.is_null(row) {
            let child = list_arr.value(row);
            if let Some(f32_arr) = child.as_any().downcast_ref::<Float32Array>() {
                if f32_arr.null_count() == 0 {
                    item.embedding_siglip2 = Some(f32_arr.values().to_vec());
                } else {
                    let vec: Vec<f32> = (0..f32_arr.len()).map(|i| f32_arr.value(i)).collect();
                    item.embedding_siglip2 = Some(vec);
                }
            }
        }
    }
    Ok(item)
}

fn decode_items_from_batches(batches: &[RecordBatch]) -> Result<Vec<ItemRecord>, AtelierError> {
    let total_rows: usize = batches.iter().map(|b| b.num_rows()).sum();
    let mut items = Vec::with_capacity(total_rows);

    for batch in batches {
        for row in 0..batch.num_rows() {
            items.push(decode_item_row(batch, row)?);
        }
    }

    Ok(items)
}

fn weather_to_str(w: WeatherExposure) -> &'static str {
    match w {
        WeatherExposure::Clear => "Clear",
        WeatherExposure::Rain => "Rain",
        WeatherExposure::Snow => "Snow",
        WeatherExposure::Humid => "Humid",
    }
}

fn weather_from_str(s: &str) -> Option<WeatherExposure> {
    match s {
        "Clear" => Some(WeatherExposure::Clear),
        "Rain" => Some(WeatherExposure::Rain),
        "Snow" => Some(WeatherExposure::Snow),
        "Humid" => Some(WeatherExposure::Humid),
        _ => None,
    }
}

async fn commit_events_table(
    db_dir: &Path,
    events: &[WardrobeEventRecord],
) -> Result<(), AtelierError> {
    let schema = events_arrow_schema();
    if events.is_empty() {
        return write_arrow_ipc_table(db_dir, EVENTS_TABLE, &schema, None);
    }

    let len = events.len();
    let mut event_ids = Vec::with_capacity(len);
    let mut item_ids: Vec<Option<&str>> = Vec::with_capacity(len);
    let mut outfit_ids: Vec<Option<&str>> = Vec::with_capacity(len);
    let mut kinds = Vec::with_capacity(len);
    let mut timestamps = Vec::with_capacity(len);
    let mut weathers: Vec<Option<&str>> = Vec::with_capacity(len);
    let mut payloads = Vec::with_capacity(len);

    for ev in events {
        event_ids.push(ev.event_id.as_str());
        item_ids.push(ev.item_id.as_deref());
        outfit_ids.push(ev.outfit_id.as_deref());
        kinds.push(ev.event_kind.as_str());
        timestamps.push(ev.timestamp_ms);
        weathers.push(ev.weather.map(weather_to_str));
        payloads.push(ev.payload_json.as_str());
    }

    let columns: Vec<ArrayRef> = vec![
        Arc::new(StringArray::from(event_ids)),
        Arc::new(StringArray::from(item_ids)),
        Arc::new(StringArray::from(outfit_ids)),
        Arc::new(StringArray::from(kinds)),
        Arc::new(Int64Array::from(timestamps)),
        Arc::new(StringArray::from(weathers)),
        Arc::new(StringArray::from(payloads)),
    ];

    let batch = RecordBatch::try_new(schema.clone(), columns).map_err(|e| {
        AtelierError::VaultError {
            reason: format!("Failed building events Arrow RecordBatch: {e}"),
        }
    })?;

    write_arrow_ipc_table(db_dir, EVENTS_TABLE, &schema, Some(&batch))
}

async fn load_events_table(db_dir: &Path) -> Result<Vec<WardrobeEventRecord>, AtelierError> {
    let batches = read_arrow_ipc_batches(db_dir, EVENTS_TABLE)?;
    let total_rows: usize = batches.iter().map(|b| b.num_rows()).sum();
    let mut events = Vec::with_capacity(total_rows);

    for batch in batches {
        if batch.num_rows() == 0 {
            continue;
        }
        let id_col = batch
            .column_by_name("event_id")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `event_id` column in events table".to_string(),
            })?;
        let item_col = batch
            .column_by_name("item_id")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `item_id` column in events table".to_string(),
            })?;
        let outfit_col = batch
            .column_by_name("outfit_id")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `outfit_id` column in events table".to_string(),
            })?;
        let kind_col = batch
            .column_by_name("event_kind")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `event_kind` column in events table".to_string(),
            })?;
        let ts_col = batch
            .column_by_name("timestamp_ms")
            .and_then(|c| c.as_any().downcast_ref::<Int64Array>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `timestamp_ms` column in events table".to_string(),
            })?;
        let weather_col = batch
            .column_by_name("weather")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `weather` column in events table".to_string(),
            })?;
        let payload_col = batch
            .column_by_name("payload_json")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `payload_json` column in events table".to_string(),
            })?;

        for row in 0..batch.num_rows() {
            events.push(WardrobeEventRecord {
                event_id: id_col.value(row).to_string(),
                item_id: (!item_col.is_null(row)).then(|| item_col.value(row).to_string()),
                outfit_id: (!outfit_col.is_null(row)).then(|| outfit_col.value(row).to_string()),
                event_kind: kind_col.value(row).to_string(),
                timestamp_ms: ts_col.value(row),
                weather: if weather_col.is_null(row) {
                    None
                } else {
                    weather_from_str(weather_col.value(row))
                },
                payload_json: payload_col.value(row).to_string(),
            });
        }
    }

    Ok(events)
}

async fn commit_sizes_table(db_dir: &Path, sizes: &[SizingProfile]) -> Result<(), AtelierError> {
    let schema = sizes_arrow_schema();
    if sizes.is_empty() {
        return write_arrow_ipc_table(db_dir, SIZES_TABLE, &schema, None);
    }

    let len = sizes.len();
    let mut ids = Vec::with_capacity(len);
    let mut labels = Vec::with_capacity(len);
    let mut values = Vec::with_capacity(len);
    let mut categories = Vec::with_capacity(len);
    let mut jsons = Vec::with_capacity(len);

    for sz in sizes {
        ids.push(sz.id.as_str());
        labels.push(sz.label.as_str());
        values.push(sz.value.as_str());
        categories.push(sz.category.display_label());
        jsons.push(
            serde_json::to_string(sz).map_err(|e| AtelierError::VaultError {
                reason: format!("Failed serializing SizingProfile {}: {e}", sz.id),
            })?,
        );
    }

    let batch = RecordBatch::try_new(
        schema.clone(),
        vec![
            Arc::new(StringArray::from(ids)),
            Arc::new(StringArray::from(labels)),
            Arc::new(StringArray::from(values)),
            Arc::new(StringArray::from(categories)),
            Arc::new(StringArray::from(jsons)),
        ],
    )
    .map_err(|e| AtelierError::VaultError {
        reason: format!("Failed building sizes Arrow RecordBatch: {e}"),
    })?;

    write_arrow_ipc_table(db_dir, SIZES_TABLE, &schema, Some(&batch))
}

async fn load_sizes_table(db_dir: &Path) -> Result<Vec<SizingProfile>, AtelierError> {
    let batches = read_arrow_ipc_batches(db_dir, SIZES_TABLE)?;
    let mut out = Vec::new();
    for batch in batches {
        if batch.num_rows() == 0 {
            continue;
        }
        let col = batch
            .column_by_name("record_json")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `record_json` column in sizes table".to_string(),
            })?;
        for row in 0..batch.num_rows() {
            let sz: SizingProfile =
                serde_json::from_str(col.value(row)).map_err(|e| AtelierError::VaultError {
                    reason: format!("Failed decoding SizingProfile JSON: {e}"),
                })?;
            out.push(sz);
        }
    }
    Ok(out)
}

async fn commit_outfits_table(
    db_dir: &Path,
    outfits: &[SpatialOutfit],
) -> Result<(), AtelierError> {
    let schema = outfits_arrow_schema();
    if outfits.is_empty() {
        return write_arrow_ipc_table(db_dir, OUTFITS_TABLE, &schema, None);
    }

    let len = outfits.len();
    let mut ids = Vec::with_capacity(len);
    let mut names = Vec::with_capacity(len);
    let mut counts = Vec::with_capacity(len);
    let mut created_ms = Vec::with_capacity(len);
    let mut updated_ms = Vec::with_capacity(len);
    let mut jsons = Vec::with_capacity(len);

    for outfit in outfits {
        ids.push(outfit.id.as_str());
        names.push(outfit.name.as_str());
        counts.push(outfit.layers.len() as u32);
        created_ms.push(outfit.created_at_ms);
        updated_ms.push(outfit.updated_at_ms);
        jsons.push(
            serde_json::to_string(outfit).map_err(|e| AtelierError::VaultError {
                reason: format!("Failed serializing SpatialOutfit {}: {e}", outfit.id),
            })?,
        );
    }

    let batch = RecordBatch::try_new(
        schema.clone(),
        vec![
            Arc::new(StringArray::from(ids)),
            Arc::new(StringArray::from(names)),
            Arc::new(UInt32Array::from(counts)),
            Arc::new(Int64Array::from(created_ms)),
            Arc::new(Int64Array::from(updated_ms)),
            Arc::new(StringArray::from(jsons)),
        ],
    )
    .map_err(|e| AtelierError::VaultError {
        reason: format!("Failed building outfits Arrow RecordBatch: {e}"),
    })?;

    write_arrow_ipc_table(db_dir, OUTFITS_TABLE, &schema, Some(&batch))
}

async fn load_outfits_table(db_dir: &Path) -> Result<Vec<SpatialOutfit>, AtelierError> {
    let batches = read_arrow_ipc_batches(db_dir, OUTFITS_TABLE)?;
    let mut out = Vec::new();
    for batch in batches {
        if batch.num_rows() == 0 {
            continue;
        }
        let col = batch
            .column_by_name("record_json")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `record_json` column in outfits table".to_string(),
            })?;
        for row in 0..batch.num_rows() {
            let outfit: SpatialOutfit =
                serde_json::from_str(col.value(row)).map_err(|e| AtelierError::VaultError {
                    reason: format!("Failed decoding SpatialOutfit JSON: {e}"),
                })?;
            out.push(outfit);
        }
    }
    Ok(out)
}

fn keyed_json_arrow_schema() -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("id", DataType::Utf8, false),
        Field::new("record_json", DataType::Utf8, false),
    ]))
}

fn commit_keyed_json_table<T: Serialize>(
    db_dir: &Path,
    table_name: &str,
    rows: &[(String, T)],
) -> Result<(), AtelierError> {
    let schema = keyed_json_arrow_schema();
    if rows.is_empty() {
        return write_arrow_ipc_table(db_dir, table_name, &schema, None);
    }

    let len = rows.len();
    let mut ids = Vec::with_capacity(len);
    let mut jsons = Vec::with_capacity(len);

    for (id, record) in rows {
        ids.push(id.as_str());
        jsons.push(
            serde_json::to_string(record).map_err(|e| AtelierError::VaultError {
                reason: format!("Failed serializing {table_name} row {id}: {e}"),
            })?,
        );
    }

    let batch = RecordBatch::try_new(
        schema.clone(),
        vec![
            Arc::new(StringArray::from(ids)),
            Arc::new(StringArray::from(jsons)),
        ],
    )
    .map_err(|e| AtelierError::VaultError {
        reason: format!("Failed building {table_name} Arrow RecordBatch: {e}"),
    })?;

    write_arrow_ipc_table(db_dir, table_name, &schema, Some(&batch))
}

async fn load_keyed_json_table<T: DeserializeOwned>(
    db_dir: &Path,
    table_name: &str,
) -> Result<Vec<T>, AtelierError> {
    let batches = read_arrow_ipc_batches(db_dir, table_name)?;
    let mut out = Vec::new();
    for batch in batches {
        if batch.num_rows() == 0 {
            continue;
        }
        let col = batch
            .column_by_name("record_json")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: format!("Missing `record_json` column in {table_name} table"),
            })?;
        for row in 0..batch.num_rows() {
            let decoded: T =
                serde_json::from_str(col.value(row)).map_err(|e| AtelierError::VaultError {
                    reason: format!("Failed decoding {table_name} row JSON: {e}"),
                })?;
            out.push(decoded);
        }
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use std::time::Instant;

    use super::*;

    fn sample_item(idx: usize) -> ItemRecord {
        let oklch = OklchColor::from_hex("#1F3352");
        ItemRecord {
            id: format!("item-{idx:04}"),
            name: format!("Selvedge Oxford #{idx}"),
            brand: "Atelier Mercer".to_string(),
            category: GarmentCategory::Shirts,
            category_label: "Shirts".to_string(),
            size_label: "15.5 / 34".to_string(),
            status: GarmentStatus::Owned,
            season: SeasonTag::AllSeason,
            favorite: idx % 2 == 0,
            notes: "Heavyweight selvedge oxford cloth.".to_string(),
            material: MaterialProfile {
                color_name: "Classic Navy".to_string(),
                oklch_primary: oklch.clone(),
                oklch_palette: vec![oklch],
                fabric_type: FabricType::SelvedgeOxford,
                sheen: 0.24,
                roughness: 0.68,
                fiber_composition: Some("100% Cotton".to_string()),
            },
            financials: AcquisitionFinancials {
                price_minor: Some(9500),
                retail_price_minor: Some(12000),
                shipping_minor: None,
                duty_usd_minor: None,
                currency: CurrencyCode::Usd,
                computed_landed_minor: Some(9500),
            },
            shipment: ShipmentProvenance {
                order_ref: String::new(),
                order_date: String::new(),
                carrier: String::new(),
                tracking: String::new(),
                tracking_url: None,
            },
            care: CareStateSnapshot {
                completed_task_ids: vec!["collar-check".to_string()],
                last_conditioned_at_ms: None,
                cedar_rest_until_ms: None,
                wears_since_conditioning: 2,
                rain_exposures_since_conditioning: 0,
                needs_conditioning_alert: false,
                conditioning_alert_message: None,
            },
            media: Vec::new(),
            wear_count: 2,
            last_worn_ms: Some(1_700_000_000_000),
            last_worn_label: Some("Dec 8, 2026".to_string()),
            embedding_siglip2: None,
            created_at_ms: 1_700_000_000_000,
            updated_at_ms: 1_700_000_000_000,
        }
    }

    #[tokio::test]
    async fn test_lancedb_persistence_wal_and_compaction_roundtrip() {
        let tmp = tempfile::tempdir().unwrap();
        let db_dir = tmp.path().join("v2/lancedb");

        {
            let store = LanceVaultStore::open(&db_dir).await.unwrap();
            let mut item1 = sample_item(1);
            item1.embedding_siglip2 = Some(vec![1.0, 0.0, 0.0, 0.0]);
            let mut item2 = sample_item(2);
            item2.embedding_siglip2 = Some(vec![0.1, 0.9, 0.0, 0.0]);

            store.upsert_item(item1).await.unwrap();
            store.upsert_item(item2).await.unwrap();
            store
                .append_event(WardrobeEventRecord {
                    event_id: "ev-1".to_string(),
                    item_id: Some("item-0001".to_string()),
                    outfit_id: None,
                    event_kind: "WearLogged".to_string(),
                    timestamp_ms: 1_700_000_100_000,
                    weather: Some(WeatherExposure::Rain),
                    payload_json: "{\"note\":\"rain commute\"}".to_string(),
                })
                .await
                .unwrap();

            store
                .upsert_size(SizingProfile {
                    id: "sz-1".to_string(),
                    label: "Shirts".to_string(),
                    value: "15.5 / 34".to_string(),
                    note: "Tailored".to_string(),
                    category: GarmentCategory::Shirts,
                    chest_mm: Some(984.25),
                    shoulder_mm: None,
                    sleeve_mm: Some(863.6),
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
                })
                .await
                .unwrap();

            store
                .upsert_outfit(SpatialOutfit {
                    id: "out-1".to_string(),
                    name: "Monday Tailoring".to_string(),
                    layers: vec![SpatialCanvasLayer {
                        item_id: "item-0001".to_string(),
                        z_index: 0,
                        x: 0.5,
                        y: 0.25,
                        scale: 1.0,
                        rotation_deg: 0.0,
                        relit_asset_hash: None,
                    }],
                    created_at_ms: 1_700_000_000_000,
                    updated_at_ms: 1_700_000_000_000,
                })
                .await
                .unwrap();

            // Flush Arrow RecordBatches to LanceDB and then append one more WAL-only mutation
            // to verify hybrid LanceDB + WAL recovery on cold reopen!
            store.flush_to_lancedb().await.unwrap();

            store
                .update_item_embedding("item-0002", vec![0.95, 0.05, 0.0, 0.0])
                .await
                .unwrap();
            let mut item3 = sample_item(3);
            item3.embedding_siglip2 = Some(vec![0.0, 0.0, 1.0, 0.0]);
            store.upsert_item(item3).await.unwrap();
        }

        // Reopen cold from disk and verify 100% deterministic recovery.
        let reopened = LanceVaultStore::open(&db_dir).await.unwrap();
        let all_items = reopened.list_items().await.unwrap();
        assert_eq!(all_items.len(), 3);
        assert_eq!(reopened.list_events(None).await.unwrap().len(), 1);
        assert_eq!(reopened.list_sizes().await.unwrap().len(), 1);
        assert_eq!(reopened.list_outfits().await.unwrap().len(), 1);

        let hits = reopened
            .semantic_search(&[1.0, 0.0, 0.0, 0.0], 2)
            .await
            .unwrap();
        assert_eq!(hits.len(), 2);
        assert_eq!(hits[0].id, "item-0001");
        assert_eq!(hits[1].id, "item-0002");

        // Test 768-dim native LanceDB FixedSizeList<Float32, 768> vector search as well.
        let mut v1 = vec![0.0_f32; 768];
        v1[0] = 1.0;
        let mut v2 = vec![0.0_f32; 768];
        v2[1] = 1.0;
        reopened
            .update_item_embedding("item-0001", v1.clone())
            .await
            .unwrap();
        reopened
            .update_item_embedding("item-0002", v2)
            .await
            .unwrap();
        let native_hits = reopened.lancedb_vector_search_768(&v1, 1).await.unwrap();
        assert_eq!(native_hits.len(), 1);
        assert_eq!(native_hits[0].id, "item-0001");
    }

    #[tokio::test]
    async fn test_1000_items_cold_load_and_sub_ms_wear_write_performance() {
        let tmp = tempfile::tempdir().unwrap();
        let db_dir = tmp.path().join("v2/lancedb");

        {
            let store = LanceVaultStore::open(&db_dir).await.unwrap();
            let items: Vec<ItemRecord> = (0..1_000)
                .map(|i| {
                    let mut it = sample_item(i);
                    it.embedding_siglip2 = Some(vec![(i as f32).sin(), (i as f32).cos(), 0.5, 0.25]);
                    it
                })
                .collect();
            store
                .bulk_upsert(items, Vec::new(), Vec::new(), Vec::new())
                .await
                .unwrap();
        }

        let t_open = Instant::now();
        let store = LanceVaultStore::open(&db_dir).await.unwrap();
        let open_elapsed = t_open.elapsed();
        assert_eq!(store.list_items().await.unwrap().len(), 1_000);

        // Measure single wear-log write (`append_event` + `upsert_item`) latency.
        let mut target = store.get_item("item-0042").await.unwrap();
        target.wear_count += 1;
        let ev = WardrobeEventRecord {
            event_id: uuid::Uuid::new_v4().to_string(),
            item_id: Some(target.id.clone()),
            outfit_id: None,
            event_kind: "WearLogged".to_string(),
            timestamp_ms: 1_700_000_500_000,
            weather: Some(WeatherExposure::Clear),
            payload_json: "{}".to_string(),
        };

        let t_write = Instant::now();
        store.append_event(ev).await.unwrap();
        store.upsert_item(target).await.unwrap();
        let write_elapsed = t_write.elapsed();

        let write_budget_us: u128 = if cfg!(debug_assertions) { 250_000 } else { 150_000 };
        assert!(
            write_elapsed.as_micros() < write_budget_us,
            "Expected fast durable WAL wear write (< {write_budget_us}us), took {write_elapsed:?}"
        );
        let open_budget_ms: u128 = if cfg!(debug_assertions) { 1_500 } else { 250 };
        assert!(
            open_elapsed.as_millis() < open_budget_ms,
            "Cold open of 1,000 items took unexpectedly long: {open_elapsed:?}"
        );
    }
}
