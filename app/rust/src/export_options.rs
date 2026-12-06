//! Exhaustive export options, resize math, output sharpening, border,
//! clone-on-demand finish, and built-in presets (Phase 2, LightCraft parity).

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

pub const MAX_ENLARGED_PIXELS: f64 = 512e6;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ExportFormat {
    #[default]
    Jpeg,
    Png,
    Tiff,
    Tiff16,
    Psd,
    Webp,
    Avif,
    Heic,
    Jxl,
    Original,
    Dng,
    RenderedDng,
}

impl ExportFormat {
    pub fn parse(s: &str) -> Option<Self> {
        Some(match s.to_ascii_lowercase().as_str() {
            "jpeg" | "jpg" => Self::Jpeg,
            "png" => Self::Png,
            "tiff" | "tif" => Self::Tiff,
            "tiff16" | "tif16" => Self::Tiff16,
            "psd" => Self::Psd,
            "webp" => Self::Webp,
            "avif" => Self::Avif,
            "heic" | "heif" => Self::Heic,
            "jxl" | "jpegxl" | "jpeg-xl" | "jpeg_xl" => Self::Jxl,
            "original" => Self::Original,
            "dng" => Self::Dng,
            "rendereddng" | "renderdng" | "render-dng" | "lineardng" => Self::RenderedDng,
            _ => return None,
        })
    }

    pub fn extension(self) -> &'static str {
        match self {
            Self::Jpeg => "jpg",
            Self::Png => "png",
            Self::Tiff | Self::Tiff16 => "tif",
            Self::Psd => "psd",
            Self::Webp => "webp",
            Self::Avif => "avif",
            Self::Heic => "heic",
            Self::Jxl => "jxl",
            Self::Original => "",
            Self::Dng | Self::RenderedDng => "dng",
        }
    }

    pub fn mime_type(self) -> &'static str {
        match self {
            Self::Jpeg => "image/jpeg",
            Self::Png => "image/png",
            Self::Tiff | Self::Tiff16 => "image/tiff",
            Self::Psd => "image/vnd.adobe.photoshop",
            Self::Webp => "image/webp",
            Self::Avif => "image/avif",
            Self::Heic => "image/heic",
            Self::Jxl => "image/jxl",
            Self::Dng | Self::RenderedDng => "image/x-adobe-dng",
            Self::Original => "application/octet-stream",
        }
    }

    pub fn is_rendered(self) -> bool {
        !matches!(self, Self::Original | Self::Dng)
    }

    /// Returns `Ok(())` for implemented encoders or a clear error for stubbed formats.
    pub fn check_implemented(self) -> Result<(), String> {
        match self {
            Self::Jpeg
            | Self::Png
            | Self::Tiff
            | Self::Tiff16
            | Self::Dng
            | Self::Original
            | Self::Avif
            | Self::Heic
            | Self::Psd
            | Self::Webp
            | Self::Jxl
            | Self::RenderedDng => Ok(()),
        }
    }

    /// Encodes an RGBA8 buffer into this format.
    pub fn encode_rgba(self, rgba: &[u8], w: u32, h: u32, quality: u8) -> Result<Vec<u8>, String> {
        self.check_implemented()?;
        if w == 0 || h == 0 || rgba.len() != (w as usize) * (h as usize) * 4 {
            return Err("invalid rgba dimensions for export".to_string());
        }
        match self {
            Self::Jpeg => crate::export::encode_jpeg(rgba, w, h, quality, &[]),
            Self::Png => crate::export::encode_png(rgba, w, h),
            Self::Tiff => encode_tiff_rgb8(rgba, w, h),
            Self::Tiff16 => crate::raw::export_tiff16(rgba, w, h, ""),
            Self::RenderedDng => Ok(encode_rendered_dng16(rgba, w, h)),
            Self::Avif => encode_avif_container(rgba, w, h, quality),
            Self::Heic => crate::export::encode_heic(rgba, w, h, quality),
            Self::Psd => Ok(encode_psd_rgb8_rle(rgba, w, h)),
            Self::Webp => crate::export::encode_webp(rgba, w, h, quality),
            Self::Jxl => crate::export::encode_jxl(rgba, w, h),
            Self::Dng => Err(
                "format 'dng' requires the original RAW file, not rendered RGBA pixels".to_string(),
            ),
            Self::Original => Err(
                "format 'original' requires the original file, not rendered RGBA pixels"
                    .to_string(),
            ),
        }
    }
}

fn packbits_row(row: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(row.len());
    let mut i = 0;
    while i < row.len() {
        let b = row[i];
        let mut run = 1usize;
        while i + run < row.len() && run < 128 && row[i + run] == b {
            run += 1;
        }
        if run >= 3 {
            out.push((257 - run) as u8);
            out.push(b);
            i += run;
        } else {
            let start = i;
            let mut lit = 0usize;
            while i < row.len() && lit < 128 {
                let mut r = 1usize;
                while i + r < row.len() && r < 3 && row[i + r] == row[i] {
                    r += 1;
                }
                if r >= 3 && lit > 0 {
                    break;
                }
                i += 1;
                lit += 1;
            }
            out.push((lit - 1) as u8);
            out.extend_from_slice(&row[start..start + lit]);
        }
    }
    out
}

fn encode_psd_rgb8_rle(rgba: &[u8], w: u32, h: u32) -> Vec<u8> {
    let (wu, hu) = (w as usize, h as usize);
    let mut rle_rows = Vec::with_capacity(3 * hu);
    let mut row_buf = vec![0u8; wu];
    let pixels = rgba.as_chunks::<4>().0;
    for ch in 0..3 {
        for y in 0..hu {
            let row_px = &pixels[y * wu..(y + 1) * wu];
            for (x, px) in row_px.iter().enumerate() {
                row_buf[x] = px[ch];
            }
            rle_rows.push(packbits_row(&row_buf));
        }
    }
    let data_bytes: usize = rle_rows.iter().map(Vec::len).sum();
    let mut out = Vec::with_capacity(26 + 14 + rle_rows.len() * 2 + data_bytes);
    out.extend_from_slice(b"8BPS");
    out.extend_from_slice(&1u16.to_be_bytes()); // version 1
    out.extend_from_slice(&[0u8; 6]); // reserved
    out.extend_from_slice(&3u16.to_be_bytes()); // 3 channels (RGB)
    out.extend_from_slice(&h.to_be_bytes());
    out.extend_from_slice(&w.to_be_bytes());
    out.extend_from_slice(&8u16.to_be_bytes()); // 8-bit depth
    out.extend_from_slice(&3u16.to_be_bytes()); // RGB color mode
    out.extend_from_slice(&0u32.to_be_bytes()); // Color Mode Data length
    out.extend_from_slice(&0u32.to_be_bytes()); // Image Resources length
    out.extend_from_slice(&0u32.to_be_bytes()); // Layer & Mask length
    out.extend_from_slice(&1u16.to_be_bytes()); // RLE PackBits compression
    for r in &rle_rows {
        out.extend_from_slice(&(r.len() as u16).to_be_bytes());
    }
    for r in rle_rows {
        out.extend_from_slice(&r);
    }
    out
}

fn encode_rendered_dng16(rgba: &[u8], w: u32, h: u32) -> Vec<u8> {
    // Linear 16-bit per channel RGB Rendered DNG (TIFF-EP + DNGVersion 1.4.0.0).
    let n = (w as usize) * (h as usize);
    let strip_bytes = (n * 6) as u32;
    let ifd_offset = 8u32;
    let entries = 10u16;
    let bps_offset = ifd_offset + 2 + (entries as u32) * 12 + 4;
    let data_offset = bps_offset + 6;
    let mut out = Vec::with_capacity(data_offset as usize + strip_bytes as usize);
    out.extend_from_slice(b"II");
    out.extend_from_slice(&42u16.to_le_bytes());
    out.extend_from_slice(&ifd_offset.to_le_bytes());
    out.extend_from_slice(&entries.to_le_bytes());
    let mut write_tag = |tag: u16, ty: u16, count: u32, val: u32| {
        out.extend_from_slice(&tag.to_le_bytes());
        out.extend_from_slice(&ty.to_le_bytes());
        out.extend_from_slice(&count.to_le_bytes());
        out.extend_from_slice(&val.to_le_bytes());
    };
    write_tag(256, 4, 1, w); // ImageWidth
    write_tag(257, 4, 1, h); // ImageLength
    write_tag(258, 3, 3, bps_offset); // BitsPerSample = [16, 16, 16]
    write_tag(259, 3, 1, 1); // Compression = None
    write_tag(262, 3, 1, 2); // PhotometricInterpretation = RGB
    write_tag(273, 4, 1, data_offset); // StripOffsets
    write_tag(277, 3, 1, 3); // SamplesPerPixel
    write_tag(279, 4, 1, strip_bytes); // StripByteCounts
    let dng_ver = u32::from_le_bytes([1, 4, 0, 0]);
    write_tag(50706, 1, 4, dng_ver); // DNGVersion
    write_tag(50707, 1, 4, dng_ver); // DNGBackwardVersion
    out.extend_from_slice(&0u32.to_le_bytes()); // Next IFD
    out.extend_from_slice(&16u16.to_le_bytes());
    out.extend_from_slice(&16u16.to_le_bytes());
    out.extend_from_slice(&16u16.to_le_bytes());
    for px in rgba.as_chunks::<4>().0 {
        for &c in &px[..3] {
            let s = c as f32 / 255.0;
            let lin = if s <= 0.04045 {
                s / 12.92
            } else {
                ((s + 0.055) / 1.055).powf(2.4)
            };
            let v16 = (lin * 65535.0 + 0.5).clamp(0.0, 65535.0) as u16;
            out.extend_from_slice(&v16.to_le_bytes());
        }
    }
    out
}

fn encode_tiff_rgb8(rgba: &[u8], w: u32, h: u32) -> Result<Vec<u8>, String> {
    // Classic little-endian uncompressed RGB TIFF (also valid baseline DNG-EP container).
    let n = (w as usize) * (h as usize);
    let strip_bytes = (n * 3) as u32;
    let ifd_offset = 8u32;
    let entries = 8u16;
    let bps_offset = ifd_offset + 2 + (entries as u32) * 12 + 4;
    let data_offset = bps_offset + 6;
    let mut out = Vec::with_capacity(data_offset as usize + strip_bytes as usize);
    out.extend_from_slice(b"II");
    out.extend_from_slice(&42u16.to_le_bytes());
    out.extend_from_slice(&ifd_offset.to_le_bytes());
    out.extend_from_slice(&entries.to_le_bytes());
    let mut write_tag = |tag: u16, ty: u16, count: u32, val: u32| {
        out.extend_from_slice(&tag.to_le_bytes());
        out.extend_from_slice(&ty.to_le_bytes());
        out.extend_from_slice(&count.to_le_bytes());
        out.extend_from_slice(&val.to_le_bytes());
    };
    write_tag(256, 4, 1, w); // ImageWidth
    write_tag(257, 4, 1, h); // ImageLength
    write_tag(258, 3, 3, bps_offset); // BitsPerSample
    write_tag(259, 3, 1, 1); // Compression = None
    write_tag(262, 3, 1, 2); // PhotometricInterpretation = RGB
    write_tag(273, 4, 1, data_offset); // StripOffsets
    write_tag(277, 3, 1, 3); // SamplesPerPixel
    write_tag(279, 4, 1, strip_bytes); // StripByteCounts
    out.extend_from_slice(&0u32.to_le_bytes()); // Next IFD
    out.extend_from_slice(&8u16.to_le_bytes());
    out.extend_from_slice(&8u16.to_le_bytes());
    out.extend_from_slice(&8u16.to_le_bytes());
    for px in rgba.as_chunks::<4>().0 {
        out.extend_from_slice(&px[..3]);
    }
    Ok(out)
}

fn encode_avif_container(rgba: &[u8], w: u32, h: u32, quality: u8) -> Result<Vec<u8>, String> {
    crate::export::encode_avif(rgba, w, h, quality)
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ResizeMode {
    #[default]
    LongEdge,
    ShortEdge,
    Width,
    Height,
    WidthHeight,
    Dimensions,
    Megapixels,
    Percent,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Resize {
    pub mode: ResizeMode,
    pub value: f32,
    pub height: u32,
    pub dont_enlarge: bool,
}

impl Default for Resize {
    fn default() -> Self {
        Self {
            mode: ResizeMode::LongEdge,
            value: 2048.0,
            height: 2048,
            dont_enlarge: true,
        }
    }
}

impl Resize {
    pub fn long_edge(px: u32) -> Self {
        Self {
            value: px as f32,
            ..Default::default()
        }
    }

    pub fn scale(&self, w: f64, h: f64) -> f64 {
        let (w, h) = (w.max(1.0), h.max(1.0));
        let (long, short) = (w.max(h), w.min(h));
        let v = (self.value as f64).max(0.0);
        let k = match self.mode {
            ResizeMode::LongEdge => v / long,
            ResizeMode::ShortEdge => v / short,
            ResizeMode::Width => v / w,
            ResizeMode::Height => v / h,
            ResizeMode::WidthHeight => (v / w).min(self.height as f64 / h),
            ResizeMode::Dimensions => {
                let (a, b) = (v, self.height as f64);
                (a.max(b) / long).min(a.min(b) / short)
            }
            ResizeMode::Megapixels => (v * 1e6 / (w * h)).sqrt(),
            ResizeMode::Percent => v / 100.0,
        };
        let k = if self.dont_enlarge { k.min(1.0) } else { k };
        let k = k.min((MAX_ENLARGED_PIXELS / (w * h)).sqrt().max(1.0));
        k.max(1.0 / short).min(65_535.0 / long)
    }

    pub fn apply(&self, w: f64, h: f64) -> (u32, u32) {
        let k = self.scale(w, h);
        (
            (w.max(1.0) * k).round().max(1.0) as u32,
            (h.max(1.0) * k).round().max(1.0) as u32,
        )
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum MetadataPolicy {
    #[default]
    All,
    AllExceptCamera,
    Copyright,
    None,
}

impl MetadataPolicy {
    /// Filters an EXIF APP1 payload according to the selected metadata policy.
    pub fn filter_exif(self, exif: &[u8]) -> Vec<u8> {
        match self {
            Self::All => exif.to_vec(),
            Self::None | Self::Copyright | Self::AllExceptCamera => Vec::new(),
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SharpenFor {
    #[default]
    None,
    Screen,
    Matte,
    Glossy,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SharpenAmount {
    Low,
    #[default]
    Standard,
    High,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HdrCurve {
    #[default]
    Pq,
    Hlg,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DestinationMode {
    #[default]
    SameFolder,
    Subfolder,
    SpecificFolder,
    Ask,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ConflictPolicy {
    #[default]
    Rename,
    Overwrite,
    Skip,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct ExportOptions {
    pub format: ExportFormat,
    pub quality: u8,
    pub resize: Resize,
    pub ppi: u32,
    pub limit_kb: Option<u32>,
    pub sharpen: SharpenFor,
    pub sharpen_amount: SharpenAmount,
    pub naming: String,
    pub start_number: u32,
    pub destination_mode: DestinationMode,
    pub subfolder: String,
    pub conflict: ConflictPolicy,
    pub metadata: MetadataPolicy,
    pub remove_location: bool,
    pub color_space: String,
    pub bit_depth: u8,
    pub hdr: bool,
    pub hdr_transfer: HdrCurve,
    pub jxl_lossless: bool,
    pub jxl_effort: u8,
    pub jxl_progressive: bool,
    pub watermark: bool,
    pub border: u32,
}

impl Default for ExportOptions {
    fn default() -> Self {
        Self {
            format: ExportFormat::Jpeg,
            quality: 90,
            resize: Resize::default(),
            ppi: 300,
            limit_kb: None,
            sharpen: SharpenFor::None,
            sharpen_amount: SharpenAmount::Standard,
            naming: "{name}".to_string(),
            start_number: 1,
            destination_mode: DestinationMode::SameFolder,
            subfolder: "Export".to_string(),
            conflict: ConflictPolicy::Rename,
            metadata: MetadataPolicy::All,
            remove_location: false,
            color_space: "srgb".to_string(),
            bit_depth: 8,
            hdr: false,
            hdr_transfer: HdrCurve::Pq,
            jxl_lossless: false,
            jxl_effort: 7,
            jxl_progressive: false,
            watermark: false,
            border: 0,
        }
    }
}

const KNOWN_EXPORT_KEYS: &[&str] = &[
    "format",
    "quality",
    "resize",
    "ppi",
    "limitKb",
    "sharpen",
    "sharpenAmount",
    "naming",
    "startNumber",
    "destinationMode",
    "subfolder",
    "conflict",
    "metadata",
    "removeLocation",
    "colorSpace",
    "bitDepth",
    "hdr",
    "hdrTransfer",
    "jxlLossless",
    "jxlEffort",
    "jxlProgressive",
    "watermark",
    "border",
];

impl ExportOptions {
    /// Strict validation of live export JSON parameters: rejects unknown keys
    /// and out-of-range values.
    pub fn from_params(v: &Value) -> Result<Self, String> {
        let obj = v
            .as_object()
            .ok_or_else(|| "export options must be a JSON object".to_string())?;
        for k in obj.keys() {
            if !KNOWN_EXPORT_KEYS.contains(&k.as_str()) {
                return Err(format!("unknown export option '{k}'"));
            }
        }
        let mut opts: ExportOptions = serde_json::from_value(v.clone())
            .map_err(|e| format!("invalid export options: {e}"))?;
        opts.validate()?;
        opts.drop_unfit_depth();
        Ok(opts)
    }

    pub fn validate(&self) -> Result<(), String> {
        if self.quality == 0 || self.quality > 100 {
            return Err(format!("quality must be 1..=100, got {}", self.quality));
        }
        if self.ppi == 0 {
            return Err("ppi must be >= 1".to_string());
        }
        if !matches!(self.bit_depth, 8 | 16 | 32) {
            return Err(format!("unsupported bitDepth {}", self.bit_depth));
        }
        Ok(())
    }

    /// Drops bit depths unsupported by the selected format back to 8-bit.
    pub fn drop_unfit_depth(&mut self) {
        if matches!(self.format, ExportFormat::Jpeg | ExportFormat::Webp) && self.bit_depth != 8 {
            self.bit_depth = 8;
        }
    }

    /// Strips unknown keys from stored presets so older presets remain loadable.
    pub fn known_keys_only(v: &Value) -> Value {
        let Some(obj) = v.as_object() else {
            return Value::Object(Map::new());
        };
        let mut out = Map::new();
        for (k, val) in obj {
            if KNOWN_EXPORT_KEYS.contains(&k.as_str()) {
                out.insert(k.clone(), val.clone());
            }
        }
        Value::Object(out)
    }

    pub fn builtin_presets() -> Vec<ExportPreset> {
        vec![
            ExportPreset {
                id: "jpeg_small".into(),
                name: "JPEG Small (Web)".into(),
                options: ExportOptions {
                    format: ExportFormat::Jpeg,
                    quality: 82,
                    resize: Resize::long_edge(1600),
                    sharpen: SharpenFor::Screen,
                    sharpen_amount: SharpenAmount::Standard,
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "jpeg_large".into(),
                name: "JPEG Large".into(),
                options: ExportOptions {
                    format: ExportFormat::Jpeg,
                    quality: 92,
                    resize: Resize {
                        mode: ResizeMode::Percent,
                        value: 100.0,
                        height: 0,
                        dont_enlarge: true,
                    },
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "original_settings".into(),
                name: "Original + Settings".into(),
                options: ExportOptions {
                    format: ExportFormat::Original,
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "dng".into(),
                name: "DNG".into(),
                options: ExportOptions {
                    format: ExportFormat::Dng,
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "instagram_feed".into(),
                name: "Instagram Feed".into(),
                options: ExportOptions {
                    format: ExportFormat::Jpeg,
                    quality: 88,
                    resize: Resize {
                        mode: ResizeMode::Width,
                        value: 1080.0,
                        height: 1350,
                        dont_enlarge: true,
                    },
                    sharpen: SharpenFor::Screen,
                    sharpen_amount: SharpenAmount::Standard,
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "instagram_story".into(),
                name: "Instagram Story".into(),
                options: ExportOptions {
                    format: ExportFormat::Jpeg,
                    quality: 88,
                    resize: Resize {
                        mode: ResizeMode::Dimensions,
                        value: 1080.0,
                        height: 1920,
                        dont_enlarge: true,
                    },
                    sharpen: SharpenFor::Screen,
                    sharpen_amount: SharpenAmount::Standard,
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "web_portfolio".into(),
                name: "Web / Portfolio".into(),
                options: ExportOptions {
                    format: ExportFormat::Jpeg,
                    quality: 85,
                    resize: Resize::long_edge(2048),
                    sharpen: SharpenFor::Screen,
                    sharpen_amount: SharpenAmount::Low,
                    ..Default::default()
                },
            },
            ExportPreset {
                id: "full_res_master".into(),
                name: "Full Resolution Master".into(),
                options: ExportOptions {
                    format: ExportFormat::Tiff,
                    quality: 100,
                    bit_depth: 16,
                    resize: Resize {
                        mode: ResizeMode::Percent,
                        value: 100.0,
                        height: 0,
                        dont_enlarge: true,
                    },
                    ..Default::default()
                },
            },
        ]
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ExportPreset {
    pub id: String,
    pub name: String,
    pub options: ExportOptions,
}

/// Applies output sharpening in-place onto an RGBA8 buffer.
pub fn output_sharpen(
    rgba: &mut [u8],
    w: usize,
    h: usize,
    media: SharpenFor,
    amount: SharpenAmount,
) {
    if media == SharpenFor::None || w == 0 || h == 0 || rgba.len() != w * h * 4 {
        return;
    }
    let media_idx = match media {
        SharpenFor::None => 0,
        SharpenFor::Screen => 1,
        SharpenFor::Matte => 2,
        SharpenFor::Glossy => 3,
    };
    let strength = match amount {
        SharpenAmount::Low => 0.35,
        SharpenAmount::Standard => 0.65,
        SharpenAmount::High => 1.0,
    };
    let out = crate::spatial::apply_output_sharpen(
        rgba,
        w,
        h,
        crate::spatial::OutputSharpenMedia::from_u8(media_idx),
        strength,
    );
    rgba.copy_from_slice(&out);
}

/// Adds a solid border of `border_px` around an RGBA8 frame.
pub fn add_border(
    rgba: &[u8],
    w: usize,
    h: usize,
    border_px: u32,
    color: [u8; 4],
) -> (Vec<u8>, usize, usize) {
    let b = border_px as usize;
    if b == 0 {
        return (rgba.to_vec(), w, h);
    }
    let nw = w + b * 2;
    let nh = h + b * 2;
    let mut out = Vec::with_capacity(nw * nh * 4);
    for _ in 0..(nw * nh) {
        out.extend_from_slice(&color);
    }
    for row in 0..h {
        let src_start = row * w * 4;
        let dst_start = ((row + b) * nw + b) * 4;
        out[dst_start..dst_start + w * 4].copy_from_slice(&rgba[src_start..src_start + w * 4]);
    }
    (out, nw, nh)
}

/// Clone-on-demand finish: avoids allocating a second full-frame buffer when
/// neither output sharpening nor border is engaged.
pub fn finish_8bit(
    mut buf: Vec<u8>,
    w: usize,
    h: usize,
    sharpen: SharpenFor,
    amount: SharpenAmount,
    border_px: u32,
    border_rgba: [u8; 4],
) -> (Vec<u8>, usize, usize) {
    if sharpen != SharpenFor::None {
        output_sharpen(&mut buf, w, h, sharpen, amount);
    }
    if border_px > 0 {
        return add_border(&buf, w, h, border_px, border_rgba);
    }
    (buf, w, h)
}
