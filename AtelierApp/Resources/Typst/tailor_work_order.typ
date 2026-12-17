// Wardrobe Atelier v3.0 — 1-Page Tailor & Cobbler Work-Order Ticket
// Compiled in-memory via embedded Typst 0.15.1 (zero-network World, bundled SIL-OFL fonts).

#let data = json("/work_order_data.json")

#let ink = rgb("#17181B")
#let slate = rgb("#52555C")
#let muted = rgb("#82868F")
#let gold = rgb("#8A6D38")
#let gold_rule = rgb("#C6B083")
#let stone_rule = rgb("#E1E1DD")
#let carrara_slab = rgb("#F6F6F4")

#set document(
  title: "Wardrobe Atelier — Tailor & Cobbler Work-Order Ticket",
  author: data.owner_name,
  description: "Bespoke alteration and cordwaining work-order folio.",
)

#set page(
  paper: "us-letter",
  margin: (top: 0.65in, bottom: 0.65in, x: 0.65in),
  footer: [
    #line(length: 100%, stroke: 0.4pt + stone_rule)
    #v(4pt)
    #set text(font: "Plus Jakarta Sans", size: 7.2pt, fill: muted)
    #grid(
      columns: (1fr, auto, 1fr),
      align: (left + horizon, center + horizon, right + horizon),
      [WARDROBE ATELIER · FOLIO WORK ORDER],
      [#text(font: "JetBrains Mono", size: 6.8pt)[TICKET #data.ticket_serial]],
      [#data.generated_at_utc],
    )
  ],
)

#set text(
  font: "Plus Jakarta Sans",
  weight: "regular",
  size: 9pt,
  fill: ink,
  lang: "en",
)

#set par(leading: 0.6em)

#grid(
  columns: (1fr, auto),
  align: (left + horizon, right + horizon),
  [
    #text(font: "JetBrains Mono", size: 7.5pt, tracking: 1.2pt, fill: gold)[ATELIER WORKBENCH · TAILOR & COBBLER SPECIFICATION]
  ],
  [
    #box(
      inset: (x: 8pt, y: 3.5pt),
      radius: 1.5pt,
      fill: carrara_slab,
      stroke: 0.5pt + gold_rule,
    )[
      #text(font: "JetBrains Mono", size: 7.2pt, fill: gold)[#data.ticket_serial]
    ]
  ],
)

#v(5pt)
#text(font: "Newsreader", size: 19pt, weight: "regular", fill: ink)[#data.item_name]
#v(2pt)
#text(font: "Newsreader", size: 11pt, style: "italic", fill: slate)[#data.maker_name · #data.category_label · Stamped #data.size_label]

#v(7pt)
#line(length: 100%, stroke: 0.9pt + gold)
#v(2pt)
#line(length: 100%, stroke: 0.35pt + stone_rule)
#v(10pt)

#block(
  width: 100%,
  fill: carrara_slab,
  stroke: 0.5pt + stone_rule,
  radius: 2pt,
  inset: (x: 11pt, y: 9pt),
)[
  #grid(
    columns: (1.2fr, 1.1fr, 1fr, 1fr),
    column-gutter: 10pt,
    [
      #text(font: "JetBrains Mono", size: 6.8pt, tracking: 0.8pt, fill: muted)[CLIENT]\
      #v(2pt)
      #text(font: "Newsreader", size: 10.5pt)[#data.owner_name]
    ],
    [
      #text(font: "JetBrains Mono", size: 6.8pt, tracking: 0.8pt, fill: muted)[CLOTH / LEATHER]\
      #v(2pt)
      #text(size: 8.6pt, weight: "semibold")[#data.color_and_fabric]
    ],
    [
      #text(font: "JetBrains Mono", size: 6.8pt, tracking: 0.8pt, fill: muted)[SPECIFIED TASKS]\
      #v(2pt)
      #text(font: "JetBrains Mono", size: 8.6pt)[#data.pin_count Annotations]
    ],
    [
      #text(font: "JetBrains Mono", size: 6.8pt, tracking: 0.8pt, fill: muted)[EST. WORK FEE]\
      #v(2pt)
      #text(font: "JetBrains Mono", size: 9pt, fill: gold)[#data.estimated_total_formatted]
    ],
  )
]

#v(14pt)

#if data.measurements.len() > 0 [
  #text(font: "JetBrains Mono", size: 7.4pt, tracking: 1pt, fill: gold)[CALIBRATED GARMENT BENCHMARKS (MM)]
  #v(5pt)
  #table(
    columns: (1.6fr, 1fr),
    stroke: 0.4pt + stone_rule,
    inset: (x: 8pt, y: 5.5pt),
    fill: (col, row) => if row == 0 { carrara_slab } else { white },
    [#text(font: "JetBrains Mono", size: 7pt, fill: muted)[ZONE]],
    [#text(font: "JetBrains Mono", size: 7pt, fill: muted)[MEASUREMENT]],
    ..for m in data.measurements {
      (
        [#text(size: 8.4pt)[#m.label]],
        [#text(font: "JetBrains Mono", size: 8.2pt)[#m.value]],
      )
    }
  )
  #v(14pt)
]

#text(font: "JetBrains Mono", size: 7.4pt, tracking: 1pt, fill: gold)[SPATIAL CHALK PINS & ALTERATION INSTRUCTIONS]
#v(5pt)

#table(
  columns: (auto, 1.2fr, 2.2fr, auto),
  stroke: 0.4pt + stone_rule,
  inset: (x: 8pt, y: 6.5pt),
  fill: (col, row) => if row == 0 { carrara_slab } else { white },
  [#text(font: "JetBrains Mono", size: 7pt, fill: muted)[№]],
  [#text(font: "JetBrains Mono", size: 7pt, fill: muted)[REGION / CALLOUT]],
  [#text(font: "JetBrains Mono", size: 7pt, fill: muted)[SPECIFICATION FOR BENCH]],
  [#text(font: "JetBrains Mono", size: 7pt, fill: muted)[ESTIMATE]],
  ..for p in data.pins {
    (
      [#text(font: "JetBrains Mono", size: 7.8pt, fill: gold)[#p.index]],
      [
        #text(weight: "semibold", size: 8.5pt)[#p.title]\
        #text(font: "JetBrains Mono", size: 6.8pt, fill: muted)[#p.kind_label · #p.coords_label]
      ],
      [#text(size: 8.4pt, fill: slate)[#p.note]],
      [#text(font: "JetBrains Mono", size: 8pt)[#p.cost_formatted]],
    )
  }
)

#if data.general_notes != "" [
  #v(12pt)
  #text(font: "JetBrains Mono", size: 7.4pt, tracking: 1pt, fill: gold)[ADDITIONAL FITTING & CARE NOTES]
  #v(4pt)
  #block(
    width: 100%,
    stroke: (left: 1.5pt + gold),
    inset: (left: 9pt, y: 3pt),
  )[
    #text(font: "Newsreader", size: 9.8pt, style: "italic", fill: slate)[#data.general_notes]
  ]
]

#v(18pt)
#grid(
  columns: (1fr, 1fr),
  column-gutter: 24pt,
  [
    #line(length: 100%, stroke: 0.5pt + stone_rule)
    #v(3pt)
    #text(font: "JetBrains Mono", size: 6.8pt, fill: muted)[TAILOR / CORDWAINER BENCH SIGNATURE]
  ],
  [
    #line(length: 100%, stroke: 0.5pt + stone_rule)
    #v(3pt)
    #text(font: "JetBrains Mono", size: 6.8pt, fill: muted)[COLLECTION / COMPLETION DATE]
  ],
)
