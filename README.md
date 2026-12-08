<p align="center">
  <img src="./app-icon.png" alt="Wardrobe Atelier App Icon" width="128" height="128" />
</p>

<h1 align="center">Wardrobe Atelier</h1>

<p align="center">
  <strong>Offline-first macOS desktop dashboard for personal clothing, heritage footwear, garment care checklists, sizing profiles, and incoming parcel tracking.</strong>
</p>

---

## Features

- **100% Offline & Private by Default:** Built with **Tauri v2**, compiled Tailwind CSS, Chart.js, and Lucide icons. Zero external CDNs, zero telemetry, and zero cloud accounts required.
- **Unlimited Local Mac Storage:** Stores your wardrobe ledger and high-resolution garment photography directly on disk inside `~/Library/Application Support/com.wardrobeatelier.app/wardrobe.json` (automatically backed up by macOS Time Machine, with no 5 MB browser `localStorage` quota limits).
- **Closet Gallery & Compact Ledger:** Filter by garment category, season, status (*Owned*, *In Transit*, *Watchlist*), or favorites, and log wears in one click.
- **Incoming Shipments & Provenance:** Group incoming orders by Order Reference, copy carrier tracking numbers, open carrier tracking pages (UPS, DHL Express, FedEx, USPS, Royal Mail) in your default browser, and mark parcels delivered.
- **Analytics & Cost-Per-Wear:** Visualize category distribution, seasonality mix, retail discounts captured, shipping/customs duties, and per-item cost-per-wear.
- **Sizing Reference & Outfit Pairing Studio:** Save brand-specific measurements/shoe lasts, preview top + trouser + footwear combinations, and log wear across an entire outfit simultaneously.
- **macOS Keyboard Shortcuts:**
  - `⌘N` — Add New Piece
  - `⌘I` — Open Local Vault, Backup & Import
  - `⌘F` or `/` — Search Closet
  - `⌘1` – `⌘4` — Switch Tabs (*Closet*, *Shipments*, *Analytics*, *Sizing & Outfits*)
  - `Esc` — Close Modal

---

## Download & Install on macOS

### For Users (Downloading from GitHub)
1. Go to the [**Releases**](../../releases) tab (or the latest **Actions → Build macOS App (.dmg)** run) and download **`Wardrobe-Atelier-macOS-universal.dmg`** (runs natively on both Apple Silicon M1–M4 and Intel Macs).
2. Double-click the `.dmg` and drag **Wardrobe Atelier** into **Applications**.
3. **One-Time First Launch Step:** Because Wardrobe Atelier is distributed free of charge without a \$99/year Apple Developer notarization signature, macOS Gatekeeper asks for one-time confirmation on downloaded copies:
   - Attempt to open **Wardrobe Atelier** once from `/Applications` (click **Done** on the prompt).
   - Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *Wardrobe Atelier*.
   - *(Power-user shortcut: `xattr -cr "/Applications/Wardrobe Atelier.app"` in Terminal.)*

---

## Publishing a New `.dmg` Download on GitHub (Zero Local Setup Required)

This repository includes [`.github/workflows/release-macos.yml`](./.github/workflows/release-macos.yml), which uses GitHub's free macOS runners to compile a Universal `.dmg` automatically:

- **Option A — 1-Click Test Build (No Release Tag):**
  1. Open your repository on GitHub → click the **Actions** tab.
  2. Select **Build macOS App (.dmg)** → click **Run workflow**.
  3. When finished (~4–6 minutes), download **`Wardrobe-Atelier-macOS-Universal-Installer`** from the bottom of the workflow summary page.

- **Option B — Publish a Public/Shareable GitHub Release:**
  Tag a version and push it (or create a release tag in the GitHub UI):
  ```bash
  git tag v1.0.0
  git push origin v1.0.0
  ```
  GitHub Actions automatically builds `Wardrobe-Atelier-macOS-universal.dmg` and attaches it to your repository's **Releases** page for anyone to download.

---

## Local Development & Building on Your Own Mac

If you want to run or build locally on macOS:

### Prerequisites
- **Node.js 20+**
- **Xcode Command Line Tools:** `xcode-select --install`
- **Rust Toolchain:** `curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh`

### Commands
```bash
# Install dependencies
npm install

# Run browser dev server (uses IndexedDB fallback vault)
npm run dev

# Launch native macOS Tauri desktop window in dev mode
npm run tauri:dev

# Build production macOS .app and .dmg locally (no Gatekeeper warning on your own Mac!)
npm run tauri:build
```

The locally built `.dmg` will appear in:
`src-tauri/target/release/bundle/dmg/`
