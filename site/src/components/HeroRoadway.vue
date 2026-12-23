<template>
  <section class="hero-roadway" aria-label="ApertureX Evolution Roadway">
    <div class="wrap">
      <div class="roadway-head">
        <span class="hud-tag">RELEASE ROADWAY</span>
        <h2>From Raw Kernel to Pro Darkroom</h2>
        <p>Select a milestone along the optical rail to inspect what shipped.</p>
      </div>

      <div class="roadway-track" role="tablist" aria-label="Release milestones">
        <div class="roadway-rail" aria-hidden="true">
          <div
            class="roadway-rail-fill"
            :style="{ transform: `scaleX(${(activeIndex + 1) / milestones.length})` }"
          ></div>
        </div>

        <button
          v-for="(m, idx) in milestones"
          :key="m.version"
          type="button"
          role="tab"
          :aria-selected="idx === activeIndex"
          class="roadway-stop"
          :class="{ active: idx === activeIndex, passed: idx <= activeIndex }"
          @click="activeIndex = idx"
        >
          <span class="stop-dot" aria-hidden="true"></span>
          <span class="stop-ver">{{ m.version }}</span>
          <span class="stop-title">{{ m.shortTitle }}</span>
        </button>
      </div>

      <div class="roadway-panel" role="tabpanel">
        <div class="roadway-panel-top">
          <span class="roadway-badge">{{ active.version }}</span>
          <h3>{{ active.title }}</h3>
          <span class="roadway-date">{{ active.date }}</span>
        </div>
        <p class="roadway-summary">{{ active.summary }}</p>
        <ul class="roadway-bullets">
          <li v-for="item in active.highlights" :key="item">{{ item }}</li>
        </ul>
      </div>
    </div>
  </section>
</template>

<script setup>
import { ref, computed } from 'vue'

const milestones = [
  {
    version: 'v0.1',
    shortTitle: 'Rust Core',
    title: 'Zero-Copy Tile & LUT Engine',
    date: 'Phase 1',
    summary: 'Established the Rust processing core, FFI bridge, and GPU Impeller 65³ 3D LUT preview pipeline.',
    highlights: [
      '65³ 3D LUT atlas rendered on GPU with zero round-trips',
      'Tile pyramid LRU cache capped under 512 MB for 200 MP captures',
      'SIMD spatial filters and sub-millisecond scrub response',
    ],
  },
  {
    version: 'v0.2',
    shortTitle: 'Dual Shells',
    title: 'Lightroom + Snapseed & Mask Algebra',
    date: 'Phase 2',
    summary: 'Unified two swappable editing shells over one non-destructive recipe with full Boolean masking.',
    highlights: [
      '15 mask kinds including stylus pressure & palm rejection',
      'Per-mask 3-way color wheels and Zone-System luminance',
      'Look QR standard, .cube / .lrtemplate / .xmp interoperability',
    ],
  },
  {
    version: 'v0.3.9',
    shortTitle: 'RAW + AI',
    title: '16-Bit RAW, Depth V2 & C2PA',
    date: 'Nov 2026',
    summary: 'Shipped scene-linear float RAW demosaicing, Depth Anything V2 bokeh, and on-device C2PA signing.',
    highlights: [
      '7 parametric bokeh apertures with Depth Visualizer heatmap',
      'YuNet face landmarks, U²-NetP saliency, and BYOM ONNX plugins',
      'Pro Print PDF 1.4, Video Color Studio, and Tethered Capture',
    ],
  },
  {
    version: 'v0.4.0',
    shortTitle: 'Pro Darkroom',
    title: 'Scopes, Steal the Look, Optical FX & Cross-Device UX',
    date: 'Nov 2026',
    summary: 'Elevates color grading, optical cinema FX, non-linear 200+ edit DAG branching, and desktop/foldable ergonomics.',
    highlights: [
      'Steal the Look reference matcher + one-tap .cube 3D LUT export',
      'Swipeable Waveform, RGB Parade, and Skin-Tone Vectorscope',
      'Black Pro-Mist, 800T Halation, Anamorphic Streak & Orton Glow',
      'Parallax Hero 200+ edit DAG, RecipeDiff inspector, mouse zoom & foldables',
    ],
  },
  {
    version: 'v4.5.0',
    shortTitle: 'Studio Core',
    title: 'EngineSession, 6 Languages, Merge & Places',
    date: 'Dec 2026',
    summary: 'Completed Lightcraft→ApertureX engine parity with disk caching, six-language localization, and EXIF-accurate decode.',
    highlights: [
      'Point Color, Camera Calibration, Double Exposure & Guided Upright',
      'HDR/Panorama merge, offline GeoNames/GPX places & Print Contact Sheet',
      '6 languages (EN/HI/GU/JA/DE/ES) + Vivo Android 11 gallery fix',
    ],
  },
  {
    version: 'v4.5.1',
    shortTitle: 'Speed & Bokeh',
    title: 'AI Creamy Bokeh, Multi-Core Rust & UX Polish',
    date: 'Current Release',
    summary: 'Major leap in scrubbing responsiveness, optical lens blur quality, ROI zoom fidelity, and tactile editor UX.',
    highlights: [
      'AI Depth Anything V2 inversion, guided upsampling & creamy bokeh',
      '17³→65³ scrub LUT + Rayon/SIMD parallelized spatial kernels',
      'Fixed Ruby Peeks, stretched preview, ROI zoom & Lightroom sheet snaps',
      'Haptic detents, modified dots & instant tap-to-type value sheet',
    ],
  },
]

const activeIndex = ref(5)
const active = computed(() => milestones[activeIndex.value])
</script>

<style scoped>
.hero-roadway {
  padding: 56px 0 40px;
  contain: layout style;
}
.roadway-head {
  text-align: center;
  max-width: 640px;
  margin: 0 auto 28px;
}
.roadway-head h2 {
  margin: 8px 0 6px;
}
.roadway-head p {
  color: var(--text-muted);
  font-size: 0.92rem;
}
.roadway-track {
  position: relative;
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 12px;
  margin-bottom: 20px;
  padding-top: 8px;
}
.roadway-rail {
  position: absolute;
  top: 22px;
  left: 12%;
  right: 12%;
  height: 2px;
  background: rgba(255, 255, 255, 0.12);
  overflow: hidden;
  pointer-events: none;
}
.roadway-rail-fill {
  width: 100%;
  height: 100%;
  background: linear-gradient(90deg, var(--amber), var(--cyan));
  transform-origin: left center;
  transition: transform 260ms cubic-bezier(0.22, 1, 0.36, 1);
  will-change: transform;
}
.roadway-stop {
  position: relative;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
  padding: 8px 6px 10px;
  background: transparent;
  border: 1px solid transparent;
  border-radius: 12px;
  color: var(--text-muted);
  cursor: pointer;
  transition: transform 180ms ease, border-color 180ms ease, background-color 180ms ease, color 180ms ease;
}
.roadway-stop:hover {
  transform: translateY(-2px);
  color: var(--text);
}
.roadway-stop.active {
  background: rgba(255, 255, 255, 0.04);
  border-color: rgba(107, 234, 247, 0.35);
  color: var(--text);
}
.stop-dot {
  width: 14px;
  height: 14px;
  border-radius: 50%;
  background: var(--bg-darkest, #0b0d10);
  border: 2px solid rgba(255, 255, 255, 0.25);
  transition: transform 180ms ease, border-color 180ms ease, background-color 180ms ease;
}
.roadway-stop.passed .stop-dot {
  border-color: var(--cyan);
}
.roadway-stop.active .stop-dot {
  background: var(--cyan);
  border-color: #fff;
  transform: scale(1.2);
}
.stop-ver {
  font-size: 0.78rem;
  font-weight: 700;
  letter-spacing: 0.04em;
}
.stop-title {
  font-size: 0.78rem;
  opacity: 0.85;
}
.roadway-panel {
  padding: 20px 24px;
  border-radius: 16px;
  background: rgba(255, 255, 255, 0.03);
  border: 1px solid rgba(255, 255, 255, 0.09);
  min-height: 176px;
}
.roadway-panel-top {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px;
  margin-bottom: 8px;
}
.roadway-badge {
  padding: 3px 10px;
  border-radius: 999px;
  font-size: 0.75rem;
  font-weight: 700;
  color: #061014;
  background: var(--cyan);
}
.roadway-panel-top h3 {
  margin: 0;
  font-size: 1.08rem;
}
.roadway-date {
  margin-left: auto;
  font-size: 0.78rem;
  color: var(--text-muted);
}
.roadway-summary {
  margin: 0 0 12px;
  color: var(--text-muted);
  font-size: 0.92rem;
}
.roadway-bullets {
  margin: 0;
  padding-left: 18px;
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
  gap: 6px 18px;
  font-size: 0.86rem;
}
@media (max-width: 640px) {
  .roadway-track {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
  .roadway-rail {
    display: none;
  }
}
@media (prefers-reduced-motion: reduce) {
  .roadway-rail-fill,
  .roadway-stop,
  .stop-dot {
    transition: none;
  }
}
</style>
