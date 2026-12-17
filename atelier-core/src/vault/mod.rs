pub mod apfs_snapshot;
pub mod lancedb_store;
pub mod media_blob;

use std::path::{Path, PathBuf};

use crate::schema::*;

/// Coordinates embedded LanceDB metadata/vector tables with the BLAKE3 content-addressed media vault.
pub struct VaultCoordinator {
    pub root_dir: PathBuf,
    pub db: lancedb_store::LanceVaultStore,
    pub blobs: media_blob::MediaBlobStore,
}

impl VaultCoordinator {
    pub async fn open(root_dir: &Path) -> Result<Self, AtelierError> {
        std::fs::create_dir_all(root_dir).map_err(|e| AtelierError::VaultError {
            reason: format!("Failed creating vault root {}: {e}", root_dir.display()),
        })?;

        let v2_dir = root_dir.join("v2");
        let lancedb_dir = v2_dir.join("lancedb");
        let v3_marker_path = v2_dir.join(".v3_upgraded_marker");
        let existing_v2_vault = lancedb_dir.join("items.arrow").is_file()
            || lancedb_dir.join("wal.jsonl").is_file();

        if existing_v2_vault && !v3_marker_path.is_file() {
            let _ = apfs_snapshot::snapshot_vault_dir(root_dir, "v2-pre-v3-upgrade");
        }

        let blobs = media_blob::MediaBlobStore::new(&v2_dir.join("blobs"))?;
        let db = lancedb_store::LanceVaultStore::open(&lancedb_dir).await?;
        let coord = Self {
            root_dir: root_dir.to_path_buf(),
            db,
            blobs,
        };

        coord.ensure_heritage_directory_seeded().await?;

        if existing_v2_vault && !v3_marker_path.is_file() {
            let marker_json = serde_json::json!({
                "schema_version": "3.0.0",
                "upgraded_at_ms": chrono::Utc::now().timestamp_millis(),
            });
            if let Ok(bytes) = serde_json::to_vec_pretty(&marker_json) {
                let _ = std::fs::write(&v3_marker_path, bytes);
            }
        }

        Ok(coord)
    }

    /// Seeds the built-in heritage Houses & Material Mills directory when empty and backfills
    /// inferred Maker/Mill records for any existing items in the vault.
    pub async fn ensure_heritage_directory_seeded(&self) -> Result<(), AtelierError> {
        let now_ms = chrono::Utc::now().timestamp_millis();
        let existing_makers = self.db.list_makers().await?;
        let existing_mills = self.db.list_mills().await?;
        let existing_items = self.db.list_items().await?;

        let mut makers_to_insert = Vec::new();
        let mut mills_to_insert = Vec::new();

        if existing_makers.is_empty() {
            makers_to_insert.extend(crate::gazetteer::builtin_makers_directory(now_ms));
        }
        if existing_mills.is_empty() {
            mills_to_insert.extend(crate::gazetteer::builtin_mills_directory(now_ms));
        }

        let mut known_maker_ids: std::collections::HashSet<String> = existing_makers
            .iter()
            .map(|m| m.id.clone())
            .chain(makers_to_insert.iter().map(|m| m.id.clone()))
            .collect();
        let mut known_mill_ids: std::collections::HashSet<String> = existing_mills
            .iter()
            .map(|m| m.id.clone())
            .chain(mills_to_insert.iter().map(|m| m.id.clone()))
            .collect();

        for item in &existing_items {
            if !item.brand.trim().is_empty() {
                let inferred = crate::gazetteer::infer_maker_for_brand(&item.brand, now_ms);
                if known_maker_ids.insert(inferred.id.clone()) {
                    makers_to_insert.push(inferred);
                }
            }
            if let Some(mill) = crate::gazetteer::infer_mill_for_item(item, now_ms) {
                if known_mill_ids.insert(mill.id.clone()) {
                    mills_to_insert.push(mill);
                }
            }
        }

        if !makers_to_insert.is_empty() || !mills_to_insert.is_empty() {
            self.db
                .bulk_upsert_v3_entities(makers_to_insert, mills_to_insert, Vec::new(), Vec::new())
                .await?;
        }
        Ok(())
    }

    pub async fn list_items(&self) -> Result<Vec<ItemRecord>, AtelierError> {
        self.db.list_items().await
    }

    pub async fn get_item(&self, item_id: &str) -> Result<ItemRecord, AtelierError> {
        self.db.get_item(item_id).await
    }

    pub async fn upsert_item(&self, item: ItemRecord) -> Result<ItemRecord, AtelierError> {
        let saved = self.db.upsert_item(item).await?;
        if !saved.brand.trim().is_empty() {
            let inferred =
                crate::gazetteer::infer_maker_for_brand(&saved.brand, saved.updated_at_ms);
            let makers = self.db.list_makers().await?;
            if !makers.iter().any(|m| m.id == inferred.id) {
                let _ = self.db.upsert_maker(inferred).await?;
            }
        }
        Ok(saved)
    }

    pub async fn delete_item(&self, item_id: &str) -> Result<bool, AtelierError> {
        self.db.delete_item(item_id).await
    }

    pub fn ingest_media_file(
        &self,
        source_path: &Path,
        role: MediaRole,
        captured_at_ms: i64,
    ) -> Result<MediaAsset, AtelierError> {
        self.blobs.ingest_file(source_path, role, captured_at_ms)
    }

    pub fn attach_cutout(
        &self,
        original_blake3_hash: &str,
        cutout_path: &Path,
    ) -> Result<MediaAsset, AtelierError> {
        self.blobs.attach_cutout(original_blake3_hash, cutout_path)
    }

    pub fn resolve_blob_path(
        &self,
        blake3_hash: &str,
        preferred_width_px: u32,
    ) -> Result<PathBuf, AtelierError> {
        self.blobs.resolve_path(blake3_hash, preferred_width_px)
    }

    pub async fn update_item_embedding(
        &self,
        item_id: &str,
        embedding: Vec<f32>,
    ) -> Result<(), AtelierError> {
        self.db.update_item_embedding(item_id, embedding).await
    }

    pub async fn semantic_search(
        &self,
        query_embedding: &[f32],
        limit: usize,
    ) -> Result<Vec<ItemRecord>, AtelierError> {
        self.db.semantic_search(query_embedding, limit).await
    }

    pub async fn append_event(&self, event: WardrobeEventRecord) -> Result<(), AtelierError> {
        self.db.append_event(event).await
    }

    pub async fn list_events(
        &self,
        item_id: Option<&str>,
    ) -> Result<Vec<WardrobeEventRecord>, AtelierError> {
        self.db.list_events(item_id).await
    }

    pub async fn list_sizes(&self) -> Result<Vec<SizingProfile>, AtelierError> {
        self.db.list_sizes().await
    }

    pub async fn upsert_size(&self, profile: SizingProfile) -> Result<SizingProfile, AtelierError> {
        self.db.upsert_size(profile).await
    }

    pub async fn delete_size(&self, size_id: &str) -> Result<bool, AtelierError> {
        self.db.delete_size(size_id).await
    }

    pub async fn list_outfits(&self) -> Result<Vec<SpatialOutfit>, AtelierError> {
        self.db.list_outfits().await
    }

    pub async fn upsert_outfit(&self, outfit: SpatialOutfit) -> Result<SpatialOutfit, AtelierError> {
        self.db.upsert_outfit(outfit).await
    }

    pub async fn delete_outfit(&self, outfit_id: &str) -> Result<bool, AtelierError> {
        self.db.delete_outfit(outfit_id).await
    }

    pub async fn list_makers(&self) -> Result<Vec<MakerRecord>, AtelierError> {
        self.db.list_makers().await
    }

    pub async fn upsert_maker(&self, maker: MakerRecord) -> Result<MakerRecord, AtelierError> {
        self.db.upsert_maker(maker).await
    }

    pub async fn delete_maker(&self, maker_id: &str) -> Result<bool, AtelierError> {
        self.db.delete_maker(maker_id).await
    }

    pub async fn list_mills(&self) -> Result<Vec<MaterialMillRecord>, AtelierError> {
        self.db.list_mills().await
    }

    pub async fn upsert_mill(
        &self,
        mill: MaterialMillRecord,
    ) -> Result<MaterialMillRecord, AtelierError> {
        self.db.upsert_mill(mill).await
    }

    pub async fn delete_mill(&self, mill_id: &str) -> Result<bool, AtelierError> {
        self.db.delete_mill(mill_id).await
    }

    pub async fn list_dossiers(&self) -> Result<Vec<ItemSpatialDossier>, AtelierError> {
        self.db.list_dossiers().await
    }

    pub async fn get_dossier(
        &self,
        item_id: &str,
    ) -> Result<Option<ItemSpatialDossier>, AtelierError> {
        self.db.get_dossier(item_id).await
    }

    pub async fn upsert_dossier(
        &self,
        dossier: ItemSpatialDossier,
    ) -> Result<ItemSpatialDossier, AtelierError> {
        self.db.upsert_dossier(dossier).await
    }

    pub async fn list_custom_lasts(&self) -> Result<Vec<LastGeometrySpec>, AtelierError> {
        self.db.list_custom_lasts().await
    }

    pub async fn upsert_custom_last(
        &self,
        last: LastGeometrySpec,
    ) -> Result<LastGeometrySpec, AtelierError> {
        self.db.upsert_custom_last(last).await
    }

    pub async fn bulk_upsert_v3_entities(
        &self,
        makers: Vec<MakerRecord>,
        mills: Vec<MaterialMillRecord>,
        dossiers: Vec<ItemSpatialDossier>,
        custom_lasts: Vec<LastGeometrySpec>,
    ) -> Result<(), AtelierError> {
        self.db
            .bulk_upsert_v3_entities(makers, mills, dossiers, custom_lasts)
            .await
    }

    pub async fn export_json_backup(&self, target_path: &Path) -> Result<String, AtelierError> {
        self.db
            .export_json_backup(target_path, Some(&self.blobs))
            .await
    }

    pub async fn bulk_upsert(
        &self,
        items: Vec<ItemRecord>,
        events: Vec<WardrobeEventRecord>,
        sizes: Vec<SizingProfile>,
        outfits: Vec<SpatialOutfit>,
    ) -> Result<(), AtelierError> {
        self.db.bulk_upsert(items, events, sizes, outfits).await
    }

    pub async fn flush_to_lancedb(&self) -> Result<(), AtelierError> {
        self.db.flush_to_lancedb().await
    }
}
