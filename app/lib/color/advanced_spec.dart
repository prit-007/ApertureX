import '../edit/recipe.dart';

/// The advanced grade carried by a recipe: the color / black & white
/// treatment, the 8-band B&W mixer, the HDR edit tone controls, and the
/// red-eye correction spots. The Rust export pipeline renders these after the
/// main grade, so they need their own spec. Build with
/// [AdvancedSpec.fromRecipe].
class AdvancedSpec {
  const AdvancedSpec({
    this.treatment = 'color',
    this.bwMix = const <double>[0, 0, 0, 0, 0, 0, 0, 0],
    this.hdrMaxEv = 0,
    this.sdrBrightness = 0,
    this.sdrContrast = 0,
    this.sdrHighlights = 0,
    this.sdrShadows = 0,
    this.sdrWhites = 0,
    this.sdrClarity = 0,
    this.redeyeSpots = const <RedEyeSpot>[],
  });

  factory AdvancedSpec.fromRecipe(EditRecipe recipe) => AdvancedSpec(
    treatment: recipe.treatment,
    bwMix: recipe.bwMix,
    hdrMaxEv: recipe.hdrMaxEv,
    sdrBrightness: recipe.sdrBrightness,
    sdrContrast: recipe.sdrContrast,
    sdrHighlights: recipe.sdrHighlights,
    sdrShadows: recipe.sdrShadows,
    sdrWhites: recipe.sdrWhites,
    sdrClarity: recipe.sdrClarity,
    redeyeSpots: recipe.redeyeSpots,
  );

  /// `'color'` or `'bw'`.
  final String treatment;

  /// The 8 B&W mixer band weights, each in `-1..1`.
  final List<double> bwMix;

  final double hdrMaxEv;
  final double sdrBrightness;
  final double sdrContrast;
  final double sdrHighlights;
  final double sdrShadows;
  final double sdrWhites;
  final double sdrClarity;

  /// Red-eye correction spots in normalized image coordinates.
  final List<RedEyeSpot> redeyeSpots;

  /// True when the recipe asks for the black & white treatment.
  bool get isBw => treatment == 'bw';

  /// The treatment index the Rust bridge expects (0 = color, 1 = B&W).
  int get treatmentIndex => isBw ? 1 : 0;
}
