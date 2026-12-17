pub mod merkle;
pub mod typst_dossier;

use std::path::Path;

use crate::schema::*;

pub use merkle::{compute_collection_merkle_root, verify_ed25519_merkle_signature};

/// Computes the deterministic domain-separated binary BLAKE3 Merkle provenance proof
/// for a single garment and its immutable event history, optionally verifying a
/// Touch ID / Keychain Ed25519 signature over the 32-byte Merkle root.
pub fn compute_merkle_proof(
    item: &ItemRecord,
    events: &[WardrobeEventRecord],
    signer_pub_hex: Option<&str>,
    signature_hex: Option<&str>,
) -> Result<MerkleProvenanceProof, AtelierError> {
    merkle::compute_merkle_proof(item, events, signer_pub_hex, signature_hex)
}

/// Compiles an archival PDF/A-2b valuation & cryptographic provenance dossier in-memory
/// via embedded Typst 0.15.1 and bundled SIL-OFL editorial variable fonts.
pub fn compile_insurance_dossier(
    items: &[ItemRecord],
    events: &[WardrobeEventRecord],
    output_pdf_path: &Path,
    owner_display_name: &str,
    signer_pub_hex: Option<&str>,
    signature_hex: Option<&str>,
) -> Result<DossierExportResult, AtelierError> {
    typst_dossier::compile_insurance_dossier(
        items,
        events,
        output_pdf_path,
        owner_display_name,
        signer_pub_hex,
        signature_hex,
    )
}

/// Compiles a 1-page Tailor & Cobbler Work-Order Ticket PDF in-memory via embedded Typst 0.15.1.
pub fn compile_tailor_work_order(
    item: &ItemRecord,
    dossier: Option<&ItemSpatialDossier>,
    output_pdf_path: &Path,
    owner_display_name: &str,
) -> Result<WorkOrderExportResult, AtelierError> {
    typst_dossier::compile_tailor_work_order(item, dossier, output_pdf_path, owner_display_name)
}

#[cfg(test)]
mod tests {
    use crate::AtelierVaultEngine;
    use ed25519_dalek::{Signer, SigningKey};

    #[test]
    fn end_to_end_vault_engine_provenance_and_typst_dossier_export() {
        let tmp = tempfile::tempdir().unwrap();
        let vault_dir = tmp.path().join("vault");
        let engine = AtelierVaultEngine::open(vault_dir.to_string_lossy().into_owned()).unwrap();

        let seeded = engine.seed_demo_closet_if_empty().unwrap();
        assert!(seeded > 0);

        let items = engine.list_items().unwrap();
        let first = items.first().expect("seeded garment");

        // 1. Unsigned garment Merkle provenance proof
        let unsigned_proof = engine
            .compute_item_provenance(first.id.clone(), None, None)
            .unwrap();
        assert_eq!(unsigned_proof.item_id, first.id);
        assert_eq!(unsigned_proof.merkle_root_blake3.len(), 64);
        assert!(unsigned_proof.leaf_hashes.len() >= 3);
        assert!(!unsigned_proof.verified);

        // 2. Sign raw 32-byte Merkle root with Ed25519 (mirroring Swift CryptoKit / Touch ID Enclave)
        let root_32_bytes = hex::decode(&unsigned_proof.merkle_root_blake3).unwrap();
        assert_eq!(root_32_bytes.len(), 32);

        let signing_key = SigningKey::from_bytes(&[0x5Au8; 32]);
        let pub_hex = hex::encode(signing_key.verifying_key().to_bytes());
        let sig_hex = hex::encode(signing_key.sign(&root_32_bytes).to_bytes());

        let signed_proof = engine
            .compute_item_provenance(
                first.id.clone(),
                Some(pub_hex.clone()),
                Some(sig_hex.clone()),
            )
            .unwrap();
        assert!(signed_proof.verified);
        assert!(signed_proof.signed_at_ms.is_some());
        assert_eq!(
            signed_proof.merkle_root_blake3,
            unsigned_proof.merkle_root_blake3
        );

        // 3. Export signed Typst PDF/A dossier (validating both single-item anchor & collection root flows)
        let pdf_item_signed = tmp.path().join("item-anchor-dossier.pdf");
        let dossier_1 = engine
            .export_insurance_dossier(
                pdf_item_signed.to_string_lossy().into_owned(),
                "Atelier Collector".to_string(),
                Some(pub_hex.clone()),
                Some(sig_hex),
            )
            .unwrap();
        assert!(pdf_item_signed.is_file());
        let pdf_1_bytes = std::fs::read(&pdf_item_signed).unwrap();
        assert!(pdf_1_bytes.starts_with(b"%PDF-"));
        assert_eq!(dossier_1.pdf_blake3_hash.len(), 64);
        assert_eq!(dossier_1.merkle_root_blake3.len(), 64);
        assert_eq!(dossier_1.item_count, items.len() as u32);

        // 4. Sign the collection master Merkle root (mirroring AtelierStore.exportTouchIdSignedInsuranceDossier)
        let coll_root_32 = hex::decode(&dossier_1.merkle_root_blake3).unwrap();
        let coll_sig_hex = hex::encode(signing_key.sign(&coll_root_32).to_bytes());
        let pdf_coll_signed = tmp.path().join("collection-signed-dossier.pdf");
        let dossier_2 = engine
            .export_insurance_dossier(
                pdf_coll_signed.to_string_lossy().into_owned(),
                "Atelier Collector".to_string(),
                Some(pub_hex.clone()),
                Some(coll_sig_hex.clone()),
            )
            .unwrap();
        assert!(pdf_coll_signed.is_file());
        let pdf_2_bytes = std::fs::read(&pdf_coll_signed).unwrap();
        assert!(pdf_2_bytes.starts_with(b"%PDF-"));
        assert_eq!(dossier_2.merkle_root_blake3, dossier_1.merkle_root_blake3);
        let budget_ms: u64 = if cfg!(debug_assertions) { 250 } else { 100 };
        let mut best_warm_ms = dossier_2.compile_duration_ms;
        for pass in 0..2 {
            let pdf_coll_warm = tmp
                .path()
                .join(format!("collection-signed-dossier-warm-{pass}.pdf"));
            let dossier_warm = engine
                .export_insurance_dossier(
                    pdf_coll_warm.to_string_lossy().into_owned(),
                    "Atelier Collector".to_string(),
                    Some(pub_hex.clone()),
                    Some(coll_sig_hex.clone()),
                )
                .unwrap();
            best_warm_ms = best_warm_ms.min(dossier_warm.compile_duration_ms);
        }
        assert!(
            best_warm_ms < budget_ms,
            "Expected warm dossier compile in < {budget_ms}ms, measured {}ms",
            best_warm_ms
        );
    }
}
