// Wardrobe Atelier v2.0 — Archival Valuation & Cryptographic Provenance Dossier
// Compiled in-memory via embedded Typst 0.15.1 (zero-network World, bundled SIL-OFL fonts).
// Note: Variable font weights are consolidated to canonical axes (Newsreader 600,
// Plus Jakarta Sans 400/600, JetBrains Mono 400) so PDF/A-2b variable-font instantiation
// and glyph subsetting remain < 30–80ms with minimal embedded font payload.

#let data = json("/dossier_data.json")

#let ink = rgb("#181715")
#let slate = rgb("#5B564E")
#let muted = rgb("#7D766B")
#let brass = rgb("#8C6D3F")
#let brass_soft = rgb("#C8B28E")
#let rule_gray = rgb("#DFD9CE")
#let paper_tint = rgb("#FAF8F4")
#let seal_verified_bg = rgb("#EFF6F1")
#let seal_verified_fg = rgb("#1B5E32")
#let seal_verified_border = rgb("#9BC4A8")
#let seal_draft_bg = rgb("#FDF8EE")
#let seal_draft_fg = rgb("#7C5821")
#let seal_draft_border = rgb("#DEC496")

#set document(
  title: "Wardrobe Atelier — Archival Valuation & Provenance Dossier",
  author: data.owner_name,
  description: "Cryptographically attested BLAKE3 Merkle inventory and insurance valuation dossier.",
  keywords: ("Wardrobe Atelier", "Archival Valuation", "BLAKE3 Merkle Provenance", "Ed25519"),
)

#set page(
  paper: "us-letter",
  margin: (top: 0.68in, bottom: 0.68in, x: 0.62in),
  footer: [
    #line(length: 100%, stroke: 0.4pt + rule_gray)
    #v(4pt)
    #set text(font: "Plus Jakarta Sans", size: 7.2pt, fill: muted)
    #grid(
      columns: (1fr, auto, 1fr),
      align: (left + horizon, center + horizon, right + horizon),
      [100% Local Vault · #data.status_badge],
      [#text(font: "JetBrains Mono", size: 6.8pt)[SERIAL #data.dossier_serial · ROOT #data.collection_merkle_root.slice(0, 16)…]],
      [#data.generated_at_utc],
    )
  ],
)

#set text(
  font: "Plus Jakarta Sans",
  weight: "regular",
  size: 8.8pt,
  fill: ink,
  lang: "en",
)

#set par(leading: 0.58em)

// ============================================================================
// 1. EDITORIAL MASTHEAD & COLLECTOR SUMMARY
// ============================================================================

#block(width: 100%, breakable: false)[
  #grid(
    columns: (1fr, auto),
    align: (left + horizon, right + horizon),
    [
      #text(
        size: 7.5pt,
        weight: "semibold",
        tracking: 1.4pt,
        fill: brass,
      )[PRIVATE ARCHIVE · INSURANCE & PROVENANCE SCHEDULE]
    ],
    [
      #box(
        inset: (x: 7pt, y: 3.5pt),
        radius: 2pt,
        fill: if data.verified { seal_verified_bg } else { seal_draft_bg },
        stroke: 0.6pt + (if data.verified { seal_verified_border } else { seal_draft_border }),
      )[
        #text(
          font: "JetBrains Mono",
          size: 7pt,
          fill: if data.verified { seal_verified_fg } else { seal_draft_fg },
        )[#data.status_badge]
      ]
    ],
  )

  #v(5pt)
  #text(
    font: "Newsreader",
    size: 17.5pt,
    weight: "semibold",
    fill: ink,
  )[WARDROBE ATELIER — ARCHIVAL VALUATION & PROVENANCE DOSSIER]

  #v(6pt)
  #line(length: 100%, stroke: 1.1pt + brass)
  #v(1.8pt)
  #line(length: 100%, stroke: 0.4pt + brass_soft)
  #v(8pt)

  #block(
    width: 100%,
    fill: paper_tint,
    stroke: 0.5pt + rule_gray,
    radius: 3pt,
    inset: (x: 10pt, y: 8pt),
  )[
    #grid(
      columns: (1.25fr, 1.15fr, 1.1fr, 1.15fr),
      column-gutter: 10pt,
      [
        #text(size: 6.8pt, weight: "semibold", tracking: 0.8pt, fill: muted)[COLLECTOR / INSURED]\
        #v(2pt)
        #text(font: "Newsreader", size: 10.5pt, weight: "semibold")[#data.owner_name]
      ],
      [
        #text(size: 6.8pt, weight: "semibold", tracking: 0.8pt, fill: muted)[APPRAISAL TIMESTAMP (UTC)]\
        #v(2pt)
        #text(font: "JetBrains Mono", size: 8.2pt)[#data.generated_at_utc]
      ],
      [
        #text(size: 6.8pt, weight: "semibold", tracking: 0.8pt, fill: muted)[SCHEDULED INVENTORY]\
        #v(2pt)
        #text(size: 8.6pt, weight: "semibold")[#data.item_count Pieces]
        #text(size: 7.5pt, fill: slate)[ (#data.owned_count Owned · #data.in_transit_count Transit)]
      ],
      [
        #text(size: 6.8pt, weight: "semibold", tracking: 0.8pt, fill: muted)[EST. LANDED VALUATION]\
        #v(2pt)
        #text(font: "JetBrains Mono", size: 9.6pt, fill: brass)[#data.approx_total_landed_usd_formatted]
      ],
    )
  ]
]

#v(12pt)

// ============================================================================
// 2. MULTI-CURRENCY VALUATION & LANDED-COST SUMMARY
// ============================================================================

#block(width: 100%, breakable: false)[
  #text(
    font: "Newsreader",
    size: 11.5pt,
    weight: "semibold",
    fill: ink,
  )[I. Multi-Currency Valuation & Landed-Cost Summary]
  #v(4pt)

  #table(
    columns: (0.75fr, 0.7fr, 1.1fr, 1.1fr, 1.05fr, 1.15fr, 1.15fr),
    stroke: 0.45pt + rule_gray,
    inset: (x: 6pt, y: 5pt),
    fill: (_, y) => if y == 0 { paper_tint } else { white },
    align: (left + horizon, right + horizon, right + horizon, right + horizon, right + horizon, right + horizon, right + horizon),
    table.header(
      [#text(size: 7pt, weight: "semibold", fill: slate)[CURRENCY]],
      [#text(size: 7pt, weight: "semibold", fill: slate)[PIECES]],
      [#text(size: 7pt, weight: "semibold", fill: slate)[ACQUISITION]],
      [#text(size: 7pt, weight: "semibold", fill: slate)[RETAIL BENCH.]],
      [#text(size: 7pt, weight: "semibold", fill: slate)[SHIP & DUTY]],
      [#text(size: 7pt, weight: "semibold", fill: slate)[TOTAL LANDED]],
      [#text(size: 7pt, weight: "semibold", fill: slate)[USD EQUIV.]],
    ),
    ..for row in data.currency_summaries {
      (
        [#text(font: "JetBrains Mono", size: 7.8pt)[#row.currency]],
        [#text(font: "JetBrains Mono", size: 7.8pt)[#row.piece_count]],
        [#text(font: "JetBrains Mono", size: 7.8pt)[#row.acquisition_formatted]],
        [#text(font: "JetBrains Mono", size: 7.8pt, fill: slate)[#row.retail_formatted]],
        [#text(font: "JetBrains Mono", size: 7.8pt, fill: slate)[#row.shipping_duty_formatted]],
        [#text(font: "JetBrains Mono", size: 7.8pt)[#row.landed_formatted]],
        [#text(font: "JetBrains Mono", size: 7.8pt, fill: brass)[#row.usd_equiv_formatted]],
      )
    }
  )

  #v(4pt)
  #grid(
    columns: (1fr, auto),
    align: (left + horizon, right + horizon),
    [#text(size: 7.4pt, fill: slate)[Cryptographic Evidence Linked: #data.total_media_blobs_count content-addressed BLAKE3 media blobs · #data.total_events_count immutable provenance events.]],
    [#text(size: 7.8pt, weight: "semibold")[Aggregate Landed Replacement Basis: #text(font: "JetBrains Mono", weight: "regular", fill: brass)[#data.approx_total_landed_usd_formatted]]],
  )
]

#v(13pt)

// ============================================================================
// 3. FULL INVENTORY & PROVENANCE SCHEDULE
// ============================================================================

#text(
  font: "Newsreader",
  size: 11.5pt,
  weight: "semibold",
  fill: ink,
)[II. Scheduled Garment Inventory & Per-Piece BLAKE3 Merkle Provenance]
#v(4pt)

#if data.items.len() == 0 [
  #block(
    width: 100%,
    inset: 10pt,
    stroke: 0.5pt + rule_gray,
    fill: paper_tint,
    radius: 2pt,
  )[
    #text(size: 8.5pt, fill: slate)[No scheduled garments present in vault at appraisal timestamp.]
  ]
] else [
  #table(
    columns: (30pt, 1.55fr, 0.92fr, 1.05fr, 0.98fr, 1.28fr),
    stroke: 0.45pt + rule_gray,
    inset: (x: 5pt, y: 5pt),
    fill: (_, y) => if y == 0 { paper_tint } else if calc.rem(y, 2) == 0 { rgb("#FDFCFA") } else { white },
    align: (center + horizon, left + top, left + top, left + top, right + top, left + top),
    table.header(
      [#text(size: 6.8pt, weight: "semibold", fill: slate)[REF]],
      [#text(size: 6.8pt, weight: "semibold", fill: slate)[PIECE & MAKER]],
      [#text(size: 6.8pt, weight: "semibold", fill: slate)[CAT. & SIZE]],
      [#text(size: 6.8pt, weight: "semibold", fill: slate)[MATERIAL & COLOR]],
      [#text(size: 6.8pt, weight: "semibold", fill: slate)[ACQ. / LANDED]],
      [#text(size: 6.8pt, weight: "semibold", fill: slate)[PROVENANCE & MERKLE]],
    ),
    ..for item in data.items {
      (
        [
          #if item.thumb_path != none {
            box(
              width: 22pt,
              height: 22pt,
              radius: 2pt,
              clip: true,
              stroke: 0.4pt + rule_gray,
              image(item.thumb_path, width: 22pt, height: 22pt, fit: "cover", alt: item.name),
            )
          } else {
            box(
              width: 18pt,
              height: 18pt,
              radius: 2pt,
              fill: rgb(item.swatch_hex),
              stroke: 0.5pt + rule_gray,
            )
          }
          #v(1pt)
          #text(font: "JetBrains Mono", size: 6.2pt, fill: muted)[\##item.index]
        ],
        [
          #text(size: 8.2pt, weight: "semibold")[#item.name]\
          #text(size: 7.4pt, fill: slate)[#item.brand]
          #if item.status_label != "Owned" [
            #h(3pt)
            #box(
              inset: (x: 3.5pt, y: 1pt),
              radius: 1.5pt,
              fill: paper_tint,
              stroke: 0.35pt + brass_soft,
            )[#text(size: 6.2pt, weight: "semibold", fill: brass)[#item.status_label]]
          ]
        ],
        [
          #text(size: 7.7pt, weight: "semibold")[#item.category_label]\
          #text(font: "JetBrains Mono", size: 7.1pt, fill: slate)[#item.size_label]\
          #text(size: 6.8pt, fill: muted)[#item.season_label]
        ],
        [
          #text(size: 7.6pt, weight: "semibold")[#item.fabric_label]\
          #text(size: 7.2pt, fill: slate)[#item.color_name]\
          #text(font: "JetBrains Mono", size: 6.5pt, fill: muted)[#item.swatch_hex]
        ],
        [
          #text(font: "JetBrains Mono", size: 7.7pt)[#item.landed_formatted]\
          #text(font: "JetBrains Mono", size: 6.8pt, fill: slate)[Acq #item.acquisition_formatted]\
          #text(size: 6.6pt, fill: muted)[#item.wear_count wears]
        ],
        [
          #text(font: "JetBrains Mono", size: 6.9pt)[#item.order_ref]\
          #text(size: 6.7pt, fill: slate)[#item.carrier_tracking]\
          #text(font: "JetBrains Mono", size: 6.5pt, fill: brass)[b3:#item.merkle_root_prefix]
          #text(size: 6.3pt, fill: muted)[ (#item.leaf_count leaves)]
        ],
      )
    }
  )
]

#v(14pt)

// ============================================================================
// 4. CRYPTOGRAPHIC ATTESTATION SEAL & OFFLINE AUDIT SPECIFICATION
// ============================================================================

#block(
  width: 100%,
  breakable: false,
  fill: if data.verified { seal_verified_bg } else { seal_draft_bg },
  stroke: 0.8pt + (if data.verified { seal_verified_border } else { seal_draft_border }),
  radius: 3.5pt,
  inset: (x: 11pt, y: 10pt),
)[
  #grid(
    columns: (1fr, auto),
    align: (left + horizon, right + horizon),
    [
      #text(
        font: "Newsreader",
        size: 11pt,
        weight: "semibold",
        fill: if data.verified { seal_verified_fg } else { seal_draft_fg },
      )[III. Cryptographic Provenance & Hardware Enclave Attestation Seal]
    ],
    [
      #box(
        inset: (x: 7pt, y: 3pt),
        radius: 2pt,
        fill: white,
        stroke: 0.6pt + (if data.verified { seal_verified_border } else { seal_draft_border }),
      )[
        #text(
          font: "JetBrains Mono",
          size: 7.2pt,
          fill: if data.verified { seal_verified_fg } else { seal_draft_fg },
        )[#data.status_badge]
      ]
    ],
  )

  #v(6pt)
  #line(length: 100%, stroke: 0.45pt + (if data.verified { seal_verified_border } else { seal_draft_border }))
  #v(6pt)

  #grid(
    columns: (130pt, 1fr),
    row-gutter: 4.5pt,
    column-gutter: 8pt,
    [#text(size: 7.1pt, weight: "semibold", fill: slate)[COLLECTION BLAKE3 ROOT]],
    [#text(font: "JetBrains Mono", size: 7.3pt)[#data.collection_merkle_root]],

    [#text(size: 7.1pt, weight: "semibold", fill: slate)[ATTESTATION SCOPE]],
    [#text(font: "JetBrains Mono", size: 7.2pt)[#data.attestation_scope (#data.attested_merkle_root.slice(0, 20)…)]],

    [#text(size: 7.1pt, weight: "semibold", fill: slate)[ED25519 PUBLIC KEY]],
    [#text(font: "JetBrains Mono", size: 7.2pt)[#data.signer_pub_hex]],

    [#text(size: 7.1pt, weight: "semibold", fill: slate)[KEY FINGERPRINT]],
    [#text(font: "JetBrains Mono", size: 7.2pt)[#data.signer_fingerprint]],

    [#text(size: 7.1pt, weight: "semibold", fill: slate)[ED25519 SIGNATURE]],
    [
      #text(font: "JetBrains Mono", size: 6.9pt)[#data.signature_line_1]\
      #if data.signature_line_2 != "" [
        #text(font: "JetBrains Mono", size: 6.9pt)[#data.signature_line_2]
      ]
    ],
  )

  #v(6pt)
  #line(length: 100%, stroke: 0.35pt + rule_gray)
  #v(4pt)
  #text(size: 6.9pt, fill: slate)[
    #text(weight: "semibold")[Independent Offline Audit Protocol:] Each garment's 256-bit BLAKE3 Merkle root is deterministically derived from domain-separated canonical leaf preimages (#text(font: "JetBrains Mono", size: 6.5pt)[atelier:leaf:\*:v2:]) reduced pairwise via #text(font: "JetBrains Mono", size: 6.5pt)[blake3("atelier:node:v2:" || L || R)]. Sorted per-piece Merkle roots combine into the Collection Master BLAKE3 Root above. When Touch ID attested, the 64-byte RFC 8032 Ed25519 signature verifies strictly (#text(font: "JetBrains Mono", size: 6.5pt)[ed25519_dalek::VerifyingKey::verify_strict]) over the raw 32-byte attested Merkle digest without any cloud authority or network dependency.
  ]
]
