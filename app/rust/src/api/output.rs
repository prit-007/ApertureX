//! Flutter Rust Bridge API for Phase 28 outputs: contact sheet, print layout, and reel export.

use crate::contact_sheet::{render_contact_sheet, ContactSheetOptions, PaperSize};
use crate::print_layout::{auto_layout, no_overlap};
use crate::reel::{export_reel, ReelSettings};

/// Input image slice for reel generation.
#[derive(Debug, Clone)]
pub struct ApiOutputImage {
    pub photo_id: u32,
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

/// Summary of rendered contact sheet pages.
#[derive(Debug, Clone)]
pub struct ApiContactSheetSummary {
    pub page_count: u32,
    pub first_page_width_px: u32,
    pub first_page_height_px: u32,
    pub total_cells: u32,
}

/// Computes a paginated contact sheet layout from `[photo_ids]`.
pub fn contact_sheet_render(
    photo_ids: Vec<u32>,
    columns: u32,
    rows: u32,
    captions: bool,
    paper_a4: bool,
) -> Result<ApiContactSheetSummary, String> {
    let opts = ContactSheetOptions {
        paper_size: if paper_a4 {
            PaperSize::A4
        } else {
            PaperSize::Letter
        },
        columns,
        rows,
        captions,
        ..Default::default()
    };
    let pages = render_contact_sheet(&photo_ids, &opts)?;
    let first = pages.first();
    let total_cells = pages.iter().map(|p| p.cells.len() as u32).sum();
    Ok(ApiContactSheetSummary {
        page_count: pages.len() as u32,
        first_page_width_px: first.map(|p| p.width_px).unwrap_or(0),
        first_page_height_px: first.map(|p| p.height_px).unwrap_or(0),
        total_cells,
    })
}

/// Computes an auto-layout print package plan as JSON.
pub fn print_auto_layout(
    photo_count: u32,
    page_w_px: u32,
    page_h_px: u32,
    cell_w_px: u32,
    cell_h_px: u32,
) -> Result<String, String> {
    let ids: Vec<u32> = (1..=photo_count).collect();
    let layout = auto_layout(&ids, page_w_px, page_h_px, cell_w_px, cell_h_px)?;
    let valid = no_overlap(&layout.pages);
    let pages_json: Vec<serde_json::Value> = layout
        .pages
        .iter()
        .map(|p| {
            serde_json::json!({
                "page_index": p.page_index,
                "width_px": p.width_px,
                "height_px": p.height_px,
                "cell_count": p.cells.len(),
            })
        })
        .collect();
    Ok(serde_json::json!({
        "total_pages": layout.total_pages,
        "no_overlap": valid,
        "pages": pages_json,
    })
    .to_string())
}

/// Generates a reel frame-sequence manifest JSON (honest frame-sequence output).
pub fn reel_export_frames(
    images: Vec<ApiOutputImage>,
    width: u32,
    height: u32,
    fps: u32,
    crossfade_frames: u32,
) -> Result<String, String> {
    let settings = ReelSettings {
        fps,
        width,
        height,
        crossfade_frames,
    };
    let frames: Vec<(u32, Vec<u8>)> = images.into_iter().map(|i| (i.photo_id, i.rgba)).collect();
    let manifest = export_reel(&frames, &settings, width, height)?;
    Ok(serde_json::json!({
        "fps": manifest.fps,
        "width": manifest.width,
        "height": manifest.height,
        "total_frames": manifest.total_frames,
        "duration_sec": manifest.duration_sec,
        "frame_count": manifest.frames.len(),
    })
    .to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn output_bridge_contact_sheet_print_and_reel_work() {
        let cs = contact_sheet_render(vec![1, 2, 3], 2, 2, true, true).unwrap();
        assert_eq!(cs.page_count, 1);
        assert_eq!(cs.total_cells, 3);

        let layout = print_auto_layout(4, 1200, 1800, 500, 700).unwrap();
        assert!(layout.contains("\"total_pages\":1"));
        assert!(layout.contains("\"no_overlap\":true"));

        let img = ApiOutputImage {
            photo_id: 1,
            width: 4,
            height: 4,
            rgba: vec![128; 4 * 4 * 4],
        };
        let reel = reel_export_frames(vec![img], 4, 4, 24, 0).unwrap();
        assert!(reel.contains("\"fps\":24"));
    }
}
