//! JPEG decode API exposed across the `flutter_rust_bridge` boundary.
//!
//! Thin wrappers over [`crate::decode`]. These give the Dart viewport a real
//! image source: read dimensions, decode a full RGBA buffer, or decode just a
//! region of interest (the tile decode path).

use crate::decode;

/// Image dimensions in pixels.
pub struct ImageDims {
    pub width: u32,
    pub height: u32,
}

/// A decoded RGBA8 image buffer with its dimensions.
#[derive(Clone)]
pub struct RgbaImage {
    pub width: u32,
    pub height: u32,
    /// RGBA8 pixels, length always `width * height * 4`.
    pub rgba: Vec<u8>,
}

/// A decoded RGBA linear float image buffer with its dimensions.
#[derive(Clone, Debug)]
pub struct LinearRgbaImage {
    pub width: u32,
    pub height: u32,
    /// RGBA linear f32 pixels in [0.0, 1.0], length always `width * height * 4`.
    pub data: Vec<f32>,
}

/// Reads JPEG dimensions without decoding pixels.
pub fn jpeg_dimensions(jpeg: Vec<u8>) -> Result<ImageDims, String> {
    let (w, h) = decode::dimensions(&jpeg)?;
    Ok(ImageDims {
        width: w as u32,
        height: h as u32,
    })
}

/// Decodes a JPEG into a full RGBA8 buffer.
pub fn decode_jpeg_rgba(jpeg: Vec<u8>) -> Result<RgbaImage, String> {
    let img = decode::decode_rgba(&jpeg)?;
    Ok(RgbaImage {
        width: img.width as u32,
        height: img.height as u32,
        rgba: img.rgba,
    })
}

/// Result of [`decode_jpeg_level`]: decoded RGBA image and selected tier (`0`=Thumb, `1`=Preview, `2`=Full).
pub struct DecodedLevelImage {
    pub image: RgbaImage,
    pub level: u8,
}

/// Decodes a JPEG at the tier appropriate for `target_long`, memoizing recent decodes by hash + tier.
pub fn decode_jpeg_level(jpeg: Vec<u8>, target_long: u32) -> Result<DecodedLevelImage, String> {
    use std::collections::HashMap;
    use std::sync::{LazyLock, Mutex};
    type DecodeCacheEntry = (u32, u32, Vec<u8>, u8);
    static DECODE_CACHE: LazyLock<Mutex<HashMap<(u64, u32), DecodeCacheEntry>>> =
        LazyLock::new(|| Mutex::new(HashMap::new()));
    static DISK_CACHE: LazyLock<Mutex<Option<crate::disk_cache::DiskCache>>> =
        LazyLock::new(|| {
            let dir = std::env::temp_dir().join("aperturex_decode_cache");
            let cap = crate::decode::default_disk_cache_bytes(64);
            Mutex::new(crate::disk_cache::DiskCache::new(&dir, cap).ok())
        });

    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for &b in &jpeg {
        hash ^= b as u64;
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    let disk_key = format!("jpeg_{hash:016x}_{target_long}");
    if let Ok(guard) = DECODE_CACHE.lock() {
        if let Some((w, h, rgba, lvl)) = guard.get(&(hash, target_long)) {
            return Ok(DecodedLevelImage {
                image: RgbaImage {
                    width: *w,
                    height: *h,
                    rgba: rgba.clone(),
                },
                level: *lvl,
            });
        }
    }
    if let Ok(mut dguard) = DISK_CACHE.lock() {
        if let Some(dc) = dguard.as_mut() {
            if let Some(blob) = dc.get(&disk_key) {
                if blob.len() >= 9 {
                    let w = u32::from_be_bytes([blob[0], blob[1], blob[2], blob[3]]);
                    let h = u32::from_be_bytes([blob[4], blob[5], blob[6], blob[7]]);
                    let lvl = blob[8];
                    let rgba = blob[9..].to_vec();
                    if rgba.len() == (w as usize) * (h as usize) * 4 {
                        return Ok(DecodedLevelImage {
                            image: RgbaImage {
                                width: w,
                                height: h,
                                rgba,
                            },
                            level: lvl,
                        });
                    }
                }
            }
        }
    }

    let (img, lvl) = decode::decode_level(&jpeg, None, None, target_long)?;
    let w = img.width as u32;
    let h = img.height as u32;
    let level = lvl as u8;
    if let Ok(mut guard) = DECODE_CACHE.lock() {
        if guard.len() >= 16 {
            guard.clear();
        }
        guard.insert((hash, target_long), (w, h, img.rgba.clone(), level));
    }
    if let Ok(mut dguard) = DISK_CACHE.lock() {
        if let Some(dc) = dguard.as_mut() {
            let mut blob = Vec::with_capacity(9 + img.rgba.len());
            blob.extend_from_slice(&w.to_be_bytes());
            blob.extend_from_slice(&h.to_be_bytes());
            blob.push(level);
            blob.extend_from_slice(&img.rgba);
            let _ = dc.put(&disk_key, &blob);
        }
    }
    Ok(DecodedLevelImage {
        image: RgbaImage {
            width: w,
            height: h,
            rgba: img.rgba,
        },
        level,
    })
}

/// Decodes a JPEG and returns the RGBA pixels inside the given region of
/// interest (ROI).
///
/// Caches the most recently decoded full-frame JPEG (keyed by length + head/tail
/// FNV-1a hash) so multi-tile zoom fetches on desktop crop instantaneously
/// instead of re-decoding the entire JPEG once per tile.
pub fn decode_jpeg_roi(
    jpeg: Vec<u8>,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) -> Result<RgbaImage, String> {
    use std::hash::{Hash, Hasher};
    use std::sync::{Arc, LazyLock, Mutex};

    type CachedJpeg = (u64, usize, Arc<decode::DecodedImage>);
    static LAST_JPEG: LazyLock<Mutex<Option<CachedJpeg>>> = LazyLock::new(|| Mutex::new(None));

    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    jpeg.len().hash(&mut hasher);
    let head_len = jpeg.len().min(4096);
    jpeg[..head_len].hash(&mut hasher);
    if jpeg.len() > 4096 {
        let tail_start = jpeg.len().saturating_sub(4096);
        jpeg[tail_start..].hash(&mut hasher);
    }
    let key = hasher.finish();
    let len = jpeg.len();

    let img = {
        let cached = LAST_JPEG.lock().ok().and_then(|guard| {
            guard
                .as_ref()
                .filter(|(k, l, _)| *k == key && *l == len)
                .map(|(_, _, img)| Arc::clone(img))
        });
        if let Some(hit) = cached {
            hit
        } else {
            let decoded = Arc::new(decode::decode_rgba(&jpeg)?);
            if let Ok(mut guard) = LAST_JPEG.lock() {
                *guard = Some((key, len, Arc::clone(&decoded)));
            }
            decoded
        }
    };

    let cropped = decode::crop_rgba(
        &img,
        x as usize,
        y as usize,
        width as usize,
        height as usize,
    )?;
    Ok(RgbaImage {
        width: cropped.width as u32,
        height: cropped.height as u32,
        rgba: cropped.rgba,
    })
}

/// Decodes a JPEG into a full RGBA linear f32 buffer.
pub fn decode_jpeg_linear(jpeg: Vec<u8>) -> Result<LinearRgbaImage, String> {
    let img = decode::decode_linear(&jpeg)?;
    Ok(LinearRgbaImage {
        width: img.width as u32,
        height: img.height as u32,
        data: img.data,
    })
}

/// Decodes a JPEG and returns the linear f32 RGBA pixels inside the given region of interest.
pub fn decode_jpeg_linear_roi(
    jpeg: Vec<u8>,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) -> Result<LinearRgbaImage, String> {
    let img = decode::decode_linear(&jpeg)?;
    let cropped = decode::crop_linear(
        &img,
        x as usize,
        y as usize,
        width as usize,
        height as usize,
    )?;
    drop(img);
    Ok(LinearRgbaImage {
        width: cropped.width as u32,
        height: cropped.height as u32,
        data: cropped.data,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use jpeg_encoder::{ColorType, Encoder};

    fn make_test_jpeg(w: u16, h: u16) -> Vec<u8> {
        let mut rgb = Vec::with_capacity(w as usize * h as usize * 3);
        for y in 0..h {
            for x in 0..w {
                rgb.extend_from_slice(&[(x % 256) as u8, (y % 256) as u8, 128]);
            }
        }
        let mut out = Vec::new();
        Encoder::new(&mut out, 95)
            .encode(&rgb, w, h, ColorType::Rgb)
            .expect("encode test jpeg");
        out
    }

    #[test]
    fn test_decode_jpeg_roi_subregion_and_buffer_size() {
        let jpeg = make_test_jpeg(100, 100);
        let roi = decode_jpeg_roi(jpeg, 10, 20, 30, 40).expect("decode roi");
        assert_eq!(roi.width, 30);
        assert_eq!(roi.height, 40);
        assert_eq!(roi.rgba.len(), 30 * 40 * 4);
        assert!(roi.rgba.len() < 100 * 100 * 4);
    }

    #[test]
    fn test_decode_jpeg_roi_out_of_bounds() {
        let jpeg = make_test_jpeg(50, 50);
        let err = decode_jpeg_roi(jpeg, 40, 40, 20, 20);
        assert!(err.is_err());
    }
}
