import '../color/blur_spec.dart';
import '../color/spatial_spec.dart';
import '../edit/recipe.dart';
import '../src/rust/api/preview.dart';

/// Builds the CPU-baked base spec for the preview from [recipe].
///
/// Straighten/perspective/skew are absent on purpose — issues #36/#52 warp
/// those live on the GPU (`PreviewBaseSpec` module docs), so baking them here
/// would double-apply the warp. Every field present here must be tracked by
/// `baseKeyOf` (`change_keys.dart`) or its slider never triggers a rebake.
PreviewBaseSpec baseSpecFromRecipe(EditRecipe recipe) {
  final spatial = SpatialSpec.fromRecipe(recipe);
  final blur = LensBlurSpec.fromRecipe(recipe);
  return PreviewBaseSpec(
    flipH: recipe.flipH,
    flipV: recipe.flipV,
    turns: recipe.rotation,
    cropL: recipe.crop[0],
    cropT: recipe.crop[1],
    cropR: recipe.crop[2],
    cropB: recipe.crop[3],
    shadows: spatial.shadows,
    highlights: spatial.highlights,
    clarity: spatial.clarity,
    texture: spatial.texture,
    sharpen: spatial.sharpen,
    sharpenRadius: spatial.sharpenRadius,
    sharpenDetail: spatial.sharpenDetail,
    sharpenMasking: spatial.sharpenMasking,
    outputSharpenMedia: spatial.outputSharpenMedia,
    outputSharpen: spatial.outputSharpen,
    denoiseLuma: spatial.denoiseLuma,
    denoiseChroma: spatial.denoiseChroma,
    aiDenoise: spatial.aiDenoise,
    dehaze: spatial.dehaze,
    vignette: spatial.vignette,
    vignetteMidpoint: spatial.vignetteMidpoint,
    vignetteFeather: spatial.vignetteFeather,
    vignetteRoundness: spatial.vignetteRoundness,
    vignetteHighlights: spatial.vignetteHighlights,
    grain: spatial.grain,
    grainSize: spatial.grainSize,
    grainRoughness: spatial.grainRoughness,
    filmHalation: spatial.filmHalation,
    filmHalationRadius: spatial.filmHalationRadius,
    filmHalationThreshold: spatial.filmHalationThreshold,
    filmBloom: spatial.filmBloom,
    filmBloomRadius: spatial.filmBloomRadius,
    filmBloomThreshold: spatial.filmBloomThreshold,
    filmDust: spatial.filmDust,
    filmScratches: spatial.filmScratches,
    removeChromaticAberration: recipe.removeChromaticAberration,
    defringePurpleAmount: recipe.defringePurpleAmount,
    defringePurpleHueMin: recipe.defringePurpleHueMin,
    defringePurpleHueMax: recipe.defringePurpleHueMax,
    defringeGreenAmount: recipe.defringeGreenAmount,
    defringeGreenHueMin: recipe.defringeGreenHueMin,
    defringeGreenHueMax: recipe.defringeGreenHueMax,
    profileCorrections: recipe.profileCorrections,
    profileDistortion: recipe.profileDistortion,
    profileVignetting: recipe.profileVignetting,
    shaderLabPreset: recipe.shaderLabPreset,
    shaderParam1: recipe.shaderParam1,
    shaderParam2: recipe.shaderParam2,
    shaderParam3: recipe.shaderParam3,
    blurEnabled: blur.enabled,
    blurAmount: blur.amount,
    blurFocalPoint: blur.focalPoint,
    blurFocalRange: blur.focalRange,
    blurBokehShape: blur.bokehShape.index,
    blurBokehBoost: blur.bokehBoost,
    blurBackgroundBlur: recipe.blurBackgroundBlur,
    blurSampleCount: blur.blurSampleCount,
    vertical: recipe.vertical,
    horizontal: recipe.horizontal,
    aspect: recipe.aspect,
    scale: recipe.scale,
    offsetX: recipe.offsetX,
    offsetY: recipe.offsetY,
  );

}
