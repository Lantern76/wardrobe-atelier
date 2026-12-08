pub mod crdt;
pub mod iroh_mesh;

use std::path::Path;
use crate::schema::*;
use crate::vault::VaultCoordinator;

pub fn generate_pairing_ticket(
    _root_dir: &Path,
    _encryption_key_hex: &str,
) -> Result<SyncPairingTicket, AtelierError> {
    let now = chrono::Utc::now().timestamp_millis();
    Ok(SyncPairingTicket {
        endpoint_id: "offline-unpaired".to_string(),
        ticket_qr_payload: "atelier-p2p://uninitialized".to_string(),
        created_at_ms: now,
        expires_at_ms: now + 300_000,
    })
}

pub async fn sync_with_peer(
    _store: &VaultCoordinator,
    _peer_ticket_payload: &str,
    _encryption_key_hex: &str,
) -> Result<SyncStatusSnapshot, AtelierError> {
    Ok(SyncStatusSnapshot {
        sync_enabled: false,
        paired_peers: 0,
        last_synced_at_ms: None,
        crdt_op_count: 0,
    })
}
