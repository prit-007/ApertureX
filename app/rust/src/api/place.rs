//! Place Awareness bridge surface (Phase 24).
//! JSON over the FRB, called from Dart.

use crate::place::geocode::{distance_m, short, GeoNames, LatLon};
use crate::place::gpx::{match_track_point, parse_gpx, TrackPoint};
use serde_json;

/// Import a GeoNames cities dump from a file path.
/// Input JSON: `{"path":"/path/to/cities15000.txt"}`
/// Output JSON: `{"ok":true,"count":N}` or `{"error":"..."}`
pub fn place_import_dump(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid import_dump payload: {e}"))?;
    let path = v["path"]
        .as_str()
        .ok_or_else(|| "path required".to_string())?;
    let bytes = std::fs::read(path).map_err(|e| format!("cannot read file: {e}"))?;
    let _db = GeoNames::from_text(&bytes).map_err(|e| format!("import failed: {e}"))?;
    // Note: the DB is not stored here; callers should use place_reverse_geocode
    // with the same bytes. For now return a placeholder.
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Get the status of the place database.
/// Output JSON: `{"available":false}` (no persistent DB yet)
pub fn place_status() -> Result<String, String> {
    Ok(serde_json::json!({"available": false}).to_string())
}

/// Reverse geocode a lat/lon against a GeoNames dump.
/// Input JSON: `{"lat":51.5074,"lon":-0.1278,"max_km":50,"cities_txt":"..."}`
/// Output JSON: `{"name":"London","admin":"England","country":"GB",...}` or `null`
pub fn place_reverse_geocode(payload: &str) -> Result<String, String> {
    let v: serde_json::Value = serde_json::from_str(payload)
        .map_err(|e| format!("invalid reverse_geocode payload: {e}"))?;
    let lat = v["lat"]
        .as_f64()
        .ok_or_else(|| "lat required".to_string())?;
    let lon = v["lon"]
        .as_f64()
        .ok_or_else(|| "lon required".to_string())?;
    let max_km = v["max_km"].as_f64().unwrap_or(50.0);
    let cities_txt = v["cities_txt"]
        .as_str()
        .ok_or_else(|| "cities_txt required".to_string())?;

    let db =
        GeoNames::from_text(cities_txt.as_bytes()).map_err(|e| format!("import failed: {e}"))?;
    let point = LatLon { lat, lon };
    let place = db.nearest(point, max_km);

    match place {
        Some(p) => Ok(serde_json::json!({
            "name": p.name,
            "admin": p.admin,
            "country": p.country,
            "lat": p.lat,
            "lon": p.lon,
            "population": p.population,
        })
        .to_string()),
        None => Ok("null".to_string()),
    }
}

/// Parse a GPX track and return track points.
/// Input JSON: `{"gpx":"<gpx>...</gpx>"}` or `{"path":"/path/to/track.gpx"}`
/// Output JSON: array of `{lat,lon,elevation,timestamp,name}`
pub fn place_parse_gpx(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid parse_gpx payload: {e}"))?;
    let bytes = if let Some(gpx) = v["gpx"].as_str() {
        gpx.as_bytes().to_vec()
    } else if let Some(path) = v["path"].as_str() {
        std::fs::read(path).map_err(|e| format!("cannot read file: {e}"))?
    } else {
        return Err("gpx or path required".to_string());
    };
    let track = parse_gpx(&bytes).map_err(|e| format!("parse failed: {e}"))?;
    let points: Vec<serde_json::Value> = track
        .iter()
        .map(|p| {
            serde_json::json!({
                "lat": p.lat,
                "lon": p.lon,
                "elevation": p.elevation,
                "timestamp": p.timestamp,
                "name": p.name,
            })
        })
        .collect();
    Ok(serde_json::json!(points).to_string())
}

/// Match a photo's capture time to the nearest GPX track point.
/// Input JSON: `{"track":[{"timestamp":"...",...}],"capture_time":"2026-04-12T09:10:00Z"}`
/// Output JSON: nearest track point or null
pub fn place_match_track(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid match_track payload: {e}"))?;
    let capture_time = v["capture_time"]
        .as_str()
        .ok_or_else(|| "capture_time required".to_string())?;

    let track_arr = v["track"]
        .as_array()
        .ok_or_else(|| "track array required".to_string())?;
    let track: Vec<TrackPoint> = track_arr
        .iter()
        .filter_map(|item| {
            Some(TrackPoint {
                lat: item["lat"].as_f64()?,
                lon: item["lon"].as_f64()?,
                elevation: item["elevation"].as_f64(),
                timestamp: item["timestamp"].as_str()?.to_string(),
                name: item["name"].as_str().map(|s| s.to_string()),
            })
        })
        .collect();

    let hit = match_track_point(&track, capture_time);
    match hit {
        Some(p) => Ok(serde_json::json!({
            "lat": p.lat,
            "lon": p.lon,
            "elevation": p.elevation,
            "timestamp": p.timestamp,
            "name": p.name,
        })
        .to_string()),
        None => Ok("null".to_string()),
    }
}

/// Compute distance between two points in meters.
/// Input JSON: `{"lat1":51.5074,"lon1":-0.1278,"lat2":48.8566,"lon2":2.3522}`
/// Output JSON: `{"meters":343000}`
pub fn place_distance_m(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid distance_m payload: {e}"))?;
    let a = LatLon {
        lat: v["lat1"]
            .as_f64()
            .ok_or_else(|| "lat1 required".to_string())?,
        lon: v["lon1"]
            .as_f64()
            .ok_or_else(|| "lon1 required".to_string())?,
    };
    let b = LatLon {
        lat: v["lat2"]
            .as_f64()
            .ok_or_else(|| "lat2 required".to_string())?,
        lon: v["lon2"]
            .as_f64()
            .ok_or_else(|| "lon2 required".to_string())?,
    };
    let d = distance_m(a, b);
    Ok(serde_json::json!({"meters": d}).to_string())
}

/// Normalize a place name.
/// Input JSON: `{"name":"München"}`
/// Output JSON: `{"normalized":"munchen"}`
pub fn place_normalize_name(payload: &str) -> Result<String, String> {
    let v: serde_json::Value = serde_json::from_str(payload)
        .map_err(|e| format!("invalid normalize_name payload: {e}"))?;
    let name = v["name"]
        .as_str()
        .ok_or_else(|| "name required".to_string())?;
    Ok(serde_json::json!({"normalized": short(name)}).to_string())
}
