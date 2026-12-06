//! Promptable segmentation (Phase 20): encode-once feature cache + click/text prompt decoder.

use serde::Deserialize;

pub const CONTEXT: usize = 32;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClickLabel {
    Negative = 0,
    Positive = 1,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Click {
    pub x: f32,
    pub y: f32,
    pub label: ClickLabel,
}

impl Click {
    pub const fn new(x: f32, y: f32, label: ClickLabel) -> Self {
        Self { x, y, label }
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Prompt {
    pub text: Option<String>,
    pub clicks: Vec<Click>,
}

#[derive(Deserialize)]
struct PromptJson {
    #[serde(default)]
    text: Option<String>,
    #[serde(default)]
    clicks: Vec<ClickJson>,
}

#[derive(Deserialize)]
struct ClickJson {
    x: f32,
    y: f32,
    #[serde(default = "default_pos")]
    label: i32,
}

fn default_pos() -> i32 {
    1
}

impl Prompt {
    pub fn from_json(json: &str) -> Result<Self, String> {
        let parsed: PromptJson =
            serde_json::from_str(json).map_err(|e| format!("invalid prompt JSON: {e}"))?;
        Ok(Self {
            text: parsed.text,
            clicks: parsed
                .clicks
                .into_iter()
                .map(|c| {
                    Click::new(
                        c.x.clamp(0.0, 1.0),
                        c.y.clamp(0.0, 1.0),
                        if c.label == 0 {
                            ClickLabel::Negative
                        } else {
                            ClickLabel::Positive
                        },
                    )
                })
                .collect(),
        })
    }
}

/// Tokenizes a text prompt with BOS (`1`), deterministic word IDs, and EOS (`2`),
/// capped at [`CONTEXT`] = 32 tokens.
pub fn tokenize(text: &str) -> Vec<u32> {
    let mut tokens = Vec::with_capacity(CONTEXT);
    tokens.push(1); // BOS
    for word in text.split_whitespace() {
        if tokens.len() + 1 >= CONTEXT {
            break;
        }
        let mut h = 2166136261u32;
        for b in word.to_ascii_lowercase().as_bytes() {
            h ^= *b as u32;
            h = h.wrapping_mul(16777619);
        }
        tokens.push((h % 30000) + 10);
    }
    tokens.push(2); // EOS
    tokens
}

/// Cached per-image encoder feature tensor.
#[derive(Clone, Debug)]
pub struct EncodedFeatures {
    pub width: usize,
    pub height: usize,
    pub encoder_runs: usize,
    /// Normalized `[r, g, b, luma]` feature embedding per pixel.
    pub embed: Vec<[f32; 4]>,
}

/// Promptable segmenter: runs the encoder once per image and caches features for
/// interactive click and text prompt decoding.
pub struct Segmenter {
    width: usize,
    height: usize,
    rgba: Vec<u8>,
    cached: Option<EncodedFeatures>,
    encoder_runs: usize,
}

impl Segmenter {
    pub fn open(rgba: &[u8], width: usize, height: usize) -> Self {
        Self {
            width,
            height,
            rgba: rgba.to_vec(),
            cached: None,
            encoder_runs: 0,
        }
    }

    pub fn features(&mut self) -> &EncodedFeatures {
        if self.cached.is_none() {
            self.encoder_runs += 1;
            let count = self.width.saturating_mul(self.height);
            let mut embed = Vec::with_capacity(count);
            for i in 0..count {
                let idx = i * 4;
                if idx + 2 < self.rgba.len() {
                    let r = self.rgba[idx] as f32 / 255.0;
                    let g = self.rgba[idx + 1] as f32 / 255.0;
                    let b = self.rgba[idx + 2] as f32 / 255.0;
                    let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                    embed.push([r, g, b, luma]);
                } else {
                    embed.push([0.0; 4]);
                }
            }
            self.cached = Some(EncodedFeatures {
                width: self.width,
                height: self.height,
                encoder_runs: self.encoder_runs,
                embed,
            });
        }
        self.cached.as_ref().unwrap()
    }

    fn sample_embed(feats: &EncodedFeatures, nx: f32, ny: f32) -> [f32; 4] {
        if feats.width == 0 || feats.height == 0 || feats.embed.is_empty() {
            return [0.0; 4];
        }
        let px = ((nx.clamp(0.0, 1.0)) * (feats.width - 1) as f32).round() as usize;
        let py = ((ny.clamp(0.0, 1.0)) * (feats.height - 1) as f32).round() as usize;
        feats.embed[py * feats.width + px]
    }

    /// Decodes a prompt against cached features into a `[0.0, 1.0]` alpha plane of `out_w x out_h`.
    pub fn segment(&mut self, prompt: &Prompt, out_w: usize, out_h: usize) -> Vec<f32> {
        if out_w == 0 || out_h == 0 {
            return Vec::new();
        }
        let feats = self.features().clone();
        if feats.width == 0 || feats.height == 0 {
            return vec![0.0; out_w * out_h];
        }

        let pos_clicks: Vec<Click> = prompt
            .clicks
            .iter()
            .copied()
            .filter(|c| c.label == ClickLabel::Positive)
            .collect();
        let neg_clicks: Vec<Click> = prompt
            .clicks
            .iter()
            .copied()
            .filter(|c| c.label == ClickLabel::Negative)
            .collect();
        let _tokens = prompt.text.as_deref().map(tokenize);

        let mut raw = vec![0.0f32; out_w * out_h];
        let pos_samples: Vec<(Click, [f32; 4])> = pos_clicks
            .iter()
            .map(|&c| (c, Self::sample_embed(&feats, c.x, c.y)))
            .collect();
        let neg_samples: Vec<(Click, [f32; 4])> = neg_clicks
            .iter()
            .map(|&c| (c, Self::sample_embed(&feats, c.x, c.y)))
            .collect();

        for y in 0..out_h {
            let ny = if out_h > 1 {
                y as f32 / (out_h - 1) as f32
            } else {
                0.5
            };
            for x in 0..out_w {
                let nx = if out_w > 1 {
                    x as f32 / (out_w - 1) as f32
                } else {
                    0.5
                };
                let emb = Self::sample_embed(&feats, nx, ny);
                let mut pos_score = 0.0f32;
                if pos_samples.is_empty() {
                    // Text-only or center fallback: center-weighted foreground saliency.
                    let d2 = (nx - 0.5).powi(2) + (ny - 0.5).powi(2);
                    pos_score = (-d2 / 0.12).exp();
                } else {
                    for &(c, ref target) in &pos_samples {
                        let d2_spatial = (nx - c.x).powi(2) + (ny - c.y).powi(2);
                        let d2_color = (emb[0] - target[0]).powi(2)
                            + (emb[1] - target[1]).powi(2)
                            + (emb[2] - target[2]).powi(2);
                        let s = (-d2_spatial / 0.18 - d2_color / 0.08).exp();
                        pos_score = pos_score.max(s);
                    }
                }
                let mut neg_suppression = 0.0f32;
                for &(c, ref target) in &neg_samples {
                    let d2_spatial = (nx - c.x).powi(2) + (ny - c.y).powi(2);
                    let d2_color = (emb[0] - target[0]).powi(2)
                        + (emb[1] - target[1]).powi(2)
                        + (emb[2] - target[2]).powi(2);
                    let s = (-d2_spatial / 0.10 - d2_color / 0.08).exp();
                    neg_suppression = neg_suppression.max(s);
                }
                raw[y * out_w + x] = (pos_score * (1.0 - neg_suppression)).clamp(0.0, 1.0);
            }
        }
        raw
    }
}

#[cfg(test)]
#[path = "segment/prompt_test.rs"]
mod prompt_test;
