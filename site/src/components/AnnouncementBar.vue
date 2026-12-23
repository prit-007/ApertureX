<template>
  <div class="announcement-bar" role="region" aria-label="Latest release announcement">
    <span class="announcement-pill">{{ version }} RELEASED</span>
    <span><strong>ApertureX {{ version }} is live!</strong> AI Depth Anything V2 creamy bokeh, multi-core Rayon/SIMD scrubbing, 17&sup3;&rarr;65&sup3; GPU 3D LUTs, Ruby Peeks, crisp ROI zoom &amp; redesigned Lightroom sheet.</span>
    <a href="#changelog" style="color: var(--cyan); font-weight:700; text-decoration:underline;">Release Notes &rarr;</a>
  </div>
</template>

<script setup>
import { APP_VERSION } from '../config/release'

const version = APP_VERSION
</script>
