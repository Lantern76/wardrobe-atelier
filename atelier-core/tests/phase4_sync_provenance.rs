use std::io::Cursor;
use std::sync::Arc;

use atelier_core::analytics::apply_wear_event;
use atelier_core::schema::*;
use atelier_core::sync::{
    AtelierCrdtDocument, LanMdnsDiscovery, PairingTicketPayload, SyncMeshNode,
    crdt_file_path_for_vault, parse_encryption_key_hex, sync_with_peer,
};
use atelier_core::vault::VaultCoordinator;
use atelier_core::AtelierVaultEngine;

fn synthesize_boot_raster_png(width: u32, height: u32) -> Vec<u8> {
    let img = image::RgbImage::from_fn(width, height, |x, y| {
        let r = (92 + ((x * 80) / width.max(1))) as u8;
        let g = (48 + ((y * 52) / height.max(1))) as u8;
        let b = 34u8;
        image::Rgb([r, g, b])
    });
    let mut png_bytes = Vec::new();
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut Cursor::new(&mut png_bytes), image::ImageFormat::Png)
        .expect("encode synthetic heritage boot PNG");
    png_bytes
}

fn make_shared_shirt() -> ItemRecord {
    let oklch = OklchColor::from_hex("#7BA4C7");
    ItemRecord {
        id: "shared-drakes-ocbd".to_string(),
        name: "Blue Stripe Selvedge OCBD".to_string(),
        brand: "Drake's".to_string(),
        category: GarmentCategory::Shirts,
        category_label: "Shirts".to_string(),
        size_label: "15.5 / 39".to_string(),
        status: GarmentStatus::Owned,
        season: SeasonTag::AllSeason,
        favorite: true,
        notes: "Somerset factory".to_string(),
        material: MaterialProfile {
            color_name: "Sky Blue".to_string(),
            oklch_primary: oklch.clone(),
            oklch_palette: vec![oklch],
            fabric_type: FabricType::SelvedgeOxford,
            sheen: 0.24,
            roughness: 0.68,
            fiber_composition: Some("100% Cotton".to_string()),
        },
        financials: AcquisitionFinancials {
            price_minor: Some(24500),
            retail_price_minor: Some(29500),
            shipping_minor: Some(1500),
            duty_usd_minor: Some(0),
            currency: CurrencyCode::Usd,
            computed_landed_minor: Some(26000),
        },
        shipment: ShipmentProvenance {
            order_ref: "DRK-1042".to_string(),
            order_date: "2026-09-12".to_string(),
            carrier: "DHL".to_string(),
            tracking: "DHL8891".to_string(),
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

fn make_alden_boot(photo_asset: MediaAsset) -> ItemRecord {
    let oklch = OklchColor::from_hex("#5A3222");
    ItemRecord {
        id: "boot-alden-403".to_string(),
        name: "Indy Boot 403 Chromexcel".to_string(),
        brand: "Alden".to_string(),
        category: GarmentCategory::Footwear,
        category_label: "Footwear".to_string(),
        size_label: "9.5D US (Trubalance)".to_string(),
        status: GarmentStatus::Owned,
        season: SeasonTag::FallWinter,
        favorite: true,
        notes: "Neocork sole, Thomas heel".to_string(),
        material: MaterialProfile {
            color_name: "Dark Brown".to_string(),
            oklch_primary: oklch.clone(),
            oklch_palette: vec![oklch],
            fabric_type: FabricType::BoxCalf,
            sheen: 0.72,
            roughness: 0.26,
            fiber_composition: Some("Horween Chromexcel".to_string()),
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
            order_ref: "ALD-403-2026".to_string(),
            order_date: "2026-10-18".to_string(),
            carrier: "UPS".to_string(),
            tracking: "1Z403999".to_string(),
            tracking_url: None,
        },
        care: CareStateSnapshot {
            completed_task_ids: vec!["cedar-trees-inserted".to_string()],
            last_conditioned_at_ms: None,
            cedar_rest_until_ms: None,
            wears_since_conditioning: 0,
            rain_exposures_since_conditioning: 0,
            needs_conditioning_alert: false,
            conditioning_alert_message: None,
        },
        media: vec![photo_asset],
        wear_count: 0,
        last_worn_ms: None,
        last_worn_label: None,
        embedding_siglip2: None,
        created_at_ms: 1_761_000_000_000,
        updated_at_ms: 1_761_000_000_000,
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn test_two_mac_serverless_quic_loro_crdt_e2ee_and_blake3_blob_sync() {
    let mac_a_tmp = tempfile::tempdir().expect("mac A tempdir");
    let mac_b_tmp = tempfile::tempdir().expect("mac B tempdir");

    let mac_a_store = Arc::new(
        VaultCoordinator::open(mac_a_tmp.path())
            .await
            .expect("open Mac A VaultCoordinator"),
    );
    let mac_b_store = Arc::new(
        VaultCoordinator::open(mac_b_tmp.path())
            .await
            .expect("open Mac B VaultCoordinator"),
    );

    // Both Macs share a pre-existing Drake's OCBD shirt at wear_count = 0.
    let base_shirt = make_shared_shirt();
    mac_a_store
        .upsert_item(base_shirt.clone())
        .await
        .expect("seed shared shirt on Mac A");
    mac_b_store
        .upsert_item(base_shirt.clone())
        .await
        .expect("seed shared shirt on Mac B");

    // -------------------------------------------------------------------------
    // Mac A offline mutations:
    // 1. Ingest a real raster PNG boot photo (lossless PNG + 256/800px AVIF mipmaps)
    // 2. Add Alden Indy Boot & log +1 Wear
    // 3. Log +1 Wear on the shared shirt
    // -------------------------------------------------------------------------
    let boot_png_bytes = synthesize_boot_raster_png(120, 64);
    let expected_boot_hash = blake3::hash(&boot_png_bytes).to_hex().to_string();
    let boot_photo_staging = mac_a_tmp.path().join("indy_boot_403.png");
    std::fs::write(&boot_photo_staging, &boot_png_bytes).expect("write staging PNG");

    let boot_media = mac_a_store
        .ingest_media_file(&boot_photo_staging, MediaRole::Primary, 1_761_000_000_000)
        .expect("ingest boot PNG on Mac A");
    assert_eq!(boot_media.blake3_hash, expected_boot_hash);
    assert_eq!(boot_media.mipmaps.len(), 2);

    let mut alden_boot = make_alden_boot(boot_media);
    let boot_wear_ev = apply_wear_event(
        &mut alden_boot,
        None,
        WeatherExposure::Clear,
        1_761_100_000_000,
    );
    mac_a_store
        .append_event(boot_wear_ev)
        .await
        .expect("append boot wear on Mac A");
    mac_a_store
        .upsert_item(alden_boot)
        .await
        .expect("upsert boot on Mac A");

    let mut shirt_on_a = mac_a_store
        .get_item("shared-drakes-ocbd")
        .await
        .expect("get shirt on Mac A");
    let shirt_wear_a = apply_wear_event(
        &mut shirt_on_a,
        None,
        WeatherExposure::Clear,
        1_761_200_000_000,
    );
    mac_a_store
        .append_event(shirt_wear_a)
        .await
        .expect("append shirt wear on Mac A");
    mac_a_store
        .upsert_item(shirt_on_a)
        .await
        .expect("upsert shirt on Mac A");

    // -------------------------------------------------------------------------
    // Mac B concurrent offline mutations:
    // 1. Concurrently log +1 Wear on the same shared shirt!
    // 2. Create a new SpatialOutfit referencing the shared shirt
    // 3. Upsert a heritage SizingProfile
    // -------------------------------------------------------------------------
    let mut shirt_on_b = mac_b_store
        .get_item("shared-drakes-ocbd")
        .await
        .expect("get shirt on Mac B");
    let shirt_wear_b = apply_wear_event(
        &mut shirt_on_b,
        Some("outfit-autumn-oxford".to_string()),
        WeatherExposure::Rain,
        1_761_300_000_000,
    );
    mac_b_store
        .append_event(shirt_wear_b)
        .await
        .expect("append concurrent shirt wear on Mac B");
    mac_b_store
        .upsert_item(shirt_on_b)
        .await
        .expect("upsert shirt on Mac B");

    let spatial_outfit = SpatialOutfit {
        id: "outfit-autumn-oxford".to_string(),
        name: "Autumn Oxford & Chromexcel".to_string(),
        layers: vec![SpatialCanvasLayer {
            item_id: "shared-drakes-ocbd".to_string(),
            z_index: 1,
            x: 180.0,
            y: 120.0,
            scale: 1.0,
            rotation_deg: 0.0,
            relit_asset_hash: None,
        }],
        created_at_ms: 1_761_300_000_000,
        updated_at_ms: 1_761_300_000_000,
    };
    mac_b_store
        .upsert_outfit(spatial_outfit.clone())
        .await
        .expect("upsert SpatialOutfit on Mac B");

    let sizing_profile = SizingProfile {
        id: "size-trubalance-95d".to_string(),
        label: "Alden Trubalance Benchmark".to_string(),
        value: "9.5D US".to_string(),
        note: "Medium wool boot sock".to_string(),
        category: GarmentCategory::Footwear,
        chest_mm: None,
        shoulder_mm: None,
        sleeve_mm: None,
        length_mm: None,
        waist_mm: None,
        rise_mm: None,
        thigh_mm: None,
        inseam_mm: None,
        hem_mm: None,
        foot_length_mm: Some(274.0),
        ball_girth_mm: Some(252.0),
        instep_girth_mm: Some(255.0),
        heel_width_mm: Some(68.0),
        benchmark_last_id: Some("alden-trubalance".to_string()),
    };
    mac_b_store
        .upsert_size(sizing_profile.clone())
        .await
        .expect("upsert SizingProfile on Mac B");

    // -------------------------------------------------------------------------
    // Serverless Localhost UDP QUIC + XChaCha20-Poly1305 E2EE Sync Session
    // -------------------------------------------------------------------------
    let shared_key_hex = "7e3c91a4b208f5d6194e8a7c3b50d2f16a8c4e9b0d1f3a5c7e9b1d3f5a7c9e1b";
    assert_eq!(shared_key_hex.len(), 64);

    let mac_a_node = Arc::new(
        SyncMeshNode::bind_loopback(&mac_a_store.root_dir)
            .await
            .expect("bind Mac A loopback QUIC endpoint"),
    );
    let live_ticket = mac_a_node
        .generate_live_ticket(shared_key_hex)
        .expect("generate Mac A live pairing ticket");
    assert!(live_ticket.ticket_qr_payload.starts_with("atelier-p2p://v2/"));

    let responder_node = mac_a_node.clone();
    let responder_store = mac_a_store.clone();
    let responder_key = shared_key_hex.to_string();
    let responder_handle = tokio::spawn(async move {
        responder_node
            .accept_sync_once(&responder_store, &responder_key)
            .await
    });

    let mac_b_status = sync_with_peer(
        &mac_b_store,
        &live_ticket.ticket_qr_payload,
        shared_key_hex,
    )
    .await
    .expect("Mac B sync_with_peer succeeds over localhost QUIC E2EE");

    let mac_a_status = responder_handle
        .await
        .expect("join Mac A responder task")
        .expect("Mac A accept_sync_once succeeds");

    mac_a_node.close().await;

    // -------------------------------------------------------------------------
    // Convergence & Cryptographic Verification Assertions
    // -------------------------------------------------------------------------
    assert!(mac_a_status.sync_enabled);
    assert!(mac_b_status.sync_enabled);
    assert_eq!(mac_a_status.paired_peers, 1);
    assert_eq!(mac_b_status.paired_peers, 1);
    assert!(mac_a_status.last_synced_at_ms.is_some());
    assert!(mac_b_status.last_synced_at_ms.is_some());
    assert!(mac_a_status.crdt_op_count > 0);
    assert!(mac_b_status.crdt_op_count > 0);

    // Persisted Loro CRDT snapshots must exist and load cleanly on both Macs.
    let crdt_a_path = crdt_file_path_for_vault(&mac_a_store.root_dir);
    let crdt_b_path = crdt_file_path_for_vault(&mac_b_store.root_dir);
    assert!(crdt_a_path.is_file());
    assert!(crdt_b_path.is_file());
    let reloaded_a = AtelierCrdtDocument::load_or_init(&crdt_a_path).unwrap();
    let reloaded_b = AtelierCrdtDocument::load_or_init(&crdt_b_path).unwrap();
    assert!(reloaded_a.op_count() > 0);
    assert!(reloaded_b.op_count() > 0);

    // Both Macs must converge to the exact same 2 garments & combined wear counts!
    let items_a = mac_a_store.list_items().await.unwrap();
    let items_b = mac_b_store.list_items().await.unwrap();
    assert_eq!(items_a.len(), 2);
    assert_eq!(items_b.len(), 2);

    let shirt_a_merged = mac_a_store.get_item("shared-drakes-ocbd").await.unwrap();
    let shirt_b_merged = mac_b_store.get_item("shared-drakes-ocbd").await.unwrap();
    assert_eq!(
        shirt_a_merged.wear_count, 2,
        "Mac A must reflect combined wear_count = 2 from concurrent +1 Wear logs"
    );
    assert_eq!(
        shirt_b_merged.wear_count, 2,
        "Mac B must reflect combined wear_count = 2 from concurrent +1 Wear logs"
    );
    assert_eq!(shirt_a_merged.last_worn_ms, Some(1_761_300_000_000));
    assert_eq!(shirt_b_merged.last_worn_ms, Some(1_761_300_000_000));

    let boot_a_merged = mac_a_store.get_item("boot-alden-403").await.unwrap();
    let boot_b_merged = mac_b_store.get_item("boot-alden-403").await.unwrap();
    assert_eq!(boot_a_merged.wear_count, 1);
    assert_eq!(boot_b_merged.wear_count, 1);
    assert!(boot_b_merged.care.cedar_rest_until_ms.is_some());
    assert_eq!(boot_b_merged.media.len(), 1);
    assert_eq!(boot_b_merged.media[0].blake3_hash, expected_boot_hash);

    // Both Macs must hold all 3 immutable WardrobeEventRecords.
    let events_a = mac_a_store.list_events(None).await.unwrap();
    let events_b = mac_b_store.list_events(None).await.unwrap();
    assert_eq!(events_a.len(), 3);
    assert_eq!(events_b.len(), 3);
    assert_eq!(events_a, events_b);

    // Mac A must now have Mac B's SpatialOutfit and SizingProfile.
    let outfits_a = mac_a_store.list_outfits().await.unwrap();
    let outfits_b = mac_b_store.list_outfits().await.unwrap();
    assert_eq!(outfits_a, vec![spatial_outfit.clone()]);
    assert_eq!(outfits_b, vec![spatial_outfit]);

    let sizes_a = mac_a_store.list_sizes().await.unwrap();
    let sizes_b = mac_b_store.list_sizes().await.unwrap();
    assert_eq!(sizes_a, vec![sizing_profile.clone()]);
    assert_eq!(sizes_b, vec![sizing_profile]);

    // Mac B's BLAKE3 media vault must now hold Mac A's boot photo (verified by BLAKE3 digest)
    // AND generated local 256px / 800px AVIF mipmaps!
    let mac_b_orig_path = mac_b_store
        .resolve_blob_path(&expected_boot_hash, 1600)
        .expect("resolve synced lossless original PNG on Mac B");
    let mac_b_orig_bytes = std::fs::read(&mac_b_orig_path).expect("read synced PNG bytes");
    assert_eq!(
        blake3::hash(&mac_b_orig_bytes).to_hex().to_string(),
        expected_boot_hash,
        "Synced media blob on Mac B must match exact BLAKE3 content hash"
    );
    assert_eq!(mac_b_orig_bytes, boot_png_bytes);

    let mac_b_mip256 = mac_b_store
        .resolve_blob_path(&expected_boot_hash, 256)
        .expect("resolve 256px AVIF mipmap on Mac B");
    assert!(mac_b_mip256.to_string_lossy().ends_with("_256.avif"));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn test_mismatched_encryption_key_rejected_cleanly_with_sync_error() {
    let mac_a_tmp = tempfile::tempdir().unwrap();
    let mac_b_tmp = tempfile::tempdir().unwrap();

    let mac_a_store = Arc::new(VaultCoordinator::open(mac_a_tmp.path()).await.unwrap());
    let mac_b_store = Arc::new(VaultCoordinator::open(mac_b_tmp.path()).await.unwrap());

    mac_a_store.upsert_item(make_shared_shirt()).await.unwrap();

    let mac_a_key_hex = "11".repeat(32);
    let wrong_key_hex = "22".repeat(32);

    let mac_a_node = Arc::new(
        SyncMeshNode::bind_loopback(&mac_a_store.root_dir)
            .await
            .unwrap(),
    );
    let live_ticket = mac_a_node.generate_live_ticket(&mac_a_key_hex).unwrap();

    // Layer 1 defense: ticket's keyed BLAKE3 commitment immediately rejects mismatched key offline!
    let commit_err = sync_with_peer(&mac_b_store, &live_ticket.ticket_qr_payload, &wrong_key_hex)
        .await
        .expect_err("Mismatched key must be rejected by ticket commitment check");
    assert!(
        matches!(commit_err, AtelierError::SyncError { .. }),
        "Expected AtelierError::SyncError, got {commit_err:?}"
    );

    // Layer 2 defense: even if an adversary forges a ticket commitment using wrong_key_hex and
    // connects over QUIC to Mac A's live listener, XChaCha20-Poly1305 AEAD rejects Frame 1!
    let decoded_payload = PairingTicketPayload::decode_uri(&live_ticket.ticket_qr_payload).unwrap();
    let wrong_key_bytes = parse_encryption_key_hex(&wrong_key_hex).unwrap();
    let forged_ticket = PairingTicketPayload::new(
        decoded_payload.endpoint_id,
        decoded_payload.direct_addrs,
        &wrong_key_bytes,
        decoded_payload.created_at_ms,
        decoded_payload.expires_at_ms,
    )
    .encode_uri()
    .unwrap();

    let responder_node = mac_a_node.clone();
    let responder_store = mac_a_store.clone();
    let responder_key = mac_a_key_hex.clone();
    let responder_task = tokio::spawn(async move {
        responder_node
            .accept_sync_once(&responder_store, &responder_key)
            .await
    });

    let wire_err = sync_with_peer(&mac_b_store, &forged_ticket, &wrong_key_hex)
        .await
        .expect_err("Wire-level XChaCha20-Poly1305 authentication must reject mismatched key");
    assert!(matches!(wire_err, AtelierError::SyncError { .. }));

    let responder_err = responder_task
        .await
        .unwrap()
        .expect_err("Mac A responder must reject unauthenticated E2EE frame");
    assert!(matches!(responder_err, AtelierError::SyncError { .. }));

    mac_a_node.close().await;

    // Mac B received nothing, and Mac A remained completely uncorrupted.
    assert!(mac_b_store.list_items().await.unwrap().is_empty());
    assert_eq!(mac_a_store.list_items().await.unwrap().len(), 1);
}

#[test]
fn test_uniffi_engine_zero_unprompted_network_and_lan_mdns_registration() {
    let tmp = tempfile::tempdir().unwrap();
    let engine = AtelierVaultEngine::open(tmp.path().join("vault").to_string_lossy().into_owned())
        .expect("open AtelierVaultEngine");

    let initial_status = engine.get_sync_status();
    assert!(!initial_status.sync_enabled);
    assert_eq!(initial_status.paired_peers, 0);
    assert!(initial_status.last_synced_at_ms.is_none());

    // Malformed key is rejected cleanly with AtelierError::SyncError.
    let bad_ticket_res = engine.generate_sync_pairing_ticket("not-a-64-char-hex-key".to_string());
    assert!(matches!(
        bad_ticket_res,
        Err(AtelierError::SyncError { .. })
    ));

    let valid_key_hex = "ab".repeat(32);
    let ticket = engine
        .generate_sync_pairing_ticket(valid_key_hex)
        .expect("generate offline pairing ticket");
    assert_eq!(ticket.endpoint_id.len(), 64);
    assert!(ticket.ticket_qr_payload.starts_with("atelier-p2p://v2/"));

    // Generating an offline QR ticket must NOT enable background sync sockets.
    assert!(!engine.get_sync_status().sync_enabled);

    // Verify LanMdnsDiscovery supports the 16-byte `_wardrobe-atelier._udp.local.` service label.
    if let Ok(mdns) = LanMdnsDiscovery::start_with_port(15_353) {
        let addr: std::net::SocketAddr = "127.0.0.1:49152".parse().unwrap();
        let fullname = mdns
            .advertise_peer("macbook-pro", &ticket.endpoint_id, addr)
            .expect("register _wardrobe-atelier._udp.local. mDNS service");
        assert!(fullname.contains("_wardrobe-atelier._udp.local."));
        mdns.shutdown();
    }
}
