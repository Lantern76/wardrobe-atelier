use serde::{Deserialize, Serialize};

/// Canonical error surface exported across the UniFFI Swift boundary.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum AtelierError {
    #[error("Vault storage error: {reason}")]
    VaultError { reason: String },
    #[error("Migration error: {reason}")]
    MigrationError { reason: String },
    #[error("Media processing error: {reason}")]
    MediaError { reason: String },
    #[error("Item not found: {item_id}")]
    NotFound { item_id: String },
    #[error("Validation error: {reason}")]
    ValidationError { reason: String },
    #[error("Sync error: {reason}")]
    SyncError { reason: String },
    #[error("Provenance / signature error: {reason}")]
    ProvenanceError { reason: String },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum GarmentCategory {
    Shirts,
    Trousers,
    Footwear,
    Outerwear,
    Knitwear,
    Tailoring,
    Accessories,
    Other,
}

impl GarmentCategory {
    pub fn from_v1_label(label: &str) -> Self {
        match label.trim().to_ascii_lowercase().as_str() {
            "shirts" | "shirt" | "dress shirts" => Self::Shirts,
            "trousers" | "pants" | "chinos" | "denim" => Self::Trousers,
            "footwear" | "shoes" | "boots" => Self::Footwear,
            "outerwear" | "coats" | "jackets" => Self::Outerwear,
            "knitwear" | "sweaters" | "knits" => Self::Knitwear,
            "tailoring" | "suits" | "blazers" | "sportcoats" => Self::Tailoring,
            "accessories" | "leather goods" | "ties" | "belts" => Self::Accessories,
            _ => Self::Other,
        }
    }

    pub fn display_label(&self) -> &'static str {
        match self {
            Self::Shirts => "Shirts",
            Self::Trousers => "Trousers",
            Self::Footwear => "Footwear",
            Self::Outerwear => "Outerwear",
            Self::Knitwear => "Knitwear",
            Self::Tailoring => "Tailoring",
            Self::Accessories => "Accessories",
            Self::Other => "Other",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum GarmentStatus {
    Owned,
    Commissioned,
    InTransit,
    Watchlist,
    Archived,
}

impl GarmentStatus {
    pub fn from_v1_label(label: &str) -> Self {
        match label.trim().to_ascii_lowercase().as_str() {
            "commissioned" | "mto" | "bespoke" | "in production" | "made to order" => {
                Self::Commissioned
            }
            "in transit" | "intransit" | "shipping" => Self::InTransit,
            "watchlist" | "wishlist" => Self::Watchlist,
            "archived" | "retired" | "sold" => Self::Archived,
            _ => Self::Owned,
        }
    }

    pub fn display_label(&self) -> &'static str {
        match self {
            Self::Owned => "Owned",
            Self::Commissioned => "Commissioned",
            Self::InTransit => "In Transit",
            Self::Watchlist => "Watchlist",
            Self::Archived => "Archived",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum SeasonTag {
    AllSeason,
    SpringSummer,
    FallWinter,
    Resort,
}

impl SeasonTag {
    pub fn from_v1_label(label: &str) -> Self {
        let lower = label.trim().to_ascii_lowercase();
        if lower.contains("fall") || lower.contains("autumn") || lower.contains("winter") {
            Self::FallWinter
        } else if lower.contains("spring") || lower.contains("summer") {
            Self::SpringSummer
        } else if lower.contains("resort") {
            Self::Resort
        } else {
            Self::AllSeason
        }
    }

    pub fn display_label(&self) -> &'static str {
        match self {
            Self::AllSeason => "All-Season",
            Self::SpringSummer => "Spring / Summer",
            Self::FallWinter => "Fall / Winter",
            Self::Resort => "Resort",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum CurrencyCode {
    Usd,
    Gbp,
    Eur,
    Jpy,
    Cad,
    Chf,
    Aud,
}

impl CurrencyCode {
    pub fn from_iso(iso: &str) -> Self {
        match iso.trim().to_ascii_uppercase().as_str() {
            "GBP" => Self::Gbp,
            "EUR" => Self::Eur,
            "JPY" => Self::Jpy,
            "CAD" => Self::Cad,
            "CHF" => Self::Chf,
            "AUD" => Self::Aud,
            _ => Self::Usd,
        }
    }

    pub fn iso_str(&self) -> &'static str {
        match self {
            Self::Usd => "USD",
            Self::Gbp => "GBP",
            Self::Eur => "EUR",
            Self::Jpy => "JPY",
            Self::Cad => "CAD",
            Self::Chf => "CHF",
            Self::Aud => "AUD",
        }
    }

    pub fn minor_unit_scale(&self) -> f64 {
        match self {
            Self::Jpy => 1.0,
            _ => 100.0,
        }
    }

    pub fn approx_usd_rate(&self) -> f64 {
        match self {
            Self::Usd => 1.0,
            Self::Gbp => 1.27,
            Self::Eur => 1.08,
            Self::Jpy => 0.0067,
            Self::Cad => 0.73,
            Self::Chf => 1.13,
            Self::Aud => 0.65,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum FabricType {
    PebbleGrainCalf,
    BoxCalf,
    Suede,
    ShellCordovan,
    WaxedCotton,
    WorstedWool,
    WoolFlannel,
    SelvedgeOxford,
    TwillChino,
    Linen,
    Silk,
    CashmereKnit,
    Denim,
    Custom,
}

impl FabricType {
    /// Infers fabric family and default PBR sheen/roughness from garment name, color, notes, and category.
    pub fn infer_from_text(text: &str, category: GarmentCategory) -> (Self, f32, f32) {
        let lower = text.to_ascii_lowercase();
        if lower.contains("cordovan") || lower.contains("shell") {
            (Self::ShellCordovan, 0.86, 0.18)
        } else if lower.contains("pebble") || lower.contains("grain") || lower.contains("zug") {
            (Self::PebbleGrainCalf, 0.58, 0.44)
        } else if lower.contains("suede") || lower.contains("nubuck") || lower.contains("roughout") {
            (Self::Suede, 0.14, 0.88)
        } else if lower.contains("calf") || lower.contains("oxford shoe") || category == GarmentCategory::Footwear {
            (Self::BoxCalf, 0.72, 0.26)
        } else if lower.contains("waxed") || lower.contains("barbour") || lower.contains("field jacket") {
            (Self::WaxedCotton, 0.46, 0.52)
        } else if lower.contains("flannel") {
            (Self::WoolFlannel, 0.18, 0.82)
        } else if lower.contains("worsted") || lower.contains("fresco") || lower.contains("tropical wool") {
            (Self::WorstedWool, 0.36, 0.54)
        } else if lower.contains("oxford") || lower.contains("ocbd") || lower.contains("poplin") {
            (Self::SelvedgeOxford, 0.24, 0.68)
        } else if lower.contains("silk") || lower.contains("grenadine") {
            (Self::Silk, 0.74, 0.24)
        } else if lower.contains("linen") {
            (Self::Linen, 0.20, 0.76)
        } else if lower.contains("cashmere") || lower.contains("merino") || lower.contains("shetland") || category == GarmentCategory::Knitwear {
            (Self::CashmereKnit, 0.16, 0.84)
        } else if lower.contains("denim") || lower.contains("jeans") {
            (Self::Denim, 0.22, 0.74)
        } else if lower.contains("twill") || lower.contains("chino") || lower.contains("gabardine") {
            (Self::TwillChino, 0.30, 0.62)
        } else {
            (Self::Custom, 0.28, 0.65)
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum MediaRole {
    Primary,
    Cutout,
    Patina,
    Receipt,
    Turntable3D,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum WeatherExposure {
    Clear,
    Rain,
    Snow,
    Humid,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum FitZoneVerdict {
    Tight,
    TailoredIdeal,
    RelaxedLoose,
}

/// Perceptually uniform OKLCH color coordinate (`l` in 0..=1, `c` in 0..=0.4, `h` in 0..360 deg).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct OklchColor {
    pub l: f32,
    pub c: f32,
    pub h: f32,
    pub fallback_hex: String,
}

impl OklchColor {
    pub fn from_hex(hex: &str) -> Self {
        let trimmed = hex.trim().trim_start_matches('#');
        let (r8, g8, b8) = if trimmed.len() == 6 {
            let r = u8::from_str_radix(&trimmed[0..2], 16).unwrap_or(44);
            let g = u8::from_str_radix(&trimmed[2..4], 16).unwrap_or(62);
            let b = u8::from_str_radix(&trimmed[4..6], 16).unwrap_or(80);
            (r, g, b)
        } else {
            (44, 62, 80)
        };
        Self::from_srgb8(r8, g8, b8)
    }

    pub fn from_srgb8(r8: u8, g8: u8, b8: u8) -> Self {
        fn srgb_to_linear(v: u8) -> f32 {
            let x = (v as f32) / 255.0;
            if x <= 0.04045 {
                x / 12.92
            } else {
                ((x + 0.055) / 1.055).powf(2.4)
            }
        }
        let r = srgb_to_linear(r8);
        let g = srgb_to_linear(g8);
        let b = srgb_to_linear(b8);

        let l_ = (0.41222147 * r + 0.53633254 * g + 0.051445995 * b).cbrt();
        let m_ = (0.2119035 * r + 0.6806995 * g + 0.10739696 * b).cbrt();
        let s_ = (0.08830246 * r + 0.28171884 * g + 0.6299787 * b).cbrt();

        let l = 0.21045426 * l_ + 0.7936178 * m_ - 0.004072047 * s_;
        let a = 1.9779985 * l_ - 2.4285922 * m_ + 0.4505937 * s_;
        let b_ok = 0.025904037 * l_ + 0.78277177 * m_ - 0.80867577 * s_;

        let c = (a * a + b_ok * b_ok).sqrt();
        let mut h = b_ok.atan2(a).to_degrees();
        if h < 0.0 {
            h += 360.0;
        }
        Self {
            l: l.clamp(0.0, 1.0),
            c: c.max(0.0),
            h,
            fallback_hex: format!("#{:02X}{:02X}{:02X}", r8, g8, b8),
        }
    }

    pub fn delta_oklab(&self, other: &Self) -> f32 {
        let h1 = self.h.to_radians();
        let h2 = other.h.to_radians();
        let a1 = self.c * h1.cos();
        let b1 = self.c * h1.sin();
        let a2 = other.c * h2.cos();
        let b2 = other.c * h2.sin();
        ((self.l - other.l).powi(2) + (a1 - a2).powi(2) + (b1 - b2).powi(2)).sqrt()
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MaterialProfile {
    pub color_name: String,
    pub oklch_primary: OklchColor,
    pub oklch_palette: Vec<OklchColor>,
    pub fabric_type: FabricType,
    pub sheen: f32,
    pub roughness: f32,
    pub fiber_composition: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct AcquisitionFinancials {
    pub price_minor: Option<i64>,
    pub retail_price_minor: Option<i64>,
    pub shipping_minor: Option<i64>,
    pub duty_usd_minor: Option<i64>,
    pub currency: CurrencyCode,
    pub computed_landed_minor: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct ShipmentProvenance {
    pub order_ref: String,
    pub order_date: String,
    pub carrier: String,
    pub tracking: String,
    pub tracking_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct MipmapTier {
    pub width_px: u32,
    pub relative_path: String,
    pub byte_size: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MediaAsset {
    pub blake3_hash: String,
    pub original_path: String,
    pub cutout_hash: Option<String>,
    pub cutout_path: Option<String>,
    pub mipmaps: Vec<MipmapTier>,
    pub captured_at_ms: i64,
    pub role: MediaRole,
    pub homography_dx: f32,
    pub homography_dy: f32,
    pub homography_rotation_rad: f32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct CareStateSnapshot {
    pub completed_task_ids: Vec<String>,
    pub last_conditioned_at_ms: Option<i64>,
    pub cedar_rest_until_ms: Option<i64>,
    pub wears_since_conditioning: u32,
    pub rain_exposures_since_conditioning: u32,
    pub needs_conditioning_alert: bool,
    pub conditioning_alert_message: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ItemRecord {
    pub id: String,
    pub name: String,
    pub brand: String,
    pub category: GarmentCategory,
    pub category_label: String,
    pub size_label: String,
    pub status: GarmentStatus,
    pub season: SeasonTag,
    pub favorite: bool,
    pub notes: String,
    pub material: MaterialProfile,
    pub financials: AcquisitionFinancials,
    pub shipment: ShipmentProvenance,
    pub care: CareStateSnapshot,
    pub media: Vec<MediaAsset>,
    pub wear_count: u32,
    pub last_worn_ms: Option<i64>,
    pub last_worn_label: Option<String>,
    pub embedding_siglip2: Option<Vec<f32>>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct WardrobeEventRecord {
    pub event_id: String,
    pub item_id: Option<String>,
    pub outfit_id: Option<String>,
    pub event_kind: String,
    pub timestamp_ms: i64,
    pub weather: Option<WeatherExposure>,
    pub payload_json: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct SizingProfile {
    pub id: String,
    pub label: String,
    pub value: String,
    pub note: String,
    pub category: GarmentCategory,
    pub chest_mm: Option<f32>,
    pub shoulder_mm: Option<f32>,
    pub sleeve_mm: Option<f32>,
    pub length_mm: Option<f32>,
    pub waist_mm: Option<f32>,
    pub rise_mm: Option<f32>,
    pub thigh_mm: Option<f32>,
    pub inseam_mm: Option<f32>,
    pub hem_mm: Option<f32>,
    pub foot_length_mm: Option<f32>,
    pub ball_girth_mm: Option<f32>,
    pub instep_girth_mm: Option<f32>,
    pub heel_width_mm: Option<f32>,
    pub benchmark_last_id: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct SpatialCanvasLayer {
    pub item_id: String,
    pub z_index: i32,
    pub x: f32,
    pub y: f32,
    pub scale: f32,
    pub rotation_deg: f32,
    pub relit_asset_hash: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct SpatialOutfit {
    pub id: String,
    pub name: String,
    pub layers: Vec<SpatialCanvasLayer>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct MigrationReport {
    pub migrated: bool,
    pub backup_path: Option<String>,
    pub items_migrated: u32,
    pub sizes_migrated: u32,
    pub outfits_migrated: u32,
    pub blobs_extracted: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct CurrencyTotal {
    pub currency: CurrencyCode,
    pub total_price_minor: i64,
    pub total_landed_minor: i64,
    pub total_retail_savings_minor: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ItemCpwEntry {
    pub item_id: String,
    pub item_name: String,
    pub brand: String,
    pub category: GarmentCategory,
    pub currency: CurrencyCode,
    pub landed_cost_minor: i64,
    pub wear_count: u32,
    pub cpw_minor: Option<i64>,
    pub wear_velocity_per_month: f32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct HueBinEntry {
    pub bin_index: u32,
    pub hue_center_deg: f32,
    pub count: u32,
    pub representative_hex: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct UmapConstellationPoint {
    pub item_id: String,
    pub x: f32,
    pub y: f32,
    pub oklch: OklchColor,
    pub category: GarmentCategory,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct WardrobeAnalyticsSnapshot {
    pub as_of_timestamp_ms: i64,
    pub total_items: u32,
    pub owned_count: u32,
    pub in_transit_count: u32,
    pub watchlist_count: u32,
    pub total_wears: u32,
    pub active_cedar_rest_items: Vec<String>,
    pub conditioning_due_items: Vec<String>,
    pub totals_by_currency: Vec<CurrencyTotal>,
    pub approx_total_landed_usd_minor: i64,
    pub approx_average_cpw_usd_minor: Option<i64>,
    pub cpw_leaderboard: Vec<ItemCpwEntry>,
    pub chromatic_hue_wheel: Vec<HueBinEntry>,
    pub style_constellation: Vec<UmapConstellationPoint>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct CpwProjectionPoint {
    pub month_offset: u32,
    pub projected_wears: f32,
    pub projected_cpw_minor: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct WatchlistSimulationReport {
    pub candidate_item_id: String,
    pub visual_redundancy_pct: f32,
    pub closest_existing_item_ids: Vec<String>,
    pub unlocked_outfit_count: u32,
    pub projected_monthly_wears: f32,
    pub cpw_curve_24m: Vec<CpwProjectionPoint>,
    pub recommendation_summary: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct LastGeometrySpec {
    pub last_id: String,
    pub maker: String,
    pub last_name: String,
    pub toe_shape: String,
    pub toe_box_allowance_mm: f32,
    pub ball_width_delta_mm: f32,
    pub instep_height_delta_mm: f32,
    pub heel_cup_delta_mm: f32,
    pub uk_to_us_offset: f32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct FitZoneAssessment {
    pub zone_name: String,
    pub delta_mm: f32,
    pub verdict: FitZoneVerdict,
    pub note: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct LastFitPrediction {
    pub target_last_id: String,
    pub recommended_size_label: String,
    pub confidence_score: f32,
    pub zones: Vec<FitZoneAssessment>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SyncPairingTicket {
    pub endpoint_id: String,
    pub ticket_qr_payload: String,
    pub created_at_ms: i64,
    pub expires_at_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SyncStatusSnapshot {
    pub sync_enabled: bool,
    pub paired_peers: u32,
    pub last_synced_at_ms: Option<i64>,
    pub crdt_op_count: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct MerkleProvenanceProof {
    pub item_id: String,
    pub merkle_root_blake3: String,
    pub leaf_hashes: Vec<String>,
    pub signer_public_key_hex: Option<String>,
    pub signature_ed25519_hex: Option<String>,
    pub verified: bool,
    pub signed_at_ms: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct DossierExportResult {
    pub output_pdf_path: String,
    pub pdf_blake3_hash: String,
    pub merkle_root_blake3: String,
    pub item_count: u32,
    pub compile_duration_ms: u64,
}

// ============================================================================
// Wardrobe Atelier v3.0 — Spatial Dossiers, Makers/Mills, Waypoints & Work Orders
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct GeoCoordinate {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ShipmentWaypoint {
    pub city: String,
    pub country_code: String,
    pub coord: GeoCoordinate,
    pub hub_code: Option<String>,
    pub status_note: String,
    pub customs_cleared: bool,
    pub timestamp_label: String,
    pub is_completed: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum DetailPinMarginSide {
    Left,
    Right,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum DetailPinKind {
    Craft,
    Alteration,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct SpatialDetailPin {
    pub id: String,
    pub u: f32,
    pub v: f32,
    pub z: f32,
    pub margin_side: DetailPinMarginSide,
    pub kind: DetailPinKind,
    pub title: String,
    pub note: String,
    pub alteration_cost_minor: Option<i64>,
    pub macro_asset_hash: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct GarmentMeasurements {
    pub chest_mm: Option<f32>,
    pub shoulder_mm: Option<f32>,
    pub sleeve_mm: Option<f32>,
    pub length_mm: Option<f32>,
    pub waist_mm: Option<f32>,
    pub rise_mm: Option<f32>,
    pub thigh_mm: Option<f32>,
    pub inseam_mm: Option<f32>,
    pub hem_mm: Option<f32>,
    pub foot_length_mm: Option<f32>,
    pub ball_girth_mm: Option<f32>,
    pub instep_girth_mm: Option<f32>,
    pub heel_width_mm: Option<f32>,
    pub reference_last_id: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MakerRecord {
    pub id: String,
    pub name: String,
    pub workshop_city: String,
    pub country: String,
    pub founded_year: Option<u32>,
    pub coord: GeoCoordinate,
    pub specialty: String,
    pub heritage_story: String,
    pub signature_lasts: Vec<String>,
    pub updated_at_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MaterialMillRecord {
    pub id: String,
    pub name: String,
    pub region: String,
    pub country: String,
    pub founded_year: Option<u32>,
    pub coord: GeoCoordinate,
    pub material_specialty: String,
    pub weight_spec: Option<String>,
    pub heritage_note: String,
    pub updated_at_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ItemSpatialDossier {
    pub item_id: String,
    pub maker_id: Option<String>,
    pub mill_id: Option<String>,
    pub measurements: Option<GarmentMeasurements>,
    pub detail_pins: Vec<SpatialDetailPin>,
    pub waypoints: Vec<ShipmentWaypoint>,
    pub commission_stage: Option<String>,
    pub target_dispatch_label: Option<String>,
    pub updated_at_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct WorkshopGazetteerEntry {
    pub key: String,
    pub display_name: String,
    pub city: String,
    pub country: String,
    pub coord: GeoCoordinate,
    pub role: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct WorkOrderExportResult {
    pub output_pdf_path: String,
    pub pdf_blake3_hash: String,
    pub item_id: String,
    pub pin_count: u32,
    pub compile_duration_ms: u64,
}

