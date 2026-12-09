use crate::schema::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SizingScale {
    Us,
    Uk,
}

#[derive(Debug, Clone)]
struct LastCatalogEntry {
    spec: LastGeometrySpec,
    native_scale: SizingScale,
    /// Stamped size offset relative to true US Brannock length:
    /// `stamped_size = true_us_brannock - brannock_to_stamped_offset`.
    /// Examples:
    /// - Alden Barrie / Trubalance (runs 0.5 US large): `0.5` -> US 9.5 Brannock wears `US 9 D`.
    /// - Alden Aberdeen / Grant (TTS US Brannock): `0.0` -> US 9.5 Brannock wears `US 9.5 D`.
    /// - C&J 325/348/375, John Lobb 7000, Paraboot Marche, Viberg 2030: `1.0` -> US 9.5 Brannock wears `UK 8.5 E`.
    /// - Edward Green 202/82 (`8.5/9` UK/US stamp, `0.5` offset): `0.5` -> US 9.5 Brannock wears `UK 9 E`.
    brannock_to_stamped_offset: f32,
}

const NEUTRAL_TOE_ALLOWANCE_MM: f32 = 15.2;
const BARLEYCORN_MM: f32 = 8.4667;
const WIDTH_STEP_GIRTH_MM: f32 = 6.35;

fn heritage_catalog() -> Vec<LastCatalogEntry> {
    vec![
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "alden-barrie".to_string(),
                maker: "Alden".to_string(),
                last_name: "Barrie".to_string(),
                toe_shape: "Rounded Heritage".to_string(),
                toe_box_allowance_mm: 19.2,
                ball_width_delta_mm: 2.4,
                instep_height_delta_mm: 1.5,
                heel_cup_delta_mm: 1.2,
                uk_to_us_offset: 0.5,
            },
            native_scale: SizingScale::Us,
            brannock_to_stamped_offset: 0.5,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "alden-trubalance".to_string(),
                maker: "Alden".to_string(),
                last_name: "Trubalance".to_string(),
                toe_shape: "Generous Moc / Work".to_string(),
                toe_box_allowance_mm: 19.6,
                ball_width_delta_mm: 4.2,
                instep_height_delta_mm: 2.2,
                heel_cup_delta_mm: 1.5,
                uk_to_us_offset: 0.5,
            },
            native_scale: SizingScale::Us,
            brannock_to_stamped_offset: 0.5,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "alden-aberdeen".to_string(),
                maker: "Alden".to_string(),
                last_name: "Aberdeen".to_string(),
                toe_shape: "Tapered Dress Almond".to_string(),
                toe_box_allowance_mm: 13.8,
                ball_width_delta_mm: -1.4,
                instep_height_delta_mm: -0.8,
                heel_cup_delta_mm: -0.4,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Us,
            brannock_to_stamped_offset: 0.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "alden-grant".to_string(),
                maker: "Alden".to_string(),
                last_name: "Grant".to_string(),
                toe_shape: "Classic Tailored Almond".to_string(),
                toe_box_allowance_mm: 15.4,
                ball_width_delta_mm: 0.4,
                instep_height_delta_mm: 0.3,
                heel_cup_delta_mm: 0.0,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Us,
            brannock_to_stamped_offset: 0.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "cj-325".to_string(),
                maker: "Crockett & Jones".to_string(),
                last_name: "325".to_string(),
                toe_shape: "Rounded Country".to_string(),
                toe_box_allowance_mm: 16.2,
                ball_width_delta_mm: 1.6,
                instep_height_delta_mm: 1.2,
                heel_cup_delta_mm: 0.8,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 1.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "cj-348".to_string(),
                maker: "Crockett & Jones".to_string(),
                last_name: "348".to_string(),
                toe_shape: "Elongated Chiselled".to_string(),
                toe_box_allowance_mm: 18.4,
                ball_width_delta_mm: -1.2,
                instep_height_delta_mm: -0.6,
                heel_cup_delta_mm: -0.3,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 1.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "cj-375".to_string(),
                maker: "Crockett & Jones".to_string(),
                last_name: "375".to_string(),
                toe_shape: "Sculpted Heel Country Round".to_string(),
                toe_box_allowance_mm: 16.2,
                ball_width_delta_mm: 1.5,
                instep_height_delta_mm: 1.0,
                heel_cup_delta_mm: -0.8,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 1.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "eg-202".to_string(),
                maker: "Edward Green".to_string(),
                last_name: "202".to_string(),
                toe_shape: "Classic Soft English Round".to_string(),
                toe_box_allowance_mm: 15.2,
                ball_width_delta_mm: 0.6,
                instep_height_delta_mm: 0.5,
                heel_cup_delta_mm: -0.4,
                uk_to_us_offset: 0.5,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 0.5,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "eg-82".to_string(),
                maker: "Edward Green".to_string(),
                last_name: "82".to_string(),
                toe_shape: "Refined Jermyn Almond".to_string(),
                toe_box_allowance_mm: 15.8,
                ball_width_delta_mm: -0.8,
                instep_height_delta_mm: -0.6,
                heel_cup_delta_mm: -0.6,
                uk_to_us_offset: 0.5,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 0.5,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "jl-7000".to_string(),
                maker: "John Lobb".to_string(),
                last_name: "7000".to_string(),
                toe_shape: "Parisian Sleek Almond".to_string(),
                toe_box_allowance_mm: 15.6,
                ball_width_delta_mm: -0.4,
                instep_height_delta_mm: -0.3,
                heel_cup_delta_mm: -0.5,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 1.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "paraboot-marche".to_string(),
                maker: "Paraboot".to_string(),
                last_name: "Marche".to_string(),
                toe_shape: "Generous Norwegian Apron".to_string(),
                toe_box_allowance_mm: 17.0,
                ball_width_delta_mm: 3.0,
                instep_height_delta_mm: 2.6,
                heel_cup_delta_mm: 1.4,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 1.0,
        },
        LastCatalogEntry {
            spec: LastGeometrySpec {
                last_id: "viberg-2030".to_string(),
                maker: "Viberg".to_string(),
                last_name: "2030".to_string(),
                toe_shape: "Almond Stitchdown Service".to_string(),
                toe_box_allowance_mm: 18.8,
                ball_width_delta_mm: 2.2,
                instep_height_delta_mm: 0.8,
                heel_cup_delta_mm: -0.2,
                uk_to_us_offset: 1.0,
            },
            native_scale: SizingScale::Uk,
            brannock_to_stamped_offset: 1.0,
        },
    ]
}

pub fn builtin_heritage_lasts() -> Vec<LastGeometrySpec> {
    heritage_catalog().into_iter().map(|e| e.spec).collect()
}

#[derive(Debug, Clone, Copy)]
struct ParsedBenchmarkSize {
    scale: SizingScale,
    explicit_scale: bool,
    size_num: f32,
    /// Relative to medium standard (`0` = US `D` / UK `E`, `-1` = narrow, `+1` = wide, `+2` = extra wide).
    width_index: i32,
}

fn parse_width_index(width_raw: &str, scale: SizingScale) -> Result<i32, AtelierError> {
    let w = width_raw.trim().to_ascii_uppercase();
    if w.is_empty() {
        return Ok(0);
    }
    match scale {
        SizingScale::Us => match w.as_str() {
            "AA" | "2A" => Ok(-3),
            "A" => Ok(-2),
            "B" => Ok(-2),
            "C" => Ok(-1),
            "D" | "M" | "B/D" => Ok(0),
            "E" | "W" => Ok(1),
            "EE" | "2E" => Ok(2),
            "EEE" | "3E" => Ok(3),
            _ => Err(AtelierError::ValidationError {
                reason: format!("Unrecognized US footwear width code '{width_raw}'"),
            }),
        },
        SizingScale::Uk => match w.as_str() {
            "C" => Ok(-2),
            "D" => Ok(-1),
            "E" | "M" | "STD" => Ok(0),
            "F" | "EE" => Ok(1),
            "G" | "FX" => Ok(2),
            "H" => Ok(3),
            _ => Err(AtelierError::ValidationError {
                reason: format!("Unrecognized UK footwear width code '{width_raw}'"),
            }),
        },
    }
}

fn width_index_to_code(width_index: i32, scale: SizingScale) -> &'static str {
    match scale {
        SizingScale::Us => match width_index.clamp(-2, 3) {
            i if i <= -2 => "B",
            -1 => "C",
            0 => "D",
            1 => "E",
            2 => "EE",
            _ => "EEE",
        },
        SizingScale::Uk => match width_index.clamp(-2, 2) {
            i if i <= -2 => "C",
            -1 => "D",
            0 => "E",
            1 => "F",
            _ => "G",
        },
    }
}

fn parse_size_label(
    raw_label: &str,
    default_scale: SizingScale,
) -> Result<ParsedBenchmarkSize, AtelierError> {
    let cleaned = raw_label
        .trim()
        .replace('½', ".5")
        .replace(',', ".");
    if cleaned.is_empty() {
        return Err(AtelierError::ValidationError {
            reason: "Size label cannot be empty".to_string(),
        });
    }

    let upper = cleaned.to_ascii_uppercase();
    let (rest, scale, explicit_scale, is_eu) = if let Some(s) = upper.strip_prefix("US") {
        (s.trim(), SizingScale::Us, true, false)
    } else if let Some(s) = upper.strip_prefix("UK") {
        (s.trim(), SizingScale::Uk, true, false)
    } else if let Some(s) = upper.strip_prefix("EU") {
        (s.trim(), default_scale, true, true)
    } else {
        (upper.as_str(), default_scale, false, false)
    };

    // Split numeric prefix (e.g. "9.5" or "9") from trailing width token (e.g. "D", "EE", " E").
    let num_end = rest
        .find(|ch: char| !(ch.is_ascii_digit() || ch == '.'))
        .unwrap_or(rest.len());
    let num_part = rest[..num_end].trim();
    let width_part = rest[num_end..]
        .trim()
        .trim_start_matches(['/', '-'])
        .trim();

    let mut size_num: f32 = num_part.parse().map_err(|_| AtelierError::ValidationError {
        reason: format!("Invalid numeric shoe size in '{raw_label}'"),
    })?;

    if is_eu || (size_num >= 35.0 && size_num <= 50.0) {
        // Convert EU shoe size (Paris points) to native scale (`EU 42.5 ~= US 9.5 / UK 8.5`).
        let us_equiv = 9.5 + (size_num - 42.5) * 0.75;
        size_num = match scale {
            SizingScale::Us => (us_equiv * 2.0).round() / 2.0,
            SizingScale::Uk => ((us_equiv - 1.0) * 2.0).round() / 2.0,
        };
    }

    if !(3.0..=18.5).contains(&size_num) {
        return Err(AtelierError::ValidationError {
            reason: format!("Shoe size {size_num} out of supported adult range (3.0..=18.5)"),
        });
    }

    let width_index = parse_width_index(width_part, scale)?;
    Ok(ParsedBenchmarkSize {
        scale,
        explicit_scale,
        size_num,
        width_index,
    })
}

fn format_half_size(size: f32) -> String {
    let rounded = (size * 2.0).round() / 2.0;
    if (rounded.fract()).abs() < 0.01 {
        format!("{}", rounded as i32)
    } else {
        format!("{rounded:.1}")
    }
}

fn classify_zone_delta(delta_mm: f32, tight_thresh: f32, loose_thresh: f32) -> FitZoneVerdict {
    if delta_mm < tight_thresh {
        FitZoneVerdict::Tight
    } else if delta_mm > loose_thresh {
        FitZoneVerdict::RelaxedLoose
    } else {
        FitZoneVerdict::TailoredIdeal
    }
}

fn round_mm(v: f32) -> f32 {
    (v * 10.0).round() / 10.0
}

pub fn predict_cross_brand_last_fit(
    benchmark_last_id: &str,
    benchmark_size_label: &str,
    target_last_id: &str,
    foot_length_mm: Option<f32>,
    ball_girth_mm: Option<f32>,
) -> Result<LastFitPrediction, AtelierError> {
    let catalog = heritage_catalog();
    let bench_key = benchmark_last_id.trim().to_ascii_lowercase();
    let target_key = target_last_id.trim().to_ascii_lowercase();

    let benchmark = catalog
        .iter()
        .find(|e| e.spec.last_id == bench_key)
        .ok_or_else(|| AtelierError::NotFound {
            item_id: benchmark_last_id.to_string(),
        })?;
    let target = catalog
        .iter()
        .find(|e| e.spec.last_id == target_key)
        .ok_or_else(|| AtelierError::NotFound {
            item_id: target_last_id.to_string(),
        })?;

    let parsed = parse_size_label(benchmark_size_label, benchmark.native_scale)?;

    // Translate benchmark size into canonical True US Brannock foot length coordinate.
    let bench_true_us = match (benchmark.native_scale, parsed.scale, parsed.explicit_scale) {
        (SizingScale::Us, SizingScale::Us, _) => {
            parsed.size_num + benchmark.brannock_to_stamped_offset
        }
        (SizingScale::Uk, SizingScale::Uk, _) => {
            parsed.size_num + benchmark.brannock_to_stamped_offset
        }
        // Caller explicitly typed UK size for a US-native last (e.g. "UK 8.5 E" on Alden).
        (SizingScale::Us, SizingScale::Uk, true) => {
            parsed.size_num + benchmark.spec.uk_to_us_offset + benchmark.brannock_to_stamped_offset
        }
        // Caller explicitly typed US size for a UK-native last (e.g. "US 9.5 D" on C&J).
        (SizingScale::Uk, SizingScale::Us, true) => parsed.size_num,
        _ => parsed.size_num + benchmark.brannock_to_stamped_offset,
    };

    // Account for benchmark forefoot width allowance when inferring anatomical foot width.
    let bench_width_float =
        (parsed.width_index as f32) + (benchmark.spec.ball_width_delta_mm / 18.0);

    let mut confidence: f32 = if benchmark.spec.last_id == target.spec.last_id {
        0.97
    } else if benchmark.spec.maker == target.spec.maker {
        0.92
    } else {
        0.88
    };

    // Fuse optional anatomical foot scan (`foot_length_mm`: US 9.5 Brannock == 266.7 mm).
    let effective_us_brannock = if let Some(len_mm) = foot_length_mm {
        if !(210.0..=340.0).contains(&len_mm) {
            return Err(AtelierError::ValidationError {
                reason: format!("foot_length_mm ({len_mm}) outside valid adult range 210..=340mm"),
            });
        }
        let scan_us = 9.5 + (len_mm - 266.7) / BARLEYCORN_MM;
        let discrepancy = (scan_us - bench_true_us).abs();
        if discrepancy <= 0.6 {
            confidence = (confidence + 0.04).min(0.98);
        } else if discrepancy > 1.25 {
            confidence = (confidence - 0.08).max(0.65);
        }
        0.55 * scan_us + 0.45 * bench_true_us
    } else {
        bench_true_us
    };

    // Fuse optional ball girth (`ball_girth_mm`: US 9.5 D standard == 242.0 mm, +4.5mm/size, +6.35mm/width).
    let effective_width_float = if let Some(girth_mm) = ball_girth_mm {
        if !(190.0..=310.0).contains(&girth_mm) {
            return Err(AtelierError::ValidationError {
                reason: format!("ball_girth_mm ({girth_mm}) outside valid adult range 190..=310mm"),
            });
        }
        let std_girth = 242.0 + (effective_us_brannock - 9.5) * 4.5;
        let scan_width_idx = (girth_mm - std_girth) / WIDTH_STEP_GIRTH_MM;
        if (scan_width_idx - bench_width_float).abs() <= 0.75 {
            confidence = (confidence + 0.03).min(0.98);
        }
        0.60 * scan_width_idx + 0.40 * bench_width_float
    } else {
        parsed.width_index as f32
    };

    // Map canonical anatomical foot onto target last's stamped scale & half-size grid.
    let raw_target_size = effective_us_brannock - target.brannock_to_stamped_offset;
    let recommended_size_num = (raw_target_size * 2.0).round() / 2.0;

    // Compensate target width only when anatomical width + target ball tightness crosses a full width letter.
    let width_compensation = if ball_girth_mm.is_some() || parsed.width_index != 0 {
        -target.spec.ball_width_delta_mm / (WIDTH_STEP_GIRTH_MM * 1.15)
    } else {
        0.0
    };
    let recommended_width_idx = (effective_width_float + width_compensation).round() as i32;

    let scale_prefix = match target.native_scale {
        SizingScale::Us => "US",
        SizingScale::Uk => "UK",
    };
    let size_str = format_half_size(recommended_size_num);
    let width_str = width_index_to_code(recommended_width_idx, target.native_scale);
    let recommended_size_label = format!("{scale_prefix} {size_str} {width_str}");

    // Compute millimeter clearances across the 4 anatomical fit zones on the recommended size/width.
    let effective_target_us_brannock = recommended_size_num + target.brannock_to_stamped_offset;
    let length_rounding_mm = (effective_target_us_brannock - effective_us_brannock) * BARLEYCORN_MM;
    // Subtract out length offset already absorbed by sizing down on oversized lasts (Barrie/Trubalance).
    let absorbed_oversize_mm = if target.native_scale == SizingScale::Us {
        target.brannock_to_stamped_offset * BARLEYCORN_MM
    } else {
        0.0
    };
    let toe_delta_mm = round_mm(
        (target.spec.toe_box_allowance_mm - absorbed_oversize_mm - NEUTRAL_TOE_ALLOWANCE_MM)
            + length_rounding_mm,
    );
    let toe_verdict = classify_zone_delta(toe_delta_mm, -1.0, 2.4);
    let toe_note = match toe_verdict {
        FitZoneVerdict::Tight => format!(
            "{} toe profile ({toe_delta_mm:+.1}mm) tapers decisively; pair with fine dress hosiery.",
            target.spec.toe_shape
        ),
        FitZoneVerdict::TailoredIdeal => format!(
            "{} profile ({toe_delta_mm:+.1}mm) provides balanced anatomical toe clearance.",
            target.spec.toe_shape
        ),
        FitZoneVerdict::RelaxedLoose => format!(
            "{} profile ({toe_delta_mm:+.1}mm) offers generous forward extension beyond the toes.",
            target.spec.toe_shape
        ),
    };

    let width_adjustment_mm =
        ((recommended_width_idx as f32) - effective_width_float) * WIDTH_STEP_GIRTH_MM;
    let ball_delta_mm = round_mm(target.spec.ball_width_delta_mm + width_adjustment_mm);
    let ball_verdict = classify_zone_delta(ball_delta_mm, -1.1, 2.5);
    let ball_note = match ball_verdict {
        FitZoneVerdict::Tight => format!(
            "Close-waisted forepart ({ball_delta_mm:+.1}mm across metatarsal heads); expects slight cork break-in."
        ),
        FitZoneVerdict::TailoredIdeal => format!(
            "Tailored ball girth ({ball_delta_mm:+.1}mm) cradles the forefoot without lateral spill."
        ),
        FitZoneVerdict::RelaxedLoose => format!(
            "Broad forepart ({ball_delta_mm:+.1}mm) accommodates heavyweight boot socks or orthotics."
        ),
    };

    let instep_delta_mm =
        round_mm(target.spec.instep_height_delta_mm + width_adjustment_mm * 0.35);
    let instep_verdict = classify_zone_delta(instep_delta_mm, -1.0, 2.2);
    let instep_note = match instep_verdict {
        FitZoneVerdict::Tight => format!(
            "Low-cut vamp cone ({instep_delta_mm:+.1}mm); expect a ~6–8mm V-gap on Oxford facings initially."
        ),
        FitZoneVerdict::TailoredIdeal => format!(
            "Balanced instep arch cone ({instep_delta_mm:+.1}mm) allows clean facing closure."
        ),
        FitZoneVerdict::RelaxedLoose => format!(
            "High-volume vamp & apron ({instep_delta_mm:+.1}mm); tongue pad optional for low-instep feet."
        ),
    };

    let heel_delta_mm = round_mm(target.spec.heel_cup_delta_mm + width_adjustment_mm * 0.25);
    let heel_verdict = classify_zone_delta(heel_delta_mm, -1.1, 1.8);
    let heel_note = match heel_verdict {
        FitZoneVerdict::Tight => {
            format!("Firmly sculpted heel counter ({heel_delta_mm:+.1}mm) grips narrow heels tightly.")
        }
        FitZoneVerdict::TailoredIdeal => {
            format!("Contoured heel seat ({heel_delta_mm:+.1}mm) locks the calcaneus with minimal slip.")
        }
        FitZoneVerdict::RelaxedLoose => {
            format!("Relaxed heritage heel cup ({heel_delta_mm:+.1}mm); best paired with mid-weight socks.")
        }
    };

    let zones = vec![
        FitZoneAssessment {
            zone_name: "Toe Box".to_string(),
            delta_mm: toe_delta_mm,
            verdict: toe_verdict,
            note: toe_note,
        },
        FitZoneAssessment {
            zone_name: "Forefoot / Ball".to_string(),
            delta_mm: ball_delta_mm,
            verdict: ball_verdict,
            note: ball_note,
        },
        FitZoneAssessment {
            zone_name: "Instep / Vamp".to_string(),
            delta_mm: instep_delta_mm,
            verdict: instep_verdict,
            note: instep_note,
        },
        FitZoneAssessment {
            zone_name: "Heel Cup".to_string(),
            delta_mm: heel_delta_mm,
            verdict: heel_verdict,
            note: heel_note,
        },
    ];

    Ok(LastFitPrediction {
        target_last_id: target.spec.last_id.clone(),
        recommended_size_label,
        confidence_score: (confidence * 100.0).round() / 100.0,
        zones,
    })
}
