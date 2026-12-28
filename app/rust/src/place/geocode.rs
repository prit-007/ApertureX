//! Offline reverse geocoding using a GeoNames city dump.
//!
//! The dump is imported once by the user, indexed in a spatial grid, and
//! queried locally. No coordinate ever leaves the device.

/// Maximum number of places to index (prevents memory exhaustion).
pub const MAX_PLACES: usize = 2_000_000;
/// Maximum search radius in km for reverse geocoding.
pub const MAX_KM: f64 = 50.0;
/// Earth radius in meters (WGS84 mean radius).
pub const EARTH_RADIUS_M: f64 = 6_371_008.8;

/// A geographic coordinate.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LatLon {
    pub lat: f64,
    pub lon: f64,
}

/// A place from the GeoNames database.
#[derive(Clone, Debug, PartialEq)]
pub struct Place {
    pub name: String,
    pub admin: String,
    pub country: String,
    pub lat: f64,
    pub lon: f64,
    pub population: u32,
}

/// Spatial grid index for fast nearest-place lookup.
pub struct GeoNames {
    cells: std::collections::HashMap<(i32, i32), Vec<usize>>,
    places: Vec<Place>,
}

impl GeoNames {
    /// Import a GeoNames `cities15000.txt` dump.
    ///
    /// Validates field count, place count (capped at [`MAX_PLACES`]), and
    /// returns a clear error for malformed dumps.
    pub fn from_text(text: &[u8]) -> Result<Self, String> {
        let text = std::str::from_utf8(text).map_err(|e| format!("invalid UTF-8: {e}"))?;
        let mut lines = text.lines();

        // Read header (or first row) and detect tab vs comma delimiter
        let header = lines
            .next()
            .ok_or_else(|| "empty GeoNames dump".to_string())?;
        let sep = if header.contains('\t') { '\t' } else { ',' };
        let expected_fields = 19;
        let header_fields: Vec<&str> = header.split(sep).collect();
        if header_fields.len() < expected_fields {
            return Err(format!(
                "GeoNames header has {} fields, expected at least {}",
                header_fields.len(),
                expected_fields
            ));
        }

        let mut places: Vec<Place> = Vec::new();
        let mut count: usize = 0;

        let parse_row = |fields: &[&str], row_num: usize| -> Result<Place, String> {
            let name: String = fields[1].to_string();
            let admin: String = fields.get(10).unwrap_or(&"").to_string();
            let country: String = fields[8].to_string();
            let lat: f64 = fields[4]
                .parse()
                .map_err(|e| format!("invalid latitude on line {}: {e}", row_num))?;
            let lon: f64 = fields[5]
                .parse()
                .map_err(|e| format!("invalid longitude on line {}: {e}", row_num))?;
            let population: u32 = fields[14].parse().unwrap_or(0);

            Ok(Place {
                name,
                admin,
                country,
                lat,
                lon,
                population,
            })
        };

        if !header_fields[0].eq_ignore_ascii_case("geonameid") {
            count += 1;
            places.push(parse_row(&header_fields, count)?);
        }

        for line in lines {
            if line.is_empty() {
                continue;
            }
            count += 1;
            if count > MAX_PLACES {
                return Err(format!("GeoNames dump exceeds {} place limit", MAX_PLACES));
            }

            let fields: Vec<&str> = line.split(sep).collect();
            if fields.len() < expected_fields {
                return Err(format!(
                    "line {} has {} fields, expected at least {}",
                    count,
                    fields.len(),
                    expected_fields
                ));
            }

            places.push(parse_row(&fields, count)?);
        }

        // Build spatial grid index (1-degree cells)
        let mut cells: std::collections::HashMap<(i32, i32), Vec<usize>> =
            std::collections::HashMap::new();
        for (i, place) in places.iter().enumerate() {
            let cell = (place.lat.floor() as i32, place.lon.floor() as i32);
            cells.entry(cell).or_default().push(i);
        }

        Ok(Self { cells, places })
    }

    /// Find the nearest place within [`MAX_KM`] km of the given point.
    ///
    /// Returns `None` if no place is within the cap — never returns a distant
    /// city as a fallback.
    pub fn nearest(&self, point: LatLon, max_km: f64) -> Option<Place> {
        let max_km = max_km.min(MAX_KM);
        let max_dist_m = max_km * 1000.0;
        let lat_cell = point.lat.floor() as i32;
        let lon_cell = point.lon.floor() as i32;

        let mut best_place: Option<Place> = None;
        let mut best_dist: f64 = f64::INFINITY;

        // Search expanding rings of cells around the point's cell
        let max_ring = ((max_km / 111.0).ceil() as i32) + 1;
        for ring in 0..=max_ring {
            for dlat in -ring..=ring {
                for dlon in -ring..=ring {
                    if dlat.abs() + dlon.abs() > ring {
                        continue;
                    }
                    let cell = (lat_cell + dlat, lon_cell + dlon);
                    if let Some(indices) = self.cells.get(&cell) {
                        for &idx in indices {
                            let place = &self.places[idx];
                            let d = distance_m(
                                point,
                                LatLon {
                                    lat: place.lat,
                                    lon: place.lon,
                                },
                            );
                            if d <= max_dist_m && d < best_dist {
                                best_dist = d;
                                best_place = Some(place.clone());
                            }
                        }
                    }
                }
            }
            if best_place.is_some() && ring > 0 {
                break;
            }
        }

        best_place
    }

    /// Number of indexed places in the spatial grid.
    pub fn len(&self) -> usize {
        self.places.len()
    }

    /// Whether the spatial grid contains zero places.
    pub fn is_empty(&self) -> bool {
        self.places.is_empty()
    }
}

/// Haversine distance between two points in meters.
pub fn distance_m(a: LatLon, b: LatLon) -> f64 {
    let lat1 = a.lat.to_radians();
    let lat2 = b.lat.to_radians();
    let dlat = (b.lat - a.lat).to_radians();
    let dlon = (b.lon - a.lon).to_radians();

    let h = (dlat / 2.0).sin().powi(2) + lat1.cos() * lat2.cos() * (dlon / 2.0).sin().powi(2);
    let c = 2.0 * h.sqrt().asin();

    EARTH_RADIUS_M * c
}

/// Normalize a place name for matching (lowercase, strip accents).
pub fn short(name: &str) -> String {
    let mut out = String::with_capacity(name.len());
    for c in name.chars() {
        let replacement = match c {
            'À' | 'Á' | 'Â' | 'Ã' | 'Ä' | 'Å' | 'à' | 'á' | 'â' | 'ã' | 'ä' | 'å' => {
                "a"
            }
            'È' | 'É' | 'Ê' | 'Ë' | 'è' | 'é' | 'ê' | 'ë' => "e",
            'Ì' | 'Í' | 'Î' | 'Ï' | 'ì' | 'í' | 'î' | 'ï' => "i",
            'Ò' | 'Ó' | 'Ô' | 'Õ' | 'Ö' | 'ò' | 'ó' | 'ô' | 'õ' | 'ö' => "o",
            'Ù' | 'Ú' | 'Û' | 'Ü' | 'ù' | 'ú' | 'û' | 'ü' => "u",
            'Ý' | 'Ÿ' | 'ý' | 'ÿ' => "y",
            'Ñ' | 'ñ' => "n",
            'Ç' | 'ç' => "c",
            _ => {
                out.extend(c.to_lowercase());
                continue;
            }
        };
        out.push_str(replacement);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const LONDON: LatLon = LatLon {
        lat: 51.5074,
        lon: -0.1278,
    };
    const PARIS: LatLon = LatLon {
        lat: 48.8566,
        lon: 2.3522,
    };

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
        assert!(
            d.abs() < 1.0,
            "distance to same point should be 0, got {} m",
            d
        );
    }

    #[test]
    fn nearest_place_within_cap_is_found() {
        let db = GeoNames::from_text(CITIES_TXT.as_bytes()).expect("should parse");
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
        let db = GeoNames::from_text(CITIES_TXT.as_bytes()).expect("should parse");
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
        let mut csv = String::from(
            "geonameid,name,asciiname,alternatenames,latitude,longitude,feature class,feature code,country code,cc2,admin1 code,admin2 code,admin3 code,admin4 code,population,elevation,dem,timezone,modification date\n",
        );
        for i in 1..=(MAX_PLACES + 1) {
            csv.push_str(&format!(
                "{},City {},City {},,51.5,-0.1,P,PPL,GB,,,,,,1000,,,Europe/London,2026-01-01\n",
                i, i, i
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

    const CITIES_TXT: &str = "geonameid,name,asciiname,alternatenames,latitude,longitude,feature class,feature code,country code,cc2,admin1 code,admin2 code,admin3 code,admin4 code,population,elevation,dem,timezone,modification date\n2643743,London,London,,51.5074,-0.1278,P,PPL,GB,,ENG,,,,8000000,,,Europe/London,2026-01-01\n2988507,Paris,Paris,,48.8566,2.3522,P,PPL,FR,,,,,,2000000,,,Europe/Paris,2026-01-01\n";
}
