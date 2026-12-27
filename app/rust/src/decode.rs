//! JPEG decode core: header/dimension reads, full RGBA decode, and ROI crop.
//!
//! This is the `ImageSource` decode path for JPEG (ARCHITECTURE §7). The real
//! platform ROI decoders (`BitmapRegionDecoder` / `CGImageSource`) can replace
//! the decode+crop strategy later without changing the call surface; for now we
//! decode with `zune-jpeg` and crop the requested region in Rust, which keeps the
//! whole path memory-safe and testable off-device.

use std::io::Cursor;
use std::sync::{LazyLock, Mutex};

pub mod heif;

use crate::disk_cache::DiskCache;
use zune_jpeg::{
    zune_core::{colorspace::ColorSpace, options::DecoderOptions},
    JpegDecoder,
};

pub const THUMB_SIZES: [u32; 4] = [128, 256, 384, 512];
pub const THUMB_SOURCE_BYTES: usize = 384 * 1024 * 1024;
pub const RENDERED_MEM_BYTES: usize = 128 * 1024 * 1024;
pub const DISK_CACHE_BYTES: usize = 2 * 1024 * 1024 * 1024;
pub const DISK_CACHE_PER_PHOTO: usize = 512 * 1024;

/// On-disk LRU cache keyed by `path + settings_hash + target_long`.
static DECODE_DISK_CACHE: LazyLock<Mutex<Option<DiskCache>>> = LazyLock::new(|| {
    let dir = std::env::temp_dir().join("aperturex_decode_level_cache");
    let cap = DISK_CACHE_BYTES;
    Mutex::new(DiskCache::new(&dir, cap).ok())
});

/// Decode resolution tier mirroring LightCraft's `SourceLevel`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SourceLevel {
    Thumb = 0,
    Preview = 1,
    Full = 2,
}

impl SourceLevel {
    pub fn max_edge(self) -> u32 {
        match self {
            Self::Thumb => 512,
            Self::Preview => 2560,
            Self::Full => u32::MAX,
        }
    }

    pub fn for_size(target_long: u32) -> Self {
        if target_long <= 512 {
            Self::Thumb
        } else if target_long <= 2560 {
            Self::Preview
        } else {
            Self::Full
        }
    }
}

pub fn default_disk_cache_bytes(photos: usize) -> usize {
    photos
        .saturating_mul(DISK_CACHE_PER_PHOTO)
        .min(DISK_CACHE_BYTES)
}

/// Decodes `data` at the [`SourceLevel`] appropriate for `target_long`.
///
/// When `path` and `settings_hash` are both supplied, the result is cached on
/// disk keyed by `path + settings_hash + target_long`, so a settings change
/// (different `settings_hash`) invalidates the cached decode.
pub fn decode_level(
    data: &[u8],
    path: Option<&str>,
    settings_hash: Option<u64>,
    target_long: u32,
) -> Result<(DecodedImage, SourceLevel), String> {
    let level = SourceLevel::for_size(target_long);
    let cache_key = match (path, settings_hash) {
        (Some(p), Some(sh)) => Some(DiskCache::cache_key(p, sh, target_long)),
        _ => None,
    };
    // Check the disk cache first.
    if let Some(ref k) = cache_key {
        if let Ok(mut guard) = DECODE_DISK_CACHE.lock() {
            if let Some(dc) = guard.as_mut() {
                if let Some(blob) = dc.get(k) {
                    if blob.len() >= 9 {
                        let w = u32::from_be_bytes([blob[0], blob[1], blob[2], blob[3]]);
                        let h = u32::from_be_bytes([blob[4], blob[5], blob[6], blob[7]]);
                        let rgba = blob[9..].to_vec();
                        return Ok((
                            DecodedImage {
                                width: w as usize,
                                height: h as usize,
                                rgba,
                            },
                            level,
                        ));
                    }
                }
            }
        }
    }
    let img = decode_rgba(data)?;
    let cap = level.max_edge() as usize;
    let result = if img.width.max(img.height) > cap {
        let (rgba, nw, nh) = crate::geometry::downscale(&img.rgba, img.width, img.height, cap);
        (
            DecodedImage {
                width: nw,
                height: nh,
                rgba,
            },
            level,
        )
    } else {
        (img, level)
    };
    // Store into the disk cache when keyed.
    if let Some(ref k) = cache_key {
        let mut blob = Vec::with_capacity(9 + result.0.rgba.len());
        blob.extend_from_slice(&(result.0.width as u32).to_be_bytes());
        blob.extend_from_slice(&(result.0.height as u32).to_be_bytes());
        blob.extend_from_slice(&result.0.rgba);
        if let Ok(mut guard) = DECODE_DISK_CACHE.lock() {
            if let Some(dc) = guard.as_mut() {
                let _ = dc.put(k, &blob);
            }
        }
    }
    Ok(result)
}

/// Decodes an ISO-BMFF HEIC/AVIF container by extracting its embedded JPEG preview.
pub fn decode_heic(data: &[u8]) -> Result<DecodedImage, String> {
    if let Some(jpeg) = crate::raw::extract_embedded_preview_jpeg(data) {
        decode_rgba(&jpeg)
    } else {
        Err("HEIC/AVIF container does not contain an embedded JPEG preview".to_string())
    }
}

/// A fully decoded RGBA8 image.
#[derive(Debug)]
pub struct DecodedImage {
    pub width: usize,
    pub height: usize,
    /// RGBA8 pixels, length always `width * height * 4`.
    pub rgba: Vec<u8>,
}

/// A fully decoded RGBA linear float image (each channel 0.0 .. 1.0 scene-linear f32).
#[derive(Clone, Debug)]
pub struct DecodedLinear {
    pub width: usize,
    pub height: usize,
    /// RGBA linear f32 pixels in [0.0, 1.0], length always `width * height * 4`.
    pub data: Vec<f32>,
}

/// Reads the JPEG display dimensions (with EXIF orientation applied) without
/// producing a pixel buffer.
pub fn dimensions(data: &[u8]) -> Result<(usize, usize), String> {
    let mut decoder = JpegDecoder::new(Cursor::new(data));
    decoder
        .decode_headers()
        .map_err(|e| format!("jpeg header: {e:?}"))?;
    let info = decoder.info().ok_or("jpeg: no image info")?;
    let (w, h) = (info.width as usize, info.height as usize);
    if matches!(crate::exif::parse_orientation(data), Some(5..=8)) {
        Ok((h, w))
    } else {
        Ok((w, h))
    }
}

/// Applies EXIF orientation (values 1..=8) to an RGBA8 image buffer so pixels
/// are always in upright display orientation.
pub(crate) fn apply_exif_orientation(img: DecodedImage, orientation: u16) -> DecodedImage {
    let w = img.width;
    let h = img.height;
    if w == 0 || h == 0 || orientation <= 1 || orientation > 8 {
        return img;
    }
    let (out_w, out_h) = if orientation >= 5 { (h, w) } else { (w, h) };
    let mut out = vec![0u8; out_w * out_h * 4];
    let src = &img.rgba;
    for y in 0..h {
        for x in 0..w {
            let (dx, dy) = match orientation {
                2 => (w - 1 - x, y),
                3 => (w - 1 - x, h - 1 - y),
                4 => (x, h - 1 - y),
                5 => (y, x),
                6 => (h - 1 - y, x),
                7 => (h - 1 - y, w - 1 - x),
                8 => (y, w - 1 - x),
                _ => (x, y),
            };
            let s = (y * w + x) * 4;
            let d = (dy * out_w + dx) * 4;
            out[d..d + 4].copy_from_slice(&src[s..s + 4]);
        }
    }
    DecodedImage {
        width: out_w,
        height: out_h,
        rgba: out,
    }
}

/// Decodes a JPEG into an upright RGBA8 buffer (with EXIF orientation applied).
pub fn decode_rgba(data: &[u8]) -> Result<DecodedImage, String> {
    let options = DecoderOptions::new_safe().jpeg_set_out_colorspace(ColorSpace::RGBA);
    let mut decoder = JpegDecoder::new_with_options(Cursor::new(data), options);
    let rgba = decoder
        .decode()
        .map_err(|e| format!("jpeg decode: {e:?}"))?;
    let info = decoder.info().ok_or("jpeg: no image info after decode")?;

    let width = info.width as usize;
    let height = info.height as usize;
    let expected = width
        .checked_mul(height)
        .and_then(|n| n.checked_mul(4))
        .ok_or("jpeg: dimensions overflow")?;
    if rgba.len() != expected {
        return Err(format!(
            "jpeg: decoded {} bytes, expected {expected}",
            rgba.len()
        ));
    }
    let decoded = DecodedImage {
        width,
        height,
        rgba,
    };
    let orientation = crate::exif::parse_orientation(data).unwrap_or(1);
    Ok(apply_exif_orientation(decoded, orientation))
}

#[cfg(test)]
#[path = "decode/decode_level_test.rs"]
mod decode_level_test;

#[cfg(test)]
#[path = "decode/heif_test.rs"]
mod heif_test;

/// Crops an RGBA image to the region `(x, y, width, height)`.
///
/// The region must lie fully inside the source image; it is copied losslessly
/// out of an already-decoded buffer.
pub fn crop_rgba(
    img: &DecodedImage,
    x: usize,
    y: usize,
    width: usize,
    height: usize,
) -> Result<DecodedImage, String> {
    if x.saturating_add(width) > img.width || y.saturating_add(height) > img.height {
        return Err(format!(
            "crop rect ({x},{y},{width},{height}) outside {}x{} image",
            img.width, img.height
        ));
    }
    let mut out = vec![0u8; width * height * 4];
    for row in 0..height {
        let src = ((y + row) * img.width + x) * 4;
        let dst = row * width * 4;
        out[dst..dst + width * 4].copy_from_slice(&img.rgba[src..src + width * 4]);
    }
    Ok(DecodedImage {
        width,
        height,
        rgba: out,
    })
}

/// Crops an owned RGBA image in place when cropping a full-width band,
/// avoiding a second heap allocation on the hot ROI decode path.
pub fn crop_rgba_owned(
    mut img: DecodedImage,
    x: usize,
    y: usize,
    width: usize,
    height: usize,
) -> Result<DecodedImage, String> {
    if x.saturating_add(width) > img.width || y.saturating_add(height) > img.height {
        return Err(format!(
            "crop rect ({x},{y},{width},{height}) outside {}x{} image",
            img.width, img.height
        ));
    }
    if x == 0 && width == img.width {
        if y == 0 && height == img.height {
            return Ok(img);
        }
        let row_bytes = width * 4;
        let start = y * row_bytes;
        let len = height * row_bytes;
        if start > 0 && len > 0 {
            img.rgba.copy_within(start..start + len, 0);
        }
        img.rgba.truncate(len);
        img.rgba.shrink_to_fit();
        img.height = height;
        return Ok(img);
    }
    crop_rgba(&img, x, y, width, height)
}

/// Decodes a JPEG into a full RGBA linear f32 buffer.
/// Converts non-linear sRGB values [0, 255] to scene-linear light [0.0, 1.0].
pub fn decode_linear(data: &[u8]) -> Result<DecodedLinear, String> {
    let img = decode_rgba(data)?;
    let mut linear_data = Vec::with_capacity(img.rgba.len());
    for chunk in img.rgba.as_chunks::<4>().0 {
        let r_lin = crate::color::srgb_u8_to_linear(chunk[0]);
        let g_lin = crate::color::srgb_u8_to_linear(chunk[1]);
        let b_lin = crate::color::srgb_u8_to_linear(chunk[2]);
        let a = chunk[3] as f32 / 255.0;
        linear_data.push(r_lin);
        linear_data.push(g_lin);
        linear_data.push(b_lin);
        linear_data.push(a);
    }
    Ok(DecodedLinear {
        width: img.width,
        height: img.height,
        data: linear_data,
    })
}

/// Crops a linear RGBA image to the region `(x, y, width, height)`.
pub fn crop_linear(
    img: &DecodedLinear,
    x: usize,
    y: usize,
    width: usize,
    height: usize,
) -> Result<DecodedLinear, String> {
    if x.saturating_add(width) > img.width || y.saturating_add(height) > img.height {
        return Err(format!(
            "crop rect ({x},{y},{width},{height}) outside {}x{} image",
            img.width, img.height
        ));
    }
    let mut out = vec![0.0f32; width * height * 4];
    for row in 0..height {
        let src = ((y + row) * img.width + x) * 4;
        let dst = row * width * 4;
        out[dst..dst + width * 4].copy_from_slice(&img.data[src..src + width * 4]);
    }
    Ok(DecodedLinear {
        width,
        height,
        data: out,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use jpeg_encoder::{ColorType, Encoder};

    fn solid_rgb(width: u16, height: u16, r: u8, g: u8, b: u8) -> Vec<u8> {
        let mut px = Vec::with_capacity(width as usize * height as usize * 3);
        for _ in 0..(width as usize * height as usize) {
            px.extend_from_slice(&[r, g, b]);
        }
        px
    }

    fn encode_test_jpeg(width: u16, height: u16, rgb: &[u8]) -> Vec<u8> {
        let mut out = Vec::new();
        Encoder::new(&mut out, 100)
            .encode(rgb, width, height, ColorType::Rgb)
            .expect("encode test jpeg");
        out
    }

    #[test]
    fn dimensions_round_trip() {
        let jpeg = encode_test_jpeg(64, 48, &solid_rgb(64, 48, 10, 20, 30));
        assert_eq!(dimensions(&jpeg).unwrap(), (64, 48));
    }

    #[test]
    fn dimensions_reject_garbage() {
        assert!(dimensions(b"not a jpeg at all").is_err());
    }

    #[test]
    fn decode_rgba_produces_expected_size_and_opaque_alpha() {
        let jpeg = encode_test_jpeg(32, 16, &solid_rgb(32, 16, 200, 40, 60));
        let img = decode_rgba(&jpeg).unwrap();
        assert_eq!(img.width, 32);
        assert_eq!(img.height, 16);
        assert_eq!(img.rgba.len(), 32 * 16 * 4);

        // Centre pixel should be close to the solid source (JPEG is lossy).
        let idx = (8 * 32 + 16) * 4;
        let (r, g, b, a) = (
            img.rgba[idx],
            img.rgba[idx + 1],
            img.rgba[idx + 2],
            img.rgba[idx + 3],
        );
        assert_eq!(a, 255, "alpha should be opaque");
        assert!(r.abs_diff(200) <= 8, "r={r}");
        assert!(g.abs_diff(40) <= 8, "g={g}");
        assert!(b.abs_diff(60) <= 8, "b={b}");
    }

    #[test]
    fn crop_returns_exact_subregion_of_full_decode() {
        let (w, h) = (40u16, 30u16);
        let mut rgb = Vec::new();
        for y in 0..h {
            for x in 0..w {
                rgb.extend_from_slice(&[(x * 5) as u8, (y * 7) as u8, (x + y) as u8]);
            }
        }
        let jpeg = encode_test_jpeg(w, h, &rgb);
        let full = decode_rgba(&jpeg).unwrap();

        let (cx, cy, cw, ch) = (10usize, 5usize, 12usize, 9usize);
        let cropped = crop_rgba(&full, cx, cy, cw, ch).unwrap();
        assert_eq!(cropped.width, cw);
        assert_eq!(cropped.height, ch);

        // Crop is a lossless copy out of the decoded buffer, so it must match a
        // manual extraction exactly.
        for row in 0..ch {
            for col in 0..cw {
                let src = ((cy + row) * full.width + (cx + col)) * 4;
                let dst = (row * cw + col) * 4;
                assert_eq!(
                    cropped.rgba[dst..dst + 4],
                    full.rgba[src..src + 4],
                    "mismatch at cropped ({col},{row})"
                );
            }
        }
    }

    #[test]
    fn crop_accepts_exact_fit_but_rejects_out_of_bounds() {
        let jpeg = encode_test_jpeg(20, 20, &solid_rgb(20, 20, 0, 0, 0));
        let full = decode_rgba(&jpeg).unwrap();
        assert!(crop_rgba(&full, 0, 0, 20, 20).is_ok());
        assert!(crop_rgba(&full, 0, 0, 21, 5).is_err());
        assert!(crop_rgba(&full, 15, 15, 10, 10).is_err());
        assert!(crop_rgba(&full, 1, 1, 0, 0).is_ok()); // degenerate but in-bounds
    }

    #[test]
    fn decode_linear_and_crop_linear_round_trip() {
        let jpeg = encode_test_jpeg(16, 16, &solid_rgb(16, 16, 128, 64, 32));
        let lin = decode_linear(&jpeg).expect("decode_linear");
        assert_eq!(lin.width, 16);
        assert_eq!(lin.height, 16);
        assert_eq!(lin.data.len(), 16 * 16 * 4);

        // Check values are in scene-linear [0.0, 1.0]
        let r0 = lin.data[0];
        let g0 = lin.data[1];
        let b0 = lin.data[2];
        let a0 = lin.data[3];
        assert!((0.0..=1.0).contains(&r0));
        assert!((0.0..=1.0).contains(&g0));
        assert!((0.0..=1.0).contains(&b0));
        assert!((a0 - 1.0).abs() < 1e-4);

        // Test crop_linear
        let cropped = crop_linear(&lin, 4, 4, 8, 8).expect("crop_linear");
        assert_eq!(cropped.width, 8);
        assert_eq!(cropped.height, 8);
        assert_eq!(cropped.data.len(), 8 * 8 * 4);
    }

    fn jpeg_with_orientation(w: u16, h: u16, rgb: &[u8], orientation: u16) -> Vec<u8> {
        let jpeg = encode_test_jpeg(w, h, rgb);
        let tiff = vec![
            b'I',
            b'I',
            0x2A,
            0x00,
            0x08,
            0x00,
            0x00,
            0x00,
            0x01,
            0x00,
            0x12,
            0x01,
            0x03,
            0x00,
            0x01,
            0x00,
            0x00,
            0x00,
            (orientation & 0xFF) as u8,
            (orientation >> 8) as u8,
            0x00,
            0x00,
            0x00,
            0x00,
            0x00,
            0x00,
        ];
        let payload_len = (2 + 6 + tiff.len()) as u16;
        let mut app1 = Vec::with_capacity(4 + 6 + tiff.len());
        app1.extend_from_slice(&[0xFF, 0xE1]);
        app1.extend_from_slice(&payload_len.to_be_bytes());
        app1.extend_from_slice(b"Exif\0\0");
        app1.extend_from_slice(&tiff);
        crate::exif::inject_app1(jpeg, &app1)
    }

    #[test]
    fn exif_orientation_swaps_dimensions_and_rotates_pixels() {
        // 32x16 landscape image with a bright red top-left quadrant (16x8)
        // and dark blue everywhere else so orientation is unambiguous after JPEG compression.
        let (w, h) = (32u16, 16u16);
        let mut rgb = Vec::with_capacity(w as usize * h as usize * 3);
        for y in 0..h {
            for x in 0..w {
                if x < 16 && y < 8 {
                    rgb.extend_from_slice(&[240, 20, 20]);
                } else {
                    rgb.extend_from_slice(&[20, 20, 200]);
                }
            }
        }

        // Orientation 6 (90 deg CW): 32x16 -> 16x32, top-left becomes top-right.
        let j6 = jpeg_with_orientation(w, h, &rgb, 6);
        assert_eq!(dimensions(&j6).unwrap(), (16, 32));
        let d6 = decode_rgba(&j6).unwrap();
        assert_eq!((d6.width, d6.height), (16, 32));
        let tr = (4 * 16 + 12) * 4;
        assert!(
            d6.rgba[tr] > 180 && d6.rgba[tr + 2] < 80,
            "expected red at top-right"
        );

        // Orientation 8 (270 deg CW): 32x16 -> 16x32, top-left becomes bottom-left.
        let j8 = jpeg_with_orientation(w, h, &rgb, 8);
        assert_eq!(dimensions(&j8).unwrap(), (16, 32));
        let d8 = decode_rgba(&j8).unwrap();
        assert_eq!((d8.width, d8.height), (16, 32));
        let bl = (28 * 16 + 4) * 4;
        assert!(
            d8.rgba[bl] > 180 && d8.rgba[bl + 2] < 80,
            "expected red at bottom-left"
        );

        // Orientation 3 (180 deg): 32x16 -> 32x16, top-left becomes bottom-right.
        let j3 = jpeg_with_orientation(w, h, &rgb, 3);
        assert_eq!(dimensions(&j3).unwrap(), (32, 16));
        let d3 = decode_rgba(&j3).unwrap();
        assert_eq!((d3.width, d3.height), (32, 16));
        let br = (12 * 32 + 28) * 4;
        assert!(
            d3.rgba[br] > 180 && d3.rgba[br + 2] < 80,
            "expected red at bottom-right"
        );
    }

    #[test]
    fn sony_ilce6000_orientation_8_decodes_upright_if_present() {
        let p = "/mnt/e/Images/Avenger_16_10_2025_(Lalpari)/DSC04848.JPG";
        if !std::path::Path::new(p).exists() {
            return;
        }
        let bytes = std::fs::read(p).unwrap();
        let orient = crate::exif::parse_orientation(&bytes);
        let dims = crate::api::decode::jpeg_dimensions(bytes.clone()).unwrap();
        let dec = decode_rgba(&bytes).unwrap();
        assert_eq!(orient, Some(8));
        assert_eq!((dims.width, dims.height), (4000, 6000));
        assert_eq!((dec.width, dec.height), (4000, 6000));

        let handle = crate::preview::open_jpeg(bytes, 1024).unwrap();
        let base = crate::api::preview::preview_base(
            handle,
            crate::api::preview::PreviewBaseSpec::default(),
            vec![],
            vec![],
        )
        .unwrap();
        assert_eq!((base.width, base.height), (683, 1024));
        crate::preview::close(handle);
    }
}
