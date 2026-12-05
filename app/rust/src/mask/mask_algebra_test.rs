use crate::mask::{join_add, join_intersect, join_subtract};

#[test]
fn mask_join_add_is_max() {
    let a = vec![0.2f32, 0.8];
    let c = vec![0.5f32, 0.3];
    let result = join_add(&a, &c);
    assert!((result[0] - 0.5).abs() < 1e-6);
    assert!((result[1] - 0.8).abs() < 1e-6);
}

#[test]
fn mask_join_subtract_is_a_times_1_minus_c() {
    let a = vec![0.2f32, 0.8];
    let c = vec![0.5f32, 0.3];
    let result = join_subtract(&a, &c);
    assert!((result[0] - 0.1).abs() < 1e-6);
    assert!((result[1] - 0.56).abs() < 1e-6);
}

#[test]
fn mask_join_intersect_is_a_times_c() {
    let a = vec![0.2f32, 0.8];
    let c = vec![0.5f32, 0.3];
    let result = join_intersect(&a, &c);
    assert!((result[0] - 0.1).abs() < 1e-6);
    assert!((result[1] - 0.24).abs() < 1e-6);
}
