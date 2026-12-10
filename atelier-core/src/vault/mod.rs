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
        let blobs = media_blob::MediaBlobStore::new(&root_dir.join("v2").join("blobs"))?;
        let db = lancedb_store::LanceVaultStore::open(&root_dir.join("v2").join("lancedb")).await?;
        Ok(Self {
            root_dir: root_dir.to_path_buf(),
            db,
            blobs,
        })
    }

    pub async fn list_items(&self) -> Result<Vec<ItemRecord>, AtelierError> {
        self.db.list_items().await
    }

    pub async fn get_item(&self, item_id: &str) -> Result<ItemRecord, AtelierError> {
        self.db.get_item(item_id).await
    }

    pub async fn upsert_item(&self, item: ItemRecord) -> Result<ItemRecord, AtelierError> {
        self.db.upsert_item(item).await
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
