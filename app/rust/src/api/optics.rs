//! Optics API wrappers across flutter_rust_bridge.

use crate::optics::{self, OpticsParams};

/// The full optics pass (lateral CA removal → longitudinal defringe).
#[allow(clippy::too_many_arguments)]
pub fn optics_apply(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    remove_chromatic_aberration: bool,
    defringe_purple_amount: f32,
    defringe_purple_hue_min: f32,
    defringe_purple_hue_max: f32,
    defringe_green_amount: f32,
    defringe_green_hue_min: f32,
    defringe_green_hue_max: f32,
    profile_corrections: bool,
    profile_distortion: f32,
    profile_vignetting: f32,
) -> Vec<u8> {
    optics::apply_optics(
        &rgba,
        width as usize,
        height as usize,
        OpticsParams {
            remove_chromatic_aberration,
            defringe_purple_amount,
            defringe_purple_hue_min,
            defringe_purple_hue_max,
            defringe_green_amount,
            defringe_green_hue_min,
            defringe_green_hue_max,
            profile_corrections,
            profile_distortion,
            profile_vignetting,
        },
    )
}

/// Applies longitudinal defringe alone.
#[allow(clippy::too_many_arguments)]
pub fn optics_defringe(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    purple_amount: f32,
    purple_min: f32,
    purple_max: f32,
    green_amount: f32,
    green_min: f32,
    green_max: f32,
) -> Vec<u8> {
    optics::apply_defringe(
        &rgba,
        width as usize,
        height as usize,
        purple_amount,
        purple_min,
        purple_max,
        green_amount,
        green_min,
        green_max,
    )
}

/// Applies lateral chromatic aberration correction alone.
pub fn optics_lateral_ca(rgba: Vec<u8>, width: u32, height: u32) -> Vec<u8> {
    optics::apply_lateral_ca(&rgba, width as usize, height as usize)
}

/// Applies lens profile geometric distortion and vignetting correction alone.
pub fn optics_lens_profile(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    distortion: f32,
    vignetting: f32,
) -> Vec<u8> {
    optics::apply_lens_profile(
        &rgba,
        width as usize,
        height as usize,
        distortion,
        vignetting,
    )
}

/// Matches a shot against a lensfun XML database (Phase 23) and returns JSON `{matched, camera, lens, crop}`.
pub fn optics_match_lens(
    xml_bytes: Vec<u8>,
    exif_strings: Vec<String>,
    focal: f64,
    aperture: f64,
) -> Result<String, String> {
    let db = crate::optics::lensdb::LensDb::from_xml(&xml_bytes)?;
    let shot = crate::optics::lensdb::Shot {
        exif: exif_strings,
        focal,
        aperture,
    };
    if let Some(p) = db.match_shot(&shot) {
        let camera = p.camera.clone();
        let lens = p.lens.clone();
        let crop = p.crop;
        optics::set_active_lens_profile(Some((p.clone(), focal, aperture)));
        Ok(serde_json::json!({
            "matched": true,
            "camera": camera,
            "lens": lens,
            "crop": crop,
        })
        .to_string())
    } else {
        optics::set_active_lens_profile(None);
        Ok(serde_json::json!({ "matched": false }).to_string())
    }
}

/// Clears any active matched lens profile so `apply_lens_profile` falls back to default curves.
pub fn optics_clear_lens_profile() {
    optics::set_active_lens_profile(None);
}
