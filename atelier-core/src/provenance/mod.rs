pub mod merkle;
pub mod typst_dossier;

use std::path::Path;
use crate::schema::*;

pub fn compute_merkle_proof(
    item: &ItemRecord,
    _events: &[WardrobeEventRecord],
    signer_pub_hex: Option<&str>,
    signature_hex: Option<&str>,
) -> Result<MerkleProvenanceProof, AtelierError> {
    let root = blake3::hash(item.id.as_bytes()).to_hex().to_string();
    Ok(MerkleProvenanceProof {
        item_id: item.id.clone(),
        merkle_root_blake3: root.clone(),
        leaf_hashes: vec![root],
        signer_public_key_hex: signer_pub_hex.map(ToOwned::to_owned),
        signature_ed25519_hex: signature_hex.map(ToOwned::to_owned),
        verified: false,
        signed_at_ms: None,
    })
}

pub fn compile_insurance_dossier(
    items: &[ItemRecord],
    _events: &[WardrobeEventRecord],
    output_pdf_path: &Path,
    _owner_display_name: &str,
    _signer_pub_hex: Option<&str>,
    _signature_hex: Option<&str>,
) -> Result<DossierExportResult, AtelierError> {
    Ok(DossierExportResult {
        output_pdf_path: output_pdf_path.to_string_lossy().into_owned(),
        pdf_blake3_hash: String::new(),
        merkle_root_blake3: String::new(),
        item_count: items.len() as u32,
        compile_duration_ms: 0,
    })
}
