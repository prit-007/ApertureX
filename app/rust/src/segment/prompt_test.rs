use crate::segment::{tokenize, Click, ClickLabel, Prompt, Segmenter};

fn subject_rgba(w: usize, h: usize) -> Vec<u8> {
    let mut out = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let idx = (y * w + x) * 4;
            let in_blob =
                (x as f32 / w as f32 - 0.35).abs() < 0.2 && (y as f32 / h as f32 - 0.4).abs() < 0.2;
            if in_blob {
                out[idx] = 220;
                out[idx + 1] = 80;
                out[idx + 2] = 60;
            } else {
                out[idx] = 30;
                out[idx + 1] = 60;
                out[idx + 2] = 160;
            }
            out[idx + 3] = 255;
        }
    }
    out
}

#[test]
fn prompt_features_are_cached_per_image() {
    let rgba = subject_rgba(32, 32);
    let mut seg = Segmenter::open(&rgba, 32, 32);
    let runs_first = seg.features().encoder_runs;
    let runs_second = seg.features().encoder_runs;
    assert_eq!(runs_first, 1);
    assert_eq!(runs_second, 1);
}

#[test]
fn click_prompt_returns_an_alpha_plane_of_the_requested_size() {
    let rgba = subject_rgba(32, 32);
    let mut seg = Segmenter::open(&rgba, 32, 32);
    let alpha = seg.segment(
        &Prompt {
            text: None,
            clicks: vec![Click::new(0.35, 0.4, ClickLabel::Positive)],
        },
        64,
        64,
    );
    assert_eq!(alpha.len(), 64 * 64);
    assert!(alpha.iter().any(|&v| v > 0.5));
}

#[test]
fn negative_click_removes_the_region() {
    let rgba = subject_rgba(32, 32);
    let mut seg = Segmenter::open(&rgba, 32, 32);
    let pos_only = seg.segment(
        &Prompt {
            text: None,
            clicks: vec![Click::new(0.35, 0.4, ClickLabel::Positive)],
        },
        32,
        32,
    );
    let with_neg = seg.segment(
        &Prompt {
            text: None,
            clicks: vec![
                Click::new(0.35, 0.4, ClickLabel::Positive),
                Click::new(0.35, 0.4, ClickLabel::Negative),
            ],
        },
        32,
        32,
    );
    let sum_pos: f32 = pos_only.iter().sum();
    let sum_neg: f32 = with_neg.iter().sum();
    assert!(
        sum_neg < sum_pos,
        "negative click must shrink selection: {sum_neg} vs {sum_pos}"
    );
}

#[test]
fn text_prompt_is_tokenized_into_the_decoder_context() {
    let tokens = tokenize("red car");
    assert_eq!(tokens.len(), 4); // BOS + "red" + "car" + EOS
    assert_eq!(tokens[0], 1);
    assert_eq!(*tokens.last().unwrap(), 2);
}
