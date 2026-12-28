//! RAW/DNG decode API exposed across the `flutter_rust_bridge` boundary.
//!
//! Thin wrappers over [`crate::raw`]: the decode is demosaic + camera colour
//! matrix → sRGB, so Dart receives the same kind of RGBA8 buffer the JPEG path
//! produces (and can push it straight into the resident preview store).

use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::sync::{Arc, Mutex};

use crate::api::decode::{ImageDims, RgbaImage};
use crate::raw;

static RAW_DECODE_CACHE: Mutex<Option<(u64, Arc<raw::RawLinearImage>)>> = Mutex::new(None);

fn raw_buffer_hash(bytes: &[u8]) -> u64 {
    let mut hasher = DefaultHasher::new();
    bytes.len().hash(&mut hasher);
    let sample_head = &bytes[..4096.min(bytes.len())];
    sample_head.hash(&mut hasher);
    let tail_start = bytes.len().saturating_sub(4096);
    let sample_tail = &bytes[tail_start..];
    sample_tail.hash(&mut hasher);
    hasher.finish()
}

pub(crate) fn get_cached_or_decode_raw(bytes: &[u8]) -> Result<Arc<raw::RawLinearImage>, String> {
    let key = raw_buffer_hash(bytes);
    if let Ok(guard) = RAW_DECODE_CACHE.lock() {
        if let Some((cached_key, ref img)) = *guard {
            if cached_key == key {
                return Ok(Arc::clone(img));
            }
        }
    }
    let decoded = decode_raw_to_srgb(bytes)?;
    let arc = Arc::new(decoded);
    if let Ok(mut guard) = RAW_DECODE_CACHE.lock() {
        *guard = Some((key, Arc::clone(&arc)));
    }
    Ok(arc)
}

/// Evicts the cached linear RAW image from resident memory.
pub fn clear_raw_decode_cache() {
    if let Ok(mut guard) = RAW_DECODE_CACHE.lock() {
        *guard = None;
    }
}

/// Reads RAW/DNG dimensions without demosaicing, in **display** orientation
/// (axes swapped for the 90°/270°/transpose EXIF cases, matching `decode_*`).
pub fn raw_dimensions(raw: Vec<u8>) -> Result<ImageDims, String> {
    let meta = raw::metadata(&raw)?;
    let (w, h) = if meta.orientation.swaps_axes() {
        (meta.height, meta.width)
    } else {
        (meta.width, meta.height)
    };
    Ok(ImageDims {
        width: w as u32,
        height: h as u32,
    })
}

/// Decodes a RAW/DNG and returns the embedded camera matrix as a flat
/// row-major `[f32; 9]` (empty when the file carries no matrix). Dart uses this
/// only for diagnostics; the RGB conversion already applies it in Rust.
pub fn raw_camera_matrix(raw: Vec<u8>) -> Result<Vec<f32>, String> {
    let meta = raw::metadata(&raw)?;
    Ok(match raw::camera_matrix(&meta) {
        Some((m, _)) => m.iter().flatten().copied().collect(),
        None => Vec::new(),
    })
}

/// Decodes a RAW/DNG into a full sRGB RGBA8 buffer.
pub fn decode_raw_rgba(raw: Vec<u8>) -> Result<RgbaImage, String> {
    let img = get_cached_or_decode_raw(&raw)?;
    Ok(RgbaImage {
        width: img.width as u32,
        height: img.height as u32,
        rgba: raw::to_rgba8(&img),
    })
}

/// Decodes a RAW/DNG and returns only the requested region (ROI/tile path).
pub fn decode_raw_roi(
    raw: Vec<u8>,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) -> Result<RgbaImage, String> {
    let img = get_cached_or_decode_raw(&raw)?;
    let cropped = raw::crop_linear(
        &img,
        x as usize,
        y as usize,
        width as usize,
        height as usize,
    )?;
    Ok(RgbaImage {
        width: cropped.width as u32,
        height: cropped.height as u32,
        rgba: raw::to_rgba8(&cropped),
    })
}

/// Decodes a RAW/DNG and returns the full scene-linear RGBA f32 buffer.
pub fn decode_raw_linear(raw: Vec<u8>) -> Result<crate::api::decode::LinearRgbaImage, String> {
    let img = get_cached_or_decode_raw(&raw)?;
    let mut rgba_linear = Vec::with_capacity(img.width * img.height * 4);
    for chunk in img.data.as_chunks::<3>().0 {
        rgba_linear.push(chunk[0]);
        rgba_linear.push(chunk[1]);
        rgba_linear.push(chunk[2]);
        rgba_linear.push(1.0);
    }
    Ok(crate::api::decode::LinearRgbaImage {
        width: img.width as u32,
        height: img.height as u32,
        data: rgba_linear,
    })
}

/// Decodes a RAW/DNG and returns the requested region in scene-linear RGBA f32.
pub fn decode_raw_linear_roi(
    raw: Vec<u8>,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) -> Result<crate::api::decode::LinearRgbaImage, String> {
    let img = get_cached_or_decode_raw(&raw)?;
    let cropped = raw::crop_linear(
        &img,
        x as usize,
        y as usize,
        width as usize,
        height as usize,
    )?;
    let mut rgba_linear = Vec::with_capacity(cropped.width * cropped.height * 4);
    for chunk in cropped.data.as_chunks::<3>().0 {
        rgba_linear.push(chunk[0]);
        rgba_linear.push(chunk[1]);
        rgba_linear.push(chunk[2]);
        rgba_linear.push(1.0);
    }
    Ok(crate::api::decode::LinearRgbaImage {
        width: cropped.width as u32,
        height: cropped.height as u32,
        data: rgba_linear,
    })
}

/// Decodes once, applies the DNG camera matrix (if any), and returns linear sRGB.
fn decode_raw_to_srgb(bytes: &[u8]) -> Result<raw::RawLinearImage, String> {
    let (mut img, meta) = raw::decode_with_metadata(bytes)?;
    if let Some((dng, is_d50)) = raw::camera_matrix(&meta) {
        if let Some(srgb) = raw::color::camera_to_srgb(dng, is_d50) {
            img = raw::color::apply(&img, &srgb);
        }
    }
    if let Some(ref huesat) = meta.hue_sat_map {
        huesat.apply_to_rgb(&mut img.data);
    }
    if !matches!(
        meta.orientation,
        raw::RawOrientation::Normal | raw::RawOrientation::Unknown
    ) {
        img = raw::apply_orientation(&img, meta.orientation);
    }
    Ok(img)
}

/// Fast-path extraction of high-res embedded JPEG preview from a RAW/DNG file.
pub fn raw_extract_embedded_preview(raw: Vec<u8>) -> Option<Vec<u8>> {
    raw::extract_embedded_preview_jpeg(&raw)
}

/// Blends `plain` and `denoised` linear buffers by `amount` (`0..1`), memoized per thousandths.
pub fn raw_denoise_twin_blend(plain: Vec<f32>, denoised: Vec<f32>, amount: f32) -> Vec<f32> {
    let twin = raw::DenoiseTwin::new(std::sync::Arc::new(plain), std::sync::Arc::new(denoised));
    twin.image_for(amount).as_ref().clone()
}

#[derive(Clone, Debug)]
pub struct ApiGainRegion {
    pub x: u32,
    pub y: u32,
    pub w: u32,
    pub h: u32,
    pub gain: f32,
}

#[derive(Clone, Debug)]
pub struct RawSemanticMask {
    pub width: u32,
    pub height: u32,
    pub alpha: Vec<u8>,
}

/// Extracts DNG semantic masks from a DNG/TIFF buffer (Phase 22).
pub fn raw_semantic_masks(raw_bytes: Vec<u8>) -> Result<Vec<RawSemanticMask>, String> {
    let masks = crate::raw::semantic::semantic_masks(&raw_bytes)?;
    Ok(masks
        .into_iter()
        .map(|m| RawSemanticMask {
            width: m.width,
            height: m.height,
            alpha: m.alpha,
        })
        .collect())
}

/// Applies ProRAW-style gain table regions to linear RGB `f32` pixels (Phase 22).
pub fn raw_apply_gain_table(
    mut pixels: Vec<f32>,
    width: u32,
    height: u32,
    regions: Vec<ApiGainRegion>,
) -> Vec<f32> {
    let table = crate::raw::gaintable::GainTable {
        width,
        height,
        regions: regions
            .into_iter()
            .map(|r| crate::raw::gaintable::GainRegion {
                x: r.x,
                y: r.y,
                w: r.w,
                h: r.h,
                gain: r.gain,
            })
            .collect(),
    };
    crate::raw::gaintable::apply_gain_table(&mut pixels, width, height, &table);
    pixels
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    use rawler::dng::writer::DngWriter;
    use rawler::dng::DngCompression;

    fn make_linear_dng(width: usize, height: usize) -> Vec<u8> {
        let data: Vec<u16> = (0..width * height * 3)
            .map(|i| ((i * 257) & 0xffff) as u16)
            .collect();
        let mut cursor = Cursor::new(Vec::new());
        {
            let mut w = DngWriter::new(&mut cursor, [1, 4, 0, 0]).unwrap();
            {
                let mut sub = w.subframe(0);
                sub.rgb_image_u16(&data, width, height, DngCompression::Uncompressed, 1)
                    .unwrap();
                sub.finalize().unwrap();
            }
            w.close().unwrap();
        }
        cursor.into_inner()
    }

    #[test]
    fn dimensions_match_decoded_size() {
        let dng = make_linear_dng(10, 6);
        let dims = raw_dimensions(dng.clone()).unwrap();
        assert_eq!((dims.width, dims.height), (10, 6));
    }

    #[test]
    fn decode_returns_opaque_rgba_of_expected_size() {
        let dng = make_linear_dng(8, 4);
        let img = decode_raw_rgba(dng).unwrap();
        assert_eq!((img.width, img.height), (8, 4));
        assert_eq!(img.rgba.len(), 8 * 4 * 4);
        assert!(img.rgba.as_chunks::<4>().0.iter().all(|p| p[3] == 255));
    }

    #[test]
    fn roi_matches_region_of_full_decode() {
        let dng = make_linear_dng(12, 8);
        let full = decode_raw_rgba(dng.clone()).unwrap();
        let roi = decode_raw_roi(dng, 2, 3, 4, 2).unwrap();
        assert_eq!((roi.width, roi.height), (4, 2));
        for row in 0..2usize {
            for col in 0..4usize {
                let src = ((3 + row) * 12 + (2 + col)) * 4;
                let dst = (row * 4 + col) * 4;
                assert_eq!(roi.rgba[dst..dst + 4], full.rgba[src..src + 4]);
            }
        }
    }

    #[test]
    fn garbage_input_errors() {
        assert!(decode_raw_rgba(b"nope".to_vec()).is_err());
        assert!(raw_dimensions(b"nope".to_vec()).is_err());
    }

    #[test]
    fn raw_extract_embedded_preview_finds_embedded_jpeg_stream() {
        // Construct a mock container with junk prefix, a valid 16KB JPEG stream, and suffix
        let mut mock_raw = vec![0xAA; 2048];
        let mut jpeg = vec![0u8; 17000];
        jpeg[0] = 0xFF;
        jpeg[1] = 0xD8;
        jpeg[2] = 0xFF;
        let last = jpeg.len() - 1;
        jpeg[last - 1] = 0xFF;
        jpeg[last] = 0xD9;

        mock_raw.extend_from_slice(&jpeg);
        mock_raw.extend_from_slice(&[0xBB; 1024]);

        let extracted = raw_extract_embedded_preview(mock_raw).expect("Must extract JPEG");
        assert_eq!(extracted, jpeg);
    }

    /// Builds a syntactically framed JPEG stream of `len` bytes.
    fn framed_jpeg(len: usize) -> Vec<u8> {
        let mut jpeg = vec![0u8; len];
        jpeg[0] = 0xFF;
        jpeg[1] = 0xD8;
        jpeg[2] = 0xFF;
        let last = jpeg.len() - 1;
        jpeg[last - 1] = 0xFF;
        jpeg[last] = 0xD9;
        jpeg
    }

    #[test]
    fn raw_extract_embedded_preview_prefers_the_largest_stream() {
        // A RAW container embeds a small thumbnail *before* the large preview.
        // Selecting the first stream would hand back the thumbnail.
        let thumbnail = framed_jpeg(17_000);
        let preview = framed_jpeg(64_000);

        let mut container = vec![0xAA; 4096];
        container.extend_from_slice(&thumbnail);
        container.extend_from_slice(&preview);
        container.extend_from_slice(&[0xBB; 1024]);

        let extracted = raw_extract_embedded_preview(container).expect("Must extract JPEG");
        assert_eq!(extracted, preview);
    }

    #[test]
    fn raw_extract_embedded_preview_does_not_span_multiple_streams() {
        // The extracted slice must be exactly one stream: SOI .. first EOI.
        let thumbnail = framed_jpeg(17_000);
        let preview = framed_jpeg(64_000);

        let mut container = vec![0xAA; 4096];
        container.extend_from_slice(&thumbnail);
        container.extend_from_slice(&preview);

        let extracted = raw_extract_embedded_preview(container).expect("Must extract JPEG");
        assert_eq!(extracted.len(), preview.len());
        assert!(extracted.starts_with(&[0xFF, 0xD8]));
        assert!(extracted.ends_with(&[0xFF, 0xD9]));
    }

    #[test]
    fn raw_apply_gain_table_modulates_target_region() {
        let out = raw_apply_gain_table(
            vec![1.0; 2 * 2 * 3],
            2,
            2,
            vec![ApiGainRegion {
                x: 0,
                y: 0,
                w: 1,
                h: 1,
                gain: 0.5,
            }],
        );
        assert!((out[0] - 0.5).abs() < 1e-4);
        assert!((out[3] - 1.0).abs() < 1e-4);
    }

    #[test]
    fn raw_semantic_masks_rejects_non_tiff_input() {
        assert!(raw_semantic_masks(vec![1, 2, 3]).is_err());
    }
}
