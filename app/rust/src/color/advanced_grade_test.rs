use crate::advanced::{HdrEdit, Treatment};
use crate::color::{apply_advanced, bake_lut3d_curves_advanced, AdvancedGrade, GradeParams};

#[test]
fn bw_treatment_produces_neutral_pixels() {
    let adv = AdvancedGrade {
        treatment: Treatment::Bw,
        bw_mix: [0.0; 8],
        hdr: HdrEdit::default(),
    };
    let out = apply_advanced([0.8, 0.3, 0.1], &adv);
    assert!(
        (out[0] - out[1]).abs() <= 0.002 && (out[1] - out[2]).abs() <= 0.002,
        "{out:?}"
    );
}

#[test]
fn bw_mix_shifts_band_luminance() {
    let flat = apply_advanced(
        [0.9, 0.5, 0.1],
        &AdvancedGrade {
            treatment: Treatment::Bw,
            bw_mix: [0.0; 8],
            hdr: HdrEdit::default(),
        },
    );
    let red = apply_advanced(
        [0.9, 0.5, 0.1],
        &AdvancedGrade {
            treatment: Treatment::Bw,
            bw_mix: [0.8, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            hdr: HdrEdit::default(),
        },
    );
    assert!(
        (red[0] - flat[0]).abs() > 0.01,
        "mix must change the tone: {red:?} vs {flat:?}"
    );
}

#[test]
fn bake_lut3d_curves_advanced_includes_bw_treatment() {
    let adv = AdvancedGrade {
        treatment: Treatment::Bw,
        bw_mix: [0.0; 8],
        hdr: HdrEdit::default(),
    };
    let lut = bake_lut3d_curves_advanced(5, GradeParams::default(), None, &[0.0; 24], &adv);
    assert!(lut
        .as_chunks::<4>()
        .0
        .iter()
        .all(|px| px[0] == px[1] && px[1] == px[2]));
}
