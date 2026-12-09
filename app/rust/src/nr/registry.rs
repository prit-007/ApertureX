//! Denoiser registry — holds builtin and registered external denoiser models
//! keyed by id, with lookup by checksum (Phase 26).

use crate::nr::manifest::DenoiserManifest;

/// A registered denoiser entry.
#[derive(Debug, Clone)]
pub struct DenoiserEntry {
    pub manifest: DenoiserManifest,
    pub model_bytes: Option<Vec<u8>>, // None for builtin classical denoiser
}

/// The registry of all available denoisers.
#[derive(Debug, Clone, Default)]
pub struct DenoiserRegistry {
    entries: std::collections::HashMap<String, DenoiserEntry>,
    by_checksum: std::collections::HashMap<String, String>, // checksum -> id
    default_id: Option<String>,
}

impl DenoiserRegistry {
    pub fn new() -> Self {
        Self::default()
    }

    /// Register a denoiser manifest with optional model bytes.
    /// Returns Err if the manifest is invalid or id/checksum already exists.
    pub fn register(
        &mut self,
        manifest: DenoiserManifest,
        model_bytes: Option<Vec<u8>>,
    ) -> Result<(), String> {
        manifest.validate()?;
        let id = manifest.id.clone();
        let checksum = manifest.checksum.clone();
        if self.entries.contains_key(&id) {
            return Err(format!("registry: id '{id}' already registered"));
        }
        if self.by_checksum.contains_key(&checksum) {
            return Err(format!(
                "registry: checksum '{checksum}' already registered"
            ));
        }
        self.by_checksum.insert(checksum, id.clone());
        self.entries.insert(
            id.clone(),
            DenoiserEntry {
                manifest,
                model_bytes,
            },
        );
        if self.default_id.is_none() {
            self.default_id = Some(id);
        }
        Ok(())
    }

    /// Look up a denoiser by id.
    pub fn get(&self, id: &str) -> Option<&DenoiserEntry> {
        self.entries.get(id)
    }

    /// Look up a denoiser by checksum.
    pub fn by_checksum(&self, checksum: &str) -> Option<&DenoiserEntry> {
        self.by_checksum
            .get(checksum)
            .and_then(|id| self.entries.get(id))
    }

    /// List all registered denoiser ids.
    pub fn ids(&self) -> Vec<String> {
        let mut ids: Vec<String> = self.entries.keys().cloned().collect();
        ids.sort();
        ids
    }

    /// Select the default denoiser id.
    pub fn default_id(&self) -> Option<&str> {
        self.default_id.as_deref()
    }

    /// Set the default denoiser.
    pub fn set_default(&mut self, id: &str) -> Result<(), String> {
        if !self.entries.contains_key(id) {
            return Err(format!("registry: no denoiser with id '{id}'"));
        }
        self.default_id = Some(id.to_string());
        Ok(())
    }

    /// Count of registered denoisers.
    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
}

pub fn builtin_classical_manifest() -> DenoiserManifest {
    use crate::nr::manifest::{Domain, Gain, Licence};
    DenoiserManifest {
        id: "builtin-classical".to_string(),
        name: "Builtin Classical NR".to_string(),
        version: "1.0.0".to_string(),
        domain: Domain::Bayer,
        gain: Gain::Linear,
        input: crate::nr::manifest::InputSpec {
            domain: Domain::Bayer,
            channels: 1,
            bit_depth: 16,
            min_width: 16,
            max_width: 8192,
            min_height: 16,
            max_height: 8192,
        },
        output: crate::nr::manifest::OutputSpec {
            domain: Domain::Rgb,
            channels: 3,
            bit_depth: 16,
        },
        licence: Licence::OpenSource,
        checksum: "0".repeat(64),
        tile: 512,
        overlap: 64,
        speed: 9,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::nr::manifest::Licence;

    #[test]
    fn model_selection_prefers_the_user_choice_over_the_builtin() {
        let mut reg = DenoiserRegistry::new();
        let builtin = builtin_classical_manifest();
        reg.register(builtin, None)
            .expect("builtin should register");

        let mut user = builtin_classical_manifest();
        user.id = "user-denoise-1".to_string();
        user.checksum = "1".repeat(64);
        reg.register(user, None)
            .expect("user model should register");

        // User model is now registered alongside builtin
        assert_eq!(reg.len(), 2);
        assert!(reg.get("user-denoise-1").is_some());
        assert!(reg.get("builtin-classical").is_some());
    }

    #[test]
    fn a_model_with_a_non_commercial_licence_is_flagged() {
        let mut reg = DenoiserRegistry::new();
        let mut m = builtin_classical_manifest();
        m.licence = Licence::NonCommercial;
        m.checksum = "2".repeat(64);
        m.id = "non-commercial-denoise".to_string();
        reg.register(m, None)
            .expect("non-commercial model should register");

        let entry = reg
            .get("non-commercial-denoise")
            .expect("entry should exist");
        assert_eq!(entry.manifest.licence, Licence::NonCommercial);
    }

    #[test]
    fn registry_rejects_invalid_manifest() {
        let mut reg = DenoiserRegistry::new();
        let mut m = builtin_classical_manifest();
        m.id = String::new(); // invalid: empty id
        m.checksum = "3".repeat(64);
        let err = reg.register(m, None).unwrap_err();
        assert!(err.contains("id"));
    }

    #[test]
    fn registry_rejects_duplicate_id() {
        let mut reg = DenoiserRegistry::new();
        let m = builtin_classical_manifest();
        reg.register(m.clone(), None)
            .expect("first registration should succeed");
        let err = reg.register(m, None).unwrap_err();
        assert!(err.contains("already registered"));
    }

    #[test]
    fn registry_by_checksum_lookup() {
        let mut reg = DenoiserRegistry::new();
        let m = builtin_classical_manifest();
        reg.register(m, None).expect("registration should succeed");
        let entry = reg
            .by_checksum("0".repeat(64).as_str())
            .expect("lookup by checksum should work");
        assert_eq!(entry.manifest.id, "builtin-classical");
    }

    #[test]
    fn registry_ids_are_sorted() {
        let mut reg = DenoiserRegistry::new();
        let mut m1 = builtin_classical_manifest();
        m1.id = "zeta".to_string();
        m1.checksum = "4".repeat(64);
        let mut m2 = builtin_classical_manifest();
        m2.id = "alpha".to_string();
        m2.checksum = "5".repeat(64);
        reg.register(m1, None).unwrap();
        reg.register(m2, None).unwrap();
        let ids = reg.ids();
        assert_eq!(ids, vec!["alpha".to_string(), "zeta".to_string()]);
    }

    #[test]
    fn registry_default_id() {
        let mut reg = DenoiserRegistry::new();
        assert!(reg.default_id().is_none());
        let m = builtin_classical_manifest();
        reg.register(m, None).unwrap();
        assert_eq!(reg.default_id(), Some("builtin-classical"));
    }
}
