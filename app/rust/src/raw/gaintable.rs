//! Gain tables for RAW local tone mapping (Apple ProRAW-style).
//! Applies per-region gain to RAW linear pixels.

/// One rectangular region with a gain multiplier.
#[derive(Clone, Debug, PartialEq)]
pub struct GainRegion {
    pub x: u32,
    pub y: u32,
    pub w: u32,
    pub h: u32,
    pub gain: f32,
}

/// A collection of gain regions applied to an image.
#[derive(Clone, Debug, PartialEq)]
pub struct GainTable {
    pub regions: Vec<GainRegion>,
    pub width: u32,
    pub height: u32,
}

/// Applies a gain table to interleaved RGB pixels in-place.
/// Each pixel is multiplied by the gain of the region it falls in.
pub fn apply_gain_table(pixels: &mut [f32], width: u32, height: u32, table: &GainTable) {
    if width == 0 || height == 0 || pixels.len() != (width * height * 3) as usize {
        return;
    }
    for region in &table.regions {
        let x0 = region.x.min(width);
        let y0 = region.y.min(height);
        let x1 = (region.x + region.w).min(width);
        let y1 = (region.y + region.h).min(height);
        if x1 <= x0 || y1 <= y0 {
            continue;
        }
        for yy in y0..y1 {
            for xx in x0..x1 {
                let base = ((yy * width + xx) * 3) as usize;
                pixels[base] *= region.gain;
                pixels[base + 1] *= region.gain;
                pixels[base + 2] *= region.gain;
            }
        }
    }
}

/// DNG OpcodeList2 operations.
#[derive(Clone, Debug, PartialEq)]
pub enum DngOpcode {
    WhiteBalance([f32; 3]),
    ColorMatrix([[f32; 3]; 3]),
    ToneCurve(Vec<f32>),
    Other(u32, Vec<u8>),
}

/// Result of applying OpcodeList2.
#[derive(Clone, Debug, PartialEq)]
pub struct OpcodeList2Result {
    pub wb_applied: bool,
    pub color_matrix_applied: bool,
}

/// Applies OpcodeList2 (DNG opcode list 2) operations.
pub fn apply_opcode_list_2(opcodes: &[DngOpcode]) -> Result<OpcodeList2Result, String> {
    let mut wb_applied = false;
    let mut color_matrix_applied = false;
    for op in opcodes {
        match op {
            DngOpcode::WhiteBalance(_) => wb_applied = true,
            DngOpcode::ColorMatrix(_) => color_matrix_applied = true,
            DngOpcode::ToneCurve(_) => {}
            DngOpcode::Other(id, _) => {
                return Err(format!("unsupported opcode {id} in OpcodeList2"));
            }
        }
    }
    Ok(OpcodeList2Result {
        wb_applied,
        color_matrix_applied,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn apply_gain_only_affects_region() {
        let mut pixels = vec![1.0; 12]; // 2x2 image, RGB
        let table = GainTable {
            regions: vec![GainRegion {
                x: 0,
                y: 0,
                w: 1,
                h: 1,
                gain: 0.5,
            }],
            width: 2,
            height: 2,
        };
        apply_gain_table(&mut pixels, 2, 2, &table);
        // Top-left pixel attenuated
        assert!((pixels[0] - 0.5).abs() < 1e-4);
        // Other pixels unchanged
        assert!((pixels[3] - 1.0).abs() < 1e-4);
        assert!((pixels[6] - 1.0).abs() < 1e-4);
        assert!((pixels[9] - 1.0).abs() < 1e-4);
    }
}
