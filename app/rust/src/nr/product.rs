//! Denoise product cache — LCDN container storing denoised results keyed by
//! content hash + settings hash (Phase 26).

use std::collections::HashMap;

/// Header magic for LCDN product files.
const LCDN_MAGIC: &[u8; 4] = b"LCDN";
/// Header version.
const LCDN_VERSION: u32 = 1;
/// CRC32 polynomial (ISO 3309).
const CRC32_POLY: u32 = 0xEDB88320;

/// A denoise product stored in the cache.
#[derive(Debug, Clone)]
pub struct DenoiseProduct {
    pub content_hash: [u8; 32],
    pub settings_hash: u64,
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>, // half-float strips would go here; we use u8 for simplicity
}

/// The in-memory product cache.
pub struct ProductCache {
    products: HashMap<([u8; 32], u64), DenoiseProduct>,
}

impl ProductCache {
    pub fn new() -> Self {
        Self {
            products: HashMap::new(),
        }
    }

    /// Store a denoised product, keyed by content hash + settings hash.
    pub fn insert(&mut self, product: DenoiseProduct) {
        let key = (product.content_hash, product.settings_hash);
        self.products.insert(key, product);
    }

    /// Look up a product by content hash + settings hash.
    pub fn get(&self, content_hash: &[u8; 32], settings_hash: u64) -> Option<&DenoiseProduct> {
        self.products.get(&(*content_hash, settings_hash))
    }

    /// Remove a product.
    pub fn remove(&mut self, content_hash: &[u8; 32], settings_hash: u64) {
        self.products.remove(&(*content_hash, settings_hash));
    }

    /// Number of cached products.
    pub fn len(&self) -> usize {
        self.products.len()
    }

    pub fn is_empty(&self) -> bool {
        self.products.is_empty()
    }
}

/// Serialize a product to bytes (LCDN container format).
pub fn write_product(product: &DenoiseProduct) -> Vec<u8> {
    let mut buf = Vec::new();
    buf.extend_from_slice(LCDN_MAGIC);
    buf.extend_from_slice(&LCDN_VERSION.to_le_bytes());
    buf.extend_from_slice(&product.content_hash);
    buf.extend_from_slice(&product.settings_hash.to_le_bytes());
    buf.extend_from_slice(&product.width.to_le_bytes());
    buf.extend_from_slice(&product.height.to_le_bytes());
    let crc = crc32(&product.rgba);
    buf.extend_from_slice(&crc.to_le_bytes());
    buf.extend_from_slice(&(product.rgba.len() as u32).to_le_bytes());
    buf.extend_from_slice(&product.rgba);
    buf
}

/// Deserialize a product from bytes.
pub fn read_product(buf: &[u8]) -> Result<DenoiseProduct, String> {
    if buf.len() < 4 + 4 + 32 + 8 + 4 + 4 + 4 + 4 {
        return Err("product: buffer too short for header".to_string());
    }
    if &buf[0..4] != LCDN_MAGIC {
        return Err("product: bad magic".to_string());
    }
    let _version = u32::from_le_bytes([buf[4], buf[5], buf[6], buf[7]]);
    let mut content_hash = [0u8; 32];
    content_hash.copy_from_slice(&buf[8..40]);
    let settings_hash = u64::from_le_bytes([
        buf[40], buf[41], buf[42], buf[43], buf[44], buf[45], buf[46], buf[47],
    ]);
    let width = u32::from_le_bytes([buf[48], buf[49], buf[50], buf[51]]);
    let height = u32::from_le_bytes([buf[52], buf[53], buf[54], buf[55]]);
    let crc = u32::from_le_bytes([buf[56], buf[57], buf[58], buf[59]]);
    let data_len = u32::from_le_bytes([buf[60], buf[61], buf[62], buf[63]]) as usize;
    if buf.len() < 64 + data_len {
        return Err("product: truncated payload".to_string());
    }
    let rgba = buf[64..64 + data_len].to_vec();
    let actual_crc = crc32(&rgba);
    if actual_crc != crc {
        return Err(format!(
            "product: crc mismatch (expected {crc:08x}, got {actual_crc:08x})"
        ));
    }
    Ok(DenoiseProduct {
        content_hash,
        settings_hash,
        width,
        height,
        rgba,
    })
}

/// CRC32 checksum.
fn crc32(data: &[u8]) -> u32 {
    let mut crc: u32 = 0xFFFF_FFFF;
    for &byte in data {
        crc ^= byte as u32;
        for _ in 0..8 {
            if crc & 1 == 1 {
                crc = (crc >> 1) ^ CRC32_POLY;
            } else {
                crc >>= 1;
            }
        }
    }
    !crc
}

/// Read a window of a product (for preview without loading full-res).
pub fn read_window(product: &DenoiseProduct, x: u32, y: u32, w: u32, h: u32) -> Vec<u8> {
    let mut out = Vec::with_capacity((w * h * 4) as usize);
    for py in y..(y + h).min(product.height) {
        for px in x..(x + w).min(product.width) {
            let i = ((py * product.width + px) * 4) as usize;
            out.extend_from_slice(&product.rgba[i..i + 4]);
        }
    }
    out
}

impl Default for ProductCache {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_product() -> DenoiseProduct {
        DenoiseProduct {
            content_hash: [1u8; 32],
            settings_hash: 0xDEADBEEF,
            width: 4,
            height: 4,
            rgba: (0..4 * 4 * 4).map(|i| (i % 256) as u8).collect(),
        }
    }

    #[test]
    fn denoise_product_round_trips_through_the_cache() {
        let product = make_product();
        let bytes = write_product(&product);
        let read_back = read_product(&bytes).expect("read should succeed");
        assert_eq!(read_back.content_hash, product.content_hash);
        assert_eq!(read_back.settings_hash, product.settings_hash);
        assert_eq!(read_back.rgba, product.rgba);
        assert_eq!(read_back.width, product.width);
        assert_eq!(read_back.height, product.height);
    }

    #[test]
    fn product_cache_insert_and_get() {
        let mut cache = ProductCache::new();
        let product = make_product();
        cache.insert(product.clone());
        assert_eq!(cache.len(), 1);
        let found = cache
            .get(&[1u8; 32], 0xDEADBEEF)
            .expect("product should be cached");
        assert_eq!(found.rgba, product.rgba);
    }

    #[test]
    fn a_product_from_a_different_settings_hash_is_not_reused() {
        let mut cache = ProductCache::new();
        let p1 = make_product();
        let p2 = DenoiseProduct {
            content_hash: [1u8; 32],
            settings_hash: 0xCAFEBABE,
            width: 4,
            height: 4,
            rgba: vec![255u8; 4 * 4 * 4],
        };
        cache.insert(p1);
        cache.insert(p2);

        let hit = cache.get(&[1u8; 32], 0xDEADBEEF);
        assert!(hit.is_some());
        assert_eq!(hit.unwrap().rgba[0], 0);

        let hit2 = cache.get(&[1u8; 32], 0xCAFEBABE);
        assert!(hit2.is_some());
        assert_eq!(hit2.unwrap().rgba[0], 255);
    }

    #[test]
    fn product_rejects_bad_magic() {
        let mut buf = write_product(&make_product());
        buf[0] = b'X';
        let err = read_product(&buf).unwrap_err();
        assert!(err.contains("bad magic"));
    }

    #[test]
    fn product_rejects_bad_crc() {
        let mut buf = write_product(&make_product());
        let last = buf.len() - 1;
        buf[last] ^= 0xFF; // corrupt last byte
        let err = read_product(&buf).unwrap_err();
        assert!(err.contains("crc mismatch"));
    }

    #[test]
    fn read_window_returns_partial_region() {
        let product = make_product();
        let window = read_window(&product, 1, 1, 2, 2);
        // 2x2 pixels × 4 bytes = 16 bytes
        assert_eq!(window.len(), 16);
    }
}
