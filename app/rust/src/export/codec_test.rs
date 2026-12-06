use crate::export_options::ExportFormat;

fn rgba_fixture(w: u32, h: u32) -> Vec<u8> {
    let mut out = Vec::with_capacity((w * h * 4) as usize);
    for y in 0..h {
        for x in 0..w {
            out.push((x * 40 + 10) as u8);
            out.push((y * 40 + 20) as u8);
            out.push(((x + y) * 20 + 30) as u8);
            out.push(255);
        }
    }
    out
}

#[test]
fn webp_export_writes_a_riff_container() {
    let rgba = rgba_fixture(8, 6);
    let bytes = ExportFormat::Webp
        .encode_rgba(&rgba, 8, 6, 90)
        .expect("webp encode");
    assert_eq!(&bytes[0..4], b"RIFF", "webp must start with a RIFF header");
    assert_eq!(&bytes[8..12], b"WEBP", "webp must declare the WEBP form");
}

#[test]
fn webp_export_round_trips_the_pixels() {
    let rgba = rgba_fixture(16, 12);
    // Quality 100 keeps the lossless VP8L path, so the pixels must survive.
    let bytes = ExportFormat::Webp
        .encode_rgba(&rgba, 16, 12, 100)
        .expect("webp encode");
    let mut decoder =
        image_webp::WebPDecoder::new(std::io::Cursor::new(bytes.as_slice())).expect("webp decode");
    assert_eq!(decoder.dimensions(), (16, 12));
    let mut pixels = vec![0u8; decoder.output_buffer_size().expect("webp size")];
    decoder.read_image(&mut pixels).expect("webp pixels");
    assert_eq!(pixels.len(), rgba.len());
    for (i, (a, b)) in pixels.iter().zip(rgba.iter()).enumerate() {
        assert_eq!(a, b, "pixel {i} differs after the webp round trip");
    }
}

#[test]
fn webp_export_honours_a_lossy_quality() {
    let rgba = rgba_fixture(32, 32);
    let lossy = ExportFormat::Webp
        .encode_rgba(&rgba, 32, 32, 40)
        .expect("webp encode");
    let lossless = ExportFormat::Webp
        .encode_rgba(&rgba, 32, 32, 100)
        .expect("webp encode");
    assert!(
        lossy.windows(4).any(|w| w == b"VP8 "),
        "a quality below 100 must use the lossy VP8 chunk"
    );
    assert!(
        lossless.windows(4).any(|w| w == b"VP8L"),
        "quality 100 must use the lossless VP8L chunk"
    );
}

#[test]
fn jxl_export_writes_a_jxl_codestream() {
    let rgba = rgba_fixture(8, 6);
    let bytes = ExportFormat::Jxl
        .encode_rgba(&rgba, 8, 6, 90)
        .expect("jxl encode");
    assert_eq!(
        &bytes[0..2],
        &[0xFF, 0x0A],
        "jxl must start with the naked codestream signature"
    );
}

#[test]
fn jxl_export_round_trips_the_pixels() {
    let rgba = rgba_fixture(16, 12);
    let bytes = ExportFormat::Jxl
        .encode_rgba(&rgba, 16, 12, 90)
        .expect("jxl encode");
    let decoded = jxl_oxide::JxlImage::builder()
        .read(std::io::Cursor::new(bytes.as_slice()))
        .expect("jxl decode");
    assert_eq!(decoded.width(), 16);
    assert_eq!(decoded.height(), 12);
    let frame = decoded.render_frame(0).expect("jxl frame");
    let mut stream = frame.stream();
    let channels = stream.channels();
    let mut pixels = vec![0f32; (16 * 12 * channels) as usize];
    stream.write_to_buffer(&mut pixels);
    for (i, sample) in pixels.iter().enumerate() {
        let channel = i % channels as usize;
        if channel == 3 {
            continue;
        }
        let expected = rgba[i] as f32 / 255.0;
        assert!(
            (sample - expected).abs() < 0.01,
            "sample {i} differs after the jxl round trip: {sample} vs {expected}"
        );
    }
}
