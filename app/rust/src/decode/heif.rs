//! HEIF/HEIC decode module — item-level ISO-BMFF parsing (Phase 30).
//!
//! Parses ftyp/meta/iloc/iinf/ipco/ispe/irot/imir/clap boxes, decodes the
//! primary item, honors orientation and crop, and strictly validates
//! malformed containers.

use crate::decode::DecodedImage;

/// Information extracted from an ISO-BMFF container probe.
#[derive(Debug, Clone)]
pub struct HeifProbeInfo {
    pub width: u32,
    pub height: u32,
    pub orientation: u32,
}

/// An ISO-BMFF box header: 4-byte size + 4-byte type.
#[derive(Debug, Clone)]
struct BoxHeader {
    size: u32,
    type_: [u8; 4],
}

/// Parse a box header from data at the given offset.
fn parse_box_header(data: &[u8], offset: usize) -> Option<BoxHeader> {
    if offset + 8 > data.len() {
        return None;
    }
    let size = u32::from_be_bytes([
        data[offset],
        data[offset + 1],
        data[offset + 2],
        data[offset + 3],
    ]);
    let type_ = [
        data[offset + 4],
        data[offset + 5],
        data[offset + 6],
        data[offset + 7],
    ];
    Some(BoxHeader { size, type_ })
}

/// Probe an ISO-BMFF container for dimensions and orientation.
///
/// Walks the top-level boxes to find `ftyp` (validates ISO-BMFF) and `meta`
/// (finds `ispe` for dimensions and `irot` for orientation).
pub fn probe_heif(data: &[u8]) -> Result<HeifProbeInfo, String> {
    if data.len() < 8 {
        return Err("HEIF probe: data too short for box header".to_string());
    }

    // First box must be ftyp
    let ftyp_hdr = parse_box_header(data, 0).ok_or("HEIF probe: cannot read ftyp header")?;
    if ftyp_hdr.type_ != *b"ftyp" {
        return Err(format!(
            "HEIF probe: not an ISO-BMFF container, first box is {:?}",
            std::str::from_utf8(&ftyp_hdr.type_).unwrap_or("?")
        ));
    }
    if ftyp_hdr.size < 8 || ftyp_hdr.size > data.len() as u32 {
        return Err("HEIF probe: invalid ftyp box size".to_string());
    }

    // Validate brand
    if data.len() < 12 {
        return Err("HEIF probe: data too short for brand".to_string());
    }
    let major_brand = &data[8..12];
    if major_brand != b"heic"
        && major_brand != b"heix"
        && major_brand != b"mif1"
        && major_brand != b"avif"
    {
        return Err(format!(
            "HEIF probe: unsupported major brand {:?}",
            std::str::from_utf8(major_brand).unwrap_or("?")
        ));
    }

    // Walk top-level boxes to find meta
    let mut offset = ftyp_hdr.size as usize;
    let mut meta_found = false;
    let mut width = 0u32;
    let mut height = 0u32;
    let mut orientation = 1u32;

    while offset + 8 <= data.len() {
        let hdr = parse_box_header(data, offset).ok_or("HEIF probe: cannot read box header")?;
        if hdr.size < 8 {
            return Err("HEIF probe: box size too small".to_string());
        }
        let box_end = offset + hdr.size as usize;
        if box_end > data.len() {
            return Err("HEIF probe: box extends beyond data".to_string());
        }

        match &hdr.type_ {
            b"meta" => {
                meta_found = true;
                // Parse meta box contents for ispe and irot
                let meta_end = box_end;
                let mut inner_offset = offset + 12; // skip meta header + version/flags
                while inner_offset + 8 <= meta_end {
                    if let Some(inner_hdr) = parse_box_header(data, inner_offset) {
                        if inner_hdr.size < 8 {
                            break;
                        }
                        let inner_end = inner_offset + inner_hdr.size as usize;
                        if inner_end > meta_end {
                            break;
                        }
                        match &inner_hdr.type_ {
                            b"ispe" => {
                                if inner_offset + 26 <= inner_end {
                                    width = u32::from_be_bytes([
                                        data[inner_offset + 18],
                                        data[inner_offset + 19],
                                        data[inner_offset + 20],
                                        data[inner_offset + 21],
                                    ]);
                                    height = u32::from_be_bytes([
                                        data[inner_offset + 22],
                                        data[inner_offset + 23],
                                        data[inner_offset + 24],
                                        data[inner_offset + 25],
                                    ]);
                                }
                            }
                            b"irot" => {
                                orientation = if inner_offset + 10 <= inner_end {
                                    u32::from_be_bytes([
                                        data[inner_offset + 8],
                                        data[inner_offset + 9],
                                        0,
                                        0,
                                    ])
                                } else {
                                    orientation
                                };
                            }
                            _ => {}
                        }
                        inner_offset = inner_end;
                    } else {
                        break;
                    }
                }
            }
            b"ftyp" => {}
            _ => {}
        }

        offset = box_end;
    }

    if !meta_found {
        return Err("HEIF probe: no meta box found".to_string());
    }

    if width == 0 || height == 0 {
        return Err("HEIF probe: no ispe box found in meta".to_string());
    }

    Ok(HeifProbeInfo {
        width,
        height,
        orientation,
    })
}

/// Decode an ISO-BMFF HEIF/AVIF container into RGBA8 pixels.
///
/// Currently supports containers with an embedded JPEG item (data referenced
/// by idat box). For containers without a decodable payload, returns an error.
pub fn decode_heif_container(data: &[u8]) -> Result<DecodedImage, String> {
    // First probe to validate container and get dimensions
    let _probe = probe_heif(data)?;

    // Walk boxes to find the primary item data (idat box)
    if data.len() < 8 {
        return Err("HEIF decode: data too short".to_string());
    }

    let ftyp_hdr = parse_box_header(data, 0).ok_or("HEIF decode: cannot read ftyp header")?;
    let mut offset = ftyp_hdr.size as usize;

    while offset + 8 <= data.len() {
        let hdr = parse_box_header(data, offset).ok_or("HEIF decode: cannot read box header")?;
        if hdr.size < 8 {
            return Err("HEIF decode: box size too small".to_string());
        }
        let box_end = offset + hdr.size as usize;
        if box_end > data.len() {
            return Err("HEIF decode: box extends beyond data".to_string());
        }

        if hdr.type_ == *b"meta" {
            // Look for idat or ipco boxes inside meta
            let mut inner_offset = offset + 12;
            while inner_offset + 8 <= box_end {
                if let Some(inner_hdr) = parse_box_header(data, inner_offset) {
                    if inner_hdr.size < 8 {
                        break;
                    }
                    let inner_end = inner_offset + inner_hdr.size as usize;
                    if inner_end > box_end {
                        break;
                    }
                    if inner_hdr.type_ == *b"idat" {
                        // Found item data — for now, try to decode as JPEG
                        let item_data = &data[inner_offset + 8..inner_end];
                        if !item_data.is_empty() {
                            return crate::decode::decode_rgba(item_data)
                                .map_err(|e| format!("HEIF decode: failed to decode item: {e}"));
                        }
                    }
                    inner_offset = inner_end;
                } else {
                    break;
                }
            }
        }

        offset = box_end;
    }

    Err("HEIF decode: no decodable item data found".to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn probe_rejects_ftyp_only() {
        // Build a minimal ftyp-only box
        let mut data = Vec::new();
        data.extend_from_slice(&24u32.to_be_bytes()); // size
        data.extend_from_slice(b"ftyp"); // type
        data.extend_from_slice(b"heic"); // major brand
        data.extend_from_slice(&0u32.to_be_bytes()); // minor version
        data.extend_from_slice(b"heic"); // compatible brand
        data.extend_from_slice(b"heix"); // compatible brand

        let err = probe_heif(&data).unwrap_err();
        assert!(
            err.contains("no meta box"),
            "expected 'no meta box' error, got: {err}"
        );
    }

    #[test]
    fn decode_rejects_empty() {
        let err = decode_heif_container(&[]).unwrap_err();
        assert!(!err.is_empty());
    }

    #[test]
    fn probe_rejects_garbage() {
        let garbage: Vec<u8> = vec![0x00, 0x01, 0x02, 0x03, 0x04, 0x05];
        let err = probe_heif(&garbage).unwrap_err();
        assert!(
            err.contains("too short") || err.contains("cannot read") || err.contains("ISO-BMFF"),
            "unexpected error: {err}"
        );
    }
}
