//! Safe, fast math expression compiler & parallel pixel evaluator for
//! modular `PluginKind.formula` plugins.

use rayon::prelude::*;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::{LazyLock, Mutex};

#[derive(Debug, Clone, Deserialize)]
struct ActiveFormulaEntry {
    expr: String,
    #[serde(default)]
    params: HashMap<String, f32>,
}

static ACTIVE_FORMULAS: LazyLock<Mutex<Vec<ActiveFormulaEntry>>> =
    LazyLock::new(|| Mutex::new(Vec::new()));

/// Replaces the active plugin math formulas evaluated during live preview & export.
pub fn set_active_formulas(formulas_json: &str) -> Result<usize, String> {
    let entries: Vec<ActiveFormulaEntry> = if formulas_json.trim().is_empty() {
        Vec::new()
    } else {
        serde_json::from_str(formulas_json)
            .map_err(|e| format!("Invalid active formulas JSON: {e}"))?
    };
    for entry in &entries {
        CompiledFormula::compile(&entry.expr)?;
    }
    let count = entries.len();
    if let Ok(mut guard) = ACTIVE_FORMULAS.lock() {
        *guard = entries;
    }
    Ok(count)
}

pub fn has_active_formulas() -> bool {
    ACTIVE_FORMULAS
        .lock()
        .map(|g| !g.is_empty())
        .unwrap_or(false)
}

/// Applies all currently active plugin math formulas to an RGBA8 frame.
pub fn apply_active_formulas(rgba: &mut [u8], width: usize, height: usize) -> Result<(), String> {
    let snapshot: Vec<ActiveFormulaEntry> = match ACTIVE_FORMULAS.lock() {
        Ok(guard) => {
            if guard.is_empty() {
                return Ok(());
            }
            guard.clone()
        }
        Err(_) => return Ok(()),
    };
    for entry in &snapshot {
        apply_formula_rgba(rgba, width, height, &entry.expr, &entry.params)?;
    }
    Ok(())
}

#[derive(Debug, Clone)]
enum Expr {
    Num(f32),
    Var(String),
    Neg(Box<Expr>),
    BinOp(Op, Box<Expr>, Box<Expr>),
    Call(String, Vec<Expr>),
}

#[derive(Debug, Clone, Copy)]
enum Op {
    Add,
    Sub,
    Mul,
    Div,
    Pow,
}

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Num(f32),
    Ident(String),
    Plus,
    Minus,
    Star,
    Slash,
    Caret,
    LParen,
    RParen,
    Comma,
}

fn tokenize(input: &str) -> Result<Vec<Token>, String> {
    let mut tokens = Vec::new();
    let bytes = input.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        let b = bytes[i];
        if b.is_ascii_whitespace() {
            i += 1;
            continue;
        }
        match b {
            b'+' => {
                tokens.push(Token::Plus);
                i += 1;
            }
            b'-' => {
                tokens.push(Token::Minus);
                i += 1;
            }
            b'*' => {
                tokens.push(Token::Star);
                i += 1;
            }
            b'/' => {
                tokens.push(Token::Slash);
                i += 1;
            }
            b'^' => {
                tokens.push(Token::Caret);
                i += 1;
            }
            b'(' => {
                tokens.push(Token::LParen);
                i += 1;
            }
            b')' => {
                tokens.push(Token::RParen);
                i += 1;
            }
            b',' => {
                tokens.push(Token::Comma);
                i += 1;
            }
            b'0'..=b'9' | b'.' => {
                let start = i;
                while i < bytes.len() && (bytes[i].is_ascii_digit() || bytes[i] == b'.') {
                    i += 1;
                }
                let s = std::str::from_utf8(&bytes[start..i]).map_err(|e| e.to_string())?;
                let val: f32 = s.parse().map_err(|_| format!("Invalid number '{s}'"))?;
                tokens.push(Token::Num(val));
            }
            b'a'..=b'z' | b'A'..=b'Z' | b'_' => {
                let start = i;
                while i < bytes.len() && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_') {
                    i += 1;
                }
                let s = std::str::from_utf8(&bytes[start..i]).map_err(|e| e.to_string())?;
                tokens.push(Token::Ident(s.to_string()));
            }
            _ => {
                return Err(format!("Unexpected character '{}' in formula", b as char));
            }
        }
    }
    Ok(tokens)
}

struct Parser<'a> {
    tokens: &'a [Token],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn peek(&self) -> Option<&Token> {
        self.tokens.get(self.pos)
    }

    fn next(&mut self) -> Option<&Token> {
        let t = self.tokens.get(self.pos);
        if t.is_some() {
            self.pos += 1;
        }
        t
    }

    fn parse_expr(&mut self) -> Result<Expr, String> {
        self.parse_add_sub()
    }

    fn parse_add_sub(&mut self) -> Result<Expr, String> {
        let mut left = self.parse_mul_div()?;
        while let Some(t) = self.peek() {
            let op = match t {
                Token::Plus => Op::Add,
                Token::Minus => Op::Sub,
                _ => break,
            };
            self.next();
            let right = self.parse_mul_div()?;
            left = Expr::BinOp(op, Box::new(left), Box::new(right));
        }
        Ok(left)
    }

    fn parse_mul_div(&mut self) -> Result<Expr, String> {
        let mut left = self.parse_pow()?;
        while let Some(t) = self.peek() {
            let op = match t {
                Token::Star => Op::Mul,
                Token::Slash => Op::Div,
                _ => break,
            };
            self.next();
            let right = self.parse_pow()?;
            left = Expr::BinOp(op, Box::new(left), Box::new(right));
        }
        Ok(left)
    }

    fn parse_pow(&mut self) -> Result<Expr, String> {
        let base = self.parse_unary()?;
        if matches!(self.peek(), Some(Token::Caret)) {
            self.next();
            let exp = self.parse_pow()?;
            return Ok(Expr::BinOp(Op::Pow, Box::new(base), Box::new(exp)));
        }
        Ok(base)
    }

    fn parse_unary(&mut self) -> Result<Expr, String> {
        if matches!(self.peek(), Some(Token::Minus)) {
            self.next();
            let inner = self.parse_unary()?;
            return Ok(Expr::Neg(Box::new(inner)));
        }
        self.parse_primary()
    }

    fn parse_primary(&mut self) -> Result<Expr, String> {
        match self.next().cloned() {
            Some(Token::Num(n)) => Ok(Expr::Num(n)),
            Some(Token::LParen) => {
                let expr = self.parse_expr()?;
                if !matches!(self.next(), Some(Token::RParen)) {
                    return Err("Expected ')'".to_string());
                }
                Ok(expr)
            }
            Some(Token::Ident(name)) => {
                if matches!(self.peek(), Some(Token::LParen)) {
                    self.next();
                    let mut args = Vec::new();
                    if !matches!(self.peek(), Some(Token::RParen)) {
                        loop {
                            args.push(self.parse_expr()?);
                            match self.peek() {
                                Some(Token::Comma) => {
                                    self.next();
                                }
                                Some(Token::RParen) => break,
                                _ => return Err("Expected ',' or ')' in function call".to_string()),
                            }
                        }
                    }
                    self.next(); // consume ')'
                    validate_fn(&name, args.len())?;
                    Ok(Expr::Call(name, args))
                } else {
                    Ok(Expr::Var(name))
                }
            }
            other => Err(format!("Unexpected token {other:?} in formula")),
        }
    }
}

fn validate_fn(name: &str, argc: usize) -> Result<(), String> {
    let expected = match name {
        "sqrt" | "abs" | "sin" | "cos" => 1,
        "pow" | "min" | "max" => 2,
        "clamp" | "mix" | "smoothstep" => 3,
        _ => return Err(format!("Unknown function '{name}'")),
    };
    if argc != expected {
        return Err(format!(
            "Function '{name}' expects {expected} args, got {argc}"
        ));
    }
    Ok(())
}

/// Compiled formula AST ready for fast parallel pixel evaluation.
#[derive(Debug, Clone)]
pub struct CompiledFormula {
    root: Expr,
}

impl CompiledFormula {
    pub fn compile(expr: &str) -> Result<Self, String> {
        let trimmed = expr.trim();
        if trimmed.is_empty() {
            return Err("Formula expression cannot be empty".to_string());
        }
        let tokens = tokenize(trimmed)?;
        let mut parser = Parser {
            tokens: &tokens,
            pos: 0,
        };
        let root = parser.parse_expr()?;
        if parser.pos != tokens.len() {
            return Err("Unexpected trailing tokens in formula".to_string());
        }
        Ok(Self { root })
    }

    #[allow(clippy::too_many_arguments)]
    pub fn eval(
        &self,
        r: f32,
        g: f32,
        b: f32,
        luma: f32,
        x: f32,
        y: f32,
        params: &HashMap<String, f32>,
    ) -> f32 {
        eval_node(&self.root, r, g, b, luma, x, y, params)
    }
}

#[allow(clippy::too_many_arguments)]
fn eval_node(
    node: &Expr,
    r: f32,
    g: f32,
    b: f32,
    luma: f32,
    x: f32,
    y: f32,
    params: &HashMap<String, f32>,
) -> f32 {
    match node {
        Expr::Num(n) => *n,
        Expr::Var(name) => match name.as_str() {
            "r" => r,
            "g" => g,
            "b" => b,
            "luma" => luma,
            "x" => x,
            "y" => y,
            other => params.get(other).copied().unwrap_or(0.0),
        },
        Expr::Neg(inner) => -eval_node(inner, r, g, b, luma, x, y, params),
        Expr::BinOp(op, a, c) => {
            let lv = eval_node(a, r, g, b, luma, x, y, params);
            let rv = eval_node(c, r, g, b, luma, x, y, params);
            match op {
                Op::Add => lv + rv,
                Op::Sub => lv - rv,
                Op::Mul => lv * rv,
                Op::Div => {
                    if rv.abs() < 1e-6 {
                        0.0
                    } else {
                        lv / rv
                    }
                }
                Op::Pow => lv.max(0.0).powf(rv),
            }
        }
        Expr::Call(name, args) => {
            let a0 = eval_node(&args[0], r, g, b, luma, x, y, params);
            match name.as_str() {
                "sqrt" => a0.max(0.0).sqrt(),
                "abs" => a0.abs(),
                "sin" => a0.sin(),
                "cos" => a0.cos(),
                "pow" => {
                    let a1 = eval_node(&args[1], r, g, b, luma, x, y, params);
                    a0.max(0.0).powf(a1)
                }
                "min" => a0.min(eval_node(&args[1], r, g, b, luma, x, y, params)),
                "max" => a0.max(eval_node(&args[1], r, g, b, luma, x, y, params)),
                "clamp" => {
                    let lo = eval_node(&args[1], r, g, b, luma, x, y, params);
                    let hi = eval_node(&args[2], r, g, b, luma, x, y, params);
                    a0.clamp(lo.min(hi), lo.max(hi))
                }
                "mix" => {
                    let b0 = eval_node(&args[1], r, g, b, luma, x, y, params);
                    let t = eval_node(&args[2], r, g, b, luma, x, y, params).clamp(0.0, 1.0);
                    a0 * (1.0 - t) + b0 * t
                }
                "smoothstep" => {
                    let e1 = eval_node(&args[1], r, g, b, luma, x, y, params);
                    let xv = eval_node(&args[2], r, g, b, luma, x, y, params);
                    let denom = (e1 - a0).abs().max(1e-6);
                    let t = ((xv - a0) / denom).clamp(0.0, 1.0);
                    t * t * (3.0 - 2.0 * t)
                }
                _ => a0,
            }
        }
    }
}

/// Applies [expr] in-place across an RGBA8 buffer in parallel using Rayon.
///
/// The formula outputs a target luminance `luma'`, and each pixel's RGB is
/// scaled proportionally (`luma' / luma`) to preserve hue and saturation.
pub fn apply_formula_rgba(
    rgba: &mut [u8],
    width: usize,
    height: usize,
    expr: &str,
    params: &HashMap<String, f32>,
) -> Result<(), String> {
    if width == 0 || height == 0 || rgba.len() < width * height * 4 {
        return Err("Invalid RGBA buffer dimensions for formula".to_string());
    }
    let compiled = CompiledFormula::compile(expr)?;
    let wf = (width.saturating_sub(1)).max(1) as f32;
    let hf = (height.saturating_sub(1)).max(1) as f32;

    rgba.par_chunks_exact_mut(width * 4)
        .enumerate()
        .for_each(|(row_idx, row)| {
            let y = row_idx as f32 / hf;
            for (col_idx, px) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let x = col_idx as f32 / wf;
                let r = px[0] as f32 / 255.0;
                let g = px[1] as f32 / 255.0;
                let b = px[2] as f32 / 255.0;
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                let out_luma = compiled.eval(r, g, b, luma, x, y, params).clamp(0.0, 1.0);
                if luma > 1e-5 {
                    let ratio = out_luma / luma;
                    px[0] = (r * ratio * 255.0).round().clamp(0.0, 255.0) as u8;
                    px[1] = (g * ratio * 255.0).round().clamp(0.0, 255.0) as u8;
                    px[2] = (b * ratio * 255.0).round().clamp(0.0, 255.0) as u8;
                } else {
                    let v = (out_luma * 255.0).round().clamp(0.0, 255.0) as u8;
                    px[0] = v;
                    px[1] = v;
                    px[2] = v;
                }
            }
        });
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compiles_and_evaluates_contrast_formula() {
        let f = CompiledFormula::compile("clamp((luma - 0.5) * gain + 0.5, 0.0, 1.0)").unwrap();
        let mut params = HashMap::new();
        params.insert("gain".to_string(), 1.5);
        let hi = f.eval(0.8, 0.8, 0.8, 0.8, 0.5, 0.5, &params);
        let lo = f.eval(0.2, 0.2, 0.2, 0.2, 0.5, 0.5, &params);
        assert!((hi - 0.95).abs() < 1e-4, "hi={hi}");
        assert!((lo - 0.05).abs() < 1e-4, "lo={lo}");
    }

    #[test]
    fn apply_formula_rgba_scales_luminance_preserving_ratio() {
        let mut buf = vec![100, 150, 200, 255, 50, 50, 50, 255];
        let mut params = HashMap::new();
        params.insert("boost".to_string(), 0.2);
        apply_formula_rgba(&mut buf, 2, 1, "clamp(luma + boost, 0.0, 1.0)", &params).unwrap();
        assert!(buf[0] > 100 && buf[1] > 150 && buf[2] > 200);
        assert_eq!(buf[3], 255);
    }

    #[test]
    fn rejects_invalid_syntax_or_unknown_fn() {
        assert!(CompiledFormula::compile("pow(luma, 0.5").is_err());
        assert!(CompiledFormula::compile("eval_evil(luma)").is_err());
        assert!(CompiledFormula::compile("").is_err());
    }

    #[test]
    fn curated_community_math_plugins_transform_pixels_as_designed() {
        // 1. Orton Dreamy Glow lifts midtone luminance
        let mut orton_buf = vec![120, 120, 120, 255];
        let mut orton_params = HashMap::new();
        orton_params.insert("glow".to_string(), 0.8);
        apply_formula_rgba(
            &mut orton_buf,
            1,
            1,
            "clamp(mix(luma, pow(luma, 0.72), glow * 0.65), 0.0, 1.0)",
            &orton_params,
        )
        .unwrap();
        assert!(
            orton_buf[0] > 120,
            "Orton should lift midtones: {}",
            orton_buf[0]
        );

        // 2. Optical Edge Vignette darkens corners (0,0) while preserving center (1,1)
        let mut vig_buf = vec![200u8; 3 * 3 * 4];
        let mut vig_params = HashMap::new();
        vig_params.insert("strength".to_string(), 0.8);
        apply_formula_rgba(
            &mut vig_buf,
            3,
            3,
            "clamp(luma * (1.0 - strength * ((x - 0.5) * (x - 0.5) + (y - 0.5) * (y - 0.5)) * 2.5), 0.0, 1.0)",
            &vig_params,
        )
        .unwrap();
        let corner = vig_buf[0];
        let center = vig_buf[4 * 4];
        assert_eq!(center, 200, "Center pixel should stay untouched");
        assert!(
            corner < center,
            "Corner ({corner}) must be darker than center ({center})"
        );
    }

    #[test]
    fn active_formulas_registry_applies_and_clears() {
        let count = set_active_formulas(
            r#"[{"expr":"clamp(luma + boost, 0.0, 1.0)","params":{"boost":0.25}}]"#,
        )
        .unwrap();
        assert_eq!(count, 1);
        assert!(has_active_formulas());

        let mut buf = vec![100, 100, 100, 255];
        apply_active_formulas(&mut buf, 1, 1).unwrap();
        assert!(buf[0] > 150, "Expected lifted luma, got {}", buf[0]);

        assert_eq!(set_active_formulas("[]").unwrap(), 0);
        assert!(!has_active_formulas());
    }
}
