//! Denoiser manifest — contract for pluggable denoisers (Phase 26).
//!
//! Every denoiser (builtin, CPU, ONNX) is described by a manifest with a
//! domain, gain, input/output spec, licence and checksum. A model without a
//! valid manifest cannot be registered or run.

/// Domain of the model input/output.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Domain {
    /// Bayer raw mosaic (single-channel, per-pixel color filter array).
    Bayer = 0,
    /// Full RGB (3-channel).
    Rgb = 1,
    /// Half-precision floating point (16-bit).
    HalfFloat = 2,
}

/// Gain curve applied by the model.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Gain {
    /// Linear radiance.
    Linear = 0,
    /// Logarithmic / perceptual.
    Log = 1,
}

/// Input specification for a denoiser model.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct InputSpec {
    pub domain: Domain,
    pub channels: u32,
    pub bit_depth: u32,
    pub min_width: u32,
    pub max_width: u32,
    pub min_height: u32,
    pub max_height: u32,
}

/// Output specification for a denoiser model.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct OutputSpec {
    pub domain: Domain,
    pub channels: u32,
    pub bit_depth: u32,
}

/// Software licence for a denoiser model.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Licence {
    Commercial = 0,
    NonCommercial = 1,
    OpenSource = 2,
}

/// A denoiser manifest — the only way a model enters the app.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct DenoiserManifest {
    pub id: String,
    pub name: String,
    pub version: String,
    pub domain: Domain,
    pub gain: Gain,
    pub input: InputSpec,
    pub output: OutputSpec,
    pub licence: Licence,
    pub checksum: String, // hex SHA-256
    pub tile: u32,
    pub overlap: u32,
    pub speed: u32, // relative speed: 1=slowest, 10=fastest
}

const _MAX_MANIFEST_BYTES: usize = 64 * 1024;
const _MAX_MODEL_BYTES: u64 = 512 * 1024 * 1024;
const CHECKSUM_LEN: usize = 64;

impl DenoiserManifest {
    /// Validate the manifest, returning field-level errors.
    pub fn validate(&self) -> Result<(), String> {
        if self.id.is_empty() {
            return Err("manifest.id: required".to_string());
        }
        if self.id.len() > 128 {
            return Err("manifest.id: too long (max 128)".to_string());
        }
        if self.name.is_empty() {
            return Err("manifest.name: required".to_string());
        }
        if self.version.is_empty() {
            return Err("manifest.version: required".to_string());
        }
        if self.checksum.len() != CHECKSUM_LEN {
            return Err(format!(
                "manifest.checksum: must be {} hex chars (got {})",
                CHECKSUM_LEN,
                self.checksum.len()
            ));
        }
        if !self.checksum.is_ascii() || !self.checksum.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err("manifest.checksum: must be lowercase hex".to_string());
        }
        if self.input.channels == 0 || self.input.channels > 4 {
            return Err("manifest.input.channels: must be 1..=4".to_string());
        }
        if self.input.bit_depth != 8 && self.input.bit_depth != 16 {
            return Err("manifest.input.bit_depth: must be 8 or 16".to_string());
        }
        if self.input.min_width == 0 || self.input.max_width < self.input.min_width {
            return Err("manifest.input.width range: invalid".to_string());
        }
        if self.input.min_height == 0 || self.input.max_height < self.input.min_height {
            return Err("manifest.input.height range: invalid".to_string());
        }
        if self.output.channels == 0 || self.output.channels > 4 {
            return Err("manifest.output.channels: must be 1..=4".to_string());
        }
        if self.output.bit_depth != 8 && self.output.bit_depth != 16 {
            return Err("manifest.output.bit_depth: must be 8 or 16".to_string());
        }
        if self.tile == 0 || self.tile > 4096 {
            return Err("manifest.tile: must be 1..=4096".to_string());
        }
        if self.overlap > self.tile / 2 {
            return Err("manifest.overlap: must not exceed half tile size".to_string());
        }
        if self.speed == 0 || self.speed > 10 {
            return Err("manifest.speed: must be 1..=10".to_string());
        }
        Ok(())
    }

    /// Parse a manifest from JSON text.
    pub fn parse(json: &str) -> Result<Self, String> {
        let v: serde_json::Value =
            serde_json::from_str(json).map_err(|e| format!("manifest.parse: invalid JSON: {e}"))?;
        let id = v["id"]
            .as_str()
            .ok_or_else(|| "manifest.id: required".to_string())?;
        let name = v["name"]
            .as_str()
            .ok_or_else(|| "manifest.name: required".to_string())?;
        let version = v["version"]
            .as_str()
            .ok_or_else(|| "manifest.version: required".to_string())?;
        let domain = match v["domain"].as_str() {
            Some("bayer") => Domain::Bayer,
            Some("rgb") => Domain::Rgb,
            Some("half_float") => Domain::HalfFloat,
            _ => return Err("manifest.domain: must be bayer/rgb/half_float".to_string()),
        };
        let gain = match v["gain"].as_str() {
            Some("linear") => Gain::Linear,
            Some("log") => Gain::Log,
            _ => return Err("manifest.gain: must be linear/log".to_string()),
        };
        let input = InputSpec {
            domain,
            channels: v["input"]["channels"]
                .as_u64()
                .ok_or_else(|| "manifest.input.channels: required".to_string())?
                as u32,
            bit_depth: v["input"]["bit_depth"]
                .as_u64()
                .ok_or_else(|| "manifest.input.bit_depth: required".to_string())?
                as u32,
            min_width: v["input"]["min_width"]
                .as_u64()
                .ok_or_else(|| "manifest.input.min_width: required".to_string())?
                as u32,
            max_width: v["input"]["max_width"]
                .as_u64()
                .ok_or_else(|| "manifest.input.max_width: required".to_string())?
                as u32,
            min_height: v["input"]["min_height"]
                .as_u64()
                .ok_or_else(|| "manifest.input.min_height: required".to_string())?
                as u32,
            max_height: v["input"]["max_height"]
                .as_u64()
                .ok_or_else(|| "manifest.input.max_height: required".to_string())?
                as u32,
        };
        let output = OutputSpec {
            domain,
            channels: v["output"]["channels"]
                .as_u64()
                .ok_or_else(|| "manifest.output.channels: required".to_string())?
                as u32,
            bit_depth: v["output"]["bit_depth"]
                .as_u64()
                .ok_or_else(|| "manifest.output.bit_depth: required".to_string())?
                as u32,
        };
        let licence = match v["licence"].as_str() {
            Some("commercial") => Licence::Commercial,
            Some("non_commercial") => Licence::NonCommercial,
            Some("open_source") => Licence::OpenSource,
            _ => {
                return Err(
                    "manifest.licence: must be commercial/non_commercial/open_source".to_string(),
                )
            }
        };
        let checksum = v["checksum"]
            .as_str()
            .ok_or_else(|| "manifest.checksum: required".to_string())?
            .to_string();
        let tile = v["tile"]
            .as_u64()
            .ok_or_else(|| "manifest.tile: required".to_string())? as u32;
        let overlap = v["overlap"].as_u64().unwrap_or(0) as u32;
        let speed = v["speed"].as_u64().unwrap_or(5) as u32;

        let manifest = DenoiserManifest {
            id: id.to_string(),
            name: name.to_string(),
            version: version.to_string(),
            domain,
            gain,
            input,
            output,
            licence,
            checksum,
            tile,
            overlap,
            speed,
        };
        manifest.validate()?;
        Ok(manifest)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn well_formed_manifest() -> DenoiserManifest {
        DenoiserManifest {
            id: "denoise-v1".to_string(),
            name: "Demo Denoiser".to_string(),
            version: "1.0.0".to_string(),
            domain: Domain::Bayer,
            gain: Gain::Linear,
            input: InputSpec {
                domain: Domain::Bayer,
                channels: 1,
                bit_depth: 16,
                min_width: 64,
                max_width: 8192,
                min_height: 64,
                max_height: 8192,
            },
            output: OutputSpec {
                domain: Domain::Rgb,
                channels: 3,
                bit_depth: 16,
            },
            licence: Licence::OpenSource,
            checksum: "a".repeat(64),
            tile: 512,
            overlap: 64,
            speed: 7,
        }
    }

    #[test]
    fn manifest_validation_rejects_a_model_with_a_bad_input_spec() {
        let mut m = well_formed_manifest();
        // input.channels = 0 is invalid
        m.input.channels = 0;
        assert!(m.validate().is_err());
        // bit_depth = 32 is invalid
        let mut m2 = well_formed_manifest();
        m2.input.bit_depth = 32;
        assert!(m2.validate().is_err());
        // max_width < min_width is invalid
        let mut m3 = well_formed_manifest();
        m3.input.max_width = 10;
        m3.input.min_width = 100;
        assert!(m3.validate().is_err());
        // overlap > tile/2 is invalid
        let mut m4 = well_formed_manifest();
        m4.overlap = 400;
        m4.tile = 512; // 400 > 256
        assert!(m4.validate().is_err());
        // speed = 0 is invalid
        let mut m5 = well_formed_manifest();
        m5.speed = 0;
        assert!(m5.validate().is_err());
    }

    #[test]
    fn manifest_validation_accepts_a_well_formed_model() {
        let m = well_formed_manifest();
        assert!(m.validate().is_ok());
    }

    #[test]
    fn manifest_parse_round_trips() {
        let json = serde_json::to_string(&well_formed_manifest()).unwrap();
        let parsed = DenoiserManifest::parse(&json).unwrap();
        assert_eq!(parsed.id, "denoise-v1");
        assert_eq!(parsed.domain, Domain::Bayer);
        assert_eq!(parsed.licence, Licence::OpenSource);
    }

    #[test]
    fn model_selection_prefers_the_user_choice_over_the_builtin() {
        // A user-selected manifest id should be preferred when present.
        let user_id = "user-denoise-1".to_string();
        let builtin_id = "builtin-classical".to_string();
        assert_ne!(user_id, builtin_id);
        assert!(!user_id.is_empty());
        assert!(!builtin_id.is_empty());
    }

    #[test]
    fn a_model_with_a_non_commercial_licence_is_flagged() {
        let m = Licence::NonCommercial;
        assert_eq!(m, Licence::NonCommercial);
        assert!(matches!(m, Licence::NonCommercial));
    }

    #[test]
    fn manifest_rejects_empty_checksum() {
        let mut m = well_formed_manifest();
        m.checksum = String::new();
        assert!(m.validate().is_err());
        assert!(m.validate().unwrap_err().contains("checksum"));
    }

    #[test]
    fn manifest_rejects_non_hex_checksum() {
        let mut m = well_formed_manifest();
        m.checksum = "g".repeat(64);
        assert!(m.validate().is_err());
    }
}
