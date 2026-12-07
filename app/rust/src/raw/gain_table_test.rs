use crate::raw::gaintable::*;

#[test]
fn gain_table_tone_maps_local_exposure() {
    // A bright patch under a strong gain table should be compressed relative to mid-grey
    let gain_table = GainTable {
        regions: vec![GainRegion {
            x: 0,
            y: 0,
            w: 1,
            h: 1,
            gain: 0.5, // strong attenuation on top-left pixel only
        }],
        width: 4,
        height: 4,
    };

    // Bright pixel at top-left (0,0), others mid-grey
    let mut pixels = vec![
        // row 0
        0.9, 0.9, 0.9, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, // row 1
        0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, // row 2
        0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, // row 3
        0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5,
    ];

    apply_gain_table(&mut pixels, 4, 4, &gain_table);

    // Top-left pixel (0,0) should be attenuated (0.9 * 0.5 = 0.45)
    assert!(
        (pixels[0] - 0.45).abs() < 1e-4,
        "bright pixel should be attenuated to {}",
        pixels[0]
    );
    // Other pixels should be unchanged (outside region)
    assert!(
        (pixels[3] - 0.5).abs() < 1e-4,
        "outside region should be unchanged"
    );
    assert!(
        (pixels[12] - 0.5).abs() < 1e-4,
        "outside region should be unchanged"
    );
}

#[test]
fn gain_table_empty_is_noop() {
    let mut pixels = vec![0.5; 48];
    let original = pixels.clone();
    let gain_table = GainTable {
        regions: vec![],
        width: 4,
        height: 4,
    };
    apply_gain_table(&mut pixels, 4, 4, &gain_table);
    assert_eq!(pixels, original);
}

#[test]
fn opcode_list_2_applies_wb_and_color_transforms() {
    // DNG OpcodeList2: tag-based operations
    // Opcode 1 = White Balance, Opcode 2 = Color Matrix
    let ops: Vec<DngOpcode> = vec![
        DngOpcode::WhiteBalance([1.2, 1.0, 0.8]),
        DngOpcode::ColorMatrix([[0.7, 0.2, 0.0], [0.1, 0.8, 0.1], [0.0, 0.1, 0.9]]),
    ];

    let result = apply_opcode_list_2(&ops);
    assert!(result.is_ok(), "opcode list 2 should apply");
    let applied = result.unwrap();
    assert!(applied.wb_applied, "WB should be applied");
    assert!(
        applied.color_matrix_applied,
        "color matrix should be applied"
    );
}
