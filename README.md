<p align="center">
  <img src="./app-icon.png" alt="Wardrobe Atelier App Icon" width="128" height="128" />
</p>

<h1 align="center">Wardrobe Atelier v2.0</h1>

<p align="center">
  <strong>Native macOS SwiftUI + Metal 3 + Rust LanceDB/BLAKE3 wardrobe, heritage footwear, patina, spatial lookbook &amp; cryptographic provenance vault.</strong>
</p>

---

## Highlights in v2.0

- **100% Offline & Private by Default:** Zero telemetry, zero cloud accounts, and zero unprompted network calls.
- **Native macOS 14+ Craftsmanship (`AtelierApp`):** 120Hz ProMotion virtualized **Editorial Masonry**, **Gallery Grid**, and **Compact Ledger** views; `NSVisualEffectView` vibrancy sidebar; bundled offline variable editorial fonts (`Newsreader`, `Plus Jakarta Sans`, `JetBrains Mono`); and wide-gamut **OKLCH → Display-P3** themes (**Archival Linen** & **Candlelit Atelier / Dark Walnut**).
- **Embedded Rust Multimodal Core (`atelier-core` + Mozilla `UniFFI`):** Embedded **LanceDB** tables, content-addressed **BLAKE3** media vault with parallel **AVIF** mipmaps (256px / 800px / lossless), instantaneous **APFS `clonefile(2)`** copy-on-write snapshots, automatic lossless migration from v1.0 `wardrobe.json`, and direct 1-click import of standalone Wardrobe Atelier `.html` dashboards (preserving embedded high-resolution garment photography), `.atelier` backups, `.json`, and `.csv`.
- **Zero-Touch Ingestion & Metal Material Shaders:** Continuity Camera (`⌘⇧C`) + Tier-0 Apple Vision foreground alpha cutouts, masked OKLCH color palettes, PDF/receipt/care-tag OCR auto-fill, and physically-based `.metal` shaders for pebble-grain calfskin, suede/flannel nap, and worsted-wool twill sheen.
- **Chrono-Patina & Tactile Care Rituals:** Sub-2px homography photo alignment, draggable **Brass-Divider Patina Curtain**, pixel-pair **CIELAB $\Delta E_{2000}$** burnish/fade heatmaps, 36h **Cedar-Rest Halos**, and fountain-pen + brass wax-seal care rituals with trackpad haptics.
- **Infinite 2.5D Spatial Lookbook, Fit Blueprints & 3D Turntables:** 120fps Savile Row cutting-table outfit canvas (`⌘4`) with studio light harmonization, interactive chalk-on-linen anatomical jacket/shirt/trouser/shoe-last blueprints (`⌘5`) with fiducial camera calibration (±2mm) and a **12-Last Cross-Brand Heritage Translation Graph** (Alden Barrie, C&J 325, EG 202, etc.), plus RealityKit/SceneKit **3D Heritage Turntables**.
- **Modular On-Device Intelligence, P2P Sync & Signed PDF/A Dossiers:**
  - **3-Tier Modular AI:** Tier 0 built into macOS (0 MB overhead); opt-in checksum-verified Tier 1 (SigLIP-2 `< 20ms` Vibe & Reverse Editorial Look Search + 2D UMAP Style Constellation) and Tier 2 (Watchlist 24-Month CPW + VLM Simulator & Studio Relighting).
  - **Serverless P2P Sync:** Conflict-free **Loro CRDT** delta merge over **Iroh QUIC P2P** + mDNS LAN discovery encrypted end-to-end with **XChaCha20-Poly1305** and paired via ephemeral QR code.
  - **Touch ID Cryptographic Provenance & Embedded Typst PDF/A:** Per-garment BLAKE3 Merkle chains signed via **Touch ID (Ed25519)** and compiled offline in `< 100ms` into print-ready **PDF/A-2b Insurance & Appraisal Dossiers**.
  - **Deep macOS System Fabric:** CoreSpotlight (`⌘Space` → `wardrobe://item/<id>`), `MenuBarExtra` quick outfit logger, Tear-Off always-on-top **Sizing Quick-Card** (`⌘⇧S`) & **Optical Weave Loupe** (`Space`), and `.atelier` **QuickLook Extension**.

---

## Download & Install on macOS

1. Open the [**Releases**](../../releases) tab and download **`Wardrobe-Atelier-v2-macOS.dmg`** (Universal2 binary for Apple Silicon M1–M4 and Intel Macs running macOS 14 Sonoma or newer; ≤ 45 MB installer).
2. Double-click the `.dmg` and drag **Wardrobe Atelier** into **Applications**.
3. **First-Launch Gatekeeper Step (Free Ad-Hoc Signed Distribution):**
   ```bash
   xattr -cr "/Applications/Wardrobe Atelier.app"
   open "/Applications/Wardrobe Atelier.app"
   ```
   *(Or attempt to open **Wardrobe Atelier** from `/Applications`, then open **System Settings → Privacy & Security** and click **Open Anyway**.)*

Existing v1.0 data in `~/Library/Application Support/com.wardrobeatelier.app/wardrobe.json` is automatically backed up via APFS `clonefile` (`wardrobe.v1.backup.<timestamp>.json`) and migrated losslessly on first launch. You can also import standalone Wardrobe Atelier `.html` dashboards (preserving embedded high-resolution garment photography), `.atelier` backups, `.json`, and `.csv` directly in 1 click.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘N` / `⌘⇧N` | New Garment or Footwear / New Incoming Shipment |
| `⌘⇧C` | Continuity Camera — Take Photo or Scan Receipt from iPhone |
| `⌘F` | Search Closet & Semantic Vibe Search |
| `⌘1` – `⌘5` | Closet · Shipments · Analytics & Constellation · Spatial Lookbook · Fit Blueprints |
| `⌘⇧T` | Toggle Closet Time Scrubber |
| `⌘⇧S` / `Space` | Pop Out Floating Sizing Quick-Card / Optical Weave Loupe |
| `⌘I` / `⌘,` | Vault, P2P Sync, Signed PDF/A Dossier & On-Device Intelligence Settings |

---

## Repository Structure

```text
wardrobe-atelier/
├── atelier-core/          # Rust workspace (LanceDB, BLAKE3/AVIF, APFS clonefile, Loro/Iroh E2EE, Merkle/Typst, UniFFI)
├── AtelierApp/            # Native macOS 14+ SwiftUI + Metal ShaderLibrary + Vision/RealityKit/MLX application
├── AtelierQuickLook/      # Native macOS QuickLook preview extension (.atelier backups)
├── scripts/               # XCFramework builder, ULMO (LZMA) .dmg packager & <=50 MB / zero-weights guardrail verifier
├── legacy-v1/             # Archived v1.0 Tauri/web source preserved cleanly
└── .github/workflows/     # Parallel macOS Universal2 build, XCTest & GitHub Releases pipeline
```

---

## Building Locally on macOS

Prerequisites: **Xcode 15.4 / 16+**, **Rust (`rustup`)**, and `brew install xcodegen protobuf`.

```bash
# 1. Run all 30 Rust unit, 1,000-item stress, P2P QUIC E2EE & Typst PDF/A tests
cargo test --manifest-path atelier-core/Cargo.toml --release

# 2. Build AtelierCore.xcframework + UniFFI Swift bindings (add --universal for arm64 + x86_64)
./scripts/build-xcframework.sh

# 3. Generate AtelierApp.xcodeproj & build Release .app + .dmg
(cd AtelierApp && xcodegen generate)
xcodebuild -project AtelierApp/AtelierApp.xcodeproj -scheme AtelierApp -configuration Release -derivedDataPath build build
xcodebuild -project AtelierApp/AtelierApp.xcodeproj -scheme AtelierApp -configuration Release -derivedDataPath build test
./scripts/package-dmg.sh
./scripts/verify-guardrails.sh
```
