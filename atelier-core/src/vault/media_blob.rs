use std::borrow::Cow;
use std::path::{Path, PathBuf};

use rayon::prelude::*;

use crate::schema::*;

/// Content-addressed BLAKE3 media blob vault under `<vault_root>/v2/blobs/<hash[0..2]>/`.
///
/// Stores lossless original files alongside parallel-encoded 256px and 800px `.avif` mipmaps
/// (with alpha preservation for subject-lifted garment cutouts) and JSON sidecar manifests.
pub struct MediaBlobStore {
    pub blobs_dir: PathBuf,
}

impl MediaBlobStore {
    pub fn new(blobs_dir: &Path) -> Result<Self, AtelierError> {
        std::fs::create_dir_all(blobs_dir).map_err(|e| AtelierError::MediaError {
            reason: format!("Failed creating media blob root {}: {e}", blobs_dir.display()),
        })?;
        Ok(Self {
            blobs_dir: blobs_dir.to_path_buf(),
        })
    }

    pub fn ingest_file(
        &self,
        source_path: &Path,
        role: MediaRole,
        captured_at_ms: i64,
    ) -> Result<MediaAsset, AtelierError> {
        let bytes = std::fs::read(source_path).map_err(|e| AtelierError::MediaError {
            reason: format!("Failed reading media file {}: {e}", source_path.display()),
        })?;
        self.ingest_bytes(&bytes, role, captured_at_ms)
    }

    pub fn ingest_bytes(
        &self,
        bytes: &[u8],
        role: MediaRole,
        captured_at_ms: i64,
    ) -> Result<MediaAsset, AtelierError> {
        if bytes.is_empty() {
            return Err(AtelierError::MediaError {
                reason: "Cannot ingest empty 0-byte media payload".to_string(),
            });
        }

        let hash = compute_blake3_hex(bytes);
        let prefix = &hash[0..2];
        let shard_dir = self.blobs_dir.join(prefix);
        let manifest_path = shard_dir.join(format!("{hash}.json"));

        // Fast-path content-addressed deduplication: if manifest + all referenced blobs exist,
        // return immediately without re-decoding or re-encoding AVIF mipmaps.
        if let Some(mut cached) = self.try_load_valid_manifest(&manifest_path) {
            if cached.captured_at_ms == 0 && captured_at_ms > 0 {
                cached.captured_at_ms = captured_at_ms;
            }
            return Ok(cached);
        }

        std::fs::create_dir_all(&shard_dir).map_err(|e| AtelierError::MediaError {
            reason: format!("Failed creating shard directory {}: {e}", shard_dir.display()),
        })?;

        let guessed_raster = match image::guess_format(bytes) {
            Ok(
                fmt @ (image::ImageFormat::Png
                | image::ImageFormat::Jpeg
                | image::ImageFormat::WebP),
            ) => Some(fmt),
            _ => None,
        };

        let (original_file, mipmaps) = if let Some(fmt) = guessed_raster {
            let decoded =
                image::load_from_memory_with_format(bytes, fmt).map_err(|e| {
                    AtelierError::MediaError {
                        reason: format!("Failed decoding raster image ({fmt:?}): {e}"),
                    }
                })?;

            let ext = match fmt {
                image::ImageFormat::Png => "png",
                image::ImageFormat::Jpeg => "jpg",
                image::ImageFormat::WebP => "webp",
                _ => "bin",
            };
            let orig_file = shard_dir.join(format!("{hash}.{ext}"));
            write_bytes_atomic(&orig_file, bytes)?;

            let preserve_alpha = role == MediaRole::Cutout || decoded.color().has_alpha();
            let tier_widths: [u32; 2] = [256, 800];
            let mut generated: Vec<MipmapTier> = tier_widths
                .par_iter()
                .map(|&tier_width| -> Result<MipmapTier, AtelierError> {
                    let avif_bytes = encode_avif_mipmap(&decoded, tier_width, preserve_alpha)?;
                    let rel_path = format!("{prefix}/{hash}_{tier_width}.avif");
                    let mip_file = self.blobs_dir.join(&rel_path);
                    write_bytes_atomic(&mip_file, &avif_bytes)?;
                    Ok(MipmapTier {
                        width_px: tier_width,
                        relative_path: rel_path,
                        byte_size: avif_bytes.len() as u64,
                    })
                })
                .collect::<Result<Vec<_>, _>>()?;
            generated.sort_by_key(|m| m.width_px);

            (orig_file, generated)
        } else {
            // Non-raster files (.pdf receipts, .usdz 3D assets, raw provenance blobs)
            let orig_file = shard_dir.join(format!("{hash}.bin"));
            write_bytes_atomic(&orig_file, bytes)?;
            (orig_file, Vec::new())
        };

        let asset = MediaAsset {
            blake3_hash: hash,
            original_path: original_file.to_string_lossy().into_owned(),
            cutout_hash: None,
            cutout_path: None,
            mipmaps,
            captured_at_ms,
            role,
            homography_dx: 0.0,
            homography_dy: 0.0,
            homography_rotation_rad: 0.0,
        };

        self.persist_manifest(&manifest_path, &asset)?;
        Ok(asset)
    }

    pub fn attach_cutout(
        &self,
        original_hash: &str,
        cutout_path: &Path,
    ) -> Result<MediaAsset, AtelierError> {
        validate_blake3_hex(original_hash)?;
        let manifest_path = self.manifest_path_for(original_hash);
        let mut orig_asset = self.read_manifest(&manifest_path).map_err(|_| {
            AtelierError::NotFound {
                item_id: original_hash.to_string(),
            }
        })?;

        let now_ms = chrono::Utc::now().timestamp_millis();
        let cutout_asset = self.ingest_file(cutout_path, MediaRole::Cutout, now_ms)?;

        orig_asset.cutout_hash = Some(cutout_asset.blake3_hash);
        orig_asset.cutout_path = Some(cutout_asset.original_path);
        self.persist_manifest(&manifest_path, &orig_asset)?;

        Ok(orig_asset)
    }

    pub fn resolve_path(
        &self,
        blake3_hash: &str,
        preferred_width_px: u32,
    ) -> Result<PathBuf, AtelierError> {
        validate_blake3_hex(blake3_hash)?;
        let orig_manifest = self.manifest_path_for(blake3_hash);
        let orig_asset = self.read_manifest(&orig_manifest)?;

        // Prefer the attached alpha cutout (and its alpha-preserving AVIF mipmaps) when present.
        let target_asset = if let Some(ref c_hash) = orig_asset.cutout_hash {
            if c_hash != blake3_hash && validate_blake3_hex(c_hash).is_ok() {
                self.read_manifest(&self.manifest_path_for(c_hash))
                    .unwrap_or(orig_asset)
            } else {
                orig_asset
            }
        } else {
            orig_asset
        };

        self.select_tier_path(&target_asset, preferred_width_px)
    }

    fn manifest_path_for(&self, hash: &str) -> PathBuf {
        self.blobs_dir
            .join(&hash[0..2])
            .join(format!("{hash}.json"))
    }

    fn read_manifest(&self, manifest_path: &Path) -> Result<MediaAsset, AtelierError> {
        let raw = std::fs::read(manifest_path).map_err(|e| AtelierError::MediaError {
            reason: format!(
                "Media manifest not found at {}: {e}",
                manifest_path.display()
            ),
        })?;
        serde_json::from_slice(&raw).map_err(|e| AtelierError::MediaError {
            reason: format!(
                "Corrupt media manifest JSON at {}: {e}",
                manifest_path.display()
            ),
        })
    }

    fn persist_manifest(
        &self,
        manifest_path: &Path,
        asset: &MediaAsset,
    ) -> Result<(), AtelierError> {
        let json_bytes = serde_json::to_vec_pretty(asset).map_err(|e| AtelierError::MediaError {
            reason: format!("Failed serializing media manifest: {e}"),
        })?;
        write_bytes_atomic(manifest_path, &json_bytes)
    }

    fn resolve_original_on_disk(&self, asset: &MediaAsset) -> Option<PathBuf> {
        let direct = PathBuf::from(&asset.original_path);
        if direct.is_file() {
            return Some(direct);
        }
        if asset.blake3_hash.len() >= 2 {
            if let Some(fname) = direct.file_name() {
                let relocated = self
                    .blobs_dir
                    .join(&asset.blake3_hash[0..2])
                    .join(fname);
                if relocated.is_file() {
                    return Some(relocated);
                }
            }
        }
        None
    }

    fn try_load_valid_manifest(&self, manifest_path: &Path) -> Option<MediaAsset> {
        if !manifest_path.is_file() {
            return None;
        }
        let mut asset = self.read_manifest(manifest_path).ok()?;
        let orig_on_disk = self.resolve_original_on_disk(&asset)?;
        asset.original_path = orig_on_disk.to_string_lossy().into_owned();

        for tier in &asset.mipmaps {
            if !self.blobs_dir.join(&tier.relative_path).is_file() {
                return None;
            }
        }
        Some(asset)
    }

    fn select_tier_path(
        &self,
        asset: &MediaAsset,
        preferred_width_px: u32,
    ) -> Result<PathBuf, AtelierError> {
        if !asset.mipmaps.is_empty() {
            let desired_tier: Option<u32> = if preferred_width_px <= 320 {
                Some(256)
            } else if preferred_width_px <= 960 {
                Some(800)
            } else {
                None
            };

            if let Some(target_w) = desired_tier {
                if let Some(tier) = asset
                    .mipmaps
                    .iter()
                    .find(|m| m.width_px == target_w)
                    .or_else(|| {
                        asset
                            .mipmaps
                            .iter()
                            .filter(|m| m.width_px <= preferred_width_px)
                            .max_by_key(|m| m.width_px)
                    })
                {
                    let mip_path = self.blobs_dir.join(&tier.relative_path);
                    if mip_path.is_file() {
                        return Ok(mip_path);
                    }
                }
            }
        }

        self.resolve_original_on_disk(asset)
            .ok_or_else(|| AtelierError::MediaError {
                reason: format!(
                    "Original media blob missing on disk for hash {}",
                    asset.blake3_hash
                ),
            })
    }

    /// Reads the lossless original payload bytes, role, and capture timestamp for `blake3_hash`
    /// so portable `.atelier` / `.json` vault backups embed content-addressed media losslessly.
    pub fn read_original_blob_for_backup(
        &self,
        blake3_hash: &str,
    ) -> Option<(Vec<u8>, MediaRole, i64)> {
        if validate_blake3_hex(blake3_hash).is_err() {
            return None;
        }
        let manifest_path = self.manifest_path_for(blake3_hash);
        let asset = self.read_manifest(&manifest_path).ok()?;
        let orig_path = self.resolve_original_on_disk(&asset)?;
        let bytes = std::fs::read(orig_path).ok()?;
        if bytes.is_empty() {
            return None;
        }
        Some((bytes, asset.role, asset.captured_at_ms))
    }

    /// Re-links an imported `MediaAsset` against this vault's active `MediaBlobStore` (attaching
    /// any ingested cutout manifest and rewriting machine-local paths while preserving role,
    /// capture timestamp, and patina homography transforms).
    pub fn rehydrate_asset_reference(&self, imported: &MediaAsset) -> Option<MediaAsset> {
        let mut stored = if validate_blake3_hex(&imported.blake3_hash).is_ok() {
            self.try_load_valid_manifest(&self.manifest_path_for(&imported.blake3_hash))
        } else {
            None
        };

        // Fallback for older v2.0.0 backups exported without `embedded_blobs` on the same machine:
        // if the original file still exists on disk, ingest it into this vault's blob store.
        if stored.is_none() {
            let candidate = PathBuf::from(&imported.original_path);
            if candidate.is_file() {
                stored = self
                    .ingest_file(&candidate, imported.role, imported.captured_at_ms)
                    .ok();
            }
        }

        let mut resolved = stored?;

        if let Some(ref c_hash) = imported.cutout_hash {
            let mut cutout_manifest = if validate_blake3_hex(c_hash).is_ok() {
                self.try_load_valid_manifest(&self.manifest_path_for(c_hash))
            } else {
                None
            };
            if cutout_manifest.is_none() {
                if let Some(ref c_path_str) = imported.cutout_path {
                    let c_candidate = PathBuf::from(c_path_str);
                    if c_candidate.is_file() {
                        cutout_manifest = self
                            .ingest_file(&c_candidate, MediaRole::Cutout, imported.captured_at_ms)
                            .ok();
                    }
                }
            }
            if let Some(cutout_asset) = cutout_manifest {
                resolved.cutout_hash = Some(cutout_asset.blake3_hash);
                resolved.cutout_path = Some(cutout_asset.original_path);
                let _ = self.persist_manifest(
                    &self.manifest_path_for(&resolved.blake3_hash),
                    &resolved,
                );
            }
        }

        resolved.role = imported.role;
        if imported.captured_at_ms > 0 {
            resolved.captured_at_ms = imported.captured_at_ms;
        }
        resolved.homography_dx = imported.homography_dx;
        resolved.homography_dy = imported.homography_dy;
        resolved.homography_rotation_rad = imported.homography_rotation_rad;
        Some(resolved)
    }
}

fn compute_blake3_hex(bytes: &[u8]) -> String {
    if bytes.len() >= 128 * 1024 {
        let mut hasher = blake3::Hasher::new();
        hasher.update_rayon(bytes);
        hasher.finalize().to_hex().to_string()
    } else {
        blake3::hash(bytes).to_hex().to_string()
    }
}

fn validate_blake3_hex(hash: &str) -> Result<(), AtelierError> {
    if hash.len() != 64 || !hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(AtelierError::ValidationError {
            reason: format!("Invalid 64-char BLAKE3 hex digest: '{hash}'"),
        });
    }
    Ok(())
}

fn write_bytes_atomic(target: &Path, bytes: &[u8]) -> Result<(), AtelierError> {
    if let Some(parent) = target.parent() {
        std::fs::create_dir_all(parent).map_err(|e| AtelierError::MediaError {
            reason: format!("Failed creating directory {}: {e}", parent.display()),
        })?;
    }
    let parent = target.parent().unwrap_or_else(|| Path::new("."));
    let fname = target
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("blob");
    let tmp = parent.join(format!(
        ".tmp_media_{}_{}",
        fname,
        uuid::Uuid::new_v4().simple()
    ));
    {
        use std::io::Write;
        let mut f = std::fs::File::create(&tmp).map_err(|e| AtelierError::MediaError {
            reason: format!("Failed creating staging blob {}: {e}", tmp.display()),
        })?;
        f.write_all(bytes).and_then(|_| f.sync_data()).map_err(|e| {
            let _ = std::fs::remove_file(&tmp);
            AtelierError::MediaError {
                reason: format!("Failed writing staging blob {}: {e}", tmp.display()),
            }
        })?;
    }
    if let Err(e) = std::fs::rename(&tmp, target) {
        let _ = std::fs::remove_file(&tmp);
        return Err(AtelierError::MediaError {
            reason: format!(
                "Failed renaming staging blob {} -> {}: {e}",
                tmp.display(),
                target.display()
            ),
        });
    }
    Ok(())
}

fn encode_avif_mipmap(
    decoded: &image::DynamicImage,
    target_width: u32,
    preserve_alpha: bool,
) -> Result<Vec<u8>, AtelierError> {
    let orig_w = decoded.width().max(1);
    let orig_h = decoded.height().max(1);

    let working: Cow<'_, image::DynamicImage> = if orig_w > target_width {
        let scaled_h =
            ((orig_h as u64 * target_width as u64 + (orig_w as u64 / 2)) / orig_w as u64).max(1)
                as u32;
        Cow::Owned(decoded.resize_exact(
            target_width,
            scaled_h,
            image::imageops::FilterType::CatmullRom,
        ))
    } else {
        Cow::Borrowed(decoded)
    };

    let encoder = ravif::Encoder::new()
        .with_quality(78.0)
        .with_alpha_quality(78.0)
        .with_speed(8)
        .with_bit_depth(ravif::BitDepth::Eight)
        .with_alpha_color_mode(ravif::AlphaColorMode::UnassociatedClean)
        .with_num_threads(Some(1));

    if preserve_alpha {
        let rgba = working.to_rgba8();
        let (w, h) = (rgba.width() as usize, rgba.height() as usize);
        let pixels: Vec<ravif::RGBA8> = rgba
            .as_raw()
            .chunks_exact(4)
            .map(|px| ravif::RGBA8::new(px[0], px[1], px[2], px[3]))
            .collect();
        let encoded =
            encoder
                .encode_rgba(ravif::Img::new(&pixels, w, h))
                .map_err(|e| AtelierError::MediaError {
                    reason: format!("AVIF RGBA mipmap encode failed ({target_width}px): {e}"),
                })?;
        Ok(encoded.avif_file)
    } else {
        let rgb = working.to_rgb8();
        let (w, h) = (rgb.width() as usize, rgb.height() as usize);
        let pixels: Vec<ravif::RGB8> = rgb
            .as_raw()
            .chunks_exact(3)
            .map(|px| ravif::RGB8::new(px[0], px[1], px[2]))
            .collect();
        let encoded =
            encoder
                .encode_rgb(ravif::Img::new(&pixels, w, h))
                .map_err(|e| AtelierError::MediaError {
                    reason: format!("AVIF RGB mipmap encode failed ({target_width}px): {e}"),
                })?;
        Ok(encoded.avif_file)
    }
}

#[cfg(test)]
mod tests {
    use std::io::Cursor;

    use super::*;

    fn make_test_png_rgb(width: u32, height: u32) -> Vec<u8> {
        let img = image::RgbImage::from_fn(width, height, |x, y| {
            image::Rgb([
                ((x * 255) / width.max(1)) as u8,
                ((y * 255) / height.max(1)) as u8,
                128,
            ])
        });
        let mut buf = Vec::new();
        image::DynamicImage::ImageRgb8(img)
            .write_to(&mut Cursor::new(&mut buf), image::ImageFormat::Png)
            .expect("encode png");
        buf
    }

    fn make_test_png_rgba_cutout(width: u32, height: u32) -> Vec<u8> {
        let img = image::RgbaImage::from_fn(width, height, |x, y| {
            let inside =
                x > width / 4 && x < (width * 3) / 4 && y > height / 4 && y < (height * 3) / 4;
            let alpha = if inside { 255 } else { 0 };
            image::Rgba([45, 72, 110, alpha])
        });
        let mut buf = Vec::new();
        image::DynamicImage::ImageRgba8(img)
            .write_to(&mut Cursor::new(&mut buf), image::ImageFormat::Png)
            .expect("encode rgba png");
        buf
    }

    #[test]
    fn test_blake3_deduplication_and_avif_mipmaps() {
        let tmp = tempfile::tempdir().unwrap();
        let store = MediaBlobStore::new(&tmp.path().join("v2/blobs")).unwrap();

        let png_bytes = make_test_png_rgb(840, 64);
        let expected_hash = blake3::hash(&png_bytes).to_hex().to_string();

        let asset1 = store
            .ingest_bytes(&png_bytes, MediaRole::Primary, 1_700_000_000_000)
            .expect("ingest primary raster");
        assert_eq!(asset1.blake3_hash, expected_hash);
        assert_eq!(asset1.mipmaps.len(), 2);
        assert_eq!(asset1.mipmaps[0].width_px, 256);
        assert_eq!(asset1.mipmaps[1].width_px, 800);

        let p256 = store.resolve_path(&expected_hash, 256).unwrap();
        let p800 = store.resolve_path(&expected_hash, 800).unwrap();
        let porig = store.resolve_path(&expected_hash, 1600).unwrap();
        assert!(p256.to_string_lossy().ends_with("_256.avif"));
        assert!(p800.to_string_lossy().ends_with("_800.avif"));
        assert!(porig.to_string_lossy().ends_with(".png"));

        // Verify valid ISOBMFF AVIF header ("ftypavif") and lossless original parity.
        let avif_256 = std::fs::read(&p256).unwrap();
        assert!(avif_256.windows(8).any(|w| w == b"ftypavif"));
        assert_eq!(std::fs::read(&porig).unwrap(), png_bytes);

        // Verify deduplication skips re-encoding on second ingest of identical bytes.
        let mtime_before = std::fs::metadata(&p256).unwrap().modified().unwrap();
        std::thread::sleep(std::time::Duration::from_millis(15));
        let asset2 = store
            .ingest_bytes(&png_bytes, MediaRole::Primary, 1_700_000_005_000)
            .expect("deduplicated ingest");
        let mtime_after = std::fs::metadata(&p256).unwrap().modified().unwrap();
        assert_eq!(asset2.blake3_hash, expected_hash);
        assert_eq!(mtime_before, mtime_after);
    }

    #[test]
    fn test_attach_cutout_preserves_alpha_and_resolves_tiers() {
        let tmp = tempfile::tempdir().unwrap();
        let store = MediaBlobStore::new(&tmp.path().join("v2/blobs")).unwrap();

        let primary_png = make_test_png_rgb(300, 48);
        let primary = store
            .ingest_bytes(&primary_png, MediaRole::Primary, 1_700_000_000_000)
            .unwrap();

        let cutout_png = make_test_png_rgba_cutout(300, 48);
        let cutout_src = tmp.path().join("cutout.png");
        std::fs::write(&cutout_src, &cutout_png).unwrap();

        let updated = store
            .attach_cutout(&primary.blake3_hash, &cutout_src)
            .expect("attach_cutout");
        let cutout_hash = updated.cutout_hash.as_ref().expect("cutout_hash populated");
        assert_eq!(
            cutout_hash,
            &blake3::hash(&cutout_png).to_hex().to_string()
        );
        assert!(updated.cutout_path.is_some());

        // Resolving the original hash now prefers the cutout's alpha AVIF mipmaps and original!
        let resolved_256 = store.resolve_path(&primary.blake3_hash, 300).unwrap();
        assert!(resolved_256
            .to_string_lossy()
            .contains(&format!("{cutout_hash}_256.avif")));
        let cutout_avif_bytes = std::fs::read(&resolved_256).unwrap();
        // Verify AV1 auxiliary alpha descriptor is embedded in the cutout AVIF container.
        assert!(cutout_avif_bytes
            .windows(b"urn:mpeg:mpegB:cicp:systems:auxiliary:alpha".len())
            .any(|w| w == b"urn:mpeg:mpegB:cicp:systems:auxiliary:alpha"));

        let resolved_full = store.resolve_path(&primary.blake3_hash, 2048).unwrap();
        assert_eq!(std::fs::read(&resolved_full).unwrap(), cutout_png);
    }

    #[test]
    fn test_non_raster_pdf_and_usdz_stored_as_lossless_bin() {
        let tmp = tempfile::tempdir().unwrap();
        let store = MediaBlobStore::new(&tmp.path().join("v2/blobs")).unwrap();

        let pdf_bytes = b"%PDF-1.7\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF";
        let asset = store
            .ingest_bytes(pdf_bytes, MediaRole::Receipt, 1_700_000_000_000)
            .unwrap();
        assert!(asset.mipmaps.is_empty());
        assert!(asset.original_path.ends_with(".bin"));

        let resolved = store.resolve_path(&asset.blake3_hash, 256).unwrap();
        assert_eq!(std::fs::read(&resolved).unwrap(), pdf_bytes);
    }
}
