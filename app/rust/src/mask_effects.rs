//! Mask effects preset system, brush settings, and import/export (Phase 12, LightCraft parity).

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::HashMap;

#[cfg(test)]
#[path = "mask/effect_test.rs"]
mod effect_test;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct LocalAdjustments {
    pub exposure: f32,
    pub contrast: f32,
    pub highlights: f32,
    pub shadows: f32,
    pub whites: f32,
    pub blacks: f32,
    pub temperature: f32,
    pub tint: f32,
    pub saturation: f32,
    pub vibrance: f32,
    pub clarity: f32,
    pub texture: f32,
    pub dehaze: f32,
    pub sharpness: f32,
    pub noise: f32,
    pub moire: f32,
    pub defringe: f32,
    pub hue: f32,
    pub amount: f32,
}

impl Default for LocalAdjustments {
    fn default() -> Self {
        Self {
            exposure: 0.0,
            contrast: 0.0,
            highlights: 0.0,
            shadows: 0.0,
            whites: 0.0,
            blacks: 0.0,
            temperature: 0.0,
            tint: 0.0,
            saturation: 0.0,
            vibrance: 0.0,
            clarity: 0.0,
            texture: 0.0,
            dehaze: 0.0,
            sharpness: 0.0,
            noise: 0.0,
            moire: 0.0,
            defringe: 0.0,
            hue: 0.0,
            amount: 1.0,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct BrushSettings {
    pub size: f64,
    pub feather: f64,
    pub flow: f64,
    pub density: f64,
    pub auto_mask: bool,
}

impl Default for BrushSettings {
    fn default() -> Self {
        Self {
            size: 0.05,
            feather: 50.0,
            flow: 100.0,
            density: 100.0,
            auto_mask: false,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct MaskEffect {
    pub name: String,
    pub adjust: LocalAdjustments,
    pub group: String,
    pub favorite: bool,
    pub fields: Vec<String>,
    pub with_amount: bool,
    pub brush: Option<BrushSettings>,
    pub extra: Map<String, Value>,
}

impl MaskEffect {
    /// Copies this effect's sliders onto `target`, filtering by `fields` if non-empty.
    pub fn apply(&self, target: &mut LocalAdjustments) {
        let all = self.fields.is_empty();
        let has = |name: &str| all || self.fields.iter().any(|f| f == name);

        if has("exposure") {
            target.exposure = self.adjust.exposure;
        }
        if has("contrast") {
            target.contrast = self.adjust.contrast;
        }
        if has("highlights") {
            target.highlights = self.adjust.highlights;
        }
        if has("shadows") {
            target.shadows = self.adjust.shadows;
        }
        if has("whites") {
            target.whites = self.adjust.whites;
        }
        if has("blacks") {
            target.blacks = self.adjust.blacks;
        }
        if has("temperature") {
            target.temperature = self.adjust.temperature;
        }
        if has("tint") {
            target.tint = self.adjust.tint;
        }
        if has("saturation") {
            target.saturation = self.adjust.saturation;
        }
        if has("vibrance") {
            target.vibrance = self.adjust.vibrance;
        }
        if has("clarity") {
            target.clarity = self.adjust.clarity;
        }
        if has("texture") {
            target.texture = self.adjust.texture;
        }
        if has("dehaze") {
            target.dehaze = self.adjust.dehaze;
        }
        if has("sharpness") {
            target.sharpness = self.adjust.sharpness;
        }
        if has("noise") {
            target.noise = self.adjust.noise;
        }
        if has("moire") {
            target.moire = self.adjust.moire;
        }
        if has("defringe") {
            target.defringe = self.adjust.defringe;
        }
        if has("hue") {
            target.hue = self.adjust.hue;
        }
        if self.with_amount {
            target.amount = self.adjust.amount;
        }
    }

    pub fn to_lceffect_json(&self) -> Result<String, String> {
        serde_json::to_string_pretty(self).map_err(|e| format!("serialize lceffect: {e}"))
    }

    pub fn from_lceffect_json(json: &str) -> Result<Self, String> {
        serde_json::from_str(json).map_err(|e| format!("parse lceffect: {e}"))
    }
}

/// Returns the name of the first effect whose adjustments match `adjust`
/// (full presets checked before partial ones).
pub fn matching_effect<'a>(
    adjust: &LocalAdjustments,
    effects: &'a [MaskEffect],
) -> Option<&'a str> {
    for full_only in [true, false] {
        for e in effects {
            if full_only && !e.fields.is_empty() {
                continue;
            }
            if !full_only && e.fields.is_empty() {
                continue;
            }
            let mut probe = adjust.clone();
            e.apply(&mut probe);
            if &probe == adjust {
                return Some(e.name.as_str());
            }
        }
    }
    None
}

/// Returns initial local adjustments for a new mask of `tool_kind`, carrying over
/// the last effect applied to that tool kind if any.
pub fn new_mask_adjust(
    tool_kind: &str,
    last_by_tool: &HashMap<String, MaskEffect>,
) -> LocalAdjustments {
    let mut adj = LocalAdjustments::default();
    if let Some(effect) = last_by_tool.get(tool_kind) {
        effect.apply(&mut adj);
    }
    adj
}
