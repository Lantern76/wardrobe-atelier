pub mod crdt;
pub mod iroh_mesh;

use std::path::Path;

use crate::schema::*;
use crate::vault::VaultCoordinator;

pub use crdt::{AtelierCrdtDocument, DEFAULT_CRDT_FILENAME, crdt_file_path_for_vault};
pub use iroh_mesh::{
    ATELIER_MDNS_SERVICE_TYPE, ATELIER_SYNC_ALPN, DEFAULT_TICKET_TTL_MS, DiscoveredLanPeer,
    E2EE_AAD, LanMdnsDiscovery, PairingTicketPayload, SyncMeshNode, TICKET_URI_PREFIX,
    compute_key_commitment, decrypt_frame, encrypt_frame, load_or_create_node_secret_key,
    parse_encryption_key_hex, verify_key_commitment,
};

/// Generates an ephemeral QR pairing ticket (`atelier-p2p://v2/<base64url_nopad>`) offline.
///
/// **Zero Unprompted Network Guardrail**: Validates the 32-byte hex key and loads/creates the
/// persistent Ed25519 node identity at `<root_dir>/v2/iroh_secret.key` without binding any socket.
pub fn generate_pairing_ticket(
    root_dir: &Path,
    encryption_key_hex: &str,
) -> Result<SyncPairingTicket, AtelierError> {
    iroh_mesh::generate_pairing_ticket_offline(root_dir, encryption_key_hex)
}

/// Connects to a peer's `atelier-p2p://v2/...` pairing ticket over Iroh QUIC (`RelayMode::Disabled`),
/// performs the `XChaCha20Poly1305` E2EE Loro CRDT + BLAKE3 media blob sync exchange, persists
/// `<root_dir>/v2/sync_state.loro`, reconciles updates into `store`, and closes all UDP sockets.
pub async fn sync_with_peer(
    store: &VaultCoordinator,
    peer_ticket_payload: &str,
    encryption_key_hex: &str,
) -> Result<SyncStatusSnapshot, AtelierError> {
    // Validate key format, ticket URI, expiry, and keyed BLAKE3 commitment BEFORE opening any UDP socket.
    let key_bytes = iroh_mesh::parse_encryption_key_hex(encryption_key_hex)?;
    let ticket = PairingTicketPayload::decode_uri(peer_ticket_payload)?;
    let now_ms = chrono::Utc::now().timestamp_millis();
    let (_peer_id, direct_addrs) = ticket.validate(&key_bytes, now_ms)?;

    let use_loopback_only =
        !direct_addrs.is_empty() && direct_addrs.iter().all(|addr| addr.ip().is_loopback());

    let node = if use_loopback_only {
        SyncMeshNode::bind_loopback(&store.root_dir).await?
    } else {
        SyncMeshNode::bind(&store.root_dir).await?
    };

    let result = node
        .connect_and_sync(store, peer_ticket_payload, encryption_key_hex)
        .await;

    // Always tear down the transient QUIC endpoint so zero background sockets remain open.
    node.close().await;

    result
}
