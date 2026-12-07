//! Print package — cell-based page layout for contact sheets and print packages (Phase 28).

/// Maximum pixels per page (prevents memory blowout).
pub const MAX_PAGE_PIXELS: u64 = 100_000_000;
/// Maximum pages per print job.
pub const MAX_JOB_PAGES: u32 = 100;

/// A print cell with position and size on a page.
#[derive(Debug, Clone)]
pub struct PrintCell {
    pub photo_id: u32,
    pub x_px: u32,
    pub y_px: u32,
    pub w_px: u32,
    pub h_px: u32,
}

/// A page in the print job.
#[derive(Debug, Clone)]
pub struct PrintPage {
    pub page_index: u32,
    pub width_px: u32,
    pub height_px: u32,
    pub cells: Vec<PrintCell>,
}

/// Result of auto-layout: pages with cells arranged without overlap.
#[derive(Debug, Clone)]
pub struct PrintLayout {
    pub pages: Vec<PrintPage>,
    pub total_pages: u32,
}

/// Auto-layout photos onto pages in a simple grid.
/// Each page gets as many cells as fit within MAX_PAGE_PIXELS.
pub fn auto_layout(
    photo_ids: &[u32],
    page_w_px: u32,
    page_h_px: u32,
    cell_w_px: u32,
    cell_h_px: u32,
) -> Result<PrintLayout, String> {
    if photo_ids.is_empty() {
        return Err("no photos for print layout".to_string());
    }

    let page_pixels = page_w_px as u64 * page_h_px as u64;
    if page_pixels > MAX_PAGE_PIXELS {
        return Err(format!(
            "page {page_pixels} px exceeds MAX_PAGE_PIXELS ({MAX_PAGE_PIXELS})"
        ));
    }

    let cols_per_page = (page_w_px / cell_w_px).max(1);
    let rows_per_page = (page_h_px / cell_h_px).max(1);
    let per_page = cols_per_page * rows_per_page;

    let total_pages = (photo_ids.len() as u32).div_ceil(per_page);
    if total_pages > MAX_JOB_PAGES {
        return Err(format!(
            "print job needs {total_pages} pages, exceeds MAX_JOB_PAGES ({MAX_JOB_PAGES})"
        ));
    }

    let mut pages = Vec::new();
    for page_idx in 0..total_pages {
        let start = (page_idx as usize) * per_page as usize;
        let end = ((page_idx as usize + 1) * per_page as usize).min(photo_ids.len());
        let mut cells = Vec::new();

        for (i, &pid) in photo_ids[start..end].iter().enumerate() {
            let col = (i % cols_per_page as usize) as u32;
            let row = (i / cols_per_page as usize) as u32;
            cells.push(PrintCell {
                photo_id: pid,
                x_px: col * cell_w_px,
                y_px: row * cell_h_px,
                w_px: cell_w_px,
                h_px: cell_h_px,
            });
        }

        pages.push(PrintPage {
            page_index: page_idx,
            width_px: page_w_px,
            height_px: page_h_px,
            cells,
        });
    }

    Ok(PrintLayout { pages, total_pages })
}

/// Check that no two cells on the same page overlap.
pub fn no_overlap(pages: &[PrintPage]) -> bool {
    for page in pages {
        for i in 0..page.cells.len() {
            for j in (i + 1)..page.cells.len() {
                let a = &page.cells[i];
                let b = &page.cells[j];
                if a.x_px < b.x_px + b.w_px
                    && a.x_px + a.w_px > b.x_px
                    && a.y_px < b.y_px + b.h_px
                    && a.y_px + a.h_px > b.y_px
                {
                    return false;
                }
            }
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn print_auto_layout_fills_pages_without_overlap() {
        let photo_ids: Vec<u32> = (0..50).collect();
        let layout = auto_layout(&photo_ids, 1240, 1754, 300, 300).expect("layout should succeed");

        assert!(layout.total_pages > 0);
        assert!(no_overlap(&layout.pages));

        // All photos should be placed exactly once
        let mut all_ids: Vec<u32> = Vec::new();
        for page in &layout.pages {
            for cell in &page.cells {
                all_ids.push(cell.photo_id);
            }
        }
        all_ids.sort();
        assert_eq!(all_ids, photo_ids);

        // No page exceeds MAX_PAGE_PIXELS
        for page in &layout.pages {
            let pixels = page.width_px as u64 * page.height_px as u64;
            assert!(pixels <= MAX_PAGE_PIXELS);
        }
    }

    #[test]
    fn print_job_pages_cap() {
        let photo_ids: Vec<u32> = (0..10_000).collect(); // Many photos → many pages
        let err = auto_layout(&photo_ids, 1240, 1754, 300, 300).unwrap_err();
        assert!(err.contains("MAX_JOB_PAGES"));
    }

    #[test]
    fn print_page_pixel_cap() {
        let err = auto_layout(
            &[1],
            200_000, // absurdly wide page
            200_000,
            100,
            100,
        )
        .unwrap_err();
        assert!(err.contains("MAX_PAGE_PIXELS"));
    }

    #[test]
    fn print_layout_no_overlap_verify() {
        let photo_ids: Vec<u32> = (0..10).collect();
        let layout = auto_layout(&photo_ids, 1240, 1754, 200, 200).expect("layout should succeed");
        assert!(no_overlap(&layout.pages));
    }

    #[test]
    fn print_rejects_empty() {
        let err = auto_layout(&[], 1240, 1754, 300, 300).unwrap_err();
        assert!(err.contains("no photos"));
    }
}
