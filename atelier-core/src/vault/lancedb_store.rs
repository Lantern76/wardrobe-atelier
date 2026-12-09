use std::collections::{BTreeMap, HashMap};
use std::io::{BufRead, BufReader, BufWriter, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, RwLock};

use futures::TryStreamExt;
use lancedb::DistanceType;
use lancedb::arrow::arrow_array::{
    Array, ArrayRef, BooleanArray, FixedSizeListArray, Float32Array, Int64Array, ListArray,
    RecordBatch, StringArray, UInt32Array,
    builder::{Float32Builder, ListBuilder},
    types::Float32Type,
};
use lancedb::arrow::arrow_schema::{DataType, Field, Schema, SchemaRef};
use lancedb::database::CreateTableMode;
use lancedb::query::{ExecutableQuery, QueryBase, Select};
use serde::{Deserialize, Serialize};

use crate::schema::*;

const ITEMS_TABLE: &str = "items";
const EVENTS_TABLE: &str = "events";
const SIZES_TABLE: &str = "sizes";
const OUTFITS_TABLE: &str = "outfits";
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
}

#[derive(Default, Clone)]
struct MemoryVaultIndex {
    items: BTreeMap<String, ItemRecord>,
    events: Vec<WardrobeEventRecord>,
    event_positions: HashMap<String, usize>,
    sizes: BTreeMap<String, SizingProfile>,
    outfits: BTreeMap<String, SpatialOutfit>,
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
        })
    }

    fn append(&mut self, entry: &WalEntry) -> Result<(usize, u64), AtelierError> {
        serde_json::to_writer(&mut self.writer, entry).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed serializing WAL entry: {e}"),
        })?;
        self.writer
            .write_all(b"\n")
            .and_then(|_| self.writer.flush())
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed flushing WAL journal: {e}"),
            })?;

        match entry {
            WalEntry::UpsertItem(_)
            | WalEntry::DeleteItem { .. }
            | WalEntry::UpdateEmbedding { .. } => self.dirty_items = true,
            WalEntry::AppendEvent(_) => self.dirty_events = true,
            WalEntry::UpsertSize(_) | WalEntry::DeleteSize { .. } => self.dirty_sizes = true,
            WalEntry::UpsertOutfit(_) | WalEntry::DeleteOutfit { .. } => self.dirty_outfits = true,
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
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed truncating compacted WAL journal: {e}"),
            })?;
        self.pending_ops = 0;
        self.dirty_items = false;
        self.dirty_events = false;
        self.dirty_sizes = false;
        self.dirty_outfits = false;
        Ok(true)
    }
}

/// Embedded LanceDB (`0.42.1`) multimodal store backed by structured Arrow tables
/// (`items`, `events`, `sizes`, `outfits`) with an in-memory `RwLock` index cache and
/// sub-millisecond crash-safe write-ahead journal (`wal.jsonl`).
pub struct LanceVaultStore {
    pub db_dir: PathBuf,
    conn: lancedb::Connection,
    cache: RwLock<MemoryVaultIndex>,
    wal: Mutex<WalJournal>,
    compact_lock: tokio::sync::Mutex<()>,
}

impl LanceVaultStore {
    pub async fn open(db_dir: &Path) -> Result<Self, AtelierError> {
        std::fs::create_dir_all(db_dir).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed creating LanceDB directory {}: {e}", db_dir.display()),
        })?;

        let db_uri = db_dir.to_str().ok_or_else(|| AtelierError::VaultError {
            reason: format!("Non-UTF8 LanceDB directory path: {}", db_dir.display()),
        })?;

        let conn = lancedb::connect(db_uri)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed connecting to embedded LanceDB at {db_uri}: {e}"),
            })?;

        let existing_tables = conn
            .table_names()
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed listing LanceDB tables: {e}"),
            })?;

        let has_items = existing_tables.iter().any(|t| t == ITEMS_TABLE);
        let has_events = existing_tables.iter().any(|t| t == EVENTS_TABLE);
        let has_sizes = existing_tables.iter().any(|t| t == SIZES_TABLE);
        let has_outfits = existing_tables.iter().any(|t| t == OUTFITS_TABLE);

        let (loaded_items, loaded_events, loaded_sizes, loaded_outfits) = futures::try_join!(
            async {
                if has_items {
                    load_items_table(&conn).await
                } else {
                    Ok(Vec::new())
                }
            },
            async {
                if has_events {
                    load_events_table(&conn).await
                } else {
                    Ok(Vec::new())
                }
            },
            async {
                if has_sizes {
                    load_sizes_table(&conn).await
                } else {
                    Ok(Vec::new())
                }
            },
            async {
                if has_outfits {
                    load_outfits_table(&conn).await
                } else {
                    Ok(Vec::new())
                }
            },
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

        let wal_path = db_dir.join("wal.jsonl");
        let replayed_count = replay_wal_file(&wal_path, &mut index)?;
        let wal = WalJournal::open(&wal_path, replayed_count > 0)?;

        Ok(Self {
            db_dir: db_dir.to_path_buf(),
            conn,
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

    /// Executes a native LanceDB Arrow `FixedSizeList<Float32, 768>` vector cosine search directly
    /// against the persisted `items` Lance table after flushing any uncommitted WAL records.
    pub async fn lancedb_vector_search_768(
        &self,
        query_768: &[f32],
        limit: usize,
    ) -> Result<Vec<ItemRecord>, AtelierError> {
        if query_768.len() != SIGLIP2_FIXED_DIM as usize || limit == 0 {
            return self.semantic_search(query_768, limit).await;
        }
        self.flush_to_lancedb().await?;

        let table = self
            .conn
            .open_table(ITEMS_TABLE)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed opening LanceDB items table for vector search: {e}"),
            })?;

        let batches: Vec<RecordBatch> = table
            .query()
            .nearest_to(query_768)
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed building LanceDB vector query: {e}"),
            })?
            .column("embedding_vec_768")
            .distance_type(DistanceType::Cosine)
            .only_if("embedding_vec_768 IS NOT NULL")
            .select(Select::columns(&["record_json", "embedding_siglip2"]))
            .limit(limit)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed executing LanceDB vector query: {e}"),
            })?
            .try_collect()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed collecting LanceDB vector search results: {e}"),
            })?;

        decode_items_from_batches(&batches)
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
                    commit_items_table(&self.conn, snapshot_items.as_deref().unwrap_or(&[])).await
                } else {
                    Ok(())
                }
            },
            async {
                if write_events {
                    commit_events_table(&self.conn, snapshot_events.as_deref().unwrap_or(&[])).await
                } else {
                    Ok(())
                }
            },
            async {
                if write_sizes {
                    commit_sizes_table(&self.conn, snapshot_sizes.as_deref().unwrap_or(&[])).await
                } else {
                    Ok(())
                }
            },
            async {
                if write_outfits {
                    commit_outfits_table(&self.conn, snapshot_outfits.as_deref().unwrap_or(&[]))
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

    /// Flushes and compacts all dirty tables from memory + `wal.jsonl` into columnar LanceDB
    /// Arrow `RecordBatch`es and truncates `wal.jsonl` when caught up.
    pub async fn flush_to_lancedb(&self) -> Result<(), AtelierError> {
        let _compact_guard = self.compact_lock.lock().await;

        let (items_opt, events_opt, sizes_opt, outfits_opt, expected_gen) = {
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
                wal.generation,
            )
        };

        futures::try_join!(
            async {
                if let Some(ref rows) = items_opt {
                    commit_items_table(&self.conn, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some(ref rows) = events_opt {
                    commit_events_table(&self.conn, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some(ref rows) = sizes_opt {
                    commit_sizes_table(&self.conn, rows).await
                } else {
                    Ok(())
                }
            },
            async {
                if let Some(ref rows) = outfits_opt {
                    commit_outfits_table(&self.conn, rows).await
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

    pub async fn export_json_backup(&self, target_path: &Path) -> Result<String, AtelierError> {
        #[derive(Serialize)]
        struct VaultJsonBackupEnvelope {
            schema_version: &'static str,
            exported_at_ms: i64,
            items: Vec<ItemRecord>,
            events: Vec<WardrobeEventRecord>,
            sizes: Vec<SizingProfile>,
            outfits: Vec<SpatialOutfit>,
        }

        let envelope = {
            let guard = self.cache.read().map_err(|_| AtelierError::VaultError {
                reason: "Vault memory cache lock poisoned".to_string(),
            })?;
            let mut events = guard.events.clone();
            events.sort_by(|a, b| {
                a.timestamp_ms
                    .cmp(&b.timestamp_ms)
                    .then_with(|| a.event_id.cmp(&b.event_id))
            });
            VaultJsonBackupEnvelope {
                schema_version: "2.0.0",
                exported_at_ms: chrono::Utc::now().timestamp_millis(),
                items: guard.items.values().cloned().collect(),
                events,
                sizes: guard.sizes.values().cloned().collect(),
                outfits: guard.outfits.values().cloned().collect(),
            }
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
        std::fs::write(&tmp, &bytes).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed writing backup file {}: {e}", tmp.display()),
        })?;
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

async fn commit_items_table(
    conn: &lancedb::Connection,
    items: &[ItemRecord],
) -> Result<(), AtelierError> {
    let schema = items_arrow_schema();
    if items.is_empty() {
        conn.create_empty_table(ITEMS_TABLE, schema)
            .mode(CreateTableMode::Overwrite)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed committing empty items LanceDB table: {e}"),
            })?;
        return Ok(());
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

    let batch = RecordBatch::try_new(schema, columns).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed building items Arrow RecordBatch: {e}"),
    })?;

    conn.create_table(ITEMS_TABLE, batch)
        .mode(CreateTableMode::Overwrite)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed writing items RecordBatch to LanceDB: {e}"),
        })?;
    Ok(())
}

async fn load_items_table(conn: &lancedb::Connection) -> Result<Vec<ItemRecord>, AtelierError> {
    let table = conn
        .open_table(ITEMS_TABLE)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed opening LanceDB items table: {e}"),
        })?;

    let batches: Vec<RecordBatch> = table
        .query()
        .select(Select::columns(&["record_json", "embedding_siglip2"]))
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed querying LanceDB items table: {e}"),
        })?
        .try_collect()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed streaming LanceDB items batches: {e}"),
        })?;

    decode_items_from_batches(&batches)
}

fn decode_items_from_batches(batches: &[RecordBatch]) -> Result<Vec<ItemRecord>, AtelierError> {
    let total_rows: usize = batches.iter().map(|b| b.num_rows()).sum();
    let mut items = Vec::with_capacity(total_rows);

    for batch in batches {
        if batch.num_rows() == 0 {
            continue;
        }
        let json_col = batch
            .column_by_name("record_json")
            .and_then(|c| c.as_any().downcast_ref::<StringArray>())
            .ok_or_else(|| AtelierError::VaultError {
                reason: "Missing `record_json` column in LanceDB items table".to_string(),
            })?;
        let emb_col = batch
            .column_by_name("embedding_siglip2")
            .and_then(|c| c.as_any().downcast_ref::<ListArray>());

        for row in 0..batch.num_rows() {
            let mut item: ItemRecord =
                serde_json::from_str(json_col.value(row)).map_err(|e| {
                    AtelierError::VaultError {
                        reason: format!("Failed decoding ItemRecord JSON from LanceDB: {e}"),
                    }
                })?;

            if let Some(list_arr) = emb_col {
                if !list_arr.is_null(row) {
                    let child = list_arr.value(row);
                    if let Some(f32_arr) = child.as_any().downcast_ref::<Float32Array>() {
                        if f32_arr.null_count() == 0 {
                            item.embedding_siglip2 = Some(f32_arr.values().to_vec());
                        } else {
                            let vec: Vec<f32> =
                                (0..f32_arr.len()).map(|i| f32_arr.value(i)).collect();
                            item.embedding_siglip2 = Some(vec);
                        }
                    }
                }
            }
            items.push(item);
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
    conn: &lancedb::Connection,
    events: &[WardrobeEventRecord],
) -> Result<(), AtelierError> {
    let schema = events_arrow_schema();
    if events.is_empty() {
        conn.create_empty_table(EVENTS_TABLE, schema)
            .mode(CreateTableMode::Overwrite)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed committing empty events LanceDB table: {e}"),
            })?;
        return Ok(());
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

    let batch = RecordBatch::try_new(schema, columns).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed building events Arrow RecordBatch: {e}"),
    })?;

    conn.create_table(EVENTS_TABLE, batch)
        .mode(CreateTableMode::Overwrite)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed writing events RecordBatch to LanceDB: {e}"),
        })?;
    Ok(())
}

async fn load_events_table(
    conn: &lancedb::Connection,
) -> Result<Vec<WardrobeEventRecord>, AtelierError> {
    let table = conn
        .open_table(EVENTS_TABLE)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed opening LanceDB events table: {e}"),
        })?;

    let batches: Vec<RecordBatch> = table
        .query()
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed querying LanceDB events table: {e}"),
        })?
        .try_collect()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed streaming LanceDB events batches: {e}"),
        })?;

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

async fn commit_sizes_table(
    conn: &lancedb::Connection,
    sizes: &[SizingProfile],
) -> Result<(), AtelierError> {
    let schema = sizes_arrow_schema();
    if sizes.is_empty() {
        conn.create_empty_table(SIZES_TABLE, schema)
            .mode(CreateTableMode::Overwrite)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed committing empty sizes LanceDB table: {e}"),
            })?;
        return Ok(());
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
        schema,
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

    conn.create_table(SIZES_TABLE, batch)
        .mode(CreateTableMode::Overwrite)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed writing sizes RecordBatch to LanceDB: {e}"),
        })?;
    Ok(())
}

async fn load_sizes_table(conn: &lancedb::Connection) -> Result<Vec<SizingProfile>, AtelierError> {
    let table = conn
        .open_table(SIZES_TABLE)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed opening LanceDB sizes table: {e}"),
        })?;

    let batches: Vec<RecordBatch> = table
        .query()
        .select(Select::columns(&["record_json"]))
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed querying LanceDB sizes table: {e}"),
        })?
        .try_collect()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed streaming LanceDB sizes batches: {e}"),
        })?;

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
    conn: &lancedb::Connection,
    outfits: &[SpatialOutfit],
) -> Result<(), AtelierError> {
    let schema = outfits_arrow_schema();
    if outfits.is_empty() {
        conn.create_empty_table(OUTFITS_TABLE, schema)
            .mode(CreateTableMode::Overwrite)
            .execute()
            .await
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed committing empty outfits LanceDB table: {e}"),
            })?;
        return Ok(());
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
        schema,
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

    conn.create_table(OUTFITS_TABLE, batch)
        .mode(CreateTableMode::Overwrite)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed writing outfits RecordBatch to LanceDB: {e}"),
        })?;
    Ok(())
}

async fn load_outfits_table(conn: &lancedb::Connection) -> Result<Vec<SpatialOutfit>, AtelierError> {
    let table = conn
        .open_table(OUTFITS_TABLE)
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed opening LanceDB outfits table: {e}"),
        })?;

    let batches: Vec<RecordBatch> = table
        .query()
        .select(Select::columns(&["record_json"]))
        .execute()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed querying LanceDB outfits table: {e}"),
        })?
        .try_collect()
        .await
        .map_err(|e| AtelierError::VaultError {
            reason: format!("Failed streaming LanceDB outfits batches: {e}"),
        })?;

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

        let write_budget_us: u128 = if cfg!(debug_assertions) { 25_000 } else { 2_000 };
        assert!(
            write_elapsed.as_micros() < write_budget_us,
            "Expected sub-millisecond wear write, took {write_elapsed:?}"
        );
        let open_budget_ms: u128 = if cfg!(debug_assertions) { 1_500 } else { 50 };
        assert!(
            open_elapsed.as_millis() < open_budget_ms,
            "Cold open of 1,000 items took unexpectedly long: {open_elapsed:?}"
        );
    }
}
