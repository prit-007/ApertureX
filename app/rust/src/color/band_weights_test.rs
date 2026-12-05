use crate::color::{band_hues, band_weights};

#[test]
fn band_weights_partition_of_unity() {
    for deg in 0..360 {
        let h = (deg as f32).to_radians();
        let w = band_weights(h);
        let sum: f32 = w.iter().sum();
        assert!(
            (sum - 1.0).abs() < 1e-4,
            "at {deg} deg, sum of weights = {sum}"
        );
    }
}

#[test]
fn band_weights_at_center() {
    let hues = band_hues();
    for (idx, &center_h) in hues.iter().enumerate() {
        let w = band_weights(center_h);
        assert!(
            w[idx] > 0.99,
            "at band {idx} center ({center_h}), weight = {}",
            w[idx]
        );
    }
}
