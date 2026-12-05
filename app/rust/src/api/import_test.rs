use super::*;
use crate::api::engine::EngineError;

#[test]
fn import_rejects_relative_path() {
    let res = import_photos(vec!["relative/photo.jpg".into()], false, false);
    assert!(matches!(res, Err(EngineError::Library(_))));
}

#[test]
fn import_report_structure() {
    let dir = std::env::temp_dir().join("aperturex_phase8_import_test");
    let _ = std::fs::create_dir_all(&dir);
    let file_path = dir.join("sample.jpg");
    let jpeg = crate::api::engine::synthetic_jpeg(8, 8);
    std::fs::write(&file_path, &jpeg).expect("write temp jpeg");

    let abs = file_path.to_string_lossy().to_string();
    let report = import_photos(vec![abs.clone()], false, false).expect("import ok");
    assert_eq!(report.imported.len(), 1);
    assert_eq!(report.duplicates, 0);
    assert!(report.existing.is_empty());
    assert!(report.failed.is_empty());

    // Duplicate detection by content hash
    let dup_report = import_photos(vec![abs], false, false).expect("dup import ok");
    assert_eq!(dup_report.duplicates, 1);
    assert_eq!(dup_report.existing.len(), 1);

    let _ = std::fs::remove_dir_all(&dir);
}
