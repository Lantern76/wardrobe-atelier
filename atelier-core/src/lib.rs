pub mod analytics;
pub mod gazetteer;
pub mod migrate_v1;
pub mod provenance;
pub mod schema;
pub mod sizing_graph;
pub mod sync;
pub mod vault;

use std::path::PathBuf;
use std::sync::{Arc, RwLock};

pub use schema::*;

uniffi::setup_scaffolding!();

/// Pure UniFFI utility: converts a `#RRGGBB` hex string into perceptual OKLCH coordinates.
#[uniffi::export]
pub fn color_hex_to_oklch(hex: String) -> OklchColor {
    OklchColor::from_hex(&hex)
}

/// Pure UniFFI utility: builds a `MaterialProfile` with inferred PBR fabric properties.
#[uniffi::export]
pub fn infer_material_from_description(
    color_name: String,
    hex: String,
    description: String,
    category: GarmentCategory,
) -> MaterialProfile {
    let oklch = OklchColor::from_hex(&hex);
    let combined = format!("{color_name} {description}");
    let (fabric_type, sheen, roughness) = FabricType::infer_from_text(&combined, category);
    let mut secondary = oklch.clone();
    secondary.l = (secondary.l * 0.78).clamp(0.12, 0.94);
    secondary.c = (secondary.c * 0.85).clamp(0.0, 0.37);
    let mut highlight = oklch.clone();
    highlight.l = (highlight.l + 0.14).clamp(0.18, 0.96);
    highlight.c = (highlight.c * 0.65).clamp(0.0, 0.37);
    MaterialProfile {
        color_name,
        oklch_primary: oklch.clone(),
        oklch_palette: vec![oklch, secondary, highlight],
        fabric_type,
        sheen,
        roughness,
        fiber_composition: None,
    }
}

/// Thread-safe embedded multimodal vault & analytics engine bridged to Swift via Mozilla UniFFI.
#[derive(uniffi::Object)]
pub struct AtelierVaultEngine {
    root_dir: PathBuf,
    runtime: tokio::runtime::Runtime,
    store: Arc<vault::VaultCoordinator>,
    sync_state: RwLock<SyncStatusSnapshot>,
}

#[uniffi::export]
impl AtelierVaultEngine {
    #[uniffi::constructor]
    pub fn open(vault_root_dir: String) -> Result<Arc<Self>, AtelierError> {
        let root_dir = PathBuf::from(&vault_root_dir);
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(|e| AtelierError::VaultError {
                reason: format!("Failed to initialize tokio runtime: {e}"),
            })?;
        let store = runtime.block_on(vault::VaultCoordinator::open(&root_dir))?;
        Ok(Arc::new(Self {
            root_dir,
            runtime,
            store: Arc::new(store),
            sync_state: RwLock::new(SyncStatusSnapshot {
                sync_enabled: false,
                paired_peers: 0,
                last_synced_at_ms: None,
                crdt_op_count: 0,
            }),
        }))
    }

    pub fn vault_root_dir(&self) -> String {
        self.root_dir.to_string_lossy().into_owned()
    }

    pub fn migrate_legacy_v1_if_present(
        &self,
        legacy_json_path: String,
    ) -> Result<MigrationReport, AtelierError> {
        self.runtime.block_on(migrate_v1::migrate_from_file(
            &self.store,
            &PathBuf::from(legacy_json_path),
        ))
    }

    pub fn import_v1_json_string(
        &self,
        json_payload: String,
    ) -> Result<MigrationReport, AtelierError> {
        self.runtime
            .block_on(migrate_v1::migrate_from_json_str(&self.store, &json_payload))
    }

    pub fn export_vault_json_backup(&self, target_path: String) -> Result<String, AtelierError> {
        self.runtime
            .block_on(self.store.export_json_backup(&PathBuf::from(target_path)))
    }

    pub fn create_vault_snapshot(&self, label: String) -> Result<String, AtelierError> {
        self.runtime.block_on(self.store.flush_to_lancedb())?;
        let snap = vault::apfs_snapshot::snapshot_vault_dir(&self.root_dir, &label)?;
        Ok(snap.to_string_lossy().into_owned())
    }

    pub fn seed_demo_closet_if_empty(&self) -> Result<u32, AtelierError> {
        self.runtime
            .block_on(migrate_v1::seed_demo_if_empty(&self.store))
    }

    pub fn list_items(&self) -> Result<Vec<ItemRecord>, AtelierError> {
        self.runtime.block_on(self.store.list_items())
    }

    pub fn get_item(&self, item_id: String) -> Result<ItemRecord, AtelierError> {
        self.runtime.block_on(self.store.get_item(&item_id))
    }

    pub fn upsert_item(&self, item: ItemRecord) -> Result<ItemRecord, AtelierError> {
        self.runtime.block_on(self.store.upsert_item(item))
    }

    pub fn delete_item(&self, item_id: String) -> Result<bool, AtelierError> {
        self.runtime.block_on(self.store.delete_item(&item_id))
    }

    pub fn ingest_media_file(
        &self,
        source_file_path: String,
        role: MediaRole,
        captured_at_ms: i64,
    ) -> Result<MediaAsset, AtelierError> {
        self.store
            .ingest_media_file(&PathBuf::from(source_file_path), role, captured_at_ms)
    }

    pub fn attach_cutout_to_media(
        &self,
        original_blake3_hash: String,
        cutout_file_path: String,
    ) -> Result<MediaAsset, AtelierError> {
        self.store
            .attach_cutout(&original_blake3_hash, &PathBuf::from(cutout_file_path))
    }

    pub fn resolve_blob_path(
        &self,
        blake3_hash: String,
        preferred_width_px: u32,
    ) -> Result<String, AtelierError> {
        let p = self
            .store
            .resolve_blob_path(&blake3_hash, preferred_width_px)?;
        Ok(p.to_string_lossy().into_owned())
    }

    pub fn update_item_embedding(
        &self,
        item_id: String,
        embedding: Vec<f32>,
    ) -> Result<(), AtelierError> {
        self.runtime
            .block_on(self.store.update_item_embedding(&item_id, embedding))
    }

    pub fn semantic_search(
        &self,
        query_embedding: Vec<f32>,
        limit: u32,
    ) -> Result<Vec<ItemRecord>, AtelierError> {
        self.runtime
            .block_on(self.store.semantic_search(&query_embedding, limit as usize))
    }

    pub fn log_wear(
        &self,
        item_id: String,
        outfit_id: Option<String>,
        weather: Option<WeatherExposure>,
        timestamp_ms: i64,
    ) -> Result<ItemRecord, AtelierError> {
        let mut item = self.runtime.block_on(self.store.get_item(&item_id))?;
        let event = analytics::apply_wear_event(
            &mut item,
            outfit_id,
            weather.unwrap_or(WeatherExposure::Clear),
            timestamp_ms,
        );
        self.runtime.block_on(self.store.append_event(event))?;
        self.runtime.block_on(self.store.upsert_item(item))
    }

    pub fn log_outfit_wear(
        &self,
        outfit_id: String,
        weather: Option<WeatherExposure>,
        timestamp_ms: i64,
    ) -> Result<Vec<ItemRecord>, AtelierError> {
        let outfits = self.runtime.block_on(self.store.list_outfits())?;
        let outfit = outfits
            .into_iter()
            .find(|o| o.id == outfit_id)
            .ok_or_else(|| AtelierError::NotFound {
                item_id: outfit_id.clone(),
            })?;
        let mut updated = Vec::with_capacity(outfit.layers.len());
        let mut seen_ids = std::collections::HashSet::with_capacity(outfit.layers.len());
        for layer in outfit.layers {
            if !seen_ids.insert(layer.item_id.clone()) {
                continue;
            }
            if let Ok(existing) = self.runtime.block_on(self.store.get_item(&layer.item_id)) {
                if existing.status != GarmentStatus::Owned {
                    continue;
                }
            }
            let item = self.log_wear(
                layer.item_id,
                Some(outfit_id.clone()),
                weather,
                timestamp_ms,
            )?;
            updated.push(item);
        }
        Ok(updated)
    }

    pub fn complete_care_task(
        &self,
        item_id: String,
        task_id: String,
        is_conditioning: bool,
        timestamp_ms: i64,
    ) -> Result<ItemRecord, AtelierError> {
        let mut item = self.runtime.block_on(self.store.get_item(&item_id))?;
        let event =
            analytics::apply_care_completion(&mut item, &task_id, is_conditioning, timestamp_ms);
        self.runtime.block_on(self.store.append_event(event))?;
        self.runtime.block_on(self.store.upsert_item(item))
    }

    pub fn list_events(
        &self,
        item_id: Option<String>,
    ) -> Result<Vec<WardrobeEventRecord>, AtelierError> {
        self.runtime
            .block_on(self.store.list_events(item_id.as_deref()))
    }

    pub fn compute_analytics(
        &self,
        as_of_timestamp_ms: Option<i64>,
    ) -> Result<WardrobeAnalyticsSnapshot, AtelierError> {
        let items = self.runtime.block_on(self.store.list_items())?;
        let events = self.runtime.block_on(self.store.list_events(None))?;
        let now_ms = as_of_timestamp_ms.unwrap_or_else(|| chrono::Utc::now().timestamp_millis());
        Ok(analytics::compute_wardrobe_analytics(&items, &events, now_ms))
    }

    pub fn scrub_closet_at(&self, as_of_timestamp_ms: i64) -> Result<Vec<ItemRecord>, AtelierError> {
        let items = self.runtime.block_on(self.store.list_items())?;
        let events = self.runtime.block_on(self.store.list_events(None))?;
        Ok(analytics::replay_items_as_of(&items, &events, as_of_timestamp_ms))
    }

    pub fn list_sizes(&self) -> Result<Vec<SizingProfile>, AtelierError> {
        self.runtime.block_on(self.store.list_sizes())
    }

    pub fn upsert_size(&self, profile: SizingProfile) -> Result<SizingProfile, AtelierError> {
        self.runtime.block_on(self.store.upsert_size(profile))
    }

    pub fn delete_size(&self, size_id: String) -> Result<bool, AtelierError> {
        self.runtime.block_on(self.store.delete_size(&size_id))
    }

    pub fn list_outfits(&self) -> Result<Vec<SpatialOutfit>, AtelierError> {
        self.runtime.block_on(self.store.list_outfits())
    }

    pub fn upsert_outfit(&self, outfit: SpatialOutfit) -> Result<SpatialOutfit, AtelierError> {
        self.runtime.block_on(self.store.upsert_outfit(outfit))
    }

    pub fn delete_outfit(&self, outfit_id: String) -> Result<bool, AtelierError> {
        self.runtime.block_on(self.store.delete_outfit(&outfit_id))
    }

    pub fn list_heritage_lasts(&self) -> Vec<LastGeometrySpec> {
        let custom = self
            .runtime
            .block_on(self.store.list_custom_lasts())
            .unwrap_or_default();
        sizing_graph::merge_heritage_lasts(&custom)
    }

    pub fn upsert_custom_heritage_last(
        &self,
        spec: LastGeometrySpec,
    ) -> Result<LastGeometrySpec, AtelierError> {
        self.runtime.block_on(self.store.upsert_custom_last(spec))
    }

    pub fn predict_last_fit(
        &self,
        benchmark_last_id: String,
        benchmark_size_label: String,
        target_last_id: String,
        foot_length_mm: Option<f32>,
        ball_girth_mm: Option<f32>,
    ) -> Result<LastFitPrediction, AtelierError> {
        let custom = self
            .runtime
            .block_on(self.store.list_custom_lasts())
            .unwrap_or_default();
        sizing_graph::predict_cross_brand_last_fit_with_custom(
            &custom,
            &benchmark_last_id,
            &benchmark_size_label,
            &target_last_id,
            foot_length_mm,
            ball_girth_mm,
        )
    }

    pub fn list_makers(&self) -> Result<Vec<MakerRecord>, AtelierError> {
        self.runtime.block_on(self.store.list_makers())
    }

    pub fn upsert_maker(&self, maker: MakerRecord) -> Result<MakerRecord, AtelierError> {
        self.runtime.block_on(self.store.upsert_maker(maker))
    }

    pub fn delete_maker(&self, maker_id: String) -> Result<bool, AtelierError> {
        self.runtime.block_on(self.store.delete_maker(&maker_id))
    }

    pub fn list_material_mills(&self) -> Result<Vec<MaterialMillRecord>, AtelierError> {
        self.runtime.block_on(self.store.list_mills())
    }

    pub fn upsert_material_mill(
        &self,
        mill: MaterialMillRecord,
    ) -> Result<MaterialMillRecord, AtelierError> {
        self.runtime.block_on(self.store.upsert_mill(mill))
    }

    pub fn delete_material_mill(&self, mill_id: String) -> Result<bool, AtelierError> {
        self.runtime.block_on(self.store.delete_mill(&mill_id))
    }

    pub fn list_item_dossiers(&self) -> Result<Vec<ItemSpatialDossier>, AtelierError> {
        self.runtime.block_on(self.store.list_dossiers())
    }

    pub fn get_item_dossier(
        &self,
        item_id: String,
    ) -> Result<Option<ItemSpatialDossier>, AtelierError> {
        self.runtime.block_on(self.store.get_dossier(&item_id))
    }

    pub fn upsert_item_dossier(
        &self,
        dossier: ItemSpatialDossier,
    ) -> Result<ItemSpatialDossier, AtelierError> {
        self.runtime.block_on(self.store.upsert_dossier(dossier))
    }

    pub fn lookup_workshop_gazetteer(&self, query: String) -> Vec<WorkshopGazetteerEntry> {
        gazetteer::lookup_gazetteer(&query)
    }

    pub fn resolve_item_route(
        &self,
        item_id: String,
        destination_city: String,
        destination_lat: f64,
        destination_lon: f64,
        supply_chain_mode: bool,
    ) -> Result<Vec<ShipmentWaypoint>, AtelierError> {
        let item = self.runtime.block_on(self.store.get_item(&item_id))?;
        let dossier = self.runtime.block_on(self.store.get_dossier(&item_id))?;
        let makers = self.runtime.block_on(self.store.list_makers())?;
        let mills = self.runtime.block_on(self.store.list_mills())?;
        Ok(gazetteer::resolve_item_route_waypoints(
            &item,
            dossier.as_ref(),
            &makers,
            &mills,
            &destination_city,
            GeoCoordinate {
                lat: destination_lat,
                lon: destination_lon,
            },
            supply_chain_mode,
        ))
    }

    pub fn export_tailor_work_order(
        &self,
        item_id: String,
        output_pdf_path: String,
        owner_display_name: String,
    ) -> Result<WorkOrderExportResult, AtelierError> {
        let item = self.runtime.block_on(self.store.get_item(&item_id))?;
        let dossier = self.runtime.block_on(self.store.get_dossier(&item_id))?;
        provenance::compile_tailor_work_order(
            &item,
            dossier.as_ref(),
            &PathBuf::from(output_pdf_path),
            &owner_display_name,
        )
    }

    pub fn simulate_watchlist_acquisition(
        &self,
        candidate_item_id: String,
    ) -> Result<WatchlistSimulationReport, AtelierError> {
        let items = self.runtime.block_on(self.store.list_items())?;
        let events = self.runtime.block_on(self.store.list_events(None))?;
        analytics::simulate_watchlist_candidate(&items, &events, &candidate_item_id)
    }

    pub fn get_sync_status(&self) -> SyncStatusSnapshot {
        self.sync_state
            .read()
            .map(|s| s.clone())
            .unwrap_or(SyncStatusSnapshot {
                sync_enabled: false,
                paired_peers: 0,
                last_synced_at_ms: None,
                crdt_op_count: 0,
            })
    }

    pub fn generate_sync_pairing_ticket(
        &self,
        encryption_key_hex: String,
    ) -> Result<SyncPairingTicket, AtelierError> {
        sync::generate_pairing_ticket(&self.root_dir, &encryption_key_hex)
    }

    pub fn sync_with_peer_ticket(
        &self,
        peer_ticket_payload: String,
        encryption_key_hex: String,
    ) -> Result<SyncStatusSnapshot, AtelierError> {
        let status = self.runtime.block_on(sync::sync_with_peer(
            &self.store,
            &peer_ticket_payload,
            &encryption_key_hex,
        ))?;
        if let Ok(mut guard) = self.sync_state.write() {
            *guard = status.clone();
        }
        Ok(status)
    }

    pub fn compute_item_provenance(
        &self,
        item_id: String,
        signer_pub_hex: Option<String>,
        signature_hex: Option<String>,
    ) -> Result<MerkleProvenanceProof, AtelierError> {
        let item = self.runtime.block_on(self.store.get_item(&item_id))?;
        let events = self
            .runtime
            .block_on(self.store.list_events(Some(&item_id)))?;
        provenance::compute_merkle_proof(
            &item,
            &events,
            signer_pub_hex.as_deref(),
            signature_hex.as_deref(),
        )
    }

    pub fn export_insurance_dossier(
        &self,
        output_pdf_path: String,
        owner_display_name: String,
        signer_pub_hex: Option<String>,
        signature_hex: Option<String>,
    ) -> Result<DossierExportResult, AtelierError> {
        let items = self.runtime.block_on(self.store.list_items())?;
        let events = self.runtime.block_on(self.store.list_events(None))?;
        provenance::compile_insurance_dossier(
            &items,
            &events,
            &PathBuf::from(output_pdf_path),
            &owner_display_name,
            signer_pub_hex.as_deref(),
            signature_hex.as_deref(),
        )
    }
}
