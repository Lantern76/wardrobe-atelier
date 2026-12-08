use std::path::{Path, PathBuf};

use crate::schema::AtelierError;

/// Atomically clones `src` to `dst` using zero-byte copy-on-write filesystem primitives where
/// supported (`clonefile(2)` on macOS APFS, `FICLONE` ioctl reflink on Linux Btrfs/XFS/bcachefs),
/// falling back cleanly to an atomic temp-file stream copy when cross-device or unsupported.
pub fn clone_file(src: &Path, dst: &Path) -> Result<(), AtelierError> {
    let src_meta = std::fs::metadata(src).map_err(|e| AtelierError::VaultError {
        reason: format!("Cannot stat source file {}: {e}", src.display()),
    })?;
    if !src_meta.is_file() {
        return Err(AtelierError::VaultError {
            reason: format!("Source path {} is not a regular file", src.display()),
        });
    }

    if dst.exists() {
        if let (Ok(canon_src), Ok(canon_dst)) =
            (std::fs::canonicalize(src), std::fs::canonicalize(dst))
        {
            if canon_src == canon_dst {
                return Ok(());
            }
        }
    }

    let parent = dst.parent().unwrap_or_else(|| Path::new("."));
    if !parent.as_os_str().is_empty() {
        std::fs::create_dir_all(parent).map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed creating destination directory {}: {e}",
                parent.display()
            ),
        })?;
    }

    let dst_name = dst
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("blob");
    let tmp_dst = parent.join(format!(
        ".tmp_cow_{}_{}",
        dst_name,
        uuid::Uuid::new_v4().simple()
    ));

    let clone_res = platform_cow_clone_to_new_path(src, &tmp_dst, &src_meta);
    if let Err(err) = clone_res {
        let _ = std::fs::remove_file(&tmp_dst);
        return Err(err);
    }

    if let Err(e) = std::fs::rename(&tmp_dst, dst) {
        let _ = std::fs::remove_file(&tmp_dst);
        return Err(AtelierError::VaultError {
            reason: format!(
                "Failed atomic rename {} -> {}: {e}",
                tmp_dst.display(),
                dst.display()
            ),
        });
    }

    Ok(())
}

#[cfg(target_os = "macos")]
fn platform_cow_clone_to_new_path(
    src: &Path,
    tmp_dst: &Path,
    src_meta: &std::fs::Metadata,
) -> Result<(), AtelierError> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    let c_src = CString::new(src.as_os_str().as_bytes()).map_err(|e| AtelierError::VaultError {
        reason: format!("Invalid NUL byte in source path {}: {e}", src.display()),
    })?;
    let c_dst =
        CString::new(tmp_dst.as_os_str().as_bytes()).map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Invalid NUL byte in destination path {}: {e}",
                tmp_dst.display()
            ),
        })?;

    // SAFETY: Both pointers come from valid NUL-terminated `CString`s alive for the call,
    // and `tmp_dst` does not exist yet.
    let rc = unsafe { libc::clonefile(c_src.as_ptr(), c_dst.as_ptr(), 0) };
    if rc == 0 {
        return Ok(());
    }

    let os_err = std::io::Error::last_os_error();
    match os_err.raw_os_error() {
        Some(libc::EXDEV)
        | Some(libc::ENOTSUP)
        | Some(libc::EOPNOTSUPP)
        | Some(libc::ENOSYS) => fallback_stream_copy(src, tmp_dst, src_meta),
        _ => Err(AtelierError::VaultError {
            reason: format!(
                "APFS clonefile({} -> {}) failed: {os_err}",
                src.display(),
                tmp_dst.display()
            ),
        }),
    }
}

#[cfg(target_os = "linux")]
fn platform_cow_clone_to_new_path(
    src: &Path,
    tmp_dst: &Path,
    src_meta: &std::fs::Metadata,
) -> Result<(), AtelierError> {
    use std::os::unix::io::AsRawFd;

    let src_file = std::fs::File::open(src).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed opening source file {}: {e}", src.display()),
    })?;
    let dst_file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(tmp_dst)
        .map_err(|e| AtelierError::VaultError {
            reason: format!(
                "Failed creating staging clone file {}: {e}",
                tmp_dst.display()
            ),
        })?;

    let _ = dst_file.set_permissions(src_meta.permissions());

    // SAFETY: `dst_file` and `src_file` are valid open file descriptors; `FICLONE` creates a
    // copy-on-write reflink extent share on supporting filesystems (Btrfs, XFS, bcachefs).
    let rc = unsafe { libc::ioctl(dst_file.as_raw_fd(), libc::FICLONE as _, src_file.as_raw_fd()) };
    drop(dst_file);
    drop(src_file);

    if rc == 0 {
        return Ok(());
    }

    let _ = std::fs::remove_file(tmp_dst);
    fallback_stream_copy(src, tmp_dst, src_meta)
}

#[cfg(not(any(target_os = "macos", target_os = "linux")))]
fn platform_cow_clone_to_new_path(
    src: &Path,
    tmp_dst: &Path,
    src_meta: &std::fs::Metadata,
) -> Result<(), AtelierError> {
    fallback_stream_copy(src, tmp_dst, src_meta)
}

fn fallback_stream_copy(
    src: &Path,
    tmp_dst: &Path,
    src_meta: &std::fs::Metadata,
) -> Result<(), AtelierError> {
    std::fs::copy(src, tmp_dst).map_err(|e| AtelierError::VaultError {
        reason: format!(
            "Fallback copy {} -> {} failed: {e}",
            src.display(),
            tmp_dst.display()
        ),
    })?;
    let _ = std::fs::set_permissions(tmp_dst, src_meta.permissions());
    Ok(())
}

/// Sanitizes an arbitrary user snapshot label into a filesystem-safe slug.
fn sanitize_snapshot_label(label: &str) -> String {
    let mut out = String::with_capacity(label.len());
    let mut prev_underscore = false;
    for ch in label.trim().chars() {
        if ch.is_ascii_alphanumeric() || ch == '-' {
            out.push(ch.to_ascii_lowercase());
            prev_underscore = false;
        } else if !prev_underscore {
            out.push('_');
            prev_underscore = true;
        }
    }
    let trimmed = out.trim_matches('_');
    if trimmed.is_empty() {
        "snapshot".to_string()
    } else {
        trimmed.to_string()
    }
}

fn clone_dir_recursive(src_dir: &Path, dst_dir: &Path) -> Result<(), AtelierError> {
    std::fs::create_dir_all(dst_dir).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed creating directory {}: {e}", dst_dir.display()),
    })?;

    if !src_dir.exists() {
        return Ok(());
    }

    let entries = std::fs::read_dir(src_dir).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed reading directory {}: {e}", src_dir.display()),
    })?;

    for entry in entries {
        let entry = entry.map_err(|e| AtelierError::VaultError {
            reason: format!("Directory entry error in {}: {e}", src_dir.display()),
        })?;
        let file_name = entry.file_name();
        let name_str = file_name.to_string_lossy();
        // Skip transient staging files if a snapshot runs concurrently with an atomic write.
        if name_str.starts_with(".tmp_cow_") {
            continue;
        }
        let src_path = entry.path();
        let dst_path = dst_dir.join(&file_name);
        let file_type = entry.file_type().map_err(|e| AtelierError::VaultError {
            reason: format!("Failed reading file type for {}: {e}", src_path.display()),
        })?;

        if file_type.is_dir() {
            clone_dir_recursive(&src_path, &dst_path)?;
        } else if file_type.is_file() {
            clone_file(&src_path, &dst_path)?;
        } else if file_type.is_symlink() && src_path.is_file() {
            clone_file(&src_path, &dst_path)?;
        }
    }

    Ok(())
}

/// Recursively CoW-clones `<vault_root>/v2/` into
/// `<vault_root>/snapshots/<sanitized_label>_<timestamp_ms>/v2/`.
pub fn snapshot_vault_dir(vault_root: &Path, label: &str) -> Result<PathBuf, AtelierError> {
    let sanitized = sanitize_snapshot_label(label);
    let snapshots_parent = vault_root.join("snapshots");
    std::fs::create_dir_all(&snapshots_parent).map_err(|e| AtelierError::VaultError {
        reason: format!(
            "Failed creating snapshots root {}: {e}",
            snapshots_parent.display()
        ),
    })?;

    let mut ts_ms = chrono::Utc::now().timestamp_millis();
    let snapshot_dir = loop {
        let candidate = snapshots_parent.join(format!("{sanitized}_{ts_ms}"));
        if !candidate.exists() {
            break candidate;
        }
        ts_ms += 1;
    };

    let v2_src = vault_root.join("v2");
    let v2_dst = snapshot_dir.join("v2");
    clone_dir_recursive(&v2_src, &v2_dst)?;

    Ok(snapshot_dir)
}

/// Atomically restores `<vault_root>/v2/` from a snapshot directory created by
/// [`snapshot_vault_dir`], leaving the snapshot itself immutable via CoW cloning.
pub fn restore_vault_snapshot(snapshot_dir: &Path, vault_root: &Path) -> Result<(), AtelierError> {
    if !snapshot_dir.exists() || !snapshot_dir.is_dir() {
        return Err(AtelierError::VaultError {
            reason: format!(
                "Snapshot directory does not exist: {}",
                snapshot_dir.display()
            ),
        });
    }

    let snap_v2 = if snapshot_dir.join("v2").is_dir() {
        snapshot_dir.join("v2")
    } else {
        snapshot_dir.to_path_buf()
    };

    std::fs::create_dir_all(vault_root).map_err(|e| AtelierError::VaultError {
        reason: format!("Failed creating vault root {}: {e}", vault_root.display()),
    })?;

    let token = uuid::Uuid::new_v4().simple().to_string();
    let staging_v2 = vault_root.join(format!(".v2_restore_staging_{token}"));
    if let Err(err) = clone_dir_recursive(&snap_v2, &staging_v2) {
        let _ = std::fs::remove_dir_all(&staging_v2);
        return Err(err);
    }

    let target_v2 = vault_root.join("v2");
    if target_v2.exists() {
        let prev_v2 = vault_root.join(format!(".v2_restore_prev_{token}"));
        std::fs::rename(&target_v2, &prev_v2).map_err(|e| {
            let _ = std::fs::remove_dir_all(&staging_v2);
            AtelierError::VaultError {
                reason: format!(
                    "Failed rotating current vault {} aside: {e}",
                    target_v2.display()
                ),
            }
        })?;

        if let Err(e) = std::fs::rename(&staging_v2, &target_v2) {
            let _ = std::fs::rename(&prev_v2, &target_v2);
            let _ = std::fs::remove_dir_all(&staging_v2);
            return Err(AtelierError::VaultError {
                reason: format!(
                    "Failed activating restored snapshot {}: {e}",
                    target_v2.display()
                ),
            });
        }

        let _ = std::fs::remove_dir_all(&prev_v2);
    } else if let Err(e) = std::fs::rename(&staging_v2, &target_v2) {
        let _ = std::fs::remove_dir_all(&staging_v2);
        return Err(AtelierError::VaultError {
            reason: format!(
                "Failed placing restored vault {}: {e}",
                target_v2.display()
            ),
        });
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_clone_file_exact_blake3_and_mutation_isolation() {
        let tmp = tempfile::tempdir().expect("tempdir");
        let src = tmp.path().join("wardrobe.json");
        let dst = tmp.path().join("backups/wardrobe.v1.backup.123.json");

        let original_payload = br#"{"items":[{"id":"shirt-1","name":"Oxford"}]}"#;
        std::fs::write(&src, original_payload).expect("write src");

        clone_file(&src, &dst).expect("clone_file succeeds");
        assert!(dst.exists());

        let dst_bytes = std::fs::read(&dst).expect("read dst");
        assert_eq!(dst_bytes.as_slice(), original_payload);
        assert_eq!(blake3::hash(original_payload), blake3::hash(&dst_bytes));

        // Mutate source after cloning; backup clone must stay untouched.
        std::fs::write(&src, br#"{"items":[]}"#).expect("mutate src");
        let dst_after = std::fs::read(&dst).expect("read dst after src mutation");
        assert_eq!(dst_after.as_slice(), original_payload);

        // Overwriting an existing destination path works atomically.
        clone_file(&src, &dst).expect("overwrite clone_file succeeds");
        assert_eq!(std::fs::read(&dst).expect("read overwritten dst"), b"{\"items\":[]}");
    }

    #[test]
    fn test_clone_file_missing_source_errors() {
        let tmp = tempfile::tempdir().expect("tempdir");
        let missing = tmp.path().join("does_not_exist.json");
        let dst = tmp.path().join("out.json");
        let res = clone_file(&missing, &dst);
        assert!(res.is_err());
        assert!(!dst.exists());
    }

    #[test]
    fn test_snapshot_and_restore_vault_dir_clean_roundtrip() {
        let tmp = tempfile::tempdir().expect("tempdir");
        let vault_root = tmp.path();

        let blob_file = vault_root.join("v2/blobs/ab/ab1234.avif");
        let wal_file = vault_root.join("v2/lancedb/wal.jsonl");
        std::fs::create_dir_all(blob_file.parent().unwrap()).unwrap();
        std::fs::create_dir_all(wal_file.parent().unwrap()).unwrap();

        let blob_v1 = b"fake-avif-payload-v1";
        let wal_v1 = b"{\"op\":\"UpsertItem\",\"id\":\"demo-1\"}\n";
        std::fs::write(&blob_file, blob_v1).unwrap();
        std::fs::write(&wal_file, wal_v1).unwrap();

        let snap_dir =
            snapshot_vault_dir(vault_root, "Pre-Migration / Safety Backup!").expect("snapshot");
        assert!(snap_dir.starts_with(vault_root.join("snapshots")));
        let snap_folder_name = snap_dir.file_name().unwrap().to_string_lossy();
        assert!(snap_folder_name.starts_with("pre-migration_safety_backup_"));
        assert!(snap_dir.join("v2/blobs/ab/ab1234.avif").exists());

        // Mutate v2: corrupt wal, delete blob, and create an extra unwanted file.
        std::fs::write(&wal_file, b"CORRUPTED").unwrap();
        std::fs::remove_file(&blob_file).unwrap();
        let extra_file = vault_root.join("v2/lancedb/unwanted_post_snap.tmp");
        std::fs::write(&extra_file, b"garbage").unwrap();

        // Restore from snapshot and verify exact bit-for-bit state and extra file cleanup.
        restore_vault_snapshot(&snap_dir, vault_root).expect("restore");
        assert!(blob_file.exists());
        assert_eq!(std::fs::read(&blob_file).unwrap(), blob_v1);
        assert_eq!(std::fs::read(&wal_file).unwrap(), wal_v1);
        assert!(!extra_file.exists());

        // Mutating restored v2 again must not affect the stored snapshot.
        std::fs::write(&wal_file, b"NEW_DATA").unwrap();
        assert_eq!(
            std::fs::read(snap_dir.join("v2/lancedb/wal.jsonl")).unwrap(),
            wal_v1
        );
    }
}
