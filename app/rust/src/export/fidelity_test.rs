use crate::api::color::{ColorParams, CurveParams};
use crate::api::export::{export_full_encoded, C2paExportSpec, ExportBrandingSpec, ExportSpec};

fn default_spec() -> ExportSpec {
    ExportSpec {
        format_name: "jpeg".to_string(),
        flip_h: false,
        flip_v: false,
        turns: 0,
        angle: 0.0,
        crop_l: 0.0,
        crop_t: 0.0,
        crop_r: 1.0,
        crop_b: 1.0,
        perspective_x: 0.0,
        perspective_y: 0.0,
        skew_x: 0.0,
        skew_y: 0.0,
        vertical: 0.0,
        horizontal: 0.0,
        aspect: 0.0,
        scale: 1.0,
        offset_x: 0.0,
        offset_y: 0.0,
        shadows: 0.0,
        highlights: 0.0,
        clarity: 0.0,
        texture: 0.0,
        sharpen: 0.0,
        sharpen_radius: 1.0,
        sharpen_detail: 0.25,
        sharpen_masking: 0.0,
        denoise_luma: 0.0,
        denoise_chroma: 0.0,
        ai_denoise: 0.0,
        dehaze: 0.0,
        vignette: 0.0,
        vignette_midpoint: 0.5,
        vignette_feather: 0.5,
        vignette_roundness: 0.0,
        vignette_highlights: 0.0,
        grain: 0.0,
        grain_size: 0.25,
        grain_roughness: 0.5,
        film_halation: 0.0,
        film_halation_radius: 0.5,
        film_halation_threshold: 0.8,
        film_bloom: 0.0,
        film_bloom_radius: 0.5,
        film_bloom_threshold: 0.75,
        film_dust: 0.0,
        film_scratches: 0.0,
        shader_lab_preset: 0,
        shader_param1: 0.0,
        shader_param2: 0.0,
        shader_param3: 0.0,
        output_sharpen_media: 0,
        output_sharpen: 0.0,
        remove_chromatic_aberration: false,
        defringe_purple_amount: 0.0,
        defringe_purple_hue_min: 0.70,
        defringe_purple_hue_max: 0.95,
        defringe_green_amount: 0.0,
        defringe_green_hue_min: 0.17,
        defringe_green_hue_max: 0.50,
        profile_corrections: false,
        profile_distortion: 1.0,
        profile_vignetting: 1.0,
        blur_enabled: false,
        blur_amount: 0.0,
        blur_focal_point: 0.5,
        blur_focal_range: 0.2,
        blur_bokeh_shape: 0,
        blur_bokeh_boost: 0.0,
        blur_background_blur: false,
        blur_sample_count: 12,
        quality: 90,
        max_dim: 0,
        band_rows: 16,
        cancel_token: 0,
        color_space: 0,
        ultra_hdr: false,
        hdr_headroom: 2.0,
        lut_atlas: Vec::new(),
        lut_size: 0,
        treatment: 0,
        bw_mix: Vec::new(),
        hdr_max_ev: 0.0,
        hdr_sdr_brightness: 0.0,
        hdr_sdr_contrast: 0.0,
        hdr_sdr_highlights: 0.0,
        hdr_sdr_shadows: 0.0,
        hdr_sdr_whites: 0.0,
        hdr_sdr_clarity: 0.0,
        redeye_spots: Vec::new(),
    }
}

fn color_params(exposure: f32) -> ColorParams {
    ColorParams {
        exposure,
        contrast: 0.0,
        highlights: 0.0,
        shadows: 0.0,
        whites: 0.0,
        blacks: 0.0,
        temperature: 0.0,
        tint: 0.0,
        vibrance: 0.0,
        saturation: 0.0,
        grade_shadow_hue: 0.0,
        grade_shadow_sat: 0.0,
        grade_shadow_lum: 0.0,
        grade_mid_hue: 0.0,
        grade_mid_sat: 0.0,
        grade_mid_lum: 0.0,
        grade_highlight_hue: 0.0,
        grade_highlight_sat: 0.0,
        grade_highlight_lum: 0.0,
        grade_global_hue: 0.0,
        grade_global_sat: 0.0,
        grade_global_lum: 0.0,
        grade_blending: 0.5,
        grade_balance: 0.0,
    }
}

fn curve_params() -> CurveParams {
    CurveParams {
        master: vec![0.0, 0.0, 1.0, 1.0],
        red: vec![0.0, 0.0, 1.0, 1.0],
        green: vec![0.0, 0.0, 1.0, 1.0],
        blue: vec![0.0, 0.0, 1.0, 1.0],
    }
}

fn default_branding() -> ExportBrandingSpec {
    ExportBrandingSpec {
        enable_museum_frame: false,
        frame_theme: 0,
        exif_line1: String::new(),
        exif_line2: String::new(),
        enable_signature: false,
        signature_text: String::new(),
        signature_anchor: 0,
        signature_opacity: 0.0,
        signature_size_pct: 0.0,
        signature_inset_pct: 0.0,
        signature_color: 0,
        signature_drop_shadow: false,
        enable_logo: false,
        logo_bytes: Vec::new(),
        logo_anchor: 0,
        logo_opacity: 0.0,
        logo_scale_pct: 0.0,
        logo_inset_pct: 0.0,
        enable_tiled_watermark: false,
        tiled_text: String::new(),
        tiled_opacity: 0.0,
        tiled_size_pct: 0.0,
        tiled_spacing_pct: 0.0,
        enable_foss_badge: false,
    }
}

fn default_c2pa() -> C2paExportSpec {
    C2paExportSpec {
        enable_c2pa: false,
        device_private_key: Vec::new(),
        exif_summary: String::new(),
        recipe_json: String::new(),
    }
}

fn solid_rgba(w: u32, h: u32, r: u8, g: u8, b: u8) -> Vec<u8> {
    let mut out = Vec::with_capacity((w * h * 4) as usize);
    for _ in 0..(w * h) {
        out.extend_from_slice(&[r, g, b, 255]);
    }
    out
}

#[test]
fn export_encoded_png_carries_the_grade() {
    let src = solid_rgba(8, 8, 100, 80, 60);
    let res = export_full_encoded(
        src.clone(),
        8,
        8,
        default_spec(),
        vec![],
        vec![],
        color_params(2.0),
        curve_params(),
        vec![],
        vec![],
        default_branding(),
        default_c2pa(),
        "png".into(),
        95,
    )
    .expect("png export");
    assert_eq!(res.mime, "image/png");
    let (decoded, dw, dh) = crate::watermark::decode_png_rgba(&res.bytes).expect("valid png");
    assert_eq!((dw, dh), (8, 8));
    assert_ne!(decoded, src, "PNG export must contain the graded pixels");
}

#[test]
fn export_encoded_dng_is_rejected_with_a_clear_error() {
    let err = export_full_encoded(
        solid_rgba(4, 4, 10, 20, 30),
        4,
        4,
        default_spec(),
        vec![],
        vec![],
        color_params(0.0),
        curve_params(),
        vec![],
        vec![],
        default_branding(),
        default_c2pa(),
        "dng".into(),
        95,
    )
    .unwrap_err();
    assert!(err.contains("dng"), "error must name the format: {err}");
}

#[test]
fn export_encoded_unknown_format_errors() {
    let err = export_full_encoded(
        solid_rgba(4, 4, 10, 20, 30),
        4,
        4,
        default_spec(),
        vec![],
        vec![],
        color_params(0.0),
        curve_params(),
        vec![],
        vec![],
        default_branding(),
        default_c2pa(),
        "bmp".into(),
        95,
    )
    .unwrap_err();
    assert!(err.contains("unknown export format"), "{err}");
}

#[test]
fn export_single_matches_tiled_with_advanced_grade() {
    let recipe = crate::export_pipeline::ExportRecipe {
        geometry: crate::geometry::GeometrySpec::default(),
        optics: crate::optics::OpticsParams::default(),
        retouch: Vec::new(),
        blur: crate::blur::LensBlurParams::default(),
        precomputed_depth_map: None,
        depth_field: None,
        spatial: crate::spatial::SpatialParams::default(),
        layers: Vec::new(),
        grade: crate::color::GradeParams::default(),
        curves: crate::color::CurveSet::identity(),
        hsl: [0.0; 24],
        lut_atlas: Vec::new(),
        lut_size: 0,
        treatment: crate::advanced::Treatment::Bw,
        bw_mix: [0.5, 0.2, 0.0, -0.2, 0.0, 0.0, 0.0, 0.0],
        hdr: crate::advanced::HdrEdit {
            max_ev: 1.5,
            sdr_brightness: 0.1,
            sdr_contrast: 0.2,
            sdr_highlights: -0.2,
            sdr_shadows: 0.3,
            sdr_whites: 0.1,
            sdr_clarity: 0.2,
        },
        redeye: vec![crate::advanced::RedEyeSpot {
            x: 0.5,
            y: 0.5,
            radius: 0.25,
            darken: 0.8,
        }],
    };
    let src = solid_rgba(16, 16, 200, 60, 40);
    let single = crate::export_pipeline::run_export_single(&recipe, &src, 16, 16);
    let tiled = crate::export_pipeline::run_export_tiled(&recipe, &src, 16, 16, 4, None, None)
        .expect("tiled")
        .into_frame()
        .expect("frame");
    assert_eq!(
        single.rgba, tiled.rgba,
        "single and tiled exports must agree"
    );
    assert!(
        single
            .rgba
            .as_chunks::<4>()
            .0
            .iter()
            .all(|px| px[0] == px[1] && px[1] == px[2]),
        "B&W treatment must neutralize pixels in both single and tiled"
    );
}
