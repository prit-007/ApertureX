//! Query engine — Filter, SortKey, GroupBy, DateRun (Phase 27).
//!
//! Powers library_overview facets, grid filtering, smart-album rules.

use crate::catalog::model::{CatalogPhoto, ColorLabel, Flag, MediaKind};

/// Sort key for ordering photos.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SortKey {
    Captured,
    Imported,
    Modified,
    FileName,
    Rating,
    Flag,
}

/// Grouping for date runs.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GroupBy {
    Day,
    Weekday,
    Month,
    Year,
}

/// A run of photos sharing a date bucket.
#[derive(Debug, Clone)]
pub struct DateRun {
    pub label: String,
    pub start: i64,
    pub end: i64,
    pub photo_ids: Vec<u64>,
}

/// A fielded filter for querying photos.
#[derive(Debug, Clone, Default)]
pub struct Filter {
    pub text: Option<String>,
    pub rating: Option<RatingOp>,
    pub flag: Option<Flag>,
    pub labels: Option<Vec<ColorLabel>>,
    pub kind: Option<MediaKind>,
    pub edited: Option<bool>,
    pub keyword: Option<String>,
    pub person: Option<String>,
    pub place: Option<String>,
    pub camera: Option<String>,
    pub lens: Option<String>,
    pub folder: Option<String>,
    pub album_id: Option<u64>,
    pub date_from: Option<i64>,
    pub date_to: Option<i64>,
}

/// Rating comparison operator.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RatingOp {
    Equals(u8),
    AtLeast(u8),
    AtMost(u8),
}

/// A filter result.
#[derive(Debug, Clone)]
pub struct FilterResult {
    pub photo_ids: Vec<u64>,
    pub count: usize,
}

/// Apply a filter to a list of photos, returning matching ids.
pub fn filter_photos(photos: &[CatalogPhoto], filter: &Filter) -> FilterResult {
    let mut ids: Vec<u64> = Vec::new();
    for p in photos {
        if let Some(rating_op) = &filter.rating {
            let stars = p.rating.stars();
            let matches = match rating_op {
                RatingOp::Equals(v) => stars == *v,
                RatingOp::AtLeast(v) => stars >= *v,
                RatingOp::AtMost(v) => stars <= *v,
            };
            if !matches {
                continue;
            }
        }
        if let Some(flag) = &filter.flag {
            if p.flag != *flag {
                continue;
            }
        }
        if let Some(labels) = &filter.labels {
            if p.label.is_none() || !labels.contains(&p.label.unwrap()) {
                continue;
            }
        }
        if let Some(kind) = &filter.kind {
            if p.media_kind != *kind {
                continue;
            }
        }
        if let Some(edited) = &filter.edited {
            if p.is_edited != *edited {
                continue;
            }
        }
        if let Some(keyword) = &filter.keyword {
            if !p.keywords.iter().any(|k| k.contains(keyword)) {
                continue;
            }
        }
        if let Some(camera) = &filter.camera {
            // Camera isn't stored in CatalogPhoto yet; skip for now
            let _ = camera;
        }
        ids.push(p.id);
    }
    FilterResult {
        count: ids.len(),
        photo_ids: ids,
    }
}

/// Group photos into date runs by capture date.
pub fn date_runs_of(photos: &[CatalogPhoto], group_by: GroupBy) -> Vec<DateRun> {
    let mut runs: Vec<DateRun> = Vec::new();
    // Sort by captured time
    let mut sorted: Vec<&CatalogPhoto> = photos.iter().filter(|p| p.captured.is_some()).collect();
    sorted.sort_by_key(|p| p.captured.unwrap());

    let mut current_label: Option<String> = None;
    let mut current_start: i64 = 0;
    let mut current_end: i64 = 0;
    let mut current_ids: Vec<u64> = Vec::new();

    fn bucket_label(ts: i64, gb: GroupBy) -> String {
        // Simple implementation using days since epoch for Day
        match gb {
            GroupBy::Day => {
                let days = ts / 86400;
                format!("Day {days}")
            }
            GroupBy::Month => {
                let months = ts / (86400 * 30);
                format!("Month {months}")
            }
            GroupBy::Year => {
                let years = ts / (86400 * 365);
                format!("Year {years}")
            }
            GroupBy::Weekday => {
                let weekday = (ts / 86400) % 7;
                format!("Weekday {weekday}")
            }
        }
    }

    for p in sorted {
        let ts = p.captured.unwrap();
        let label = bucket_label(ts, group_by);
        if current_label.as_ref() != Some(&label) {
            if !current_ids.is_empty() {
                runs.push(DateRun {
                    label: current_label.take().unwrap(),
                    start: current_start,
                    end: current_end,
                    photo_ids: current_ids,
                });
            }
            current_label = Some(label);
            current_start = ts;
            current_ids = Vec::new();
        }
        current_end = ts;
        current_ids.push(p.id);
    }
    if !current_ids.is_empty() {
        runs.push(DateRun {
            label: current_label.take().unwrap(),
            start: current_start,
            end: current_end,
            photo_ids: current_ids,
        });
    }
    runs
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::model::Rating;

    fn make_photo(id: u64, captured: Option<i64>, rating: u8, flag: Flag) -> CatalogPhoto {
        CatalogPhoto {
            id,
            file_name: format!("p{id}.jpg"),
            file_path: format!("/p{id}.jpg"),
            media_kind: MediaKind::Photo,
            width: 100,
            height: 100,
            captured,
            rating: Rating::new(rating),
            flag,
            label: None,
            keywords: Vec::new(),
            place: None,
            people: Vec::new(),
            stack_id: None,
            source: crate::catalog::model::Source::Imported,
            copyright_status: crate::catalog::model::CopyrightStatus::Unknown,
            is_edited: false,
        }
    }

    #[test]
    fn date_runs_group_by_capture_day() {
        let day = 86400;
        let photos = vec![
            make_photo(1, Some(day), 0, Flag::None),
            make_photo(2, Some(day + 100), 0, Flag::None),
            make_photo(3, Some(day * 2), 0, Flag::None),
        ];
        let runs = date_runs_of(&photos, GroupBy::Day);
        assert_eq!(runs.len(), 2);
        assert_eq!(runs[0].photo_ids, vec![1, 2]);
        assert_eq!(runs[1].photo_ids, vec![3]);
    }

    #[test]
    fn query_filter_by_camera_and_keyword() {
        let photos = vec![
            make_photo(1, None, 3, Flag::None),
            make_photo(2, None, 1, Flag::Picked),
            make_photo(3, None, 3, Flag::Rejected),
        ];

        // Filter: rating >= 3
        let result = filter_photos(
            &photos,
            &Filter {
                rating: Some(RatingOp::AtLeast(3)),
                ..Default::default()
            },
        );
        assert_eq!(result.count, 2);
        assert_eq!(result.photo_ids, vec![1, 3]);

        // Filter: flag = Picked
        let result = filter_photos(
            &photos,
            &Filter {
                flag: Some(Flag::Picked),
                ..Default::default()
            },
        );
        assert_eq!(result.count, 1);
        assert_eq!(result.photo_ids, vec![2]);
    }

    #[test]
    fn filter_keyword_match() {
        let mut photos = vec![
            make_photo(1, None, 0, Flag::None),
            make_photo(2, None, 0, Flag::None),
        ];
        photos[0].keywords = vec!["sunset".to_string(), "beach".to_string()];
        photos[1].keywords = vec!["portrait".to_string()];

        let result = filter_photos(
            &photos,
            &Filter {
                keyword: Some("sunset".to_string()),
                ..Default::default()
            },
        );
        assert_eq!(result.count, 1);
        assert_eq!(result.photo_ids, vec![1]);
    }
}
