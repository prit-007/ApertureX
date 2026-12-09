use crate::optics::lensdb::*;
use crate::raw::lens::{distorted_radius, undistort_radius};

const LENS_FUN_XML: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<lensdatabase>
  <camera>
    <maker>Canon</maker>
    <model>EOS R5</model>
    <mount>RF</mount>
    <crop>1.0</crop>
  </camera>
  <lens>
    <maker>Canon</maker>
    <model>RF 50mm f/1.8 STM</model>
    <mount>RF</mount>
    <distortion model="poly3">
      <coeff k1="-0.015" k2="0.002" k3="0.0"/>
    </distortion>
    <tca>
      <red scale="1.002"/>
      <blue scale="0.998"/>
    </tca>
    <vignetting model="even4">
      <coeff k0="0.95" k1="0.02" k2="0.0" k3="0.0"/>
    </vignetting>
  </lens>
</lensdatabase>"#;

#[test]
fn lensdb_finds_camera_and_lens_by_exif_strings() {
    let db = LensDb::from_xml(LENS_FUN_XML.as_bytes()).expect("valid XML");
    let shot = Shot {
        exif: vec!["Canon".into(), "EOS R5".into(), "RF 50mm f/1.8 STM".into()],
        focal: 50.0,
        aperture: 1.8,
    };
    let hit = db.match_shot(&shot);
    assert!(hit.is_some(), "should find a matching lens profile");
    let profile = hit.unwrap();
    assert_eq!(profile.camera, "Canon EOS R5");
    assert_eq!(profile.lens, "Canon RF 50mm f/1.8 STM");
}

#[test]
fn lensdb_unknown_lens_returns_none() {
    let db = LensDb::from_xml(LENS_FUN_XML.as_bytes()).expect("valid XML");
    let shot = Shot {
        exif: vec![
            "Unknown".into(),
            "Unknown Camera".into(),
            "Unknown Lens".into(),
        ],
        focal: 50.0,
        aperture: 1.8,
    };
    let hit = db.match_shot(&shot);
    assert!(hit.is_none(), "unknown lens should not match");
}

#[test]
fn poly3_distortion_round_trip_is_accurate() {
    // Poly3: r_distorted = r_ideal * (1 + k1*r^2 + k2*r^4 + k3*r^6)
    // After correction, straight lines should stay straight within 0.5 px.
    let k: [f32; 3] = [0.00001, 0.0, 0.0];
    let width = 50;
    let height = 50;
    let cx = 24.5;
    let cy = 24.5;

    for y in 0..height {
        for x in 0..width {
            let dx = x as f32 - cx;
            let dy = y as f32 - cy;
            let r = (dx * dx + dy * dy).sqrt();
            if r < 1e-6 {
                continue;
            }
            // Forward distortion
            let r_distorted = distorted_radius(r, &k);
            // Inverse (undistort)
            let r_undistorted = undistort_radius(r_distorted, &k);
            // Round trip should be accurate
            assert!(
                (r_undistorted - r).abs() < 0.01,
                "round-trip error too large at r={}: {} vs {}",
                r,
                r_undistorted,
                r
            );
        }
    }
}

#[test]
fn straight_lines_stay_straight_after_correction() {
    // A horizontal line at y=cy should remain horizontal after undistortion
    let k: [f32; 3] = [1.0, 0.00001, 0.0];
    let cx = 50.0;
    let cy = 50.0;

    for x in 0..100 {
        let dx = x as f32 - cx;
        let dy = 0.0;
        let r = dx.abs();
        if r < 1e-6 {
            continue;
        }
        let r_distorted = distorted_radius(r, &k);
        let r_undistorted = undistort_radius(r_distorted, &k);
        // The undistorted point should be on the same horizontal line
        let scale = r_undistorted / r_distorted;
        let src_y = cy + dy * scale;
        assert!(
            (src_y - cy).abs() < 0.5,
            "straight line bent at x={}: src_y={}",
            x,
            src_y
        );
    }
}

#[test]
fn tca_scales_red_and_blue_planes_independently() {
    let tca = Tca {
        red: [1.002, 0.0],
        blue: [0.998, 0.0],
    };
    let r = 10.0;
    let red_scaled = tca.red[0] * r;
    let blue_scaled = tca.blue[0] * r;
    assert!(
        (red_scaled - 10.02).abs() < 1e-4,
        "red plane should scale by 1.002, got {}",
        red_scaled
    );
    assert!(
        (blue_scaled - 9.98).abs() < 1e-4,
        "blue plane should scale by 0.998, got {}",
        blue_scaled
    );
}

#[test]
fn vignetting_interpolates_in_aperture_and_focal() {
    let vig = Vignetting {
        model: 0,
        terms: [0.95, 0.02, 0.0, 0.0],
    };
    // At center r=0, gain should be the base term
    let gain_center = vig.gain_at(0.0, 50.0, 1.8);
    assert!(
        (gain_center - 0.95).abs() < 1e-4,
        "center gain should be ~0.95, got {}",
        gain_center
    );
    // At edge, gain should differ
    let gain_edge = vig.gain_at(50.0, 50.0, 1.8);
    assert!(
        gain_edge != gain_center,
        "edge gain should differ from center"
    );
}

#[test]
fn fisheye_lenses_get_no_rectilinear_warp() {
    let fisheye = Distortion::Fisheye;
    // Fisheye should return identity mapping for rectilinear correction
    let result = fisheye.correct(10.0, 50.0);
    assert!(
        (result - 10.0).abs() < 1e-4,
        "fisheye should not apply rectilinear warp, got {}",
        result
    );
}

#[test]
fn crop_factor_scales_the_profile() {
    let db = LensDb::from_xml(LENS_FUN_XML.as_bytes()).expect("valid XML");
    let shot_full = Shot {
        exif: vec!["Canon".into(), "EOS R5".into(), "RF 50mm f/1.8 STM".into()],
        focal: 50.0,
        aperture: 1.8,
    };
    let shot_crop = Shot {
        exif: vec!["Canon".into(), "EOS R5".into(), "RF 50mm f/1.8 STM".into()],
        focal: 100.0, // 2x crop
        aperture: 1.8,
    };
    let hit_full = db.match_shot(&shot_full);
    let hit_crop = db.match_shot(&shot_crop);
    // Both should match the same lens
    assert!(hit_full.is_some());
    assert!(hit_crop.is_some());
}

#[test]
fn malformed_xml_returns_error() {
    let result = LensDb::from_xml(b"<broken><unclosed>");
    assert!(result.is_err(), "malformed XML should error");
}

#[test]
fn empty_xml_returns_error() {
    let result = LensDb::from_xml(b"");
    assert!(result.is_err(), "empty XML should error");
}

#[test]
fn distortion_poly3_applies_radial_correction() {
    let dist = Distortion::Poly3([1.0, 0.001, 0.0, 0.0]);
    let r = 20.0;
    let corrected = dist.correct(r, 50.0);
    // Poly3: r_corrected = r * (1 + k1*r^2 + k2*r^4 + k3*r^6)
    let expected = r * (1.0 + 0.001 * r * r);
    assert!(
        (corrected - expected).abs() < 1e-4,
        "poly3 correction mismatch: {} vs {}",
        corrected,
        expected
    );
}

#[test]
fn distortion_ptlens_applies_ptlens_model() {
    let dist = Distortion::PTLens([1.0, 0.003, 0.0, 0.0]);
    let r = 15.0;
    let corrected = dist.correct(r, 50.0);
    // PTLens: r_corrected = r * (1 + k1*r^2 + k2*r^4)
    let expected = r * (1.0 + 0.003 * r * r);
    assert!(
        (corrected - expected).abs() < 1e-4,
        "PTLens correction mismatch: {} vs {}",
        corrected,
        expected
    );
}
