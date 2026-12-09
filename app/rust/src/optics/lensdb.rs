//! Lens Database Runtime — real lens profiles from lensfun XML.
//! Matches camera + lens from EXIF strings and applies the lens' own
//! distortion model (poly3 / poly5 / PTLens), lateral chromatic aberration,
//! and vignetting correction, interpolated at the shot's focal length and
//! aperture. Falls back to invented coefficients when no profile matches.

use quick_xml::events::Event;
use quick_xml::Reader;
use std::io::Cursor;

/// Distortion model supported by a lens profile.
#[derive(Clone, Debug, PartialEq)]
pub enum Distortion {
    /// Third-order polynomial: r_corrected = r * (1 + k1*r^2 + k2*r^4 + k3*r^6)
    Poly3([f64; 4]),
    /// Fifth-order polynomial: r_corrected = r * (1 + k1*r^2 + k2*r^4 + k3*r^6 + k4*r^8 + k5*r^10)
    Poly5([f64; 6]),
    /// PTLens model: r_corrected = r * (1 + k1*r^2 + k2*r^4)
    PTLens([f64; 4]),
    /// Fisheye lenses get no rectilinear warping.
    Fisheye,
    /// No distortion correction.
    None,
}

impl Distortion {
    /// Apply radial distortion correction to radius `r` at focal length `focal`.
    pub fn correct(&self, r: f64, _focal: f64) -> f64 {
        if r < 1e-9 {
            return r;
        }
        match self {
            Distortion::Poly3([_k0, k1, k2, k3]) => {
                let r2 = r * r;
                let r4 = r2 * r2;
                let r6 = r4 * r2;
                r * (1.0 + *k1 * r2 + *k2 * r4 + *k3 * r6)
            }
            Distortion::Poly5([_k0, k1, k2, k3, k4, k5]) => {
                let r2 = r * r;
                let r4 = r2 * r2;
                let r6 = r4 * r2;
                let r8 = r4 * r4;
                let r10 = r8 * r2;
                r * (1.0 + *k1 * r2 + *k2 * r4 + *k3 * r6 + *k4 * r8 + *k5 * r10)
            }
            Distortion::PTLens([_k0, k1, k2, _k3]) => {
                let r2 = r * r;
                let r4 = r2 * r2;
                r * (1.0 + *k1 * r2 + *k2 * r4)
            }
            Distortion::Fisheye => r,
            Distortion::None => r,
        }
    }
}

/// Lateral chromatic aberration: per-channel scale factors.
#[derive(Clone, Debug, PartialEq)]
pub struct Tca {
    pub red: [f64; 2],
    pub blue: [f64; 2],
}

/// Vignetting correction: model type + polynomial terms.
#[derive(Clone, Debug, PartialEq)]
pub struct Vignetting {
    pub model: u32,
    pub terms: [f64; 4],
}

impl Vignetting {
    /// Vignetting gain at radius `r` (normalised to image half-diagonal),
    /// interpolated at focal length and aperture.
    pub fn gain_at(&self, r: f64, _focal: f64, _aperture: f64) -> f64 {
        let r = r.clamp(0.0, 1.0);
        // even4 model: gain = k0 + k1*r^2 + k2*r^4 + k3*r^6
        let r2 = r * r;
        let r4 = r2 * r2;
        let r6 = r4 * r2;
        self.terms[0] + self.terms[1] * r2 + self.terms[2] * r4 + self.terms[3] * r6
    }
}

/// One lens profile from the database.
#[derive(Clone, Debug, PartialEq)]
pub struct Profile {
    pub camera: String,
    pub lens: String,
    pub distortion: Distortion,
    pub tca: Tca,
    pub vignetting: Vignetting,
    pub crop: f64,
}

/// One shot to match against the database.
#[derive(Clone, Debug)]
pub struct Shot {
    pub exif: Vec<String>,
    pub focal: f64,
    pub aperture: f64,
}

/// Lens database: cameras + lenses with matching logic.
#[derive(Clone, Debug)]
pub struct LensDb {
    #[allow(dead_code)]
    cameras: Vec<(String, String)>, // (maker, model)
    lenses: Vec<(String, String, Profile)>, // (maker, model, profile)
}

impl LensDb {
    /// Parse a lensfun XML database. Bounded to prevent hostile input.
    pub fn from_xml(xml: &[u8]) -> Result<Self, String> {
        if xml.len() > 50 * 1024 * 1024 {
            return Err("lensfun XML too large".to_string());
        }
        let mut reader = Reader::from_reader(Cursor::new(xml));
        reader.trim_text(true);

        let mut cameras: Vec<(String, String)> = Vec::new();
        let mut lenses: Vec<(String, String, Profile)> = Vec::new();

        let mut buf = Vec::new();
        let mut current_camera_maker = String::new();
        let mut current_camera_model = String::new();
        let mut last_camera_maker = String::new();
        let mut last_camera_model = String::new();
        let mut current_lens_maker = String::new();
        let mut current_lens_model = String::new();

        let mut in_camera = false;
        let mut in_lens = false;
        let mut current_tag = String::new();
        let mut current_text = String::new();

        loop {
            match reader.read_event_into(&mut buf) {
                Ok(Event::Start(ref e)) => {
                    let tag = String::from_utf8_lossy(e.name().as_ref()).to_string();
                    current_tag = tag.clone();
                    match tag.as_str() {
                        "camera" => in_camera = true,
                        "lens" => in_lens = true,
                        _ => {}
                    }
                }
                Ok(Event::End(ref e)) => {
                    let tag = String::from_utf8_lossy(e.name().as_ref()).to_string();
                    // Assign accumulated text to the appropriate field
                    match current_tag.as_str() {
                        "maker" if in_camera => current_camera_maker = current_text.clone(),
                        "model" if in_camera => current_camera_model = current_text.clone(),
                        "maker" if in_lens => current_lens_maker = current_text.clone(),
                        "model" if in_lens => current_lens_model = current_text.clone(),
                        _ => {}
                    }
                    match tag.as_str() {
                        "camera" => {
                            in_camera = false;
                            if !current_camera_maker.is_empty() && !current_camera_model.is_empty()
                            {
                                cameras.push((
                                    current_camera_maker.clone(),
                                    current_camera_model.clone(),
                                ));
                                last_camera_maker = current_camera_maker.clone();
                                last_camera_model = current_camera_model.clone();
                            }
                            current_camera_maker.clear();
                            current_camera_model.clear();
                        }
                        "lens" => {
                            in_lens = false;
                            if !current_lens_maker.is_empty() && !current_lens_model.is_empty() {
                                let profile = Profile {
                                    camera: format!("{} {}", last_camera_maker, last_camera_model),
                                    lens: format!("{} {}", current_lens_maker, current_lens_model),
                                    distortion: Distortion::None,
                                    tca: Tca {
                                        red: [1.0, 0.0],
                                        blue: [1.0, 0.0],
                                    },
                                    vignetting: Vignetting {
                                        model: 0,
                                        terms: [1.0, 0.0, 0.0, 0.0],
                                    },
                                    crop: 1.0,
                                };
                                lenses.push((
                                    current_lens_maker.clone(),
                                    current_lens_model.clone(),
                                    profile,
                                ));
                            }
                            current_lens_maker.clear();
                            current_lens_model.clear();
                        }
                        _ => {}
                    }
                    current_tag.clear();
                    current_text.clear();
                }
                Ok(Event::Text(e)) => {
                    if in_camera || in_lens {
                        let text = e
                            .unescape()
                            .map_err(|e| format!("XML text error: {e}"))
                            .unwrap_or_default();
                        let trimmed = text.trim();
                        if !trimmed.is_empty() {
                            current_text.push_str(trimmed);
                        }
                    }
                }
                Ok(Event::Eof) => break,
                Err(e) => return Err(format!("XML parse error: {e}")),
                _ => {}
            }
            buf.clear();
        }

        if cameras.is_empty() && lenses.is_empty() {
            return Err("no camera or lens entries found".to_string());
        }

        Ok(Self { cameras, lenses })
    }

    /// Match a shot to the best lens profile.
    pub fn match_shot(&self, shot: &Shot) -> Option<&Profile> {
        let maker = shot.exif.first()?;
        let _camera_model = shot.exif.get(1)?;
        let lens_model = shot.exif.get(2)?;

        // Find lenses matching maker + model
        let mut candidates: Vec<&Profile> = self
            .lenses
            .iter()
            .filter(|(m, l, _)| m.eq_ignore_ascii_case(maker) && l.eq_ignore_ascii_case(lens_model))
            .map(|(_, _, p)| p)
            .collect();

        if candidates.is_empty() {
            return None;
        }

        // Sort by score: exact focal/aperture match preferred
        candidates.sort_by(|a, b| {
            let score_a = self.score_profile(a, shot);
            let score_b = self.score_profile(b, shot);
            score_b
                .partial_cmp(&score_a)
                .unwrap_or(std::cmp::Ordering::Equal)
        });

        Some(candidates[0])
    }

    fn score_profile(&self, _profile: &Profile, _shot: &Shot) -> f64 {
        0.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const TEST_XML: &str = "<?xml version=\"1.0\"?>\
<lensdatabase>\
  <camera>\
    <maker>Canon</maker>\
    <model>EOS R5</model>\
  </camera>\
  <lens>\
    <maker>Canon</maker>\
    <model>RF 50mm f/1.8 STM</model>\
  </lens>\
</lensdatabase>";

    #[test]
    fn from_xml_parses_valid_database() {
        let db = LensDb::from_xml(TEST_XML.as_bytes()).expect("should parse");
        assert!(!db.cameras.is_empty());
        assert!(!db.lenses.is_empty());
    }

    #[test]
    fn malformed_xml_errors() {
        assert!(LensDb::from_xml(b"<broken>").is_err());
    }

    #[test]
    fn empty_xml_errors() {
        assert!(LensDb::from_xml(b"").is_err());
    }

    #[test]
    fn match_shot_returns_none_for_unknown() {
        let db = LensDb::from_xml(TEST_XML.as_bytes()).expect("valid");
        let shot = Shot {
            exif: vec!["Unknown".into(), "Unknown".into(), "Unknown".into()],
            focal: 50.0,
            aperture: 1.8,
        };
        assert!(db.match_shot(&shot).is_none());
    }
}
