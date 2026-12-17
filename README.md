<p align="center">
  <img src="./app-icon.png" alt="Wardrobe Atelier App Icon" width="128" height="128" />
</p>

<h1 align="center">Wardrobe Atelier v3.0</h1>

<p align="center">
  <strong>Honed Marble &amp; Champagne Gold spatial wardrobe archive, heritage footwear last matrix, offline 3D geodesic journeys globe, blueprint margin dossiers &amp; cryptographic provenance vault for macOS.</strong>
</p>

---

## Highlights in v3.0

- **100% Offline & Private by Default:** Zero telemetry, zero cloud accounts, zero bundled AI model bloat (`<= 45 MB` Universal2 `.dmg`), and zero outbound network tile requests.
- **Honed Marble & Champagne Gold Editorial Design (`macOS 15+` & `macOS 26` Liquid Glass):**
  - Wide-gamut **OKLCH → Display-P3** architectural palettes defaulting to macOS System Appearance: **Honed Carrara & Brushed Dore** (Light) and **Pietra Grey & 24k Champagne Gold** (Dark).
  - Stitchable `.metal` shaders for honed Carrara/Pietra mineral veining, anisotropic brushed champagne-gold seals, pebble-grain calfskin, suede/flannel nap, and worsted-wool twill sheen.
  - Top-center floating **Liquid Glass Command Chrome** (`Wardrobe · Journeys · Fit & Tailor · Archive`) with event-driven champagne-gold transit cues, **Discreet Mode** (`⌘⇧D` valuation masking), and crisp `4pt` gallery plinths with `1pt` gold registration marks.
- **Offline 3D Geodesic Journeys & Supply-Chain Globe (`Journeys`):**
  - Interactive 3D Honed Stone & Champagne Gold globe rendering elevated glowing gold great-circle arcs across a 57-hub offline workshop, tannery, cloth-mill, and customs gazetteer.
  - Tracks both **Active Dispatches & MTO Commissions** (`.commissioned` + `.inTransit`) and **Mill → Maker → Wardrobe Provenance** (e.g., *Tanneries d'Annonay → Crockett & Jones Northampton → Home Vault*).
- **3-Chapter Z-Axis Spatial Garment Dossier (`I · Folio` · `II · Craft & Fit` · `III · House & Cloth`):**
  - **Chapter I (`Folio`):** Uncropped studio hero cutouts, tactile care rituals, 36h **Cedar-Rest Halos**, and embedded Watchlist 24-month cost-per-wear amortization forecasts.
  - **Chapter II (`Craft & Fit`):** Architectural blueprint leader lines projecting construction & alteration pins out to **Left & Right Margin Callouts** (never occluding the garment), paired with an inline **4× Optical Weave Loupe**, **Vernier Caliper Fit Tolerance Scales** against your anatomical profile, and 1-click **Typst Tailor & Cobbler Work-Order Ticket PDFs**.
  - **Chapter III (`House & Cloth`):** Z-axis depth-of-field monograph for normalized **Heritage Houses (`MakerRecord`)** & **Material Mills (`MaterialMillRecord`)**, **Chrono-Patina** $\Delta E_{2000}$ comparison curtain, and Touch ID **Ed25519 Provenance Seals**.
- **36+ Heritage Footwear Last Matrix & Custom Lasts (`Fit & Tailor`):**
  - Cross-brand anatomical toe-box, ball-girth, instep, and heel-cup comparisons across **36 built-in lasts** (Alden, Crockett & Jones, Edward Green, Carmina, Tricker's, John Lobb, Gaziano & Girling, Grant Stone, Viberg, Cheaney, Paraboot) plus user-defined custom lasts.
- **Embedded Rust Multimodal Core (`atelier-core` + Mozilla `UniFFI`):**
  - Embedded columnar Arrow/LanceDB tables (`items`, `events`, `sizes`, `outfits`, `makers`, `mills`, `dossiers`, `custom_lasts`), content-addressed **BLAKE3** media vault, automatic **APFS `clonefile(2)`** copy-on-write upgrade snapshots (`v1 → v2 → v3`), E2EE **Iroh QUIC + Loro CRDT** P2P sync, **PDF/A-2b Insurance Dossiers**, and `.atelier` **QuickLook Extension**.

---

## Download & Install on macOS

1. Open the [**Releases**](../../releases) tab and download **`Wardrobe-Atelier-v3-macOS.dmg`** (Universal2 binary for Apple Silicon M1–M4 and Intel Macs running macOS 15 Sequoia or newer, with native Liquid Glass on macOS 26 Tahoe; ≤ 45 MB installer).
2. Double-click the `.dmg` and drag **Wardrobe Atelier** into **Applications**.
3. **First-Launch Gatekeeper Step (Free Ad-Hoc Signed Distribution):**
   ```bash
   xattr -cr "/Applications/Wardrobe Atelier.app"
   open "/Applications/Wardrobe Atelier.app"
   ```
   *(Or attempt to open **Wardrobe Atelier** from `/Applications`, then open **System Settings → Privacy & Security** and click **Open Anyway**.)*

Existing v1.0 and v2.0 vaults in `~/Library/Application Support/com.wardrobeatelier.app/` are automatically snapshotted via APFS CoW and upgraded losslessly on first launch.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘N` / `⌘⇧N` | Catalogue New Garment or Footwear / Log Dispatch or Commission |
| `⌘K` / `⌘F` | Unified Search — Pieces, Houses, Material Mills & Editorial Look Photo Match |
| `⌘⇧D` | Toggle Discreet Mode (Mask Prices & Archive Valuations) |
| `⌘1` – `⌘4` | Wardrobe · Journeys (3D Globe) · Fit & Tailor · Archive (Houses, Mills & Ledger) |
| `←` / `→` | Step Across Spatial Dossier Chapters (`I · Folio` ↔ `II · Craft & Fit` ↔ `III · House & Cloth`) |
| `⌘⇧C` | Continuity Camera — Capture Photo or Scan Receipt from iPhone |
| `⌘⇧T` | Toggle Archive Time Scrubber |
| `⌘⇧S` / `Space` | Pop Out Floating Tailor Sizing Card / Optical Weave Loupe |
| `⌘I` / `⌘,` | Archive Settings, Portable `.atelier` Backups, Paired Sync & Insurance Dossier |

---

## Repository Structure

```text
wardrobe-atelier/
├── atelier-core/          # Rust workspace (Arrow/LanceDB, Gazetteer, 36+ Lasts, BLAKE3/AVIF, APFS CoW, Loro/Iroh E2EE, Typst PDFs, UniFFI)
├── AtelierApp/            # Native macOS 15+ SwiftUI + Metal ShaderLibrary + SceneKit/RealityKit 3D Globe & Spatial Dossier app
├── AtelierQuickLook/      # Native macOS QuickLook preview extension (.atelier backups)
├── scripts/               # XCFramework builder, ULMO (LZMA) .dmg packager & <=50 MB / zero-weights guardrail verifier
├── legacy-v1/             # Archived v1.0 Tauri/web source preserved cleanly
└── .github/workflows/     # Parallel macOS Universal2 build, XCTest & GitHub Releases pipeline
```

---

## Building Locally on macOS

Prerequisites: **Xcode 16+**, **Rust (`rustup`)**, and `brew install xcodegen protobuf`.

```bash
# 1. Run Rust unit, 1,000-item stress, Gazetteer, P2P QUIC E2EE & Typst PDF tests
cargo test --manifest-path atelier-core/Cargo.toml --release

# 2. Build AtelierCore.xcframework + UniFFI Swift bindings (add --universal for arm64 + x86_64)
./scripts/build-xcframework.sh --universal

# 3. Generate AtelierApp.xcodeproj & build Release .app + .dmg
(cd AtelierApp && xcodegen generate)
xcodebuild -project AtelierApp/AtelierApp.xcodeproj -scheme AtelierApp -configuration Release -derivedDataPath build build
xcodebuild -project AtelierApp/AtelierApp.xcodeproj -scheme AtelierApp -configuration Release -derivedDataPath build test
./scripts/package-dmg.sh
./scripts/verify-guardrails.sh
```
