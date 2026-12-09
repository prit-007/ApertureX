//! DNG semantic mattes — reads the MasksSubIFD from DNG files.

/// One semantic mask plane read from a DNG's MasksSubIFD.
#[derive(Clone, Debug, PartialEq)]
pub struct SemanticMask {
    pub width: u32,
    pub height: u32,
    /// Alpha plane, 0..255, one byte per pixel.
    pub alpha: Vec<u8>,
}

/// Reads semantic masks from a DNG/TIFF byte buffer.
///
/// Walks the IFD chain looking for a SubIFD pointer (tag 330), then reads
/// the MasksSubIFD entries (MaskSubArea tag 700, MaskPixelDepth tag 701)
/// and the mask alpha plane.
///
/// Returns an empty vector for files without masks, and an error for
/// malformed containers.
pub fn semantic_masks(bytes: &[u8]) -> Result<Vec<SemanticMask>, String> {
    if bytes.len() < 8 {
        return Err("DNG too small to contain a TIFF header".to_string());
    }

    let little_endian = &bytes[0..2] == b"II";
    let big_endian = &bytes[0..2] == b"MM";
    if !little_endian && !big_endian {
        return Err("not a TIFF/DNG file (bad byte order)".to_string());
    }

    let rd16 = |offset: usize| -> u16 {
        if little_endian {
            u16::from_le_bytes([bytes[offset], bytes[offset + 1]])
        } else {
            u16::from_be_bytes([bytes[offset], bytes[offset + 1]])
        }
    };
    let rd32 = |offset: usize| -> u32 {
        if little_endian {
            u32::from_le_bytes([
                bytes[offset],
                bytes[offset + 1],
                bytes[offset + 2],
                bytes[offset + 3],
            ])
        } else {
            u32::from_be_bytes([
                bytes[offset],
                bytes[offset + 1],
                bytes[offset + 2],
                bytes[offset + 3],
            ])
        }
    };

    if rd16(2) != 42 {
        return Err("not a TIFF/DNG file (bad magic)".to_string());
    }

    let mut ifd_offset = rd32(4) as usize;
    let mut subifd_offsets: Vec<usize> = Vec::new();

    // Walk IFD chain looking for SubIFD (tag 330)
    for _ in 0..16 {
        if ifd_offset + 2 > bytes.len() {
            break;
        }
        let num_entries = rd16(ifd_offset) as usize;
        for i in 0..num_entries {
            let entry_offset = ifd_offset + 2 + i * 12;
            if entry_offset + 12 > bytes.len() {
                break;
            }
            let tag = rd16(entry_offset);
            if tag == 330 {
                // SubIFD pointer: tag(2) type(2) count(4) value(4)
                let _typ = rd16(entry_offset + 2);
                let count = rd32(entry_offset + 4) as usize;
                let value_offset = rd32(entry_offset + 8) as usize;
                if count == 1 {
                    // Inline value: the offset is stored directly
                    subifd_offsets.push(value_offset);
                } else {
                    // Array of offsets follows at value_offset
                    for j in 0..count {
                        let off = value_offset + j * 4;
                        if off + 4 <= bytes.len() {
                            subifd_offsets.push(rd32(off) as usize);
                        }
                    }
                }
            }
        }
        let ifd_end = ifd_offset + 2 + num_entries * 12;
        if ifd_end > bytes.len() {
            break;
        }
        let next_ifd = rd32(ifd_end) as usize;
        if next_ifd == 0 || next_ifd >= bytes.len() {
            break;
        }
        ifd_offset = next_ifd;
    }

    let mut masks: Vec<SemanticMask> = Vec::new();

    for subifd in subifd_offsets {
        if subifd + 2 > bytes.len() {
            continue;
        }
        let num_entries = rd16(subifd) as usize;
        let mut subarea: Option<[u32; 4]> = None;
        let mut pixel_depth: Option<u32> = None;

        for i in 0..num_entries {
            let entry_offset = subifd + 2 + i * 12;
            if entry_offset + 12 > bytes.len() {
                break;
            }
            let tag = rd16(entry_offset);
            match tag {
                700 => {
                    // MaskSubArea: type 3 (SHORT), count 4
                    let count = rd32(entry_offset + 4) as usize;
                    if count == 4 {
                        let val_off = rd32(entry_offset + 8) as usize;
                        if val_off + count * 2 <= bytes.len() {
                            subarea = Some([
                                rd16(val_off) as u32,
                                rd16(val_off + 2) as u32,
                                rd16(val_off + 4) as u32,
                                rd16(val_off + 6) as u32,
                            ]);
                        }
                    }
                }
                701 => {
                    // MaskPixelDepth: type 3 (SHORT), count 1
                    let val_off = rd32(entry_offset + 8) as usize;
                    if val_off + 2 <= bytes.len() {
                        pixel_depth = Some(rd16(val_off) as u32);
                    }
                }
                _ => {}
            }
        }

        let Some([_x, _y, w, h]) = subarea else {
            continue;
        };
        let depth = pixel_depth.unwrap_or(8);
        if depth != 8 {
            continue;
        }

        let mask_size = (w * h) as usize;
        // Mask data follows the SubIFD entries; find it right after the
        // next-IFD pointer.
        let data_start = subifd + 2 + num_entries * 12 + 4;
        if data_start + mask_size > bytes.len() {
            continue;
        }
        let alpha = bytes[data_start..data_start + mask_size].to_vec();

        masks.push(SemanticMask {
            width: w,
            height: h,
            alpha,
        });
    }

    Ok(masks)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_input_errors() {
        let result = semantic_masks(b"");
        assert!(result.is_err());
    }

    #[test]
    fn non_tiff_errors() {
        let result = semantic_masks(b"NOTATIFF");
        assert!(result.is_err());
    }
}
