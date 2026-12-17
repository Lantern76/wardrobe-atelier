use std::time::Instant;

use atelier_core::analytics::{
    apply_care_completion, apply_wear_event, compute_wardrobe_analytics,
    effective_landed_cost_minor, format_timestamp_label, replay_items_as_of,
    simulate_watchlist_candidate,
};
use atelier_core::sizing_graph::{builtin_heritage_lasts, predict_cross_brand_last_fit};
use atelier_core::*;

fn make_test_item(
    id: &str,
    name: &str,
    brand: &str,
    category: GarmentCategory,
    status: GarmentStatus,
    season: SeasonTag,
    hex: &str,
    fabric: FabricType,
    currency: CurrencyCode,
    price_minor: i64,
    retail_minor: Option<i64>,
    shipping_minor: i64,
    duty_usd_minor: i64,
    created_at_ms: i64,
) -> ItemRecord {
    let oklch = OklchColor::from_hex(hex);
    ItemRecord {
        id: id.to_string(),
        name: name.to_string(),
        brand: brand.to_string(),
        category,
        category_label: category.display_label().to_string(),
        size_label: "M".to_string(),
        status,
        season,
        favorite: false,
        notes: String::new(),
        material: MaterialProfile {
            color_name: hex.to_string(),
            oklch_primary: oklch.clone(),
            oklch_palette: vec![oklch],
            fabric_type: fabric,
            sheen: 0.35,
            roughness: 0.60,
            fiber_composition: None,
        },
        financials: AcquisitionFinancials {
            price_minor: Some(price_minor),
            retail_price_minor: retail_minor,
            shipping_minor: Some(shipping_minor),
            duty_usd_minor: Some(duty_usd_minor),
            currency,
            computed_landed_minor: None,
        },
        shipment: ShipmentProvenance {
            order_ref: format!("ORD-{id}"),
            order_date: String::new(),
            carrier: "DHL Express".to_string(),
            tracking: String::new(),
            tracking_url: None,
        },
        care: CareStateSnapshot {
            completed_task_ids: vec![],
            last_conditioned_at_ms: None,
            cedar_rest_until_ms: None,
            wears_since_conditioning: 0,
            rain_exposures_since_conditioning: 0,
            needs_conditioning_alert: false,
            conditioning_alert_message: None,
        },
        media: vec![],
        wear_count: 0,
        last_worn_ms: None,
        last_worn_label: None,
        embedding_siglip2: None,
        created_at_ms,
        updated_at_ms: created_at_ms,
    }
}

#[test]
fn test_care_state_machine_cedar_rest_and_conditioning_lifecycle() {
    // Dec 8, 2026 12:00:00 UTC
    let t0_ms: i64 = 1_796_731_200_000;
    assert_eq!(format_timestamp_label(t0_ms), "Dec 8, 2026");

    let mut cordovan_boot = make_test_item(
        "boot-islay",
        "Islay Wingtip Boot",
        "Crockett & Jones",
        GarmentCategory::Footwear,
        GarmentStatus::Owned,
        SeasonTag::FallWinter,
        "#4A2C1D",
        FabricType::PebbleGrainCalf,
        CurrencyCode::Gbp,
        59_500,
        Some(69_500),
        3_000,
        2_500,
        t0_ms - 30 * 86_400_000,
    );

    let mut ocbd_shirt = make_test_item(
        "shirt-ocbd",
        "Mercerized Selvedge OCBD",
        "Drake's",
        GarmentCategory::Shirts,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#F4F5F7",
        FabricType::SelvedgeOxford,
        CurrencyCode::Usd,
        29_500,
        None,
        0,
        0,
        t0_ms - 30 * 86_400_000,
    );

    let mut events = Vec::new();

    // 1st wear in Rain: activates 36h Cedar-Rest window, 1 rain exposure (not yet at >= 2 threshold).
    let ev1 = apply_wear_event(
        &mut cordovan_boot,
        Some("outfit-rainy-tuesday".to_string()),
        WeatherExposure::Rain,
        t0_ms,
    );
    assert_eq!(ev1.event_kind, "WearLogged");
    assert_eq!(cordovan_boot.wear_count, 1);
    assert_eq!(cordovan_boot.last_worn_ms, Some(t0_ms));
    assert_eq!(
        cordovan_boot.last_worn_label.as_deref(),
        Some("Dec 8, 2026")
    );
    assert_eq!(
        cordovan_boot.care.cedar_rest_until_ms,
        Some(t0_ms + 36 * 3_600_000)
    );
    assert_eq!(cordovan_boot.care.wears_since_conditioning, 1);
    assert_eq!(cordovan_boot.care.rain_exposures_since_conditioning, 1);
    assert!(!cordovan_boot.care.needs_conditioning_alert);
    events.push(ev1);

    // Verify Cedar-Rest active at +12h and +35h, expired at +37h.
    let snap_12h = compute_wardrobe_analytics(
        &[cordovan_boot.clone(), ocbd_shirt.clone()],
        &events,
        t0_ms + 12 * 3_600_000,
    );
    assert_eq!(snap_12h.active_cedar_rest_items, vec!["boot-islay"]);

    let snap_37h = compute_wardrobe_analytics(
        &[cordovan_boot.clone(), ocbd_shirt.clone()],
        &events,
        t0_ms + 37 * 3_600_000,
    );
    assert!(
        snap_37h.active_cedar_rest_items.is_empty(),
        "Cedar-rest window should expire after 36 hours"
    );

    // 2nd wear in Snow after 48h rest: hits 2 precipitation exposures -> conditioning alert fires!
    let t1_ms = t0_ms + 48 * 3_600_000;
    let ev2 = apply_wear_event(&mut cordovan_boot, None, WeatherExposure::Snow, t1_ms);
    events.push(ev2);
    assert!(cordovan_boot.care.needs_conditioning_alert);
    assert_eq!(
        cordovan_boot.care.conditioning_alert_message.as_deref(),
        Some("2 wears & 2 rain days since last conditioning")
    );

    let snap_alert = compute_wardrobe_analytics(
        &[cordovan_boot.clone(), ocbd_shirt.clone()],
        &events,
        t1_ms + 1_000,
    );
    assert_eq!(snap_alert.conditioning_due_items, vec!["boot-islay"]);

    // Non-conditioning care task (brushing) records task_id without clearing conditioning alert.
    let ev_brush = apply_care_completion(&mut cordovan_boot, "horsehair_brush", false, t1_ms + 3_600_000);
    events.push(ev_brush);
    assert!(cordovan_boot.care.needs_conditioning_alert);
    assert!(cordovan_boot
        .care
        .completed_task_ids
        .contains(&"horsehair_brush".to_string()));

    // Conditioning task resets counters & clears alert.
    let t_cond = t1_ms + 7_200_000;
    let ev_cond = apply_care_completion(
        &mut cordovan_boot,
        "saphir_renovateur_condition",
        false,
        t_cond,
    );
    events.push(ev_cond);
    assert!(!cordovan_boot.care.needs_conditioning_alert);
    assert_eq!(cordovan_boot.care.conditioning_alert_message, None);
    assert_eq!(cordovan_boot.care.wears_since_conditioning, 0);
    assert_eq!(cordovan_boot.care.rain_exposures_since_conditioning, 0);
    assert_eq!(cordovan_boot.care.last_conditioned_at_ms, Some(t_cond));

    // Verify 6 dry wears also trigger conditioning on footwear, while 8 wears on a cotton shirt do NOT.
    for d in 1..=6 {
        let ev = apply_wear_event(
            &mut cordovan_boot,
            None,
            WeatherExposure::Clear,
            t_cond + d * 48 * 3_600_000,
        );
        events.push(ev);
    }
    assert!(cordovan_boot.care.needs_conditioning_alert);
    assert_eq!(
        cordovan_boot.care.conditioning_alert_message.as_deref(),
        Some("6 wears since last conditioning")
    );

    for d in 1..=8 {
        apply_wear_event(
            &mut ocbd_shirt,
            None,
            WeatherExposure::Rain,
            t0_ms + d * 86_400_000,
        );
    }
    assert_eq!(ocbd_shirt.care.cedar_rest_until_ms, None);
    assert!(!ocbd_shirt.care.needs_conditioning_alert);
}

#[test]
fn test_closet_time_scrubber_historical_replay_and_multicurrency_analytics() {
    let t1: i64 = 1_790_000_000_000; // Epoch T1
    let t2: i64 = 1_792_500_000_000; // Epoch T2 (~29 days later)
    let t3: i64 = 1_795_000_000_000; // Epoch T3 (~58 days later)

    // Item 1: Alden 990 Shell Cordovan PTB created at T1 (USD: $850 paid off $920 retail + $25 ship)
    let mut alden_ptb = make_test_item(
        "alden-990",
        "990 Color 8 Shell Cordovan PTB",
        "Alden",
        GarmentCategory::Footwear,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#4E1E24",
        FabricType::ShellCordovan,
        CurrencyCode::Usd,
        85_000,
        Some(92_000),
        2_500,
        0,
        t1,
    );

    // Item 2: Private White V.C. Twin Track created at T1 as InTransit, delivered (Owned) at T2 (GBP)
    let mut pwvc_jacket = make_test_item(
        "pwvc-twintrack",
        "Waxed Twin Track 2.0",
        "Private White V.C.",
        GarmentCategory::Outerwear,
        GarmentStatus::Owned, // Current latest status after T2 delivery
        SeasonTag::FallWinter,
        "#3E4A36",
        FabricType::WaxedCotton,
        CurrencyCode::Gbp,
        55_000,
        Some(69_000),
        3_500,
        2_540, // $25.40 USD duty -> £20.00 (2_000 pence) at 1.27 USD/GBP!
        t1,
    );

    // Item 3: Momotaro Selvedge Denim acquired at T3 (JPY: ¥36,000 + ¥3,000 shipping)
    let mut momotaro_denim = make_test_item(
        "momotaro-0405",
        "0405-SP 15.7oz Zimbabwe Selvedge",
        "Momotaro",
        GarmentCategory::Trousers,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#1D293D",
        FabricType::Denim,
        CurrencyCode::Jpy,
        36_000,
        Some(40_000),
        3_000,
        0,
        t3,
    );

    let mut events = Vec::new();
    // Log wears on Alden: 1 wear at T1+1h, 2 more wears at T2+1h, 2 more wears at T3+1h (total 5 wears)
    events.push(apply_wear_event(
        &mut alden_ptb,
        None,
        WeatherExposure::Clear,
        t1 + 3_600_000,
    ));
    events.push(apply_wear_event(
        &mut alden_ptb,
        None,
        WeatherExposure::Clear,
        t2 + 3_600_000,
    ));
    events.push(apply_wear_event(
        &mut alden_ptb,
        None,
        WeatherExposure::Rain,
        t2 + 72 * 3_600_000,
    ));
    events.push(apply_wear_event(
        &mut alden_ptb,
        None,
        WeatherExposure::Clear,
        t3 + 3_600_000,
    ));
    // Condition Alden 990 at T3 + 12h after its 4th wear (including 1 rain day), then wear once more at T3 + 72h
    events.push(apply_care_completion(
        &mut alden_ptb,
        "cordovan_deer_bone_condition",
        true,
        t3 + 12 * 3_600_000,
    ));
    events.push(apply_wear_event(
        &mut alden_ptb,
        None,
        WeatherExposure::Clear,
        t3 + 72 * 3_600_000,
    ));

    // StatusChanged event for PWVC Jacket: InTransit -> Owned at T2
    events.push(WardrobeEventRecord {
        event_id: "ev-status-pwvc".to_string(),
        item_id: Some("pwvc-twintrack".to_string()),
        outfit_id: None,
        event_kind: "StatusChanged".to_string(),
        timestamp_ms: t2,
        weather: None,
        payload_json: serde_json::json!({
            "from_status": "InTransit",
            "to_status": "Owned"
        })
        .to_string(),
    });
    // Log 2 wears on PWVC jacket at T2+5h and T3+5h
    events.push(apply_wear_event(
        &mut pwvc_jacket,
        None,
        WeatherExposure::Rain,
        t2 + 5 * 3_600_000,
    ));
    events.push(apply_wear_event(
        &mut pwvc_jacket,
        None,
        WeatherExposure::Rain,
        t3 + 5 * 3_600_000,
    ));

    // Log 1 wear on Momotaro denim at T3+2h
    events.push(apply_wear_event(
        &mut momotaro_denim,
        None,
        WeatherExposure::Clear,
        t3 + 2 * 3_600_000,
    ));

    let current_closet = vec![alden_ptb, pwvc_jacket, momotaro_denim];

    // Scrub before T1: empty closet
    let pre_t1 = replay_items_as_of(&current_closet, &events, t1 - 1);
    assert!(pre_t1.is_empty());

    // Scrub at T1 + 2h: 2 items exist (Alden Owned with 1 wear, PWVC InTransit with 0 wears; Momotaro not yet bought!)
    let snap_t1 = compute_wardrobe_analytics(&current_closet, &events, t1 + 2 * 3_600_000);
    assert_eq!(snap_t1.total_items, 2);
    assert_eq!(snap_t1.owned_count, 1);
    assert_eq!(snap_t1.in_transit_count, 1);
    assert_eq!(snap_t1.total_wears, 1);
    assert_eq!(snap_t1.cpw_leaderboard.len(), 1);
    assert_eq!(snap_t1.cpw_leaderboard[0].item_id, "alden-990");
    assert_eq!(snap_t1.cpw_leaderboard[0].landed_cost_minor, 87_500);
    assert_eq!(snap_t1.cpw_leaderboard[0].cpw_minor, Some(87_500));

    // Scrub at T2 + 96h: PWVC is now Owned (1 wear), Alden has 3 wears (CPW = 87500 / 3 = 29167), Momotaro still absent
    let snap_t2 = compute_wardrobe_analytics(&current_closet, &events, t2 + 96 * 3_600_000);
    assert_eq!(snap_t2.total_items, 2);
    assert_eq!(snap_t2.owned_count, 2);
    assert_eq!(snap_t2.in_transit_count, 0);
    assert_eq!(snap_t2.total_wears, 4);

    let gbp_total = snap_t2
        .totals_by_currency
        .iter()
        .find(|c| c.currency == CurrencyCode::Gbp)
        .expect("GBP currency bucket should exist");
    assert_eq!(gbp_total.total_price_minor, 55_000);
    // £550 + £35 shipping + £20 converted duty ($25.40 / 1.27) = £605.00 (60_500 pence)
    assert_eq!(gbp_total.total_landed_minor, 60_500);
    assert_eq!(gbp_total.total_retail_savings_minor, 14_000);

    // Scrub at T3 + 6h (BEFORE Alden conditioning at T3 + 12h): both Alden (4 wears + 1 rain) and PWVC (2 rains) are due!
    let snap_t3_pre_cond = compute_wardrobe_analytics(&current_closet, &events, t3 + 6 * 3_600_000);
    assert_eq!(
        snap_t3_pre_cond.conditioning_due_items,
        vec!["alden-990", "pwvc-twintrack"]
    );

    // Scrub at T3 + 96h (AFTER Alden conditioning at T3 + 12h): only PWVC remains due, total wears = 5 + 2 + 1 = 8!
    let snap_t3 = compute_wardrobe_analytics(&current_closet, &events, t3 + 96 * 3_600_000);
    assert_eq!(snap_t3.total_items, 3);
    assert_eq!(snap_t3.owned_count, 3);
    assert_eq!(snap_t3.total_wears, 8);
    assert_eq!(snap_t3.conditioning_due_items, vec!["pwvc-twintrack"]);
    assert_eq!(snap_t3.chromatic_hue_wheel.len(), 12);
    assert_eq!(
        snap_t3
            .chromatic_hue_wheel
            .iter()
            .map(|b| b.count)
            .sum::<u32>(),
        3
    );
    assert_eq!(snap_t3.style_constellation.len(), 3);

    let jpy_total = snap_t3
        .totals_by_currency
        .iter()
        .find(|c| c.currency == CurrencyCode::Jpy)
        .expect("JPY bucket should exist");
    assert_eq!(jpy_total.total_landed_minor, 39_000);
    assert_eq!(jpy_total.total_retail_savings_minor, 4_000);
}

#[test]
fn test_heritage_last_translation_graph_12_lasts_and_anatomical_zones() {
    let lasts = builtin_heritage_lasts();
    assert_eq!(lasts.len(), 36);

    let expected_ids = [
        "alden-barrie",
        "alden-trubalance",
        "alden-aberdeen",
        "alden-grant",
        "alden-van",
        "cj-325",
        "cj-348",
        "cj-365",
        "cj-375",
        "carmina-rain",
        "trickers-4497s",
        "eg-202",
        "eg-82",
        "jl-7000",
        "paraboot-marche",
        "viberg-2030",
    ];
    for id in expected_ids {
        assert!(
            lasts.iter().any(|l| l.last_id == id),
            "Missing builtin heritage last {id}"
        );
    }

    // Canonical translation 1: Alden Barrie "US 9 D" -> Crockett & Jones 325 "UK 8.5 E"
    let barrie_to_cj325 =
        predict_cross_brand_last_fit("alden-barrie", "US 9 D", "cj-325", None, None)
            .expect("Barrie -> C&J 325 should succeed");
    assert_eq!(barrie_to_cj325.recommended_size_label, "UK 8.5 E");
    assert!(barrie_to_cj325.confidence_score >= 0.85);
    assert_eq!(barrie_to_cj325.zones.len(), 4);
    assert_eq!(barrie_to_cj325.zones[0].zone_name, "Toe Box");
    assert_eq!(barrie_to_cj325.zones[1].zone_name, "Forefoot / Ball");
    assert_eq!(barrie_to_cj325.zones[2].zone_name, "Instep / Vamp");
    assert_eq!(barrie_to_cj325.zones[3].zone_name, "Heel Cup");

    // Canonical translation 2: Alden Barrie "US 9 D" -> Alden Aberdeen "US 9.5 D"
    let barrie_to_aberdeen =
        predict_cross_brand_last_fit("alden-barrie", "US 9 D", "alden-aberdeen", None, None)
            .expect("Barrie -> Aberdeen should succeed");
    assert_eq!(barrie_to_aberdeen.recommended_size_label, "US 9.5 D");
    assert_eq!(barrie_to_aberdeen.zones[0].verdict, FitZoneVerdict::Tight);
    assert_eq!(barrie_to_aberdeen.zones[1].verdict, FitZoneVerdict::Tight);

    // Canonical translation 3: Compact size string "9D" -> Edward Green 82 ("UK 9 E") & Viberg 2030 ("UK 8.5 E")
    let barrie_to_eg82 = predict_cross_brand_last_fit("alden-barrie", "9D", "eg-82", None, None)
        .expect("Compact '9D' should parse cleanly");
    assert_eq!(barrie_to_eg82.recommended_size_label, "UK 9 E");

    let barrie_to_viberg =
        predict_cross_brand_last_fit("alden-barrie", "9D", "viberg-2030", None, None)
            .expect("Barrie -> Viberg 2030 should succeed");
    assert_eq!(barrie_to_viberg.recommended_size_label, "UK 8.5 E");

    // Symmetric round-trip: C&J 325 "UK 8.5 E" -> Alden Trubalance "US 9 D" (relaxed forefoot)
    let cj_to_trubalance =
        predict_cross_brand_last_fit("cj-325", "UK 8.5 E", "alden-trubalance", None, None)
            .expect("C&J 325 -> Trubalance should succeed");
    assert_eq!(cj_to_trubalance.recommended_size_label, "US 9 D");
    assert_eq!(
        cj_to_trubalance.zones[1].verdict,
        FitZoneVerdict::RelaxedLoose
    );

    // Anatomical foot scan integration: wide 251mm ball girth shifts sleek Aberdeen from D up to E!
    let wide_scan_aberdeen = predict_cross_brand_last_fit(
        "alden-barrie",
        "US 9 D",
        "alden-aberdeen",
        Some(266.7),
        Some(251.0),
    )
    .expect("Foot scan prediction should succeed");
    assert_eq!(wide_scan_aberdeen.recommended_size_label, "US 9.5 E");

    // Validation error checks
    assert!(predict_cross_brand_last_fit("unknown-last", "US 9 D", "cj-325", None, None).is_err());
    assert!(predict_cross_brand_last_fit("alden-barrie", "INVALID", "cj-325", None, None).is_err());
}

#[test]
fn test_watchlist_acquisition_simulator_redundancy_harmony_and_24m_cpw() {
    let base_ts: i64 = 1_790_000_000_000;
    let mut white_ocbd = make_test_item(
        "top-white-ocbd",
        "White Royal Oxford",
        "Kamakura",
        GarmentCategory::Shirts,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#F7F7F5",
        FabricType::SelvedgeOxford,
        CurrencyCode::Usd,
        12_000,
        None,
        0,
        0,
        base_ts,
    );
    white_ocbd.wear_count = 14;

    let mut blue_chambray = make_test_item(
        "top-sky-ocbd",
        "Sky Blue University Stripe OCBD",
        "Drake's",
        GarmentCategory::Shirts,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#A7C4DC",
        FabricType::SelvedgeOxford,
        CurrencyCode::Usd,
        24_500,
        None,
        0,
        0,
        base_ts,
    );
    blue_chambray.wear_count = 10;

    let mut grey_flannel = make_test_item(
        "bot-grey-flannel",
        "Mid-Grey Fox Brothers Flannel Trousers",
        "Rota",
        GarmentCategory::Trousers,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#6E7175",
        FabricType::WoolFlannel,
        CurrencyCode::Eur,
        38_000,
        None,
        0,
        0,
        base_ts,
    );
    grey_flannel.wear_count = 12;

    let mut khaki_chino = make_test_item(
        "bot-khaki-chino",
        "British Khaki Cavalry Twill Chino",
        "Rubato",
        GarmentCategory::Trousers,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#B29A76",
        FabricType::TwillChino,
        CurrencyCode::Usd,
        31_000,
        None,
        0,
        0,
        base_ts,
    );
    khaki_chino.wear_count = 15;

    let mut dark_oak_shoe = make_test_item(
        "shoe-eg-dover",
        "Dover Dark Oak Antique",
        "Edward Green",
        GarmentCategory::Footwear,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#4B2E1E",
        FabricType::BoxCalf,
        CurrencyCode::Gbp,
        115_000,
        None,
        0,
        0,
        base_ts,
    );
    dark_oak_shoe.wear_count = 18;

    let mut owned_navy_blazer = make_test_item(
        "tailor-navy-hopsack",
        "Navy Hopsack Single-Breasted Blazer",
        "Ring Jacket",
        GarmentCategory::Tailoring,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#1B263B",
        FabricType::WorstedWool,
        CurrencyCode::Usd,
        125_000,
        None,
        0,
        0,
        base_ts,
    );
    owned_navy_blazer.wear_count = 9;
    owned_navy_blazer.embedding_siglip2 = Some(vec![0.82, 0.41, -0.15, 0.36]);

    // Watchlist Candidate 1: Near-duplicate Navy Worsted Blazer (with matching Tier-1 vector)
    let mut dup_navy_blazer = make_test_item(
        "watch-dup-navy",
        "Midnight Mock-Leno Navy Jacket",
        "Armoury",
        GarmentCategory::Tailoring,
        GarmentStatus::Watchlist,
        SeasonTag::AllSeason,
        "#1D283E",
        FabricType::WorstedWool,
        CurrencyCode::Usd,
        145_000,
        None,
        2_500,
        0,
        base_ts + 86_400_000,
    );
    dup_navy_blazer.embedding_siglip2 = Some(vec![0.81, 0.42, -0.14, 0.37]);

    // Watchlist Candidate 2: Olive Waxed Cotton Field Jacket (0 Outerwear owned -> low redundancy, high utility!)
    let gap_olive_jacket = make_test_item(
        "watch-olive-wax",
        "Olive Waxed Beaufort Field Jacket",
        "Barbour",
        GarmentCategory::Outerwear,
        GarmentStatus::Watchlist,
        SeasonTag::AllSeason,
        "#485239",
        FabricType::WaxedCotton,
        CurrencyCode::Gbp,
        32_000,
        Some(39_500),
        2_000,
        0,
        base_ts + 86_400_000,
    );

    let items = vec![
        white_ocbd,
        blue_chambray,
        grey_flannel,
        khaki_chino,
        dark_oak_shoe,
        owned_navy_blazer,
        dup_navy_blazer,
        gap_olive_jacket,
    ];

    let dup_report = simulate_watchlist_candidate(&items, &[], "watch-dup-navy")
        .expect("Duplicate blazer simulation should succeed");
    assert!(
        dup_report.visual_redundancy_pct >= 80.0,
        "Expected high redundancy on near-duplicate navy blazer, got {}",
        dup_report.visual_redundancy_pct
    );
    assert_eq!(
        dup_report.closest_existing_item_ids.first().map(String::as_str),
        Some("tailor-navy-hopsack")
    );
    assert_eq!(dup_report.cpw_curve_24m.len(), 24);

    let gap_report = simulate_watchlist_candidate(&items, &[], "watch-olive-wax")
        .expect("Gap-filler field jacket simulation should succeed");
    assert!(
        gap_report.visual_redundancy_pct <= 35.0,
        "Expected low redundancy on olive waxed field jacket, got {}",
        gap_report.visual_redundancy_pct
    );
    assert!(
        gap_report.unlocked_outfit_count >= 4,
        "Olive waxed jacket should harmonize with white/sky OCBDs x grey/khaki trousers x dark oak shoes"
    );
    assert!(gap_report.projected_monthly_wears > 0.0);
    assert_eq!(gap_report.cpw_curve_24m.len(), 24);
    assert_eq!(gap_report.cpw_curve_24m[0].month_offset, 1);
    assert_eq!(gap_report.cpw_curve_24m[23].month_offset, 24);
    for pair in gap_report.cpw_curve_24m.windows(2) {
        assert!(
            pair[1].projected_cpw_minor <= pair[0].projected_cpw_minor,
            "24-month CPW projection curve must decrease monotonically"
        );
    }
    assert!(!gap_report.recommendation_summary.is_empty());
}

#[test]
fn test_1000_item_stress_and_latency_benchmarks() {
    let now_ms: i64 = 1_796_731_200_000;
    let categories = [
        GarmentCategory::Shirts,
        GarmentCategory::Trousers,
        GarmentCategory::Footwear,
        GarmentCategory::Outerwear,
        GarmentCategory::Knitwear,
        GarmentCategory::Tailoring,
        GarmentCategory::Accessories,
        GarmentCategory::Other,
    ];
    let currencies = [
        CurrencyCode::Usd,
        CurrencyCode::Gbp,
        CurrencyCode::Eur,
        CurrencyCode::Jpy,
        CurrencyCode::Cad,
        CurrencyCode::Chf,
        CurrencyCode::Aud,
    ];
    let fabrics = [
        FabricType::SelvedgeOxford,
        FabricType::WoolFlannel,
        FabricType::ShellCordovan,
        FabricType::WaxedCotton,
        FabricType::CashmereKnit,
        FabricType::WorstedWool,
        FabricType::BoxCalf,
        FabricType::TwillChino,
    ];
    let palette_hexes = [
        "#1E3A5F", "#4A2C1D", "#F5F5F0", "#6B7280", "#3F4E3A", "#8C3B32", "#B59B75", "#23272F",
        "#A3B8CC", "#5C4033", "#D8CFC2", "#2C3E50",
    ];

    let mut items = Vec::with_capacity(1_000);
    let mut events = Vec::with_capacity(2_000);

    for i in 0..1_000usize {
        let cat = categories[i % categories.len()];
        let status = match i % 20 {
            0 => GarmentStatus::Watchlist,
            1 => GarmentStatus::InTransit,
            _ => GarmentStatus::Owned,
        };
        let season = match i % 4 {
            0 => SeasonTag::AllSeason,
            1 => SeasonTag::FallWinter,
            2 => SeasonTag::SpringSummer,
            _ => SeasonTag::Resort,
        };
        let currency = currencies[i % currencies.len()];
        let price_minor = if currency == CurrencyCode::Jpy {
            35_000 + ((i as i64 % 25) * 2_000)
        } else {
            25_000 + ((i as i64 % 30) * 1_500)
        };
        let created_ms = now_ms - ((1_000 - i) as i64) * 43_200_000;
        let mut item = make_test_item(
            &format!("item-{i:04}"),
            &format!("Archive Piece #{i:04}"),
            "Atelier Bespoke",
            cat,
            status,
            season,
            palette_hexes[i % palette_hexes.len()],
            fabrics[i % fabrics.len()],
            currency,
            price_minor,
            Some(price_minor + 6_000),
            1_200,
            800,
            created_ms,
        );

        // Populate 768-D SigLIP-2 Tier-1 vectors on half the vault and leave half Tier-0 to test hybrid manifold!
        if i % 2 == 0 {
            let base_phase = (i % 16) as f32 * 0.3927;
            let vec768: Vec<f32> = (0..768)
                .map(|d| ((d as f32 * 0.05) + base_phase).sin() * 0.05)
                .collect();
            item.embedding_siglip2 = Some(vec768);
        }

        if status == GarmentStatus::Owned {
            let wear_runs = (i % 3) + 1;
            for w in 0..wear_runs {
                let ts = created_ms + ((w + 1) as i64) * 3_600_000;
                let weather = if (i + w) % 7 == 0 {
                    WeatherExposure::Rain
                } else {
                    WeatherExposure::Clear
                };
                events.push(apply_wear_event(&mut item, None, weather, ts.min(now_ms)));
            }
        }

        items.push(item);
    }

    assert_eq!(items.len(), 1_000);
    assert!(effective_landed_cost_minor(&items[0].financials) > 0);

    // 1. Benchmark 1,000-item analytics snapshot (Time Scrubber + Multi-currency + Hue Wheel + 768-D Constellation)
    let start_analytics = Instant::now();
    let snapshot = compute_wardrobe_analytics(&items, &events, now_ms);
    let analytics_elapsed = start_analytics.elapsed();
    let analytics_ms = analytics_elapsed.as_secs_f64() * 1_000.0;
    println!(
        "[BENCHMARK] 1,000-item cold analytics + 768-D constellation + event replay: {:.3} ms",
        analytics_ms
    );

    assert_eq!(snapshot.total_items, 1_000);
    assert_eq!(snapshot.owned_count, 900);
    assert_eq!(snapshot.in_transit_count, 50);
    assert_eq!(snapshot.watchlist_count, 50);
    assert_eq!(snapshot.cpw_leaderboard.len(), 900);
    assert_eq!(snapshot.chromatic_hue_wheel.len(), 12);
    assert_eq!(
        snapshot
            .chromatic_hue_wheel
            .iter()
            .map(|b| b.count)
            .sum::<u32>(),
        1_000
    );
    assert_eq!(snapshot.style_constellation.len(), 1_000);
    for pt in &snapshot.style_constellation {
        assert!(
            pt.x.is_finite() && (-1.0..=1.0).contains(&pt.x),
            "Invalid constellation x={}",
            pt.x
        );
        assert!(
            pt.y.is_finite() && (-1.0..=1.0).contains(&pt.y),
            "Invalid constellation y={}",
            pt.y
        );
    }
    let analytics_budget_ms = if cfg!(debug_assertions) { 150.0 } else { 50.0 };
    assert!(
        analytics_ms < analytics_budget_ms,
        "1,000-item analytics snapshot took {analytics_ms:.3}ms, exceeding {analytics_budget_ms:.1}ms budget!"
    );

    // 2. Benchmark wear-log append latency (< 1ms target)
    let mut target_shoe = items[2].clone();
    let start_wear = Instant::now();
    let wear_ev = apply_wear_event(
        &mut target_shoe,
        Some("outfit-bench".to_string()),
        WeatherExposure::Rain,
        now_ms + 5_000,
    );
    let wear_elapsed = start_wear.elapsed();
    let wear_ms = wear_elapsed.as_secs_f64() * 1_000.0;
    println!(
        "[BENCHMARK] Single wear-log mutation & event emission: {:.4} ms",
        wear_ms
    );
    assert_eq!(wear_ev.event_kind, "WearLogged");
    assert!(
        wear_ms < 1.0,
        "Wear-log operation took {wear_ms:.4}ms, exceeding 1ms budget!"
    );

    // 3. Exercise UniFFI AtelierVaultEngine facade on a temporary directory
    let tmp = tempfile::tempdir().expect("tempdir should create");
    let vault_path = tmp.path().to_string_lossy().into_owned();
    let engine = AtelierVaultEngine::open(vault_path).expect("AtelierVaultEngine::open should succeed");
    assert_eq!(engine.list_heritage_lasts().len(), 36);
    let fit = engine
        .predict_last_fit(
            "alden-barrie".to_string(),
            "US 9 D".to_string(),
            "cj-325".to_string(),
            None,
            None,
        )
        .expect("Engine predict_last_fit should succeed");
    assert_eq!(fit.recommended_size_label, "UK 8.5 E");
    let empty_snap = engine
        .compute_analytics(Some(now_ms))
        .expect("Engine compute_analytics should succeed");
    assert_eq!(empty_snap.chromatic_hue_wheel.len(), 12);
}

#[test]
fn test_atelier_vault_engine_end_to_end_persistence_scrubber_and_simulator() {
    let tmp = tempfile::tempdir().expect("tempdir should create");
    let vault_path = tmp.path().to_string_lossy().into_owned();

    let t1: i64 = 1_790_000_000_000;
    let t2: i64 = 1_792_000_000_000;
    let t3: i64 = 1_794_000_000_000;

    {
        let engine = AtelierVaultEngine::open(vault_path.clone())
            .expect("AtelierVaultEngine::open should succeed");

        let boot = make_test_item(
            "vault-cj-coniston",
            "Coniston Tan Scotch Grain",
            "Crockett & Jones",
            GarmentCategory::Footwear,
            GarmentStatus::Owned,
            SeasonTag::FallWinter,
            "#6F4228",
            FabricType::PebbleGrainCalf,
            CurrencyCode::Gbp,
            56_000,
            Some(65_000),
            2_500,
            1_270,
            t1,
        );
        let shirt = make_test_item(
            "vault-ocbd",
            "White Everyday OCBD",
            "Drake's",
            GarmentCategory::Shirts,
            GarmentStatus::Owned,
            SeasonTag::AllSeason,
            "#F6F6F2",
            FabricType::SelvedgeOxford,
            CurrencyCode::Usd,
            24_500,
            None,
            0,
            0,
            t1,
        );
        let trouser = make_test_item(
            "vault-flannel",
            "Charcoal Worsted Flannel",
            "Rota",
            GarmentCategory::Trousers,
            GarmentStatus::Owned,
            SeasonTag::AllSeason,
            "#3B3E42",
            FabricType::WoolFlannel,
            CurrencyCode::Eur,
            39_000,
            None,
            0,
            0,
            t1,
        );
        let candidate = make_test_item(
            "vault-watch-coat",
            "Navy Cashmere Raglan Balmacaan",
            "Cohérence",
            GarmentCategory::Outerwear,
            GarmentStatus::Watchlist,
            SeasonTag::FallWinter,
            "#1B263B",
            FabricType::WorstedWool,
            CurrencyCode::Usd,
            195_000,
            None,
            0,
            0,
            t2,
        );

        engine.upsert_item(boot).expect("upsert boot");
        engine.upsert_item(shirt).expect("upsert shirt");
        engine.upsert_item(trouser).expect("upsert trouser");
        engine.upsert_item(candidate).expect("upsert candidate");

        let after_w1 = engine
            .log_wear(
                "vault-cj-coniston".to_string(),
                None,
                Some(WeatherExposure::Rain),
                t1 + 3_600_000,
            )
            .expect("log_wear 1");
        assert_eq!(after_w1.wear_count, 1);
        assert_eq!(
            after_w1.care.cedar_rest_until_ms,
            Some(t1 + 3_600_000 + 36 * 3_600_000)
        );

        let after_w2 = engine
            .log_wear(
                "vault-cj-coniston".to_string(),
                None,
                Some(WeatherExposure::Rain),
                t2 + 3_600_000,
            )
            .expect("log_wear 2");
        assert_eq!(after_w2.wear_count, 2);
        assert!(after_w2.care.needs_conditioning_alert);

        let after_care = engine
            .complete_care_task(
                "vault-cj-coniston".to_string(),
                "saphir_condition_wax".to_string(),
                true,
                t3,
            )
            .expect("complete_care_task");
        assert!(!after_care.care.needs_conditioning_alert);

        // Scrub backward across T1, T2, T3 via AtelierVaultEngine::scrub_closet_at!
        let scrubbed_t1 = engine
            .scrub_closet_at(t1 + 7_200_000)
            .expect("scrub at T1+2h");
        assert_eq!(scrubbed_t1.len(), 3, "Watchlist coat not yet created at T1");
        let boot_t1 = scrubbed_t1
            .iter()
            .find(|i| i.id == "vault-cj-coniston")
            .unwrap();
        assert_eq!(boot_t1.wear_count, 1);
        assert!(!boot_t1.care.needs_conditioning_alert);

        let scrubbed_t2 = engine
            .scrub_closet_at(t2 + 7_200_000)
            .expect("scrub at T2+2h");
        assert_eq!(scrubbed_t2.len(), 4);
        let boot_t2 = scrubbed_t2
            .iter()
            .find(|i| i.id == "vault-cj-coniston")
            .unwrap();
        assert_eq!(boot_t2.wear_count, 2);
        assert!(
            boot_t2.care.needs_conditioning_alert,
            "At T2+2h (before T3 conditioning), boot should show conditioning due"
        );

        let sim = engine
            .simulate_watchlist_acquisition("vault-watch-coat".to_string())
            .expect("simulate watchlist via engine");
        assert_eq!(sim.cpw_curve_24m.len(), 24);
        assert!(sim.unlocked_outfit_count >= 1);
    }

    // Cold reopen verification
    let reopen_start = Instant::now();
    let reopened =
        AtelierVaultEngine::open(vault_path).expect("Cold reopen of AtelierVaultEngine should succeed");
    let snap = reopened
        .compute_analytics(Some(t3 + 3_600_000))
        .expect("compute_analytics after cold reopen");
    let reopen_ms = reopen_start.elapsed().as_secs_f64() * 1_000.0;
    println!(
        "[BENCHMARK] Cold LanceDB reopen + full analytics snapshot: {:.3} ms",
        reopen_ms
    );
    assert_eq!(snap.total_items, 4);
    assert_eq!(snap.owned_count, 3);
    assert_eq!(snap.watchlist_count, 1);
    assert_eq!(snap.total_wears, 2);
    assert!(snap.conditioning_due_items.is_empty());
}

#[test]
fn test_v3_spatial_dossier_gazetteer_route_and_tailor_work_order() {
    let dir = tempfile::tempdir().expect("tempdir");
    let vault_path = dir.path().join("v3_vault");
    let engine =
        AtelierVaultEngine::open(vault_path.to_string_lossy().to_string()).expect("open v3 vault");

    // Seeded directory should contain heritage houses & mills
    let makers = engine.list_makers().expect("list_makers");
    let mills = engine.list_material_mills().expect("list_material_mills");
    assert!(makers.len() >= 9, "Expected seeded heritage makers");
    assert!(mills.len() >= 6, "Expected seeded material mills");

    let northampton_hits = engine.lookup_workshop_gazetteer("Crockett".to_string());
    assert!(!northampton_hits.is_empty());
    assert!(northampton_hits[0].city.contains("Northampton"));

    // Insert a Commissioned bespoke/MTO boot
    let boot = make_test_item(
        "v3-cj-islay",
        "Islay Scotch Grain Brogue Boot",
        "Crockett & Jones",
        GarmentCategory::Footwear,
        GarmentStatus::Commissioned,
        SeasonTag::FallWinter,
        "#5C3822",
        FabricType::PebbleGrainCalf,
        CurrencyCode::Gbp,
        56_500,
        Some(64_000),
        3_000,
        0,
        1_760_000_000_000,
    );
    engine.upsert_item(boot).expect("upsert commissioned boot");

    // Attach spatial dossier with blueprint margin pins & vernier measurements
    let dossier = ItemSpatialDossier {
        item_id: "v3-cj-islay".to_string(),
        maker_id: Some("maker-crockett-jones".to_string()),
        mill_id: Some("mill-annonay".to_string()),
        measurements: Some(GarmentMeasurements {
            chest_mm: None,
            shoulder_mm: None,
            sleeve_mm: None,
            length_mm: None,
            waist_mm: None,
            rise_mm: None,
            thigh_mm: None,
            inseam_mm: None,
            hem_mm: None,
            foot_length_mm: Some(279.0),
            ball_girth_mm: Some(249.0),
            instep_girth_mm: Some(254.0),
            heel_width_mm: Some(67.0),
            reference_last_id: Some("cj-365".to_string()),
        }),
        detail_pins: vec![
            SpatialDetailPin {
                id: "pin-welt".to_string(),
                u: 0.34,
                v: 0.78,
                z: 0.04,
                margin_side: DetailPinMarginSide::Left,
                kind: DetailPinKind::Craft,
                title: "360° Goodyear Storm Welt".to_string(),
                note: "Barbour linen thread · 7 SPI".to_string(),
                alteration_cost_minor: None,
                macro_asset_hash: None,
            },
            SpatialDetailPin {
                id: "pin-tip".to_string(),
                u: 0.72,
                v: 0.84,
                z: 0.05,
                margin_side: DetailPinMarginSide::Right,
                kind: DetailPinKind::Alteration,
                title: "Install Flush Brass Toe Plates".to_string(),
                note: "Lulu flushed triumph toe taps prior to maiden wear".to_string(),
                alteration_cost_minor: Some(4500),
                macro_asset_hash: None,
            },
        ],
        waypoints: Vec::new(),
        commission_stage: Some("Hand-lasting & storm welt stitching".to_string()),
        target_dispatch_label: Some("EST. JAN 2027".to_string()),
        updated_at_ms: 1_760_000_050_000,
    };
    engine
        .upsert_item_dossier(dossier)
        .expect("upsert_item_dossier");

    let fetched = engine
        .get_item_dossier("v3-cj-islay".to_string())
        .expect("get_item_dossier")
        .expect("dossier exists");
    assert_eq!(fetched.detail_pins.len(), 2);

    // Resolve supply-chain route (Annonay -> Northampton -> New Orleans)
    let supply_route = engine
        .resolve_item_route(
            "v3-cj-islay".to_string(),
            "New Orleans, LA".to_string(),
            29.9511,
            -90.0715,
            true,
        )
        .expect("resolve supply chain route");
    assert_eq!(supply_route.len(), 3);
    assert_eq!(supply_route[0].hub_code.as_deref(), Some("MILL"));
    assert_eq!(supply_route[1].hub_code.as_deref(), Some("MAKER"));
    assert_eq!(supply_route[2].hub_code.as_deref(), Some("VAULT"));

    // Custom last persistence & merge into list_heritage_lasts
    let custom_last = LastGeometrySpec {
        last_id: "gaziano-deco".to_string(),
        maker: "Gaziano & Girling".to_string(),
        last_name: "Deco".to_string(),
        toe_shape: "Chiseled".to_string(),
        toe_box_allowance_mm: 16.5,
        ball_width_delta_mm: -2.0,
        instep_height_delta_mm: -0.8,
        heel_cup_delta_mm: -1.0,
        uk_to_us_offset: 0.5,
    };
    engine
        .upsert_custom_heritage_last(custom_last)
        .expect("upsert custom last");
    assert_eq!(engine.list_heritage_lasts().len(), 37);

    // Export 1-page Typst Tailor / Cobbler Work-Order Ticket PDF
    let pdf_out = dir.path().join("islay_work_order.pdf");
    let export_res = engine
        .export_tailor_work_order(
            "v3-cj-islay".to_string(),
            pdf_out.to_string_lossy().to_string(),
            "Private Archive".to_string(),
        )
        .expect("export_tailor_work_order");
    assert!(pdf_out.is_file());
    assert_eq!(export_res.pdf_blake3_hash.len(), 64);
    assert_eq!(export_res.pin_count, 2);
}

#[test]
fn test_engine_v2_backup_roundtrip_and_in_transit_outfit_wear_guard() {
    let tmp = tempfile::tempdir().expect("tempdir");
    let vault_a = tmp.path().join("engine_a").to_string_lossy().into_owned();
    let vault_b = tmp.path().join("engine_b").to_string_lossy().into_owned();
    let t0: i64 = 1_796_731_200_000;

    let engine_a = AtelierVaultEngine::open(vault_a).expect("open engine A");

    let owned_shoe = make_test_item(
        "owned-alden-975",
        "975 Color 8 Longwing",
        "Alden",
        GarmentCategory::Footwear,
        GarmentStatus::Owned,
        SeasonTag::AllSeason,
        "#4E1E24",
        FabricType::ShellCordovan,
        CurrencyCode::Usd,
        89_500,
        Some(94_000),
        0,
        0,
        t0,
    );
    let incoming_trouser = make_test_item(
        "transit-rota-flannel",
        "Mid-Grey Flannel Trousers",
        "Rota",
        GarmentCategory::Trousers,
        GarmentStatus::InTransit,
        SeasonTag::FallWinter,
        "#6B7280",
        FabricType::WoolFlannel,
        CurrencyCode::Eur,
        41_000,
        None,
        2_500,
        1_800,
        t0,
    );
    let watchlist_coat = make_test_item(
        "watch-drakes-raglan",
        "Donegal Tweed Raglan Coat",
        "Drake's",
        GarmentCategory::Outerwear,
        GarmentStatus::Watchlist,
        SeasonTag::FallWinter,
        "#3F4E3A",
        FabricType::WoolFlannel,
        CurrencyCode::Gbp,
        165_000,
        None,
        0,
        0,
        t0,
    );

    engine_a.upsert_item(owned_shoe).unwrap();
    engine_a.upsert_item(incoming_trouser).unwrap();
    engine_a.upsert_item(watchlist_coat).unwrap();

    let mixed_outfit = SpatialOutfit {
        id: "mixed-prearrival-outfit".to_string(),
        name: "Pre-Arrival Winter Pairing".to_string(),
        layers: vec![
            SpatialCanvasLayer {
                item_id: "owned-alden-975".to_string(),
                z_index: 0,
                x: 0.5,
                y: 0.8,
                scale: 1.0,
                rotation_deg: 0.0,
                relit_asset_hash: None,
            },
            SpatialCanvasLayer {
                item_id: "transit-rota-flannel".to_string(),
                z_index: 1,
                x: 0.5,
                y: 0.5,
                scale: 1.0,
                rotation_deg: 0.0,
                relit_asset_hash: None,
            },
            SpatialCanvasLayer {
                item_id: "watch-drakes-raglan".to_string(),
                z_index: 2,
                x: 0.5,
                y: 0.2,
                scale: 1.0,
                rotation_deg: 0.0,
                relit_asset_hash: None,
            },
        ],
        created_at_ms: t0,
        updated_at_ms: t0,
    };
    engine_a.upsert_outfit(mixed_outfit).unwrap();

    // Logging wear on a mixed outfit must ONLY increment Owned items — never In Transit or Watchlist!
    let updated = engine_a
        .log_outfit_wear(
            "mixed-prearrival-outfit".to_string(),
            Some(WeatherExposure::Clear),
            t0 + 60_000,
        )
        .expect("log_outfit_wear");
    assert_eq!(updated.len(), 1);
    assert_eq!(updated[0].id, "owned-alden-975");
    assert_eq!(updated[0].wear_count, 1);
    assert_eq!(
        engine_a
            .get_item("transit-rota-flannel".to_string())
            .unwrap()
            .wear_count,
        0,
        "In Transit parcels must not accrue wears before delivery"
    );
    assert_eq!(
        engine_a
            .get_item("watch-drakes-raglan".to_string())
            .unwrap()
            .wear_count,
        0,
        "Watchlist items must not accrue wears"
    );

    // Export .atelier backup via UniFFI facade & import into clean engine B
    let archive_path = tmp
        .path()
        .join("roundtrip.atelier")
        .to_string_lossy()
        .into_owned();
    engine_a
        .export_vault_json_backup(archive_path.clone())
        .expect("export .atelier");
    let raw_archive = std::fs::read_to_string(&archive_path).unwrap();

    let engine_b = AtelierVaultEngine::open(vault_b).expect("open engine B");
    let report = engine_b
        .import_v1_json_string(raw_archive)
        .expect("import v2 .atelier via import_v1_json_string");
    assert!(report.migrated);
    assert_eq!(report.items_migrated, 3);
    assert_eq!(report.outfits_migrated, 1);

    let shoe_b = engine_b.get_item("owned-alden-975".to_string()).unwrap();
    assert_eq!(shoe_b.wear_count, 1);
    assert_eq!(shoe_b.financials.price_minor, Some(89_500));
    let trouser_b = engine_b
        .get_item("transit-rota-flannel".to_string())
        .unwrap();
    assert_eq!(trouser_b.status, GarmentStatus::InTransit);
    assert_eq!(trouser_b.financials.currency, CurrencyCode::Eur);
    assert_eq!(trouser_b.financials.shipping_minor, Some(2_500));
    assert_eq!(trouser_b.financials.duty_usd_minor, Some(1_800));
    assert_eq!(engine_b.list_outfits().unwrap()[0].layers.len(), 3);
}


