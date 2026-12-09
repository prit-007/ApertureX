use crate::raw::DenoiseTwin;
use std::sync::Arc;

#[test]
fn denoise_twin_image_for_memoizes_per_amount() {
    let base = Arc::new(vec![0.2f32; 16]);
    let denoised = Arc::new(vec![0.8f32; 16]);
    let twin = DenoiseTwin::new(base, denoised);

    let m1 = twin.image_for(0.5);
    let m2 = twin.image_for(0.5);
    let m3 = twin.image_for(0.75);

    assert!(Arc::ptr_eq(&m1, &m2));
    assert!(!Arc::ptr_eq(&m1, &m3));
    assert!((m1[0] - 0.5).abs() < 1e-5);
    assert!((m3[0] - 0.65).abs() < 1e-5);
}
