//! Contact sheet renderer — paginated proof sheets for client review (Phase 28).

/// Standard paper sizes (in mm).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PaperSize {
    A4,     // 210 × 297 mm
    Letter, // 215.9 × 279.4 mm
}

impl PaperSize {
    pub fn width_mm(self) -> f32 {
        match self {
            PaperSize::A4 => 210.0,
            PaperSize::Letter => 215.9,
        }
    }
    pub fn height_mm(self) -> f32 {
        match self {
            PaperSize::A4 => 297.0,
            PaperSize::Letter => 279.4,
        }
    }
}

/// Default print resolution (DPI).
pub const DEFAULT_DPI: f32 = 150.0;

/// Contact sheet layout options.
#[derive(Debug, Clone)]
pub struct ContactSheetOptions {
    pub paper_size: PaperSize,
    pub columns: u32,
    pub rows: u32,
    pub margin_mm: f32,
    pub dpi: f32,
    pub captions: bool,
}

impl Default for ContactSheetOptions {
    fn default() -> Self {
        Self {
            paper_size: PaperSize::A4,
            columns: 4,
            rows: 5,
            margin_mm: 10.0,
            dpi: DEFAULT_DPI,
            captions: true,
        }
    }
}

/// Result of rendering a contact sheet page.
#[derive(Debug, Clone)]
pub struct ContactSheetPage {
    pub page_index: u32,
    pub width_px: u32,
    pub height_px: u32,
    pub cells: Vec<ContactCell>,
}

/// A single cell on a contact sheet page.
#[derive(Debug, Clone)]
pub struct ContactCell {
    pub photo_id: u32,
    pub x_px: u32,
    pub y_px: u32,
    pub w_px: u32,
    pub h_px: u32,
}

/// Render a contact sheet from a list of photo IDs.
/// Returns one page per batch of columns*rows photos.
pub fn render_contact_sheet(
    photo_ids: &[u32],
    options: &ContactSheetOptions,
) -> Result<Vec<ContactSheetPage>, String> {
    if photo_ids.is_empty() {
        return Err("no photos for contact sheet".to_string());
    }
    if options.columns == 0 || options.columns > 8 {
        return Err("columns must be 1..=8".to_string());
    }
    if options.rows == 0 || options.rows > 10 {
        return Err("rows must be 1..=10".to_string());
    }

    let mm_per_px = 25.4 / options.dpi;
    let printable_w_mm = options.paper_size.width_mm() - 2.0 * options.margin_mm;
    let printable_h_mm = options.paper_size.height_mm() - 2.0 * options.margin_mm;

    let cell_w_mm = printable_w_mm / options.columns as f32;
    let cell_h_mm = printable_h_mm / options.rows as f32;

    let cell_w_px = (cell_w_mm / mm_per_px).round() as u32;
    let cell_h_px = (cell_h_mm / mm_per_px).round() as u32;

    let margin_px = (options.margin_mm / mm_per_px).round() as u32;
    let page_w_px = (options.paper_size.width_mm() / mm_per_px).round() as u32;
    let page_h_px = (options.paper_size.height_mm() / mm_per_px).round() as u32;

    let per_page = options.columns * options.rows;
    let total_pages = (photo_ids.len() as u32).div_ceil(per_page);

    let mut pages = Vec::new();
    for page_idx in 0..total_pages {
        let start = (page_idx as usize) * per_page as usize;
        let end = ((page_idx as usize + 1) * per_page as usize).min(photo_ids.len());
        let mut cells = Vec::new();

        for (i, &pid) in photo_ids[start..end].iter().enumerate() {
            let col = (i % options.columns as usize) as u32;
            let row = (i / options.columns as usize) as u32;
            let x_px = margin_px + col * cell_w_px;
            let y_px = margin_px + row * cell_h_px;

            cells.push(ContactCell {
                photo_id: pid,
                x_px,
                y_px,
                w_px: cell_w_px,
                h_px: cell_h_px,
            });
        }

        pages.push(ContactSheetPage {
            page_index: page_idx,
            width_px: page_w_px,
            height_px: page_h_px,
            cells,
        });
    }

    Ok(pages)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_options() -> ContactSheetOptions {
        ContactSheetOptions {
            paper_size: PaperSize::A4,
            columns: 4,
            rows: 5,
            margin_mm: 10.0,
            dpi: 150.0,
            captions: true,
        }
    }

    #[test]
    fn contact_sheet_grid_fits_page_bounds() {
        let photo_ids: Vec<u32> = (0..20).collect();
        let options = make_options();
        let pages = render_contact_sheet(&photo_ids, &options).expect("render should succeed");

        // A4 at 150 DPI: 210mm/25.4 * 150 ≈ 1240 px wide
        // With 10mm margins: printable ≈ 190mm ≈ 1122 px
        // 4 columns: each cell ≈ 280 px
        assert!(!pages.is_empty());
        for page in &pages {
            assert_eq!(page.width_px, 1240); // A4 width at 150 DPI
            assert_eq!(page.height_px, 1754); // A4 height at 150 DPI

            // All cells must be within page bounds
            for cell in &page.cells {
                assert!(
                    cell.x_px + cell.w_px <= page.width_px,
                    "cell {} extends beyond right edge",
                    cell.photo_id
                );
                assert!(
                    cell.y_px + cell.h_px <= page.height_px,
                    "cell {} extends beyond bottom edge",
                    cell.photo_id
                );
            }
        }
    }

    #[test]
    fn contact_sheet_respects_columns_rows_cap() {
        let photo_ids: Vec<u32> = vec![1, 2, 3];

        // Columns > 8 should fail
        let mut opts = make_options();
        opts.columns = 9;
        let err = render_contact_sheet(&photo_ids, &opts).unwrap_err();
        assert!(err.contains("columns"));

        // Rows > 10 should fail
        let mut opts = make_options();
        opts.rows = 11;
        let err = render_contact_sheet(&photo_ids, &opts).unwrap_err();
        assert!(err.contains("rows"));

        // Columns = 0 should fail
        let mut opts = make_options();
        opts.columns = 0;
        let err = render_contact_sheet(&photo_ids, &opts).unwrap_err();
        assert!(err.contains("columns"));

        // Rows = 0 should fail
        let mut opts = make_options();
        opts.rows = 0;
        let err = render_contact_sheet(&photo_ids, &opts).unwrap_err();
        assert!(err.contains("rows"));
    }

    #[test]
    fn contact_sheet_paginates_correctly() {
        let photo_ids: Vec<u32> = (0..23).collect(); // 23 photos, 4*5=20 per page → 2 pages
        let options = make_options();
        let pages = render_contact_sheet(&photo_ids, &options).expect("render should succeed");

        assert_eq!(pages.len(), 2);
        assert_eq!(pages[0].cells.len(), 20); // first page full
        assert_eq!(pages[1].cells.len(), 3); // second page has remaining 3

        // Page 0 should have photos 0..19
        for (i, cell) in pages[0].cells.iter().enumerate() {
            assert_eq!(cell.photo_id, i as u32);
        }
        // Page 1 should have photos 20..22
        for (i, cell) in pages[1].cells.iter().enumerate() {
            assert_eq!(cell.photo_id, (20 + i) as u32);
        }
    }

    #[test]
    fn contact_sheet_rejects_empty() {
        let err = render_contact_sheet(&[], &make_options()).unwrap_err();
        assert!(err.contains("no photos"));
    }
}
