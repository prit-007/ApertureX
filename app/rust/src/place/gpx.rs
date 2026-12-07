//! GPX track parsing for offline place tagging.
//!
//! Parses `<trkpt>` / `<rtept>` / `<wpt>` elements with ISO-8601 timestamps
//! and matches photos to the nearest track point by capture time.

/// A single track point from a GPX file.
#[derive(Clone, Debug, PartialEq)]
pub struct TrackPoint {
    pub lat: f64,
    pub lon: f64,
    pub elevation: Option<f64>,
    pub timestamp: String,
    pub name: Option<String>,
}

/// Parse a GPX document and return all track/route/waypoints sorted by timestamp.
#[allow(clippy::while_let_loop)]
pub fn parse_gpx(bytes: &[u8]) -> Result<Vec<TrackPoint>, String> {
    let text = std::str::from_utf8(bytes).map_err(|e| format!("invalid UTF-8: {e}"))?;
    if !text.contains("<gpx") {
        return Err("malformed GPX: missing <gpx> root element".to_string());
    }

    // Minimal XML parsing without a full XML crate dependency
    let mut points: Vec<TrackPoint> = Vec::new();

    // Find all <trkpt>, <rtept>, <wpt> elements
    let mut search_from = 0;
    loop {
        let pt_start = match find_next_tag(text, search_from, "trkpt")
            .or_else(|| find_next_tag(text, search_from, "rtept"))
            .or_else(|| find_next_tag(text, search_from, "wpt"))
        {
            Some(p) => p,
            None => break,
        };

        // Extract lat/lon attributes from the opening tag
        let tag_end = text[pt_start..]
            .find('>')
            .map(|i| pt_start + i)
            .ok_or_else(|| "malformed GPX: tag without closing >".to_string())?;
        let tag_contents = &text[pt_start..tag_end];

        let lat = extract_attr(tag_contents, "lat")
            .and_then(|v| v.parse::<f64>().ok())
            .ok_or_else(|| "GPX point missing lat attribute".to_string())?;
        let lon = extract_attr(tag_contents, "lon")
            .and_then(|v| v.parse::<f64>().ok())
            .ok_or_else(|| "GPX point missing lon attribute".to_string())?;

        // Extract just the tag name (e.g., "trkpt") from the opening tag
        let tag_name = tag_contents[1..]
            .split_whitespace()
            .next()
            .ok_or_else(|| "malformed GPX: empty tag".to_string())?;

        let (inner, next_pos) = if tag_contents.trim_end().ends_with('/') {
            ("", tag_end + 1)
        } else {
            let close_tag = format!("</{}>", tag_name);
            let close_pos = text[tag_end + 1..]
                .find(&close_tag)
                .map(|i| tag_end + 1 + i)
                .ok_or_else(|| format!("malformed GPX: missing {}", close_tag))?;
            (&text[tag_end + 1..close_pos], close_pos + close_tag.len())
        };

        let elevation = extract_child(inner, "ele").and_then(|v| v.parse::<f64>().ok());
        let timestamp = extract_child(inner, "time").unwrap_or_default().to_string();
        let name = extract_child(inner, "name");

        points.push(TrackPoint {
            lat,
            lon,
            elevation,
            timestamp,
            name,
        });

        search_from = next_pos;
    }

    // Sort by timestamp
    points.sort_by(|a, b| a.timestamp.cmp(&b.timestamp));

    Ok(points)
}

/// Find the next occurrence of an opening tag like `<trkpt` (with optional attributes).
fn find_next_tag(text: &str, from: usize, tag_name: &str) -> Option<usize> {
    let search = format!("<{}", tag_name);
    text[from..].find(&search).map(|i| from + i)
}

/// Extract an attribute value from an XML tag string.
fn extract_attr(tag: &str, attr: &str) -> Option<String> {
    let pattern = format!("{}=", attr);
    let start = tag.find(&pattern)? + pattern.len();
    let rest = &tag[start..];
    let quote = rest.chars().next()?;
    let rest = &rest[1..];
    let end = rest.find(quote)?;
    Some(rest[..end].to_string())
}

/// Extract a child element's text content.
fn extract_child(xml: &str, child: &str) -> Option<String> {
    let open = format!("<{}>", child);
    let close = format!("</{}>", child);
    let start = xml.find(&open)? + open.len();
    let end = xml[start..].find(&close)?;
    Some(xml[start..start + end].to_string())
}

/// Match a photo's capture time to the nearest track point.
pub fn match_track_point<'a>(
    track: &'a [TrackPoint],
    capture_time: &str,
) -> Option<&'a TrackPoint> {
    if track.is_empty() {
        return None;
    }

    // Binary search for the closest timestamp
    let mut best: Option<(&'a TrackPoint, u64)> = None;

    for point in track {
        let diff = time_diff_seconds(capture_time, &point.timestamp);
        match &mut best {
            None => best = Some((point, diff)),
            Some((best_pt, best_diff)) if diff < *best_diff => {
                *best_pt = point;
                *best_diff = diff;
            }
            _ => {}
        }
    }

    best.map(|(p, _)| p)
}

/// Compute absolute time difference in seconds between two ISO-8601 timestamps.
fn time_diff_seconds(a: &str, b: &str) -> u64 {
    let parse_ts = |ts: &str| -> Option<u64> {
        // Expected format: 2026-04-12T09:15:00Z
        let year: u64 = ts.get(0..4)?.parse().ok()?;
        let month: u64 = ts.get(5..7)?.parse().ok()?;
        let day: u64 = ts.get(8..10)?.parse().ok()?;
        let hour: u64 = ts.get(11..13)?.parse().ok()?;
        let minute: u64 = ts.get(14..16)?.parse().ok()?;
        let second: u64 = ts.get(17..19)?.parse().ok()?;

        // Days since epoch (approximate, ignoring leap seconds)
        let days = year * 365 + year / 4 - year / 100
            + year / 400
            + match month {
                1 => 0,
                2 => 31,
                3 => 59,
                4 => 90,
                5 => 120,
                6 => 151,
                7 => 181,
                8 => 212,
                9 => 243,
                10 => 273,
                11 => 304,
                12 => 334,
                _ => 0,
            }
            + day
            - 1;

        Some(days * 86400 + hour * 3600 + minute * 60 + second)
    };

    let ta = parse_ts(a).unwrap_or(0);
    let tb = parse_ts(b).unwrap_or(0);
    ta.abs_diff(tb)
}

#[cfg(test)]
mod tests {
    use super::*;

    const GPX_SAMPLE: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test">
  <trk>
    <name>Test Track</name>
    <trkseg>
      <trkpt lat="51.5074" lon="-0.1278">
        <ele>35.0</ele>
        <time>2026-04-12T09:00:00Z</time>
      </trkpt>
      <trkpt lat="51.5100" lon="-0.1300">
        <ele>40.0</ele>
        <time>2026-04-12T09:15:00Z</time>
      </trkpt>
      <trkpt lat="51.5200" lon="-0.1400">
        <ele>45.0</ele>
        <time>2026-04-12T09:30:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>"#;

    #[test]
    fn parse_gpx_reads_track_points_with_timestamps() {
        let track = parse_gpx(GPX_SAMPLE.as_bytes()).expect("should parse GPX");
        assert_eq!(track.len(), 3);
        assert!(track[0].timestamp <= track[1].timestamp);
        assert!(track[1].timestamp <= track[2].timestamp);
    }

    #[test]
    fn parse_gpx_extracts_elevation() {
        let track = parse_gpx(GPX_SAMPLE.as_bytes()).expect("should parse GPX");
        assert!((track[0].elevation.unwrap_or(0.0) - 35.0).abs() < 0.01);
        assert!((track[1].elevation.unwrap_or(0.0) - 40.0).abs() < 0.01);
    }

    #[test]
    fn parse_gpx_extracts_coordinates() {
        let track = parse_gpx(GPX_SAMPLE.as_bytes()).expect("should parse GPX");
        assert!((track[0].lat - 51.5074).abs() < 0.0001);
        assert!((track[0].lon - (-0.1278)).abs() < 0.0001);
    }

    #[test]
    fn photo_is_matched_to_nearest_track_point_by_capture_time() {
        let track = parse_gpx(GPX_SAMPLE.as_bytes()).expect("should parse GPX");
        let hit = match_track_point(&track, "2026-04-12T09:10:00Z");
        assert!(hit.is_some());
        let point = hit.unwrap();
        assert_eq!(point.timestamp, "2026-04-12T09:15:00Z");
    }

    #[test]
    fn parse_gpx_rejects_invalid_xml() {
        let result = parse_gpx(b"not valid gpx");
        assert!(result.is_err());
    }

    #[test]
    fn parse_gpx_empty_returns_empty_track() {
        let result = parse_gpx(b"<?xml version=\"1.0\"?><gpx version=\"1.1\"></gpx>");
        assert!(result.is_ok());
        let track = result.unwrap();
        assert!(track.is_empty());
    }
}
