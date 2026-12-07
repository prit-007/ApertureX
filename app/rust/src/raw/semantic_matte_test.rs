use crate::raw::semantic::*;

fn build_tiff_with_mask() -> Vec<u8> {
    let mut tiff = Vec::new();
    // TIFF header: II (little endian), magic 42, IFD0 offset = 8
    tiff.extend_from_slice(b"II");
    tiff.extend_from_slice(&42u16.to_le_bytes());
    tiff.extend_from_slice(&8u32.to_le_bytes());

    // IFD0: 1 entry - SubIFD pointer (tag 330)
    let masks_ifd_offset = 200u32;
    tiff.extend_from_slice(&1u16.to_le_bytes()); // 1 entry
    tiff.extend_from_slice(&330u16.to_le_bytes()); // tag: SubIFD
    tiff.extend_from_slice(&4u16.to_le_bytes()); // type: LONG
    tiff.extend_from_slice(&1u32.to_le_bytes()); // count: 1
    tiff.extend_from_slice(&masks_ifd_offset.to_le_bytes()); // value: offset to MasksSubIFD
    tiff.extend_from_slice(&0u32.to_le_bytes()); // next IFD = 0

    // Pad to MasksSubIFD at offset 200
    while tiff.len() < masks_ifd_offset as usize {
        tiff.push(0);
    }

    // MasksSubIFD: 2 entries (MaskSubArea=700, MaskPixelDepth=701)
    // Mask data goes right after the IFD (offset 230), which is where
    // semantic_matches() looks for it.
    let mask_data_offset = 230u32;

    tiff.extend_from_slice(&2u16.to_le_bytes()); // 2 entries

    // Entry 1: MaskSubArea (tag 700), type SHORT(3), count 4
    // Value offset = 246 (right after IFD entries)
    let subarea_offset = 246u32;
    tiff.extend_from_slice(&700u16.to_le_bytes());
    tiff.extend_from_slice(&3u16.to_le_bytes());
    tiff.extend_from_slice(&4u32.to_le_bytes());
    tiff.extend_from_slice(&subarea_offset.to_le_bytes());

    // Entry 2: MaskPixelDepth (tag 701), type SHORT(3), count 1
    // Value offset = 254 (right after subarea data)
    let pixel_depth_offset = 254u32;
    tiff.extend_from_slice(&701u16.to_le_bytes());
    tiff.extend_from_slice(&3u16.to_le_bytes());
    tiff.extend_from_slice(&1u32.to_le_bytes());
    tiff.extend_from_slice(&pixel_depth_offset.to_le_bytes());

    // Next IFD offset = 0
    tiff.extend_from_slice(&0u32.to_le_bytes());

    // Mask data: 4x4 = 16 bytes of alpha (255 = opaque) at offset 230
    while tiff.len() < mask_data_offset as usize {
        tiff.push(0);
    }
    tiff.extend_from_slice(&[255u8; 16]);

    // Subarea data: [0, 0, 4, 4] as SHORTs at offset 246
    while tiff.len() < subarea_offset as usize {
        tiff.push(0);
    }
    tiff.extend_from_slice(&0u16.to_le_bytes());
    tiff.extend_from_slice(&0u16.to_le_bytes());
    tiff.extend_from_slice(&4u16.to_le_bytes());
    tiff.extend_from_slice(&4u16.to_le_bytes());

    // Pixel depth: 8 as SHORT at offset 254
    while tiff.len() < pixel_depth_offset as usize {
        tiff.push(0);
    }
    tiff.extend_from_slice(&8u16.to_le_bytes());

    tiff
}

#[test]
fn semantic_masks_reads_the_dng_masks_subifd() {
    let tiff = build_tiff_with_mask();
    let masks = semantic_masks(&tiff).expect("should parse masks");
    assert_eq!(masks.len(), 1);
    assert_eq!(masks[0].width, 4);
    assert_eq!(masks[0].height, 4);
    assert!(masks[0].alpha.iter().all(|&a| a == 255));
}

#[test]
fn semantic_masks_returns_empty_for_a_file_without_masks() {
    // Minimal valid TIFF: "II" + magic 42 + IFD0 offset = 0 (no entries)
    let tiff = b"II*\0\0\0\0\0\0\0";
    let masks = semantic_masks(tiff).expect("should not error");
    assert!(masks.is_empty(), "expected no masks, got {}", masks.len());
}

#[test]
fn semantic_masks_rejects_garbage() {
    let result = semantic_masks(b"NOTATIFF");
    assert!(result.is_err(), "garbage should be rejected");
}
