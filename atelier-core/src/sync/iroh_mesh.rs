use std::collections::{BTreeMap, BTreeSet};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::path::{Path, PathBuf};
use std::str::FromStr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use base64::Engine as _;
use base64::engine::general_purpose::{STANDARD as BASE64_STD, URL_SAFE_NO_PAD};
use chacha20poly1305::XChaCha20Poly1305;
use chacha20poly1305::aead::array::Array;
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use iroh::endpoint::{PortmapperConfig, RecvStream, SendStream, presets};
use iroh::{Endpoint, EndpointAddr, EndpointId, RelayMode, SecretKey, TransportAddr};
use mdns_sd::{ServiceDaemon, ServiceEvent, ServiceInfo};
use serde::{Deserialize, Serialize};

use crate::schema::*;
use crate::sync::crdt::{AtelierCrdtDocument, crdt_file_path_for_vault, write_file_atomic};
use crate::vault::VaultCoordinator;
use crate::vault::media_blob::MediaBlobStore;

/// Application-Layer Protocol Negotiation identifier for Wardrobe Atelier v2 P2P QUIC sync.
pub const ATELIER_SYNC_ALPN: &[u8] = b"wardrobe-atelier/p2p-sync/2";

/// Local-area network mDNS-SD service type (`mdns-sd` configured with extended 24-byte label limit).
pub const ATELIER_MDNS_SERVICE_TYPE: &str = "_wardrobe-atelier._udp.local.";

/// URI scheme prefix for ephemeral QR pairing payloads.
pub const TICKET_URI_PREFIX: &str = "atelier-p2p://v2/";

/// Associated Authenticated Data bound to every XChaCha20-Poly1305 wire frame.
pub const E2EE_AAD: &[u8] = b"wardrobe-atelier-e2ee-v2";

/// Default ephemeral pairing ticket validity window (5 minutes).
pub const DEFAULT_TICKET_TTL_MS: i64 = 300_000;

const XNONCE_LEN: usize = 24;
const POLY1305_TAG_LEN: usize = 16;
const MAX_WIRE_FRAME_BYTES: usize = 128 * 1024 * 1024;
const NODE_SECRET_FILENAME: &str = "iroh_secret.key";
const PAIRED_PEERS_FILENAME: &str = "paired_peers.json";

static NONCE_COUNTER: AtomicU64 = AtomicU64::new(1);

/// Parses a 64-character hex string into a 32-byte `XChaCha20Poly1305` symmetric key.
pub fn parse_encryption_key_hex(encryption_key_hex: &str) -> Result<[u8; 32], AtelierError> {
    let clean = encryption_key_hex.trim();
    if clean.len() != 64 {
        return Err(AtelierError::SyncError {
            reason: format!(
                "Invalid E2EE hex key length: expected 64 hex chars (32 bytes), got {}",
                clean.len()
            ),
        });
    }
    let decoded = hex::decode(clean).map_err(|e| AtelierError::SyncError {
        reason: format!("Invalid E2EE hex key encoding: {e}"),
    })?;
    decoded.try_into().map_err(|_| AtelierError::SyncError {
        reason: "Decoded E2EE key did not produce 32 bytes".to_string(),
    })
}

/// Generates a unique 24-byte `XNonce` by combining 256 bits of OS CSPRNG entropy
/// (`SecretKey::generate()`) with a process-wide monotonic counter and nanosecond clock
/// through a keyed BLAKE3 XOF.
fn generate_random_xnonce(key_bytes: &[u8; 32]) -> [u8; XNONCE_LEN] {
    let os_entropy = SecretKey::generate().to_bytes();
    let seq = NONCE_COUNTER.fetch_add(1, Ordering::Relaxed);
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);

    let mut hasher = blake3::Hasher::new_keyed(key_bytes);
    hasher.update(b"wardrobe-atelier-xchacha20-xnonce-v2:");
    hasher.update(&os_entropy);
    hasher.update(&seq.to_le_bytes());
    hasher.update(&nanos.to_le_bytes());

    let mut nonce = [0u8; XNONCE_LEN];
    hasher.finalize_xof().fill(&mut nonce);
    nonce
}

/// Encrypts `plaintext` with `XChaCha20Poly1305` (`AAD = b"wardrobe-atelier-e2ee-v2"`)
/// and prepends the 24-byte `XNonce` (`[nonce_24 || ciphertext || tag_16]`).
pub fn encrypt_frame(key_bytes: &[u8; 32], plaintext: &[u8]) -> Result<Vec<u8>, AtelierError> {
    let key = Array(*key_bytes);
    let nonce_bytes = generate_random_xnonce(key_bytes);
    let nonce = Array(nonce_bytes);
    let cipher = XChaCha20Poly1305::new(&key);

    let ciphertext = cipher
        .encrypt(
            &nonce,
            Payload {
                msg: plaintext,
                aad: E2EE_AAD,
            },
        )
        .map_err(|_| AtelierError::SyncError {
            reason: "XChaCha20-Poly1305 frame encryption failed".to_string(),
        })?;

    let mut frame = Vec::with_capacity(XNONCE_LEN + ciphertext.len());
    frame.extend_from_slice(&nonce_bytes);
    frame.extend_from_slice(&ciphertext);
    Ok(frame)
}

/// Authenticates and decrypts an `XChaCha20Poly1305` frame (`[nonce_24 || ciphertext || tag_16]`).
/// Returns `AtelierError::SyncError` immediately on tampered ciphertext, wrong AAD, or wrong peer key.
pub fn decrypt_frame(key_bytes: &[u8; 32], frame: &[u8]) -> Result<Vec<u8>, AtelierError> {
    if frame.len() < XNONCE_LEN + POLY1305_TAG_LEN {
        return Err(AtelierError::SyncError {
            reason: format!(
                "Truncated E2EE frame: expected >= {} bytes, got {}",
                XNONCE_LEN + POLY1305_TAG_LEN,
                frame.len()
            ),
        });
    }

    let mut nonce_bytes = [0u8; XNONCE_LEN];
    nonce_bytes.copy_from_slice(&frame[..XNONCE_LEN]);
    let ciphertext = &frame[XNONCE_LEN..];

    let key = Array(*key_bytes);
    let nonce = Array(nonce_bytes);
    let cipher = XChaCha20Poly1305::new(&key);

    cipher
        .decrypt(
            &nonce,
            Payload {
                msg: ciphertext,
                aad: E2EE_AAD,
            },
        )
        .map_err(|_| AtelierError::SyncError {
            reason: "XChaCha20-Poly1305 E2EE authentication failed: mismatched encryption key or tampered ciphertext".to_string(),
        })
}

/// Computes a keyed BLAKE3 MAC proving possession of `key_bytes` for an ephemeral pairing ticket
/// without exposing the key itself in the QR payload.
pub fn compute_key_commitment(
    key_bytes: &[u8; 32],
    endpoint_id: &str,
    created_at_ms: i64,
    expires_at_ms: i64,
) -> String {
    let mut hasher = blake3::Hasher::new_keyed(key_bytes);
    hasher.update(b"wardrobe-atelier-p2p-ticket-mac-v2:");
    hasher.update(endpoint_id.as_bytes());
    hasher.update(b":");
    hasher.update(&created_at_ms.to_le_bytes());
    hasher.update(b":");
    hasher.update(&expires_at_ms.to_le_bytes());
    hasher.finalize().to_hex().to_string()
}

/// Verifies the ticket's `key_commitment_blake3` in constant time via `blake3::Hash` equality.
pub fn verify_key_commitment(
    key_bytes: &[u8; 32],
    endpoint_id: &str,
    created_at_ms: i64,
    expires_at_ms: i64,
    expected_commitment_hex: &str,
) -> Result<(), AtelierError> {
    let computed_hex = compute_key_commitment(key_bytes, endpoint_id, created_at_ms, expires_at_ms);
    let computed_hash =
        blake3::Hash::from_hex(&computed_hex).map_err(|_| AtelierError::SyncError {
            reason: "Internal BLAKE3 commitment digest error".to_string(),
        })?;
    let expected_hash =
        blake3::Hash::from_hex(expected_commitment_hex).map_err(|_| AtelierError::SyncError {
            reason: "Malformed key_commitment_blake3 digest in pairing ticket".to_string(),
        })?;

    if computed_hash != expected_hash {
        return Err(AtelierError::SyncError {
            reason: "Pairing ticket key commitment mismatch: encryption_key_hex does not match peer".to_string(),
        });
    }
    Ok(())
}

/// Serializable ephemeral QR pairing payload encoded as `atelier-p2p://v2/<base64url_nopad>`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairingTicketPayload {
    pub endpoint_id: String,
    pub direct_addrs: Vec<String>,
    pub key_commitment_blake3: String,
    pub created_at_ms: i64,
    pub expires_at_ms: i64,
}

impl PairingTicketPayload {
    pub fn new(
        endpoint_id: String,
        direct_addrs: Vec<String>,
        key_bytes: &[u8; 32],
        created_at_ms: i64,
        expires_at_ms: i64,
    ) -> Self {
        let key_commitment_blake3 =
            compute_key_commitment(key_bytes, &endpoint_id, created_at_ms, expires_at_ms);
        Self {
            endpoint_id,
            direct_addrs,
            key_commitment_blake3,
            created_at_ms,
            expires_at_ms,
        }
    }

    pub fn encode_uri(&self) -> Result<String, AtelierError> {
        let json_bytes = serde_json::to_vec(self).map_err(|e| AtelierError::SyncError {
            reason: format!("Failed serializing pairing ticket payload: {e}"),
        })?;
        Ok(format!(
            "{TICKET_URI_PREFIX}{}",
            URL_SAFE_NO_PAD.encode(&json_bytes)
        ))
    }

    pub fn decode_uri(uri: &str) -> Result<Self, AtelierError> {
        let encoded = uri
            .trim()
            .strip_prefix(TICKET_URI_PREFIX)
            .ok_or_else(|| AtelierError::SyncError {
                reason: format!(
                    "Unsupported pairing ticket URI scheme (expected '{TICKET_URI_PREFIX}...')"
                ),
            })?;
        if encoded.is_empty() {
            return Err(AtelierError::SyncError {
                reason: "Empty pairing ticket payload".to_string(),
            });
        }
        let json_bytes = URL_SAFE_NO_PAD
            .decode(encoded)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Invalid base64url encoding in pairing ticket: {e}"),
            })?;
        serde_json::from_slice(&json_bytes).map_err(|e| AtelierError::SyncError {
            reason: format!("Malformed pairing ticket JSON payload: {e}"),
        })
    }

    /// Validates ticket expiry, keyed BLAKE3 commitment, and Iroh `EndpointId` + direct `SocketAddr`s.
    pub fn validate(
        &self,
        key_bytes: &[u8; 32],
        now_ms: i64,
    ) -> Result<(EndpointId, Vec<SocketAddr>), AtelierError> {
        if self.expires_at_ms <= self.created_at_ms {
            return Err(AtelierError::SyncError {
                reason: "Invalid pairing ticket timestamps (expires_at_ms <= created_at_ms)"
                    .to_string(),
            });
        }
        if now_ms > self.expires_at_ms {
            return Err(AtelierError::SyncError {
                reason: format!(
                    "Pairing ticket expired at {} (current time {})",
                    self.expires_at_ms, now_ms
                ),
            });
        }

        verify_key_commitment(
            key_bytes,
            &self.endpoint_id,
            self.created_at_ms,
            self.expires_at_ms,
            &self.key_commitment_blake3,
        )?;

        let peer_id = EndpointId::from_str(&self.endpoint_id).map_err(|e| {
            AtelierError::SyncError {
                reason: format!("Invalid peer Iroh EndpointId '{}': {e}", self.endpoint_id),
            }
        })?;

        let mut addrs = Vec::with_capacity(self.direct_addrs.len());
        for raw in &self.direct_addrs {
            let parsed = SocketAddr::from_str(raw).map_err(|e| AtelierError::SyncError {
                reason: format!("Invalid direct SocketAddr '{raw}' in pairing ticket: {e}"),
            })?;
            addrs.push(parsed);
        }

        Ok((peer_id, addrs))
    }
}

/// Loads or atomically initializes the persistent 32-byte node `SecretKey` at
/// `<root_dir>/v2/iroh_secret.key` **completely offline** without opening any network socket.
pub fn load_or_create_node_secret_key(root_dir: &Path) -> Result<SecretKey, AtelierError> {
    let key_path = root_dir.join("v2").join(NODE_SECRET_FILENAME);
    if key_path.is_file() {
        let raw = std::fs::read(&key_path).map_err(|e| AtelierError::SyncError {
            reason: format!("Failed reading node secret key {}: {e}", key_path.display()),
        })?;
        if let Ok(bytes32) = <[u8; 32]>::try_from(raw.as_slice()) {
            return Ok(SecretKey::from_bytes(&bytes32));
        }
        if let Ok(text) = std::str::from_utf8(&raw) {
            if let Ok(decoded) = hex::decode(text.trim()) {
                if let Ok(bytes32) = <[u8; 32]>::try_from(decoded.as_slice()) {
                    return Ok(SecretKey::from_bytes(&bytes32));
                }
            }
        }
        return Err(AtelierError::SyncError {
            reason: format!(
                "Corrupt Iroh secret key at {} (expected 32 bytes)",
                key_path.display()
            ),
        });
    }

    let secret = SecretKey::generate();
    write_file_atomic(&key_path, &secret.to_bytes())?;

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&key_path, std::fs::Permissions::from_mode(0o600));
    }

    Ok(secret)
}

/// Generates an ephemeral QR pairing ticket offline without binding any UDP/TCP listener.
pub fn generate_pairing_ticket_offline(
    root_dir: &Path,
    encryption_key_hex: &str,
) -> Result<SyncPairingTicket, AtelierError> {
    let key_bytes = parse_encryption_key_hex(encryption_key_hex)?;
    let secret_key = load_or_create_node_secret_key(root_dir)?;
    let endpoint_id = secret_key.public().to_string();

    let created_at_ms = chrono::Utc::now().timestamp_millis();
    let expires_at_ms = created_at_ms + DEFAULT_TICKET_TTL_MS;

    let payload = PairingTicketPayload::new(
        endpoint_id.clone(),
        Vec::new(),
        &key_bytes,
        created_at_ms,
        expires_at_ms,
    );
    let ticket_qr_payload = payload.encode_uri()?;

    Ok(SyncPairingTicket {
        endpoint_id,
        ticket_qr_payload,
        created_at_ms,
        expires_at_ms,
    })
}

/// Resolved peer discovered on the local-area network via `_wardrobe-atelier._udp.local.` mDNS-SD.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DiscoveredLanPeer {
    pub fullname: String,
    pub endpoint_id: String,
    pub addrs: Vec<SocketAddr>,
}

/// Opt-in LAN mDNS service advertiser and browser (`_wardrobe-atelier._udp.local.`).
///
/// Never instantiated on startup; only created when LAN advertisement or browsing is requested.
pub struct LanMdnsDiscovery {
    daemon: ServiceDaemon,
}

impl LanMdnsDiscovery {
    pub fn start() -> Result<Self, AtelierError> {
        let daemon = ServiceDaemon::new().map_err(|e| AtelierError::SyncError {
            reason: format!("Failed starting mDNS LAN discovery daemon: {e}"),
        })?;
        // "wardrobe-atelier" is 16 bytes; raise RFC 6763 label cap from 15 -> 24 bytes.
        daemon
            .set_service_name_len_max(24)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed configuring mDNS service name length limit: {e}"),
            })?;
        Ok(Self { daemon })
    }

    pub fn start_with_port(mdns_port: u16) -> Result<Self, AtelierError> {
        let daemon =
            ServiceDaemon::new_with_port(mdns_port).map_err(|e| AtelierError::SyncError {
                reason: format!("Failed starting mDNS daemon on port {mdns_port}: {e}"),
            })?;
        daemon
            .set_service_name_len_max(24)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed configuring mDNS service name length limit: {e}"),
            })?;
        Ok(Self { daemon })
    }

    pub fn advertise_peer(
        &self,
        instance_name: &str,
        endpoint_id: &str,
        listen_addr: SocketAddr,
    ) -> Result<String, AtelierError> {
        let ip_str = listen_addr.ip().to_string();
        let short_id = &endpoint_id[..endpoint_id.len().min(12)];
        let host_name = format!("atelier-{short_id}.local.");
        let props = [("eid", endpoint_id), ("v", "2")];

        let mut service_info = ServiceInfo::new(
            ATELIER_MDNS_SERVICE_TYPE,
            instance_name,
            &host_name,
            ip_str.as_str(),
            listen_addr.port(),
            &props[..],
        )
        .map_err(|e| AtelierError::SyncError {
            reason: format!("Failed constructing mDNS ServiceInfo: {e}"),
        })?;
        service_info.set_requires_probe(false);
        let fullname = service_info.get_fullname().to_string();

        self.daemon
            .register(service_info)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed registering mDNS service: {e}"),
            })?;
        Ok(fullname)
    }

    pub async fn browse_peers(
        &self,
        timeout: Duration,
    ) -> Result<Vec<DiscoveredLanPeer>, AtelierError> {
        let receiver = self
            .daemon
            .browse(ATELIER_MDNS_SERVICE_TYPE)
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed browsing mDNS service {ATELIER_MDNS_SERVICE_TYPE}: {e}"),
            })?;

        let discovered = tokio::task::spawn_blocking(move || {
            let mut found: BTreeMap<String, DiscoveredLanPeer> = BTreeMap::new();
            let deadline = std::time::Instant::now() + timeout;

            loop {
                let now = std::time::Instant::now();
                if now >= deadline {
                    break;
                }
                let remaining = deadline.saturating_duration_since(now);
                let Ok(event) = receiver.recv_timeout(remaining) else {
                    break;
                };
                if let ServiceEvent::ServiceResolved(resolved) = event {
                    let Some(eid) = resolved.txt_properties.get_property_val_str("eid") else {
                        continue;
                    };
                    let port = resolved.port;
                    let addrs: Vec<SocketAddr> = resolved
                        .addresses
                        .iter()
                        .map(|scoped| SocketAddr::new(scoped.to_ip_addr(), port))
                        .collect();
                    if !addrs.is_empty() {
                        found.insert(
                            eid.to_string(),
                            DiscoveredLanPeer {
                                fullname: resolved.fullname,
                                endpoint_id: eid.to_string(),
                                addrs,
                            },
                        );
                    }
                }
            }
            found
        })
        .await
        .map_err(|e| AtelierError::SyncError {
            reason: format!("mDNS browse worker task join failed: {e}"),
        })?;

        let _ = self.daemon.stop_browse(ATELIER_MDNS_SERVICE_TYPE);
        Ok(discovered.into_values().collect())
    }

    pub fn shutdown(self) {
        let _ = self.daemon.shutdown();
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct SyncedBlobPayload {
    blake3_hash: String,
    role: MediaRole,
    captured_at_ms: i64,
    cutout_hash: Option<String>,
    raw_bytes_b64: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
enum SyncWireMessage {
    ClientHello {
        sender_endpoint_id: String,
        crdt_snapshot_b64: String,
        available_blob_hashes: Vec<String>,
    },
    ServerWelcome {
        responder_endpoint_id: String,
        crdt_snapshot_b64: String,
        blobs: Vec<SyncedBlobPayload>,
        requested_blob_hashes: Vec<String>,
    },
    ClientFinish {
        blobs: Vec<SyncedBlobPayload>,
    },
    ServerAck {
        crdt_op_count: u64,
    },
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct PairedPeersRegistry {
    peers: BTreeSet<String>,
    last_synced_at_ms: Option<i64>,
}

fn record_paired_peer(
    root_dir: &Path,
    peer_endpoint_id: &str,
    synced_at_ms: i64,
) -> Result<u32, AtelierError> {
    let path = root_dir.join("v2").join(PAIRED_PEERS_FILENAME);
    let mut reg: PairedPeersRegistry = if path.is_file() {
        std::fs::read(&path)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    } else {
        PairedPeersRegistry::default()
    };
    reg.peers.insert(peer_endpoint_id.to_string());
    reg.last_synced_at_ms = Some(synced_at_ms);

    let encoded = serde_json::to_vec_pretty(&reg).map_err(|e| AtelierError::SyncError {
        reason: format!("Failed serializing paired peers registry: {e}"),
    })?;
    write_file_atomic(&path, &encoded)?;
    Ok(reg.peers.len() as u32)
}

/// Explicit opt-in Iroh (`1.6.0`) QUIC P2P mesh endpoint (`RelayMode::Disabled`, zero cloud relays).
pub struct SyncMeshNode {
    root_dir: PathBuf,
    endpoint: Endpoint,
}

impl SyncMeshNode {
    /// Binds an offline/LAN-only Iroh QUIC endpoint on OS-assigned UDP sockets
    /// (`RelayMode::Disabled`, `PortmapperConfig::Disabled`, zero external DNS/Pkarr traffic).
    pub async fn bind(root_dir: &Path) -> Result<Self, AtelierError> {
        Self::bind_on(root_dir, None).await
    }

    /// Binds an offline Iroh QUIC endpoint strictly on `127.0.0.1:0` loopback UDP.
    pub async fn bind_loopback(root_dir: &Path) -> Result<Self, AtelierError> {
        let loopback = SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0);
        Self::bind_on(root_dir, Some(loopback)).await
    }

    /// Binds an offline Iroh QUIC endpoint on an optional explicit `SocketAddr`.
    pub async fn bind_on(
        root_dir: &Path,
        bind_addr: Option<SocketAddr>,
    ) -> Result<Self, AtelierError> {
        let secret_key = load_or_create_node_secret_key(root_dir)?;
        let mut builder = Endpoint::builder(presets::Minimal)
            .relay_mode(RelayMode::Disabled)
            .clear_address_lookup()
            .portmapper_config(PortmapperConfig::Disabled)
            .alpns(vec![ATELIER_SYNC_ALPN.to_vec()])
            .secret_key(secret_key);

        if let Some(addr) = bind_addr {
            builder = builder
                .clear_ip_transports()
                .bind_addr(addr)
                .map_err(|e| AtelierError::SyncError {
                    reason: format!("Invalid Iroh bind address {addr}: {e}"),
                })?;
        }

        let endpoint = builder.bind().await.map_err(|e| AtelierError::SyncError {
            reason: format!("Failed binding Iroh QUIC endpoint: {e}"),
        })?;

        Ok(Self {
            root_dir: root_dir.to_path_buf(),
            endpoint,
        })
    }

    /// Returns this node's 64-character hex Iroh `EndpointId` (`PublicKey`).
    pub fn endpoint_id(&self) -> String {
        self.endpoint.id().to_string()
    }

    /// Returns concrete dialable local/LAN UDP `SocketAddr`s for this bound endpoint.
    pub fn direct_addrs(&self) -> Vec<SocketAddr> {
        let mut addrs: BTreeSet<SocketAddr> = BTreeSet::new();

        for ip_addr in self.endpoint.addr().ip_addrs() {
            if !ip_addr.ip().is_unspecified() {
                addrs.insert(*ip_addr);
            }
        }

        for sock in self.endpoint.bound_sockets() {
            if sock.ip().is_unspecified() {
                if sock.is_ipv4() {
                    addrs.insert(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), sock.port()));
                }
            } else {
                addrs.insert(sock);
            }
        }

        addrs.into_iter().collect()
    }

    /// Generates a live ephemeral QR pairing ticket embedding this bound node's direct QUIC addresses.
    pub fn generate_live_ticket(
        &self,
        encryption_key_hex: &str,
    ) -> Result<SyncPairingTicket, AtelierError> {
        let key_bytes = parse_encryption_key_hex(encryption_key_hex)?;
        let endpoint_id = self.endpoint_id();
        let direct_addrs: Vec<String> = self
            .direct_addrs()
            .into_iter()
            .map(|a| a.to_string())
            .collect();

        let created_at_ms = chrono::Utc::now().timestamp_millis();
        let expires_at_ms = created_at_ms + DEFAULT_TICKET_TTL_MS;

        let payload = PairingTicketPayload::new(
            endpoint_id.clone(),
            direct_addrs,
            &key_bytes,
            created_at_ms,
            expires_at_ms,
        );
        let ticket_qr_payload = payload.encode_uri()?;

        Ok(SyncPairingTicket {
            endpoint_id,
            ticket_qr_payload,
            created_at_ms,
            expires_at_ms,
        })
    }

    /// Gracefully closes the QUIC endpoint and releases all bound UDP sockets.
    pub async fn close(&self) {
        self.endpoint.close().await;
    }

    /// Accepts one incoming QUIC P2P sync session, authenticates every frame with
    /// `XChaCha20Poly1305`, merges Loro CRDT state + BLAKE3-verified media blobs,
    /// persists `sync_state.loro`, and reconciles changes into `store`.
    pub async fn accept_sync_once(
        &self,
        store: &VaultCoordinator,
        encryption_key_hex: &str,
    ) -> Result<SyncStatusSnapshot, AtelierError> {
        let key_bytes = parse_encryption_key_hex(encryption_key_hex)?;

        let incoming = self
            .endpoint
            .accept()
            .await
            .ok_or_else(|| AtelierError::SyncError {
                reason: "Iroh QUIC endpoint closed while awaiting incoming peer".to_string(),
            })?;

        let conn = incoming.await.map_err(|e| AtelierError::SyncError {
            reason: format!("Incoming QUIC TLS handshake failed: {e}"),
        })?;
        let remote_peer_id = conn.remote_id().to_string();

        let (mut send, mut recv) = conn.accept_bi().await.map_err(|e| AtelierError::SyncError {
            reason: format!("Failed accepting bidirectional QUIC stream: {e}"),
        })?;

        // Step 1: Receive & authenticate ClientHello.
        let hello_msg = match read_encrypted_message(&mut recv, &key_bytes).await {
            Ok(msg) => msg,
            Err(err) => {
                conn.close(401u32.into(), b"e2ee-auth-failed");
                return Err(err);
            }
        };

        let (peer_crdt_bytes, peer_available_hashes) = match hello_msg {
            SyncWireMessage::ClientHello {
                crdt_snapshot_b64,
                available_blob_hashes,
                ..
            } => {
                let snap = BASE64_STD.decode(&crdt_snapshot_b64).map_err(|e| {
                    AtelierError::SyncError {
                        reason: format!("Invalid base64 CRDT snapshot in ClientHello: {e}"),
                    }
                })?;
                let set: BTreeSet<String> = available_blob_hashes.into_iter().collect();
                (snap, set)
            }
            _ => {
                conn.close(400u32.into(), b"unexpected-frame");
                return Err(AtelierError::SyncError {
                    reason: "Protocol violation: expected ClientHello as first frame".to_string(),
                });
            }
        };

        // Step 2: Load local CRDT, pull local vault mutations, and merge peer's Loro snapshot.
        let sync_path = crdt_file_path_for_vault(&store.root_dir);
        let mut crdt = AtelierCrdtDocument::load_or_init(&sync_path)?;
        crdt.sync_from_vault(store).await?;
        crdt.import_peer_snapshot(&peer_crdt_bytes)?;

        let merged_snapshot = crdt.export_snapshot()?;
        let referenced_assets = crdt.referenced_media_assets()?;
        let local_hashes = collect_available_blob_hashes(&store.blobs, &referenced_assets);

        let blobs_for_client =
            build_outgoing_blobs(&store.blobs, &referenced_assets, &peer_available_hashes)?;
        let requested_from_client =
            compute_missing_blob_hashes(&referenced_assets, &local_hashes);

        let welcome = SyncWireMessage::ServerWelcome {
            responder_endpoint_id: self.endpoint_id(),
            crdt_snapshot_b64: BASE64_STD.encode(&merged_snapshot),
            blobs: blobs_for_client,
            requested_blob_hashes: requested_from_client,
        };
        write_encrypted_message(&mut send, &key_bytes, &welcome).await?;

        // Step 3: Receive ClientFinish carrying any missing blobs from the initiator.
        let finish_msg = match read_encrypted_message(&mut recv, &key_bytes).await {
            Ok(msg) => msg,
            Err(err) => {
                conn.close(401u32.into(), b"e2ee-auth-failed");
                return Err(err);
            }
        };

        let client_blobs = match finish_msg {
            SyncWireMessage::ClientFinish { blobs } => blobs,
            _ => {
                conn.close(400u32.into(), b"unexpected-frame");
                return Err(AtelierError::SyncError {
                    reason: "Protocol violation: expected ClientFinish frame".to_string(),
                });
            }
        };

        verify_and_ingest_blobs(&store.blobs, &client_blobs, &referenced_assets)?;
        let crdt_op_count = crdt.apply_to_vault(store).await?;
        crdt.save()?;

        // Step 4: Send final authenticated ServerAck so initiator knows responder has committed.
        let ack = SyncWireMessage::ServerAck { crdt_op_count };
        write_encrypted_message(&mut send, &key_bytes, &ack).await?;
        send.finish().map_err(|e| AtelierError::SyncError {
            reason: format!("Failed finishing responder QUIC stream: {e}"),
        })?;

        // Wait briefly for initiator to acknowledge & close cleanly.
        let _ = tokio::time::timeout(Duration::from_secs(2), conn.closed()).await;

        let now_ms = chrono::Utc::now().timestamp_millis();
        let paired_peers = record_paired_peer(&self.root_dir, &remote_peer_id, now_ms)?;
        Ok(SyncStatusSnapshot {
            sync_enabled: true,
            paired_peers,
            last_synced_at_ms: Some(now_ms),
            crdt_op_count,
        })
    }

    /// Connects to a peer's `atelier-p2p://v2/...` pairing ticket over Iroh QUIC,
    /// exchanges `XChaCha20Poly1305`-encrypted Loro CRDT updates and BLAKE3-verified blobs,
    /// persists `sync_state.loro`, and reconciles merged state into `store`.
    pub async fn connect_and_sync(
        &self,
        store: &VaultCoordinator,
        peer_ticket_payload: &str,
        encryption_key_hex: &str,
    ) -> Result<SyncStatusSnapshot, AtelierError> {
        let key_bytes = parse_encryption_key_hex(encryption_key_hex)?;
        let ticket = PairingTicketPayload::decode_uri(peer_ticket_payload)?;
        let now_ms = chrono::Utc::now().timestamp_millis();
        let (peer_id, mut direct_addrs) = ticket.validate(&key_bytes, now_ms)?;

        if peer_id == self.endpoint.id() {
            return Err(AtelierError::SyncError {
                reason: "Cannot sync an endpoint with its own pairing ticket".to_string(),
            });
        }

        // If ticket carried no direct addresses, attempt a brief LAN mDNS browse for the peer.
        if direct_addrs.is_empty() {
            if let Ok(mdns) = LanMdnsDiscovery::start() {
                if let Ok(found) = mdns.browse_peers(Duration::from_millis(750)).await {
                    for candidate in found {
                        if candidate.endpoint_id == ticket.endpoint_id {
                            direct_addrs.extend(candidate.addrs);
                        }
                    }
                }
                mdns.shutdown();
            }
        }

        if direct_addrs.is_empty() {
            return Err(AtelierError::SyncError {
                reason: format!(
                    "No direct QUIC addresses in ticket and peer {} not found via LAN mDNS",
                    ticket.endpoint_id
                ),
            });
        }

        let endpoint_addr = EndpointAddr::from_parts(
            peer_id,
            direct_addrs.into_iter().map(TransportAddr::Ip),
        );

        let conn = self
            .endpoint
            .connect(endpoint_addr, ATELIER_SYNC_ALPN)
            .await
            .map_err(|e| AtelierError::SyncError {
                reason: format!("Failed establishing QUIC connection to peer: {e}"),
            })?;

        let sync_result = self
            .run_initiator_exchange(store, &conn, &key_bytes)
            .await;

        match sync_result {
            Ok(crdt_op_count) => {
                conn.close(0u32.into(), b"sync-complete");
                let finished_ms = chrono::Utc::now().timestamp_millis();
                let paired_peers =
                    record_paired_peer(&self.root_dir, &peer_id.to_string(), finished_ms)?;
                Ok(SyncStatusSnapshot {
                    sync_enabled: true,
                    paired_peers,
                    last_synced_at_ms: Some(finished_ms),
                    crdt_op_count,
                })
            }
            Err(err) => {
                conn.close(400u32.into(), b"sync-aborted");
                Err(err)
            }
        }
    }

    async fn run_initiator_exchange(
        &self,
        store: &VaultCoordinator,
        conn: &iroh::endpoint::Connection,
        key_bytes: &[u8; 32],
    ) -> Result<u64, AtelierError> {
        let sync_path = crdt_file_path_for_vault(&store.root_dir);
        let mut crdt = AtelierCrdtDocument::load_or_init(&sync_path)?;
        crdt.sync_from_vault(store).await?;

        let local_snapshot = crdt.export_snapshot()?;
        let local_assets = crdt.referenced_media_assets()?;
        let local_hashes = collect_available_blob_hashes(&store.blobs, &local_assets);

        let (mut send, mut recv) = conn.open_bi().await.map_err(|e| AtelierError::SyncError {
            reason: format!("Failed opening bidirectional QUIC stream: {e}"),
        })?;

        // Frame 1: Send encrypted ClientHello immediately (activates lazy QUIC stream on peer).
        let hello = SyncWireMessage::ClientHello {
            sender_endpoint_id: self.endpoint_id(),
            crdt_snapshot_b64: BASE64_STD.encode(&local_snapshot),
            available_blob_hashes: local_hashes.into_iter().collect(),
        };
        write_encrypted_message(&mut send, key_bytes, &hello).await?;

        // Frame 2: Read & authenticate ServerWelcome.
        let welcome_msg = read_encrypted_message(&mut recv, key_bytes).await?;
        let (peer_merged_crdt, incoming_blobs, requested_hashes) = match welcome_msg {
            SyncWireMessage::ServerWelcome {
                crdt_snapshot_b64,
                blobs,
                requested_blob_hashes,
                ..
            } => {
                let snap = BASE64_STD.decode(&crdt_snapshot_b64).map_err(|e| {
                    AtelierError::SyncError {
                        reason: format!("Invalid base64 CRDT snapshot in ServerWelcome: {e}"),
                    }
                })?;
                (snap, blobs, requested_blob_hashes)
            }
            _ => {
                return Err(AtelierError::SyncError {
                    reason: "Protocol violation: expected ServerWelcome frame".to_string(),
                });
            }
        };

        crdt.import_peer_snapshot(&peer_merged_crdt)?;
        let merged_assets = crdt.referenced_media_assets()?;

        // Verify BLAKE3 hash of every received blob before ingesting into MediaBlobStore!
        verify_and_ingest_blobs(&store.blobs, &incoming_blobs, &merged_assets)?;

        // Frame 3: Send any missing local blobs requested by the responder.
        let requested_set: BTreeSet<String> = requested_hashes.into_iter().collect();
        let blobs_for_server =
            build_requested_blobs(&store.blobs, &merged_assets, &requested_set)?;
        let finish = SyncWireMessage::ClientFinish {
            blobs: blobs_for_server,
        };
        write_encrypted_message(&mut send, key_bytes, &finish).await?;
        send.finish().map_err(|e| AtelierError::SyncError {
            reason: format!("Failed finishing initiator QUIC stream: {e}"),
        })?;

        // Reconcile merged CRDT items/events/sizes/outfits into local VaultCoordinator & save .loro.
        let local_op_count = crdt.apply_to_vault(store).await?;
        crdt.save()?;

        // Frame 4: Await authenticated ServerAck confirming responder has also committed.
        let ack_msg = read_encrypted_message(&mut recv, key_bytes).await?;
        let final_op_count = match ack_msg {
            SyncWireMessage::ServerAck { crdt_op_count } => crdt_op_count.max(local_op_count),
            _ => {
                return Err(AtelierError::SyncError {
                    reason: "Protocol violation: expected ServerAck frame".to_string(),
                });
            }
        };

        Ok(final_op_count)
    }
}

async fn write_encrypted_message(
    send: &mut SendStream,
    key_bytes: &[u8; 32],
    message: &SyncWireMessage,
) -> Result<(), AtelierError> {
    let plaintext = serde_json::to_vec(message).map_err(|e| AtelierError::SyncError {
        reason: format!("Failed serializing P2P wire message: {e}"),
    })?;
    let encrypted = encrypt_frame(key_bytes, &plaintext)?;
    if encrypted.len() > MAX_WIRE_FRAME_BYTES {
        return Err(AtelierError::SyncError {
            reason: format!(
                "Encrypted sync frame ({} bytes) exceeds 128 MiB limit",
                encrypted.len()
            ),
        });
    }

    let len_prefix = (encrypted.len() as u32).to_be_bytes();
    send.write_all(&len_prefix)
        .await
        .map_err(|e| AtelierError::SyncError {
            reason: format!("Failed writing QUIC frame length prefix: {e}"),
        })?;
    send.write_all(&encrypted)
        .await
        .map_err(|e| AtelierError::SyncError {
            reason: format!("Failed writing encrypted QUIC frame payload: {e}"),
        })?;
    Ok(())
}

async fn read_encrypted_message(
    recv: &mut RecvStream,
    key_bytes: &[u8; 32],
) -> Result<SyncWireMessage, AtelierError> {
    let mut len_buf = [0u8; 4];
    recv.read_exact(&mut len_buf)
        .await
        .map_err(|e| AtelierError::SyncError {
            reason: format!("Failed reading QUIC frame length prefix (connection closed or rejected): {e}"),
        })?;
    let frame_len = u32::from_be_bytes(len_buf) as usize;
    if frame_len == 0 || frame_len > MAX_WIRE_FRAME_BYTES {
        return Err(AtelierError::SyncError {
            reason: format!("Invalid QUIC encrypted frame length: {frame_len} bytes"),
        });
    }

    let mut frame_buf = vec![0u8; frame_len];
    recv.read_exact(&mut frame_buf)
        .await
        .map_err(|e| AtelierError::SyncError {
            reason: format!("Failed reading encrypted QUIC frame payload: {e}"),
        })?;

    let plaintext = decrypt_frame(key_bytes, &frame_buf)?;
    serde_json::from_slice(&plaintext).map_err(|e| AtelierError::SyncError {
        reason: format!("Failed decoding authenticated P2P wire message: {e}"),
    })
}

fn read_exact_blob_bytes(blobs: &MediaBlobStore, hash: &str) -> Option<(MediaAsset, Vec<u8>)> {
    if hash.len() != 64 || !hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let shard = blobs.blobs_dir.join(&hash[0..2]);
    let manifest_path = shard.join(format!("{hash}.json"));
    let manifest_raw = std::fs::read(&manifest_path).ok()?;
    let asset = serde_json::from_slice::<MediaAsset>(&manifest_raw).ok()?;

    let orig_path = {
        let direct = PathBuf::from(&asset.original_path);
        if direct.is_file() {
            Some(direct)
        } else {
            direct
                .file_name()
                .map(|f| shard.join(f))
                .filter(|p| p.is_file())
        }
    }?;

    let bytes = std::fs::read(&orig_path).ok()?;
    if blake3::hash(&bytes).to_hex().as_str() != hash {
        return None;
    }
    Some((asset, bytes))
}

fn collect_available_blob_hashes(
    blobs: &MediaBlobStore,
    referenced_assets: &[MediaAsset],
) -> BTreeSet<String> {
    let mut available = BTreeSet::new();
    for asset in referenced_assets {
        if read_exact_blob_bytes(blobs, &asset.blake3_hash).is_some() {
            available.insert(asset.blake3_hash.clone());
        }
        if let Some(ref c_hash) = asset.cutout_hash {
            if read_exact_blob_bytes(blobs, c_hash).is_some() {
                available.insert(c_hash.clone());
            }
        }
    }
    available
}

fn compute_missing_blob_hashes(
    referenced_assets: &[MediaAsset],
    local_hashes: &BTreeSet<String>,
) -> Vec<String> {
    let mut missing = BTreeSet::new();
    for asset in referenced_assets {
        if !local_hashes.contains(&asset.blake3_hash) {
            missing.insert(asset.blake3_hash.clone());
        }
        if let Some(ref c_hash) = asset.cutout_hash {
            if !local_hashes.contains(c_hash) {
                missing.insert(c_hash.clone());
            }
        }
    }
    missing.into_iter().collect()
}

fn build_outgoing_blobs(
    blobs: &MediaBlobStore,
    referenced_assets: &[MediaAsset],
    peer_has_hashes: &BTreeSet<String>,
) -> Result<Vec<SyncedBlobPayload>, AtelierError> {
    let mut out: BTreeMap<String, SyncedBlobPayload> = BTreeMap::new();
    for asset in referenced_assets {
        // Send cutout first if missing so primary manifest linkage can find it immediately.
        if let Some(ref c_hash) = asset.cutout_hash {
            if !peer_has_hashes.contains(c_hash) && !out.contains_key(c_hash) {
                if let Some((c_asset, c_bytes)) = read_exact_blob_bytes(blobs, c_hash) {
                    out.insert(
                        c_hash.clone(),
                        SyncedBlobPayload {
                            blake3_hash: c_hash.clone(),
                            role: MediaRole::Cutout,
                            captured_at_ms: c_asset.captured_at_ms,
                            cutout_hash: None,
                            raw_bytes_b64: BASE64_STD.encode(&c_bytes),
                        },
                    );
                }
            }
        }

        if !peer_has_hashes.contains(&asset.blake3_hash) && !out.contains_key(&asset.blake3_hash) {
            if let Some((disk_asset, bytes)) = read_exact_blob_bytes(blobs, &asset.blake3_hash) {
                out.insert(
                    asset.blake3_hash.clone(),
                    SyncedBlobPayload {
                        blake3_hash: asset.blake3_hash.clone(),
                        role: disk_asset.role,
                        captured_at_ms: disk_asset.captured_at_ms,
                        cutout_hash: asset.cutout_hash.clone().or(disk_asset.cutout_hash),
                        raw_bytes_b64: BASE64_STD.encode(&bytes),
                    },
                );
            }
        }
    }
    Ok(out.into_values().collect())
}

fn build_requested_blobs(
    blobs: &MediaBlobStore,
    referenced_assets: &[MediaAsset],
    requested_hashes: &BTreeSet<String>,
) -> Result<Vec<SyncedBlobPayload>, AtelierError> {
    if requested_hashes.is_empty() {
        return Ok(Vec::new());
    }
    let mut out: BTreeMap<String, SyncedBlobPayload> = BTreeMap::new();
    for hash in requested_hashes {
        if let Some((disk_asset, bytes)) = read_exact_blob_bytes(blobs, hash) {
            let linked_cutout = referenced_assets
                .iter()
                .find(|a| &a.blake3_hash == hash)
                .and_then(|a| a.cutout_hash.clone())
                .or(disk_asset.cutout_hash);
            out.insert(
                hash.clone(),
                SyncedBlobPayload {
                    blake3_hash: hash.clone(),
                    role: disk_asset.role,
                    captured_at_ms: disk_asset.captured_at_ms,
                    cutout_hash: linked_cutout,
                    raw_bytes_b64: BASE64_STD.encode(&bytes),
                },
            );
        }
    }
    Ok(out.into_values().collect())
}

/// Verifies `blake3::hash(&bytes) == expected_hash` for every received blob BEFORE writing
/// anything to [`MediaBlobStore`], and links cutout manifests when present.
fn verify_and_ingest_blobs(
    blobs: &MediaBlobStore,
    incoming: &[SyncedBlobPayload],
    referenced_assets: &[MediaAsset],
) -> Result<(), AtelierError> {
    // Pass 1: cryptographically verify & ingest every blob payload.
    for payload in incoming {
        if payload.blake3_hash.len() != 64
            || !payload.blake3_hash.bytes().all(|b| b.is_ascii_hexdigit())
        {
            return Err(AtelierError::SyncError {
                reason: format!("Invalid peer blob BLAKE3 hash '{}'", payload.blake3_hash),
            });
        }
        let raw_bytes = BASE64_STD
            .decode(&payload.raw_bytes_b64)
            .map_err(|e| AtelierError::SyncError {
                reason: format!(
                    "Invalid base64 encoding for synced blob {}: {e}",
                    payload.blake3_hash
                ),
            })?;

        let computed_hash = blake3::hash(&raw_bytes).to_hex().to_string();
        if computed_hash != payload.blake3_hash {
            return Err(AtelierError::SyncError {
                reason: format!(
                    "BLAKE3 media blob integrity check failed: expected {}, computed {}",
                    payload.blake3_hash, computed_hash
                ),
            });
        }

        blobs.ingest_bytes(&raw_bytes, payload.role, payload.captured_at_ms)?;
    }

    // Pass 2: link cutout_hash -> cutout_path in primary manifests when both blobs exist on disk.
    for asset in referenced_assets {
        let Some(ref c_hash) = asset.cutout_hash else {
            continue;
        };
        if let (Some((mut primary_manifest, _)), Some((cutout_manifest, _))) = (
            read_exact_blob_bytes(blobs, &asset.blake3_hash),
            read_exact_blob_bytes(blobs, c_hash),
        ) {
            if primary_manifest.cutout_hash.as_deref() != Some(c_hash.as_str()) {
                primary_manifest.cutout_hash = Some(c_hash.clone());
                primary_manifest.cutout_path = Some(cutout_manifest.original_path);
                let manifest_path = blobs
                    .blobs_dir
                    .join(&asset.blake3_hash[0..2])
                    .join(format!("{}.json", asset.blake3_hash));
                let json_bytes = serde_json::to_vec_pretty(&primary_manifest).map_err(|e| {
                    AtelierError::SyncError {
                        reason: format!("Failed updating synced cutout manifest: {e}"),
                    }
                })?;
                write_file_atomic(&manifest_path, &json_bytes)?;
            }
        }
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_xchacha20_poly1305_e2ee_roundtrip_and_tamper_rejection() {
        let key_hex = "a1".repeat(32);
        let wrong_key_hex = "b2".repeat(32);
        let key = parse_encryption_key_hex(&key_hex).unwrap();
        let wrong_key = parse_encryption_key_hex(&wrong_key_hex).unwrap();

        let plaintext = b"Alden 975 Color 8 Shell Cordovan Longwing Blucher";
        let frame1 = encrypt_frame(&key, plaintext).unwrap();
        let frame2 = encrypt_frame(&key, plaintext).unwrap();
        // Distinct 24-byte random XNonces must produce distinct ciphertexts for identical plaintexts.
        assert_ne!(frame1[..24], frame2[..24]);
        assert_ne!(frame1, frame2);

        let recovered = decrypt_frame(&key, &frame1).unwrap();
        assert_eq!(recovered, plaintext);

        // Wrong peer key must fail with AtelierError::SyncError.
        let wrong_err = decrypt_frame(&wrong_key, &frame1).unwrap_err();
        assert!(matches!(wrong_err, AtelierError::SyncError { .. }));

        // Tampered ciphertext byte must fail Poly1305 authentication immediately.
        let mut tampered = frame1.clone();
        let last = tampered.len() - 1;
        tampered[last] ^= 0x01;
        let tamper_err = decrypt_frame(&key, &tampered).unwrap_err();
        assert!(matches!(tamper_err, AtelierError::SyncError { .. }));
    }

    #[test]
    fn test_offline_pairing_ticket_commitment_and_expiry() {
        let tmp = tempfile::tempdir().unwrap();
        let key_hex = "4f".repeat(32);
        let wrong_key_hex = "9c".repeat(32);

        let ticket = generate_pairing_ticket_offline(tmp.path(), &key_hex).unwrap();
        assert_eq!(ticket.endpoint_id.len(), 64);
        assert!(ticket.ticket_qr_payload.starts_with(TICKET_URI_PREFIX));

        // Persistent node secret key yields the exact same EndpointId across calls.
        let ticket2 = generate_pairing_ticket_offline(tmp.path(), &key_hex).unwrap();
        assert_eq!(ticket.endpoint_id, ticket2.endpoint_id);

        let decoded = PairingTicketPayload::decode_uri(&ticket.ticket_qr_payload).unwrap();
        let key_bytes = parse_encryption_key_hex(&key_hex).unwrap();
        let wrong_bytes = parse_encryption_key_hex(&wrong_key_hex).unwrap();

        decoded
            .validate(&key_bytes, ticket.created_at_ms + 1_000)
            .expect("valid key & timestamp");

        // Wrong key fails keyed BLAKE3 commitment check.
        assert!(matches!(
            decoded.validate(&wrong_bytes, ticket.created_at_ms + 1_000),
            Err(AtelierError::SyncError { .. })
        ));

        // Expired timestamp fails expiry check.
        assert!(matches!(
            decoded.validate(&key_bytes, ticket.expires_at_ms + 1),
            Err(AtelierError::SyncError { .. })
        ));
    }
}
