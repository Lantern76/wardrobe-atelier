use crate::schema::*;

/// Built-in 100% offline Heritage Workshop, Mill/Tannery, and International Courier Hub Gazetteer.
pub fn builtin_workshop_gazetteer() -> Vec<WorkshopGazetteerEntry> {
    let raw: &[(&str, &str, &str, &str, f64, f64, &str)] = &[
        // British Shoemaking, Tailoring & Mills
        ("northampton", "Northampton Benchrooms", "Northampton", "GB", 52.2405, -0.9027, "Workshop"),
        ("london-savile", "Savile Row & Jermyn St.", "London", "GB", 51.5113, -0.1405, "Workshop"),
        ("guiseley-yorkshire", "Abraham Moon & Sons", "Guiseley, Yorkshire", "GB", 53.8753, -1.7114, "Mill"),
        ("huddersfield", "Huddersfield Fine Worsteds", "Huddersfield", "GB", 53.6458, -1.7850, "Mill"),
        ("leeds-stead", "Charles F. Stead Tannery", "Leeds", "GB", 53.8008, -1.5491, "Tannery"),
        ("wellington-somerset", "Fox Brothers & Co.", "Wellington, Somerset", "GB", 50.9772, -3.2244, "Mill"),
        ("dundee-baltic", "Halley Stevensons Baltic Works", "Dundee, Scotland", "GB", 56.4620, -2.9707, "Mill"),
        ("hawick-borders", "Hawick Cashmere & Knitwear", "Hawick, Scotland", "GB", 55.4222, -2.7875, "Mill"),
        ("outer-hebrides", "Outer Hebrides Tweed Looms", "Stornoway", "GB", 58.2094, -6.3849, "Mill"),
        ("manchester-salford", "Cottonopolis Rainwear Works", "Manchester", "GB", 53.4808, -2.2426, "Workshop"),
        // Italian Mills & Sartoria
        ("biella-pratrivero", "Vitale Barberis Canonico", "Pratrivero, Biella", "IT", 45.6596, 8.1565, "Mill"),
        ("trivero-valsessera", "Valdilana Alpine Wool Mills", "Trivero, Biella", "IT", 45.6689, 8.1636, "Mill"),
        ("bergamo-albini", "Cotonificio Albini / Thomas Mason", "Albino, Bergamo", "IT", 45.7615, 9.7968, "Mill"),
        ("naples-chiaia", "Sartoria Partenopea / Chiaia", "Naples", "IT", 40.8359, 14.2488, "Workshop"),
        ("milan-brera", "Milanese Tailoring Houses", "Milan", "IT", 45.4642, 9.1900, "Workshop"),
        ("florence-arno", "Florentine Bespoke & Leather", "Florence", "IT", 43.7696, 11.2558, "Workshop"),
        ("parma-fidenza", "Emilian Trouser & Coat Workshops", "Fidenza, Parma", "IT", 44.8663, 10.0615, "Workshop"),
        ("marche-montegranaro", "Marche Benchmade Shoemakers", "Montegranaro", "IT", 43.2333, 13.6333, "Workshop"),
        // French Tanneries & Workshops
        ("annonay", "Tanneries d'Annonay", "Annonay, Ardèche", "FR", 45.2411, 4.6708, "Tannery"),
        ("le-puy", "Tanneries du Puy", "Le Puy-en-Velay", "FR", 45.0428, 3.8829, "Tannery"),
        ("paris-faubourg", "Rue du Faubourg Saint-Honoré", "Paris", "FR", 48.8704, 2.3169, "Workshop"),
        ("limoges", "Limoges Shoe Workshops", "Limoges", "FR", 45.8336, 1.2611, "Workshop"),
        ("saint-jean-muzols", "Isère Norwegian-Welt Workshops", "Saint-Jean-de-Muzols", "FR", 45.0831, 4.8142, "Workshop"),
        // Spanish & Portuguese Makers
        ("inca-mallorca", "Inca Cordwainers", "Inca, Mallorca", "ES", 39.7211, 2.9109, "Workshop"),
        ("almansa", "Almansa Goodyear Workshops", "Almansa", "ES", 38.8692, -1.0971, "Workshop"),
        ("porto-sao-joao", "São João da Madeira Shoemakers", "Porto", "PT", 40.9005, -8.4907, "Workshop"),
        // Japanese Tailoring & Selvedge Mills
        ("osaka-yodoyabashi", "Osaka Sartorial Workshops", "Osaka", "JP", 34.6937, 135.5023, "Workshop"),
        ("tokyo-ginza", "Tokyo Bespoke & Trunk Houses", "Tokyo", "JP", 35.6712, 139.7665, "Workshop"),
        ("kojima-okayama", "Kojima Shuttle-Loom Denim", "Kurashiki, Okayama", "JP", 34.4633, 133.8058, "Mill"),
        ("wakayama", "Wakayama Loopwheel Knitters", "Wakayama", "JP", 34.2305, 135.1708, "Mill"),
        // North American Makers & Tanneries
        ("chicago-horween", "Horween Leather Company", "Chicago, IL", "US", 41.9182, -87.6634, "Tannery"),
        ("middleborough-ma", "New England Shoe Co.", "Middleborough, MA", "US", 41.8932, -70.9103, "Workshop"),
        ("port-washington-wi", "Wisconsin Welted Workshops", "Port Washington, WI", "US", 43.3872, -87.8756, "Workshop"),
        ("red-wing-mn", "Red Wing Tannery & Works", "Red Wing, MN", "US", 44.5625, -92.5338, "Workshop"),
        ("new-york-garment", "Manhattan Garment District", "New York, NY", "US", 40.7536, -73.9896, "Workshop"),
        ("mississauga-toronto", "Greater Toronto Tailoring", "Mississauga, ON", "CA", 43.5890, -79.6441, "Workshop"),
        ("victoria-bc", "Vancouver Island Bootmakers", "Victoria, BC", "CA", 48.4284, -123.3656, "Workshop"),
        ("xiamen-island", "Xiamen Island Benchmade Works", "Xiamen", "CN", 24.4798, 118.0894, "Workshop"),
        // International Air, Customs & Regional Hubs
        ("hub-ema", "East Midlands Air Hub", "Castle Donington, UK", "GB", 52.8311, -1.3281, "Hub"),
        ("hub-lej", "Leipzig Euro-Sort Hub", "Leipzig, DE", "DE", 51.4239, 12.2364, "Hub"),
        ("hub-cdg", "Charles de Gaulle Freight Hub", "Roissy, Paris", "FR", 49.0097, 2.5479, "Hub"),
        ("hub-mxp", "Malpensa Northern Italy Hub", "Milan Malpensa", "IT", 45.6301, 8.7255, "Hub"),
        ("hub-kix", "Kansai Air Freight Hub", "Osaka Kansai", "JP", 34.4320, 135.2304, "Hub"),
        ("hub-cvg", "Cincinnati US Customs Hub", "Hebron / Cincinnati, OH", "US", 39.0488, -84.6678, "Hub"),
        ("hub-sdf", "Louisville Worldport Hub", "Louisville, KY", "US", 38.1744, -85.7360, "Hub"),
        ("hub-mem", "Memphis SuperHub", "Memphis, TN", "US", 35.0424, -89.9767, "Hub"),
        ("hub-jfk", "JFK International Customs", "Jamaica, NY", "US", 40.6413, -73.7781, "Hub"),
        ("hub-buf", "Buffalo-Niagara Border Crossing", "Buffalo, NY", "US", 42.9405, -78.7322, "Hub"),
        ("hub-msy", "New Orleans / Kenner Regional", "Kenner, LA", "US", 29.9934, -90.2580, "Destination"),
        ("hub-lax", "Los Angeles Gateway", "Los Angeles, CA", "US", 33.9416, -118.4085, "Hub"),
        ("hub-sfo", "San Francisco Gateway", "San Francisco, CA", "US", 37.6213, -122.3790, "Hub"),
        ("hub-ord", "Chicago O'Hare Customs", "Chicago, IL", "US", 41.9742, -87.9073, "Hub"),
    ];

    raw.iter()
        .map(|&(key, display_name, city, country, lat, lon, role)| WorkshopGazetteerEntry {
            key: key.to_string(),
            display_name: display_name.to_string(),
            city: city.to_string(),
            country: country.to_string(),
            coord: GeoCoordinate { lat, lon },
            role: role.to_string(),
        })
        .collect()
}

pub fn lookup_gazetteer(query: &str) -> Vec<WorkshopGazetteerEntry> {
    let q = query.trim().to_ascii_lowercase();
    let all = builtin_workshop_gazetteer();
    if q.is_empty() {
        return all;
    }
    let mut results: Vec<WorkshopGazetteerEntry> = all
        .into_iter()
        .filter(|e| {
            e.key.contains(&q)
                || e.display_name.to_ascii_lowercase().contains(&q)
                || e.city.to_ascii_lowercase().contains(&q)
                || e.country.to_ascii_lowercase().contains(&q)
                || e.role.to_ascii_lowercase().contains(&q)
        })
        .collect();

    for maker in builtin_makers_directory(0) {
        if (maker.id.contains(&q)
            || maker.name.to_ascii_lowercase().contains(&q)
            || maker.workshop_city.to_ascii_lowercase().contains(&q)
            || maker.country.to_ascii_lowercase().contains(&q))
            && !results
                .iter()
                .any(|r| r.display_name.eq_ignore_ascii_case(&maker.name))
        {
            results.push(WorkshopGazetteerEntry {
                key: maker.id,
                display_name: maker.name,
                city: maker.workshop_city,
                country: maker.country,
                coord: maker.coord,
                role: "Workshop".to_string(),
            });
        }
    }

    for mill in builtin_mills_directory(0) {
        if (mill.id.contains(&q)
            || mill.name.to_ascii_lowercase().contains(&q)
            || mill.region.to_ascii_lowercase().contains(&q)
            || mill.country.to_ascii_lowercase().contains(&q))
            && !results
                .iter()
                .any(|r| r.display_name.eq_ignore_ascii_case(&mill.name))
        {
            results.push(WorkshopGazetteerEntry {
                key: mill.id,
                display_name: mill.name,
                city: mill.region,
                country: mill.country,
                coord: mill.coord,
                role: "Mill".to_string(),
            });
        }
    }

    results
}

pub fn builtin_makers_directory(timestamp_ms: i64) -> Vec<MakerRecord> {
    vec![
        MakerRecord {
            id: "maker-crockett-jones".to_string(),
            name: "Crockett & Jones".to_string(),
            workshop_city: "Northampton".to_string(),
            country: "England".to_string(),
            founded_year: Some(1879),
            coord: GeoCoordinate { lat: 52.2405, lon: -0.9027 },
            specialty: "Goodyear-Welted Benchgrade & Handgrade Footwear".to_string(),
            heritage_story: "Founded on Perry Street in Northampton in 1879 and still directed by the fourth generation of the Jones family. Every pair passes through more than 200 skilled operations over eight weeks, pairing French calfskins with Dainite or oak-bark tanned leather soles.".to_string(),
            signature_lasts: vec!["cj-325".into(), "cj-365".into(), "cj-348".into(), "cj-375".into(), "cj-341".into(), "cj-337".into()],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-edward-green".to_string(),
            name: "Edward Green".to_string(),
            workshop_city: "Northampton".to_string(),
            country: "England".to_string(),
            founded_year: Some(1890),
            coord: GeoCoordinate { lat: 52.2432, lon: -0.8814 },
            specialty: "Hand-Antiqued Calfskin & Boar-Bristle Skin Stitching".to_string(),
            heritage_story: "Established in 1890 on Cliftonville Road, Northampton, crafting roughly 350 pairs each week. Renowned for the hand-sewn boar-bristle apron of the Dover, the dress-country Galway boot, and hand-burnished Dark Oak patina across the 202 and 82 lasts.".to_string(),
            signature_lasts: vec!["eg-202".into(), "eg-82".into(), "eg-606".into(), "eg-184".into()],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-alden".to_string(),
            name: "Alden Shoe Company".to_string(),
            workshop_city: "Middleborough, MA".to_string(),
            country: "United States".to_string(),
            founded_year: Some(1884),
            coord: GeoCoordinate { lat: 41.8932, lon: -70.9103 },
            specialty: "Horween Shell Cordovan & Tempered Steel-Shank Goodyear Footwear".to_string(),
            heritage_story: "Founded in 1884 by Charles H. Alden, remaining New England's flagship traditional dress and heritage bootmaker, famous for Color 8 Horween Shell Cordovan leisure handsewns, Indy boots, and longwing bluchers.".to_string(),
            signature_lasts: vec!["alden-barrie".into(), "alden-trubalance".into(), "alden-aberdeen".into(), "alden-van".into(), "alden-plaza".into()],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-ring-jacket".to_string(),
            name: "Ring Jacket".to_string(),
            workshop_city: "Osaka".to_string(),
            country: "Japan".to_string(),
            founded_year: Some(1954),
            coord: GeoCoordinate { lat: 34.6937, lon: 135.5023 },
            specialty: "Soft Spalla Camicia Tailoring & Balloon High-Twist Wool".to_string(),
            heritage_story: "Founded in Osaka in 1954 to unite Southern Italian soft tailoring fullness across the chest blade with exacting Japanese collar-hug ergonomics and proprietary 3-ply high-twist Balloon wool.".to_string(),
            signature_lasts: vec![],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-drakes".to_string(),
            name: "Drake's".to_string(),
            workshop_city: "London".to_string(),
            country: "England".to_string(),
            founded_year: Some(1977),
            coord: GeoCoordinate { lat: 51.5278, lon: -0.0886 },
            specialty: "Haberdashery, Unstructured Games Tailoring & Raglan Overcoats".to_string(),
            heritage_story: "Founded in Clerkenwell and now anchored on Haberdasher Street and Savile Row, pairing hand-tipped English silk ties with relaxed Italian-made tailoring, Scottish knitwear, and proofed raglan balmacaans.".to_string(),
            signature_lasts: vec![],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-spier-mackay".to_string(),
            name: "Spier & Mackay".to_string(),
            workshop_city: "Mississauga, ON".to_string(),
            country: "Canada".to_string(),
            founded_year: Some(2010),
            coord: GeoCoordinate { lat: 43.5890, lon: -79.6441 },
            specialty: "Full-Canvas Tailoring, Yorkshire Donegal Trousers & Unfused OCBDs".to_string(),
            heritage_story: "Canadian tailoring house pairing honest half- and full-canvas construction and unfused soft-roll Oxford shirts with historic European cloths from Abraham Moon, Vitale Barberis Canonico, and Fox Brothers.".to_string(),
            signature_lasts: vec![],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-carmina".to_string(),
            name: "Carmina Shoemaker".to_string(),
            workshop_city: "Inca, Mallorca".to_string(),
            country: "Spain".to_string(),
            founded_year: Some(1866),
            coord: GeoCoordinate { lat: 39.7211, lon: 2.9109 },
            specialty: "Mallorcan Goodyear-Welted Dress Shoes & Boots".to_string(),
            heritage_story: "Rooted in the Albaladejo family's 1866 Mallorcan cordwaining lineage, sculpting sleek Mediterranean waists and soft chisels across the Rain, Simpson, and Forest lasts.".to_string(),
            signature_lasts: vec!["carmina-rain".into(), "carmina-simpson".into(), "carmina-forest".into()],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-john-lobb".to_string(),
            name: "John Lobb".to_string(),
            workshop_city: "Northampton / Paris".to_string(),
            country: "England / France".to_string(),
            founded_year: Some(1866),
            coord: GeoCoordinate { lat: 52.2415, lon: -0.8950 },
            specialty: "Prestige Single-Piece Calfskin & Double-Buckle Monks".to_string(),
            heritage_story: "Bridging Parisian bespoke flair and Northampton ready-to-wear craft on Westminster Road, renowned for the William double monk, Lopez loafer, and sleek 7000 and 8695 lasts.".to_string(),
            signature_lasts: vec!["jl-7000".into(), "jl-8695".into()],
            updated_at_ms: timestamp_ms,
        },
        MakerRecord {
            id: "maker-viberg".to_string(),
            name: "Viberg Boot".to_string(),
            workshop_city: "Victoria, BC".to_string(),
            country: "Canada".to_string(),
            founded_year: Some(1931),
            coord: GeoCoordinate { lat: 48.4284, lon: -123.3656 },
            specialty: "Brass-Tacked Stitchdown Service Boots".to_string(),
            heritage_story: "Third-generation Canadian bootmaker crafting heavy-gauge stitchdown and Goodyear-channeled service boots on the almond 2030 and rounded 1035 lasts.".to_string(),
            signature_lasts: vec!["viberg-2030".into(), "viberg-1035".into(), "viberg-2040".into()],
            updated_at_ms: timestamp_ms,
        },
    ]
}

pub fn builtin_mills_directory(timestamp_ms: i64) -> Vec<MaterialMillRecord> {
    vec![
        MaterialMillRecord {
            id: "mill-abraham-moon".to_string(),
            name: "Abraham Moon & Sons".to_string(),
            region: "Guiseley, West Yorkshire".to_string(),
            country: "England".to_string(),
            founded_year: Some(1837),
            coord: GeoCoordinate { lat: 53.8753, lon: -1.7114 },
            material_specialty: "Woollen Donegal, Shetland & Heritage Tweeds".to_string(),
            weight_spec: Some("370–420 gsm".to_string()),
            heritage_note: "One of Britain's last remaining vertical woollen mills—dyeing raw wool, carding, spinning, warping, weaving, and finishing entirely under one Yorkshire roof since 1837.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-annonay".to_string(),
            name: "Tanneries d'Annonay".to_string(),
            region: "Annonay, Ardèche".to_string(),
            country: "France".to_string(),
            founded_year: Some(1838),
            coord: GeoCoordinate { lat: 45.2411, lon: 4.6708 },
            material_specialty: "Vocalou Box Calf & Highland Scotch Pebble Grain".to_string(),
            weight_spec: Some("1.4–1.6 mm Alpine Calf".to_string()),
            heritage_note: "Mineral-pure mountain streams in the Ardèche yield tight-pored box calf and deeply embossed country Scotch grain prized by Northampton cordwainers.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-du-puy".to_string(),
            name: "Tanneries du Puy".to_string(),
            region: "Le Puy-en-Velay, Auvergne".to_string(),
            country: "France".to_string(),
            founded_year: Some(1946),
            coord: GeoCoordinate { lat: 45.0428, lon: 3.8829 },
            material_specialty: "Fine Box Calf & Supple Saddle/Boot Calfskins".to_string(),
            weight_spec: Some("1.3–1.5 mm Full-Grain Calf".to_string()),
            heritage_note: "Auvergne tannery supplying fine-grained aniline calfskins capable of taking deep hand-burnished Dark Oak and antique patinas.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-cf-stead".to_string(),
            name: "Charles F. Stead & Co.".to_string(),
            region: "Sheepscar, Leeds".to_string(),
            country: "England".to_string(),
            founded_year: Some(1895),
            coord: GeoCoordinate { lat: 53.8008, lon: -1.5491 },
            material_specialty: "Janus Butt Reverse-Calf Suede, Repello & Kudu".to_string(),
            weight_spec: Some("1.6–1.8 mm Reverse Calf".to_string()),
            heritage_note: "World benchmark for tight-napped full-substance Janus reverse-calf suede that keeps its smooth grain backing intact for lasting structural longevity.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-horween".to_string(),
            name: "Horween Leather Company".to_string(),
            region: "Elston Ave, Chicago".to_string(),
            country: "United States".to_string(),
            founded_year: Some(1905),
            coord: GeoCoordinate { lat: 41.9182, lon: -87.6634 },
            material_specialty: "Genuine Vegetable-Tanned Shell Cordovan & Chromexcel".to_string(),
            weight_spec: Some("6-Month Pit-Tanned Equine Shell".to_string()),
            heritage_note: "Five-generation Chicago tannery hand-currying, shaving, and glazing equine shells in tree-bark liquors for six months to produce ripple-rolling Color 8 and Cigar Cordovan.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-vbc".to_string(),
            name: "Vitale Barberis Canonico".to_string(),
            region: "Pratrivero, Biella".to_string(),
            country: "Italy".to_string(),
            founded_year: Some(1663),
            coord: GeoCoordinate { lat: 45.6596, lon: 8.1565 },
            material_specialty: "21-Micron High-Twist Worsted, Flannel & Revenge Super 110s–150s".to_string(),
            weight_spec: Some("260–340 gsm".to_string()),
            heritage_note: "Documented since 1663 in the Piedmontese Alps, weaving resilient 4-ply high-twist tropicals and soft carded flannels washed in soft Biella glacial meltwater.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-halley-stevensons".to_string(),
            name: "Halley Stevensons".to_string(),
            region: "Baltic Works, Dundee".to_string(),
            country: "Scotland".to_string(),
            founded_year: Some(1864),
            coord: GeoCoordinate { lat: 56.4620, lon: -2.9707 },
            material_specialty: "Dry-Waxed & Hybrid Weatherproofed Scottish Cotton Canvas".to_string(),
            weight_spec: Some("240–310 gsm Proofed Cotton".to_string()),
            heritage_note: "Pioneers of dyed and proofed waxed cotton canvases at Baltic Works since 1864, formulating dry-touch crystalline emulsions that shed rain and crease with character.".to_string(),
            updated_at_ms: timestamp_ms,
        },
        MaterialMillRecord {
            id: "mill-fox-brothers".to_string(),
            name: "Fox Brothers & Co.".to_string(),
            region: "Wellington, Somerset".to_string(),
            country: "England".to_string(),
            founded_year: Some(1772),
            coord: GeoCoordinate { lat: 50.9772, lon: -3.2244 },
            material_specialty: "West of England Woollen Flannel & Fox Air High-Twist".to_string(),
            weight_spec: Some("285–430 gsm".to_string()),
            heritage_note: "Creators of original West of England chalkstripe and grey woollen flannel since 1772, prized for its dry mossy handle and decades-long tailoring drape.".to_string(),
            updated_at_ms: timestamp_ms,
        },
    ]
}

/// Resolves or synthesizes a `MakerRecord` from a brand string offline.
pub fn infer_maker_for_brand(brand: &str, timestamp_ms: i64) -> MakerRecord {
    let lower = brand.trim().to_ascii_lowercase();
    let builtin = builtin_makers_directory(timestamp_ms);
    if let Some(hit) = builtin.iter().find(|m| {
        let mn = m.name.to_ascii_lowercase();
        lower.contains(&mn)
            || (lower.contains("crockett") && mn.contains("crockett"))
            || (lower.contains("edward green") && mn.contains("edward green"))
            || (lower.contains("alden") && mn.contains("alden"))
            || (lower.contains("ring jacket") && mn.contains("ring jacket"))
            || (lower.contains("drake") && mn.contains("drake"))
            || (lower.contains("spier") && mn.contains("spier"))
            || (lower.contains("carmina") && mn.contains("carmina"))
            || (lower.contains("john lobb") && mn.contains("john lobb"))
            || (lower.contains("viberg") && mn.contains("viberg"))
    }) {
        return hit.clone();
    }

    let (city, country, coord) = if lower.contains("italian") || lower.contains("rota") || lower.contains("napoli") {
        ("Naples / Milan", "Italy", GeoCoordinate { lat: 43.7696, lon: 11.2558 })
    } else if lower.contains("spanish") || lower.contains("tlb") || lower.contains("meermin") {
        ("Inca, Mallorca", "Spain", GeoCoordinate { lat: 39.7211, lon: 2.9109 })
    } else if lower.contains("english") || lower.contains("tricker") || lower.contains("cheaney") || lower.contains("benchmade") {
        ("Northampton", "England", GeoCoordinate { lat: 52.2405, lon: -0.9027 })
    } else if lower.contains("scottish") || lower.contains("lockie") {
        ("Hawick", "Scotland", GeoCoordinate { lat: 55.4222, lon: -2.7875 })
    } else if lower.contains("japan") || lower.contains("kamakura") || lower.contains("momotaro") {
        ("Tokyo / Osaka", "Japan", GeoCoordinate { lat: 35.6712, lon: 139.7665 })
    } else {
        ("London / New York", "Atelier", GeoCoordinate { lat: 51.5113, lon: -0.1405 })
    };

    let slug: String = lower
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect::<String>()
        .trim_matches('-')
        .to_string();

    MakerRecord {
        id: format!("maker-{}", if slug.is_empty() { "house" } else { &slug }),
        name: if brand.trim().is_empty() {
            "Private Atelier".to_string()
        } else {
            brand.trim().to_string()
        },
        workshop_city: city.to_string(),
        country: country.to_string(),
        founded_year: None,
        coord,
        specialty: "Bespoke & Heritage Garment Make".to_string(),
        heritage_story: format!(
            "{} workshop provenance recorded in your private local archive ({}, {}).",
            brand.trim(),
            city,
            country
        ),
        signature_lasts: vec![],
        updated_at_ms: timestamp_ms,
    }
}

/// Infers the most likely `MaterialMillRecord` from a garment's fabric type, color, and notes.
pub fn infer_mill_for_item(item: &ItemRecord, timestamp_ms: i64) -> Option<MaterialMillRecord> {
    let hay = format!(
        "{} {} {} {}",
        item.name,
        item.material.color_name,
        item.notes,
        item.material.fiber_composition.as_deref().unwrap_or("")
    )
    .to_ascii_lowercase();
    let mills = builtin_mills_directory(timestamp_ms);

    let target_id = if hay.contains("cordovan") || hay.contains("horween") {
        "mill-horween"
    } else if hay.contains("donegal") || hay.contains("moon") || hay.contains("tweed") {
        "mill-abraham-moon"
    } else if hay.contains("suede") || hay.contains("stead") || item.material.fabric_type == FabricType::Suede {
        "mill-cf-stead"
    } else if hay.contains("wax") || hay.contains("halley") || item.material.fabric_type == FabricType::WaxedCotton {
        "mill-halley-stevensons"
    } else if hay.contains("scotch grain") || hay.contains("pebble") || item.material.fabric_type == FabricType::PebbleGrainCalf {
        "mill-annonay"
    } else if item.category == GarmentCategory::Footwear || item.material.fabric_type == FabricType::BoxCalf {
        "mill-du-puy"
    } else if hay.contains("flannel") || item.material.fabric_type == FabricType::WoolFlannel {
        "mill-fox-brothers"
    } else if matches!(item.material.fabric_type, FabricType::WorstedWool | FabricType::CashmereKnit) {
        "mill-vbc"
    } else {
        return None;
    };

    mills.into_iter().find(|m| m.id == target_id)
}

/// Resolves an offline multi-hop geodesic route for `item`:
/// - When `supply_chain_mode == true`: `Material Mill / Tannery -> Maker Workshop -> Destination Wardrobe`.
/// - When `supply_chain_mode == false`: `Maker Workshop -> Regional Export Hub -> Customs / Sort Hub -> Destination`
///   (honoring any explicit user-saved `dossier.waypoints` first, and heuristically extracting hub scans/duty clearance from `item.notes` and `item.shipment.carrier`).
pub fn resolve_item_route_waypoints(
    item: &ItemRecord,
    dossier: Option<&ItemSpatialDossier>,
    makers: &[MakerRecord],
    mills: &[MaterialMillRecord],
    destination_city: &str,
    destination_coord: GeoCoordinate,
    supply_chain_mode: bool,
) -> Vec<ShipmentWaypoint> {
    let dest_label = if destination_city.trim().is_empty() {
        "New Orleans / Kenner, LA"
    } else {
        destination_city.trim()
    };

    if !supply_chain_mode {
        if let Some(d) = dossier {
            if !d.waypoints.is_empty() {
                return d.waypoints.clone();
            }
        }
    }

    let now_ms = item.updated_at_ms;
    let maker = dossier
        .and_then(|d| d.maker_id.as_deref())
        .and_then(|id| makers.iter().find(|m| m.id == id))
        .cloned()
        .unwrap_or_else(|| {
            makers
                .iter()
                .find(|m| m.name.eq_ignore_ascii_case(item.brand.trim()))
                .cloned()
                .unwrap_or_else(|| infer_maker_for_brand(&item.brand, now_ms))
        });

    let mill_opt = dossier
        .and_then(|d| d.mill_id.as_deref())
        .and_then(|id| mills.iter().find(|m| m.id == id))
        .cloned()
        .or_else(|| infer_mill_for_item(item, now_ms));

    if supply_chain_mode {
        let mut hops = Vec::with_capacity(3);
        if let Some(mill) = mill_opt {
            hops.push(ShipmentWaypoint {
                city: format!("{} ({})", mill.region, mill.name),
                country_code: mill.country.clone(),
                coord: mill.coord,
                hub_code: Some("MILL".to_string()),
                status_note: mill.material_specialty,
                customs_cleared: true,
                timestamp_label: mill
                    .founded_year
                    .map(|y| format!("EST. {y}"))
                    .unwrap_or_else(|| "RAW MATERIAL".to_string()),
                is_completed: true,
            });
        }
        hops.push(ShipmentWaypoint {
            city: format!("{}, {}", maker.workshop_city, maker.country),
            country_code: maker.country.clone(),
            coord: maker.coord,
            hub_code: Some("MAKER".to_string()),
            status_note: format!("{} — {}", maker.name, maker.specialty),
            customs_cleared: true,
            timestamp_label: maker
                .founded_year
                .map(|y| format!("EST. {y}"))
                .unwrap_or_else(|| "WORKSHOP".to_string()),
            is_completed: item.status != GarmentStatus::Commissioned,
        });
        hops.push(ShipmentWaypoint {
            city: dest_label.to_string(),
            country_code: "US".to_string(),
            coord: destination_coord,
            hub_code: Some("VAULT".to_string()),
            status_note: if item.status == GarmentStatus::Owned {
                format!("Active Wardrobe · {} wears recorded", item.wear_count)
            } else {
                format!("Status: {}", item.status.display_label())
            },
            customs_cleared: true,
            timestamp_label: item.status.display_label().to_ascii_uppercase(),
            is_completed: item.status == GarmentStatus::Owned,
        });
        return hops;
    }

    // Logistics / Commissioned dispatch route
    let is_delivered = item.status == GarmentStatus::Owned;
    let is_commissioned = item.status == GarmentStatus::Commissioned;
    let notes_lower = item.notes.to_ascii_lowercase();
    let carrier_lower = item.shipment.carrier.to_ascii_lowercase();
    let duty_paid = item.financials.duty_usd_minor.unwrap_or(0) > 0
        || notes_lower.contains("duty paid")
        || notes_lower.contains("cleared");

    let mut route = Vec::with_capacity(4);
    route.push(ShipmentWaypoint {
        city: format!("{}, {}", maker.workshop_city, maker.country),
        country_code: maker.country.clone(),
        coord: maker.coord,
        hub_code: Some("ORIGIN".to_string()),
        status_note: if is_commissioned {
            dossier
                .and_then(|d| d.commission_stage.clone())
                .unwrap_or_else(|| format!("In {} benchroom production", maker.name))
        } else {
            format!("Dispatched from {} workshop", maker.name)
        },
        customs_cleared: true,
        timestamp_label: if item.shipment.order_date.is_empty() {
            "ORIGIN".to_string()
        } else {
            item.shipment.order_date.clone()
        },
        is_completed: !is_commissioned,
    });

    if is_commissioned {
        route.push(ShipmentWaypoint {
            city: dest_label.to_string(),
            country_code: "US".to_string(),
            coord: destination_coord,
            hub_code: Some("DEST".to_string()),
            status_note: "Awaiting workshop completion & courier handoff".to_string(),
            customs_cleared: false,
            timestamp_label: dossier
                .and_then(|d| d.target_dispatch_label.clone())
                .unwrap_or_else(|| "SCHEDULED MTO".to_string()),
            is_completed: false,
        });
        return route;
    }

    // Intermediate international export & US customs hubs inferred from maker geography & carrier
    let is_uk_origin = maker.country.to_ascii_lowercase().contains("england")
        || maker.country.to_ascii_lowercase().contains("scotland")
        || maker.country == "GB";
    let is_eu_origin = matches!(
        maker.country.to_ascii_lowercase().as_str(),
        "italy" | "france" | "spain" | "portugal"
    );
    let is_jp_origin = maker.country.to_ascii_lowercase().contains("japan");
    let is_ca_origin = maker.country.to_ascii_lowercase().contains("canada");

    if is_uk_origin {
        route.push(ShipmentWaypoint {
            city: "East Midlands Air Hub, UK".to_string(),
            country_code: "GB".to_string(),
            coord: GeoCoordinate { lat: 52.8311, lon: -1.3281 },
            hub_code: Some("EMA".to_string()),
            status_note: "Export air manifest departed".to_string(),
            customs_cleared: true,
            timestamp_label: "EXPORT HUB".to_string(),
            is_completed: true,
        });
    } else if is_eu_origin {
        route.push(ShipmentWaypoint {
            city: "Leipzig Euro-Sort Hub, DE".to_string(),
            country_code: "DE".to_string(),
            coord: GeoCoordinate { lat: 51.4239, lon: 12.2364 },
            hub_code: Some("LEJ".to_string()),
            status_note: "European air freight consolidation".to_string(),
            customs_cleared: true,
            timestamp_label: "EXPORT HUB".to_string(),
            is_completed: true,
        });
    } else if is_jp_origin {
        route.push(ShipmentWaypoint {
            city: "Kansai Air Hub, JP".to_string(),
            country_code: "JP".to_string(),
            coord: GeoCoordinate { lat: 34.4320, lon: 135.2304 },
            hub_code: Some("KIX".to_string()),
            status_note: "Trans-Pacific air departure".to_string(),
            customs_cleared: true,
            timestamp_label: "EXPORT HUB".to_string(),
            is_completed: true,
        });
    }

    // US Customs / Regional Carrier Sort Hub
    let (us_hub_city, us_hub_code, us_hub_coord) = if carrier_lower.contains("dhl") {
        (
            "Cincinnati US Customs Hub, OH",
            "CVG",
            GeoCoordinate { lat: 39.0488, lon: -84.6678 },
        )
    } else if carrier_lower.contains("ups") {
        if is_ca_origin {
            (
                "Louisville Worldport Hub, KY",
                "SDF",
                GeoCoordinate { lat: 38.1744, lon: -85.7360 },
            )
        } else {
            (
                "Louisville Customs Sort, KY",
                "SDF",
                GeoCoordinate { lat: 38.1744, lon: -85.7360 },
            )
        }
    } else if carrier_lower.contains("fedex") {
        (
            "Memphis SuperHub, TN",
            "MEM",
            GeoCoordinate { lat: 35.0424, lon: -89.9767 },
        )
    } else {
        (
            "JFK International Gateway, NY",
            "JFK",
            GeoCoordinate { lat: 40.6413, lon: -73.7781 },
        )
    };

    route.push(ShipmentWaypoint {
        city: us_hub_city.to_string(),
        country_code: "US".to_string(),
        coord: us_hub_coord,
        hub_code: Some(us_hub_code.to_string()),
        status_note: if duty_paid {
            "Customs clearance complete · Import duty settled".to_string()
        } else {
            format!(
                "Processed through {} hub",
                if item.shipment.carrier.is_empty() {
                    "carrier"
                } else {
                    &item.shipment.carrier
                }
            )
        },
        customs_cleared: duty_paid || is_delivered,
        timestamp_label: if duty_paid {
            "CUSTOMS CLEARED".to_string()
        } else {
            "TRANSIT HUB".to_string()
        },
        is_completed: is_delivered || !item.shipment.tracking.is_empty(),
    });

    route.push(ShipmentWaypoint {
        city: dest_label.to_string(),
        country_code: "US".to_string(),
        coord: destination_coord,
        hub_code: Some("DEST".to_string()),
        status_note: if is_delivered {
            "Delivered to private wardrobe".to_string()
        } else {
            "Final courier leg to destination".to_string()
        },
        customs_cleared: true,
        timestamp_label: if is_delivered {
            "DELIVERED".to_string()
        } else {
            "EST. ARRIVAL".to_string()
        },
        is_completed: is_delivered,
    });

    route
}
