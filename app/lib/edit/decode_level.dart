enum DecodeLevel {
  thumb,
  preview,
  full,
}

DecodeLevel decodeLevel(int targetLong) {
  if (targetLong <= 512) return DecodeLevel.thumb;
  if (targetLong <= 2560) return DecodeLevel.preview;
  return DecodeLevel.full;
}
