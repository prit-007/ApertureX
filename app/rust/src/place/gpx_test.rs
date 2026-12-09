use crate::place::gpx::*;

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
    assert!((track[0].elevation - 35.0).abs() < 0.01);
    assert!((track[1].elevation - 40.0).abs() < 0.01);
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
    // Photo taken at 09:10:00 is closest to 09:00:00 (10 min) vs 09:15:00 (5 min)
    // Actually 09:15:00 is closer (5 min vs 10 min)
    let hit = match_track_point(&track, "2026-04-12T09:10:00Z");
    assert!(hit.is_some());
    let point = hit.unwrap();
    // 09:10 is 10 min from 09:00 and 5 min from 09:15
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
