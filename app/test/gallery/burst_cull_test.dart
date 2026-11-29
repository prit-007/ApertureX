import 'package:aperturex/gallery/photo_quality_evaluator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pickBestInBurst selects sharpest open-eyes candidate', () {
    const candidates = [
      BurstCandidate(
        id: 'frame-1',
        score: QualityScore(
          sharpnessScore: 340.0,
          isBlurry: false,
          hasFace: true,
          faceConfidence: 0.95,
          eyesOpenConfidence: 0.1,
          hasClosedEyes: true,
        ),
      ),
      BurstCandidate(
        id: 'frame-2',
        score: QualityScore(
          sharpnessScore: 260.0,
          isBlurry: false,
          hasFace: true,
          faceConfidence: 0.95,
          eyesOpenConfidence: 0.92,
          hasClosedEyes: false,
        ),
      ),
      BurstCandidate(
        id: 'frame-3',
        score: QualityScore(
          sharpnessScore: 30.0,
          isBlurry: true,
          hasFace: false,
        ),
      ),
    ];

    final best = PhotoQualityEvaluator.pickBestInBurst(candidates);
    expect(best?.id, 'frame-2');
    expect(PhotoQualityEvaluator.pickBestInBurst(const []), isNull);
  });
}
