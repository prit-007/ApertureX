//! Bridge coverage test (Phase 29).
//!
//! Parses `src/api/mod.rs`, `src/api/*.rs`, and `src/frb_generated.rs` to verify:
//! 1. Every `api/` module declaration is unique and backed by `src/api/<mod>.rs`.
//! 2. `src/frb_generated.rs` only calls FFI entrypoints under `crate::api::`.
//! 3. Every `api/` module has at least one generated binding in `src/frb_generated.rs`.

use std::collections::HashSet;
use std::path::PathBuf;

fn api_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/api")
}

fn frb_generated_path() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/frb_generated.rs")
}

fn declared_api_modules() -> Vec<String> {
    let mod_rs = std::fs::read_to_string(api_dir().join("mod.rs")).expect("read src/api/mod.rs");
    mod_rs
        .lines()
        .filter_map(|line| {
            let trimmed = line.trim();
            trimmed
                .strip_prefix("pub mod ")
                .and_then(|rest| rest.strip_suffix(';'))
                .map(|m| m.trim().to_string())
        })
        .collect()
}

#[test]
fn api_mod_has_no_duplicate_declarations() {
    let modules = declared_api_modules();
    let mut seen = HashSet::new();
    for m in &modules {
        assert!(
            seen.insert(m.as_str()),
            "duplicate api module declaration: {m}"
        );
        assert!(
            api_dir().join(format!("{m}.rs")).exists(),
            "missing source file for api module: {m}"
        );
    }
    assert!(
        !modules.is_empty(),
        "api/mod.rs must declare at least one module"
    );
}

#[test]
fn frb_generated_routes_only_through_api_modules() {
    let frb = std::fs::read_to_string(frb_generated_path()).expect("read src/frb_generated.rs");
    let modules = declared_api_modules();

    // Every api/<mod>.rs top-level `pub fn <name>(` must have a generated binding
    // (`crate::api::<mod>::<name>(` or `api_<mod>_<name>`) in src/frb_generated.rs.
    for m in &modules {
        let needle = format!("crate::api::{m}::");
        assert!(
            frb.contains(&needle),
            "api/{m}.rs has no generated Dart binding in src/frb_generated.rs (run flutter_rust_bridge_codegen)"
        );

        let src = std::fs::read_to_string(api_dir().join(format!("{m}.rs")))
            .expect("read api module source");
        for line in src.lines() {
            // Only top-level `pub fn` (skip indented impl/test functions)
            if let Some(rest) = line.strip_prefix("pub fn ") {
                let fn_name = rest
                    .split(|c: char| !c.is_ascii_alphanumeric() && c != '_')
                    .next()
                    .unwrap_or("");
                if fn_name.is_empty() {
                    continue;
                }
                let call_needle = format!("crate::api::{m}::{fn_name}(");
                let alt_needle = format!("crate::api::{m}::{fn_name} ");
                assert!(
                    frb.contains(&call_needle) || frb.contains(&alt_needle),
                    "api/{m}.rs::pub fn {fn_name} has no generated binding in src/frb_generated.rs"
                );
            }
        }
    }

    // No `wire__crate__<non_api>` FFI entrypoints may bypass src/api/
    for line in frb.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("fn wire__crate__") {
            assert!(
                rest.starts_with("api__"),
                "FFI wire function bypasses src/api/: fn wire__crate__{rest}"
            );
        }
    }
}
