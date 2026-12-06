use crate::advanced::{
    parse_cube_lut, read_xmp_sidecar, settings_hash64, write_xmp_sidecar, XmpPrefs, XmpSidecarData,
};

#[test]
fn xmp_sidecar_round_trip() {
    let data = XmpSidecarData {
        exposure: 1.25,
        contrast: 0.35,
        treatment: "bw".into(),
        process_version: 7,
        rating: 4,
    };
    let xml = write_xmp_sidecar(&data);
    let parsed = read_xmp_sidecar(&xml).expect("parse xmp");
    assert!((parsed.exposure - 1.25).abs() < 1e-4);
    assert!((parsed.contrast - 0.35).abs() < 1e-4);
    assert_eq!(parsed.treatment, "bw");
    assert_eq!(parsed.process_version, 7);
    assert_eq!(parsed.rating, 4);
    assert!(XmpPrefs::default().auto_write);
}

#[test]
fn camera_profile_cube_parse() {
    let cube = "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n";
    let (size, entries) = parse_cube_lut(cube).expect("parse cube");
    assert_eq!(size, 2);
    assert_eq!(entries.len(), 8);
}

#[test]
fn settings_hash_changes_on_edit() {
    let h1 = settings_hash64("[\"exposure\",0.0]".into());
    let h2 = settings_hash64("[\"exposure\",1.0]".into());
    assert_ne!(h1, h2, "changing any setting must change the hash");
    let h3 = settings_hash64("[\"contrast\",0.0]".into());
    assert_ne!(h1, h3, "a different setting must change the hash");
}
