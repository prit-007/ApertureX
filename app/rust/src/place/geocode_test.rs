use crate::place::geocode::*;

const LONDON: LatLon = LatLon {
    lat: 51.5074,
    lon: -0.1278,
};
const PARIS: LatLon = LatLon {
    lat: 48.8566,
    lon: 2.3522,
};

fn cities_txt() -> String {
    let t = '\t';
    let header = format!(
        "geonameid{}name{}asciiname{}alternatenames{}latitude{}longitude{}feature class{}feature code{}country code{}cc2{}admin1 code{}admin2 code{}admin3 code{}admin4 code{}population{}elevation{}dem{}timezone{}modification date{}",
        t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t
    );
    let row1 = "2643743\tLondon\tLondon\t\t51.5074\t-0.1278\tP\tPPL\tGB\t\tENG\t\t\t\t8000000\t\t\tEurope/London\t2026-01-01\n".to_string();
    let row2 = "2988507\tParis\tParis\t\t48.8566\t2.3522\tP\tPPL\tFR\t\t\t\t\t\t2000000\t\t\tEurope/Paris\t2026-01-01\n".to_string();
    header + &row1 + &row2
}

#[test]
fn distance_m_matches_haversine_reference() {
    let d = distance_m(LONDON, PARIS);
    assert!(
        (d - 343_000.0).abs() < 5_000.0,
        "London-Paris distance should be ~343 km, got {} m",
        d
    );
}

#[test]
fn distance_m_is_symmetric() {
    let d1 = distance_m(LONDON, PARIS);
    let d2 = distance_m(PARIS, LONDON);
    assert!((d1 - d2).abs() < 1.0, "distance should be symmetric");
}

#[test]
fn distance_m_same_point_is_zero() {
    let d = distance_m(LONDON, LONDON);
    assert!(d.abs() < 1.0, "distance to same point should be 0, got {} m", d);
}

    eprintln!("DEBUG cities_txt bytes: {:?}", s.as_bytes());
    eprintln!("DEBUG cities_txt len: {}", s.len());
    for (i, &b) in s.as_bytes().iter().enumerate().take(120) {
        eprint!("{}", b as char);
    }
    eprintln!();
}

#[test]
fn nearest_place_within_cap_is_found() {
    let db = GeoNames::from_text(cities_txt().as_bytes()).expect("should parse");
    let hit = db.nearest(LONDON, 50.0);
    assert!(
        hit.is_some(),
        "should find a place near London within 50 km"
    );
    let place = hit.unwrap();
    assert_eq!(place.name, "London");
}

#[test]
fn far_away_point_returns_none() {
    let db = GeoNames::from_text(cities_txt().as_bytes()).expect("should parse");
    let sydney = LatLon {
        lat: -33.8688,
        lon: 151.2093,
    };
    let hit = db.nearest(sydney, 50.0);
    assert!(hit.is_none(), "should return None beyond cap");
}

#[test]
fn place_names_are_normalized_for_matching() {
    assert_eq!(short("München"), "munchen");
    assert_eq!(short("São Paulo"), "sao paulo");
    assert_eq!(short("New York"), "new york");
    assert_eq!(short(""), "");
}

#[test]
fn geonames_index_is_bounded() {
    let t = '\t';
    let mut csv = format!(
        "geonameid{}name{}asciiname{}alternatenames{}latitude{}longitude{}feature class{}feature code{}country code{}cc2{}admin1 code{}admin2 code{}admin3 code{}admin4 code{}population{}elevation{}dem{}timezone{}modification date{}",
        t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t, t
    );
    for i in 1..=(MAX_PLACES + 1) {
        csv.push_str(&format!(
            "{}{}City {}{}City {}\t\t51.5\t-0.1\tP\tPPL\tGB\t\t\t\t\t\t1000\t\t\tEurope/London\t2026-01-01\n",
            i, t, i, t, i, t
        ));
    }
    let result = GeoNames::from_text(csv.as_bytes());
    assert!(result.is_err(), "should reject dump above MAX_PLACES");
}

#[test]
fn place_struct_has_expected_fields() {
    let place = Place {
        name: "London".to_string(),
        admin: "England".to_string(),
        country: "GB".to_string(),
        lat: 51.5074,
        lon: -0.1278,
        population: 8_000_000,
    };
    assert_eq!(place.name, "London");
    assert_eq!(place.population, 8_000_000);
}
