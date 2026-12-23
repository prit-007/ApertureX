use super::*;
use std::sync::Arc;

fn make_entry(src_ptr: usize, geo: u64, img: Arc<Vec<u8>>, width: u32, height: u32) -> CacheEntry {
    CacheEntry {
        src_ptr,
        geo,
        prepared: Prepared {
            img,
            width,
            height,
            log_l: None,
            base: None,
            clarity_blur: None,
            texture_blur: None,
            sharpen_blur: None,
            dark: None,
            chroma_blur: None,
            px_per_long: width.max(height) as f64,
        },
    }
}

#[test]
fn stage_cache_get_put_evicts_lru() {
    let cache = StageCache::new(2);
    let img_a = Arc::new(vec![1u8; 16]);
    let img_b = Arc::new(vec![2u8; 16]);
    let img_c = Arc::new(vec![3u8; 16]);

    cache.put(make_entry(100, 1, img_a, 2, 2));
    cache.put(make_entry(100, 2, img_b, 2, 2));
    cache.put(make_entry(100, 3, img_c, 2, 2)); // evicts (100, 1)

    assert!(cache.get(100, 1).is_none());
    assert!(cache.get(100, 2).is_some());
    assert!(cache.get(100, 3).is_some());
    assert_eq!(cache.len(), 2);
}

#[test]
fn stage_cache_bytes_counts_unique_buffers() {
    let cache = StageCache::new(2);
    let shared_img = Arc::new(vec![42u8; 64]);
    let shared_plane = Arc::new(vec![0.5f32; 16]);

    let mut e1 = make_entry(100, 1, Arc::clone(&shared_img), 4, 4);
    e1.prepared.log_l = Some(Arc::clone(&shared_plane));
    let mut e2 = make_entry(100, 2, Arc::clone(&shared_img), 4, 4);
    e2.prepared.log_l = Some(Arc::clone(&shared_plane));

    cache.put(e1);
    cache.put(e2);

    // Unique bytes = 64 (shared_img) + 16 * 4 (shared_plane) = 128
    assert_eq!(cache.bytes(), 64 + 16 * std::mem::size_of::<f32>());
}

#[test]
fn plan_geo_hash_tracks_vignette_grain_film_optics_and_blur_params() {
    let base = PreviewBaseSpec::default();
    let h0 = plan_geo_hash(&base, 64, 64, 0, 0);

    let cases: Vec<(&str, PreviewBaseSpec)> = vec![
        (
            "vignette",
            PreviewBaseSpec {
                vignette: 0.6,
                ..base
            },
        ),
        (
            "vignette_midpoint",
            PreviewBaseSpec {
                vignette_midpoint: 0.2,
                ..base
            },
        ),
        (
            "vignette_feather",
            PreviewBaseSpec {
                vignette_feather: 0.9,
                ..base
            },
        ),
        (
            "vignette_roundness",
            PreviewBaseSpec {
                vignette_roundness: 0.8,
                ..base
            },
        ),
        (
            "vignette_highlights",
            PreviewBaseSpec {
                vignette_highlights: 0.5,
                ..base
            },
        ),
        ("grain", PreviewBaseSpec { grain: 0.4, ..base }),
        (
            "grain_size",
            PreviewBaseSpec {
                grain_size: 0.8,
                ..base
            },
        ),
        (
            "grain_roughness",
            PreviewBaseSpec {
                grain_roughness: 0.2,
                ..base
            },
        ),
        (
            "sharpen_radius",
            PreviewBaseSpec {
                sharpen_radius: 2.5,
                ..base
            },
        ),
        (
            "sharpen_detail",
            PreviewBaseSpec {
                sharpen_detail: 0.9,
                ..base
            },
        ),
        (
            "sharpen_masking",
            PreviewBaseSpec {
                sharpen_masking: 0.7,
                ..base
            },
        ),
        (
            "output_sharpen",
            PreviewBaseSpec {
                output_sharpen: 0.5,
                ..base
            },
        ),
        (
            "film_halation",
            PreviewBaseSpec {
                film_halation: 0.4,
                ..base
            },
        ),
        (
            "film_bloom",
            PreviewBaseSpec {
                film_bloom: 0.4,
                ..base
            },
        ),
        (
            "film_dust",
            PreviewBaseSpec {
                film_dust: 0.3,
                ..base
            },
        ),
        (
            "film_scratches",
            PreviewBaseSpec {
                film_scratches: 0.3,
                ..base
            },
        ),
        (
            "shader_lab_preset",
            PreviewBaseSpec {
                shader_lab_preset: 2,
                ..base
            },
        ),
        (
            "remove_ca",
            PreviewBaseSpec {
                remove_chromatic_aberration: true,
                ..base
            },
        ),
        (
            "defringe_purple",
            PreviewBaseSpec {
                defringe_purple_amount: 0.5,
                ..base
            },
        ),
        (
            "profile_corrections",
            PreviewBaseSpec {
                profile_corrections: true,
                ..base
            },
        ),
        (
            "blur_focal_point",
            PreviewBaseSpec {
                blur_focal_point: 0.2,
                ..base
            },
        ),
        (
            "blur_focal_range",
            PreviewBaseSpec {
                blur_focal_range: 0.6,
                ..base
            },
        ),
        (
            "blur_bokeh_shape",
            PreviewBaseSpec {
                blur_bokeh_shape: 3,
                ..base
            },
        ),
        (
            "blur_bokeh_boost",
            PreviewBaseSpec {
                blur_bokeh_boost: 0.8,
                ..base
            },
        ),
        (
            "blur_background_blur",
            PreviewBaseSpec {
                blur_background_blur: true,
                ..base
            },
        ),
    ];

    for (name, spec) in cases {
        let h = plan_geo_hash(&spec, 64, 64, 0, 0);
        assert_ne!(h, h0, "plan_geo_hash ignored field `{name}`");
    }
}
