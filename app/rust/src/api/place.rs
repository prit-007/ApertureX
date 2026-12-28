//! Place Awareness bridge surface (Phase 24).
//! JSON over the FRB, called from Dart.

use crate::place::geocode::{distance_m, short, GeoNames, LatLon};
use crate::place::gpx::{match_track_point, parse_gpx, TrackPoint};
use serde_json;
use std::sync::{LazyLock, RwLock};

static PLACE_DB: LazyLock<RwLock<Option<GeoNames>>> = LazyLock::new(|| RwLock::new(None));

fn extract_json_bytes(v: &serde_json::Value) -> Option<Vec<u8>> {
    let arr = v["bytes"].as_array()?;
    let mut out = Vec::with_capacity(arr.len());
    for item in arr {
        let n = item.as_u64()?;
        if n > 255 {
            return None;
        }
        out.push(n as u8);
    }
    Some(out)
}

/// Import a GeoNames cities dump from a file path, inline text, or byte array.
/// Input JSON: `{"path":"/path/to/cities15000.txt"}` or `{"cities_txt":"..."}` or `{"bytes":[...]}`
/// Output JSON: `{"ok":true,"count":N}`
pub fn place_import_dump(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid import_dump payload: {e}"))?;
    let bytes = if let Some(path) = v["path"].as_str() {
        std::fs::read(path).map_err(|e| format!("cannot read file: {e}"))?
    } else if let Some(txt) = v["cities_txt"].as_str() {
        txt.as_bytes().to_vec()
    } else if let Some(raw) = extract_json_bytes(&v) {
        raw
    } else {
        return Err("path, cities_txt, or bytes required".to_string());
    };
    let db = GeoNames::from_text(&bytes).map_err(|e| format!("import failed: {e}"))?;
    let count = db.len();
    let mut guard = PLACE_DB
        .write()
        .map_err(|_| "place DB lock poisoned".to_string())?;
    *guard = Some(db);
    Ok(serde_json::json!({"ok": true, "count": count}).to_string())
}

/// Get the status of the place database.
/// Output JSON: `{"available":true,"count":N}` or `{"available":false,"count":0}`
pub fn place_status() -> Result<String, String> {
    let guard = PLACE_DB
        .read()
        .map_err(|_| "place DB lock poisoned".to_string())?;
    match guard.as_ref() {
        Some(db) => Ok(serde_json::json!({"available": true, "count": db.len()}).to_string()),
        None => Ok(serde_json::json!({"available": false, "count": 0}).to_string()),
    }
}

/// Reverse geocode a lat/lon against a GeoNames dump (inline or persisted).
/// Input JSON: `{"lat":51.5074,"lon":-0.1278,"max_km":50,"cities_txt":"..."}` (`cities_txt` optional if imported)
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
    let point = LatLon { lat, lon };

    let place = if let Some(cities_txt) = v["cities_txt"].as_str() {
        let db = GeoNames::from_text(cities_txt.as_bytes())
            .map_err(|e| format!("import failed: {e}"))?;
        db.nearest(point, max_km)
    } else {
        let guard = PLACE_DB
            .read()
            .map_err(|_| "place DB lock poisoned".to_string())?;
        guard.as_ref().and_then(|db| db.nearest(point, max_km))
    };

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
/// Input JSON: `{"gpx":"<gpx>...</gpx>"}`, `{"path":"/path/to/track.gpx"}`, or `{"bytes":[...]}`
/// Output JSON: array of `{lat,lon,elevation,timestamp,name}`
pub fn place_parse_gpx(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid parse_gpx payload: {e}"))?;
    let bytes = if let Some(gpx) = v["gpx"].as_str() {
        gpx.as_bytes().to_vec()
    } else if let Some(path) = v["path"].as_str() {
        std::fs::read(path).map_err(|e| format!("cannot read file: {e}"))?
    } else if let Some(raw) = extract_json_bytes(&v) {
        raw
    } else {
        return Err("gpx, path, or bytes required".to_string());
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn place_import_dump_persists_db_and_reverse_geocodes_without_inline_text() {
        let sample = "2643743\tLondon\tLondon\t\t51.50853\t-0.12574\tP\tPPLC\tGB\t\tENG\t\t\t\t8961989\t\t25\tEurope/London\t2024-01-01\n";
        let res = place_import_dump(&serde_json::json!({"cities_txt": sample}).to_string())
            .expect("import dump");
        let v: serde_json::Value = serde_json::from_str(&res).expect("json");
        assert_eq!(v["ok"], true);
        assert_eq!(v["count"], 1);

        let status: serde_json::Value =
            serde_json::from_str(&place_status().expect("status")).expect("json");
        assert_eq!(status["available"], true);
        assert_eq!(status["count"], 1);

        let rev =
            place_reverse_geocode(&serde_json::json!({"lat": 51.5074, "lon": -0.1278}).to_string())
                .expect("reverse geocode");
        let rev_v: serde_json::Value = serde_json::from_str(&rev).expect("json");
        assert_eq!(rev_v["name"], "London");
        assert_eq!(rev_v["country"], "GB");
    }

    #[test]
    fn place_parse_gpx_accepts_bytes_array() {
        let gpx = br#"<gpx version="1.1"><trk><trkseg><trkpt lat="51.5" lon="-0.1"><time>2026-04-12T09:10:00Z</time></trkpt></trkseg></trk></gpx>"#;
        let bytes: Vec<u8> = gpx.to_vec();
        let res = place_parse_gpx(&serde_json::json!({"bytes": bytes}).to_string())
            .expect("parse gpx bytes");
        let arr: serde_json::Value = serde_json::from_str(&res).expect("json");
        assert_eq!(arr.as_array().expect("array").len(), 1);
    }
}
