<template>
  <section class="compare-section" id="compare">
    <div class="wrap">
      <div class="section-head center">
        <span class="hud-tag">INTERACTIVE HARDWARE DEMO</span>
        <h2>Drag to compare the grading math</h2>
        <p>
          True 32-bit floating point color pipeline running completely on device.
          Slide to compare flat camera sensor capture against the ApertureX film-calibrated
          3D LUT grade.
        </p>
      </div>

      <div class="compare-container">
        <div
          class="compare-viewport"
          :class="{ dragging: isDragging }"
          id="compareViewport"
          ref="viewportRef"
          role="slider"
          tabindex="0"
          aria-label="Before and after color grading comparison slider"
          :aria-valuenow="Math.round(comparePercent)"
          aria-valuemin="0"
          aria-valuemax="100"
          :aria-valuetext="`${Math.round(comparePercent)}% graded image`"
          @pointerdown="onPointerDown"
          @pointermove="onPointerMove"
          @pointerup="onPointerUp"
          @pointercancel="onPointerUp"
          @lostpointercapture="onPointerUp"
          @keydown="onKeyDown"
        >
          <!-- Underneath: Raw capture layer -->
          <div class="compare-layer compare-raw">
            <img
              id="compareRawImg"
              class="compare-img"
              :src="compareImg"
              alt="Original flat RAW camera capture before color grading"
              loading="eager"
              decoding="async"
              :style="{ width: '100%', height: '100%', objectFit: 'cover', opacity: rawLoaded ? 1 : 0, transition: 'opacity .35s ease' }"
              @load="rawLoaded = true"
              @error="rawLoaded = false"
            />
            <div
              v-show="!rawLoaded"
              id="compareRawFallback"
              style="position:absolute;inset:0;background:radial-gradient(circle at 35% 45%, #4B5565 0%, #242B36 55%, #12151D 100%);filter:saturate(0.65) contrast(0.9) brightness(0.92);"
            />
          </div>

          <!-- On top: Graded layer -->
          <div class="compare-layer compare-graded">
            <img
              id="compareGradedImg"
              class="compare-img"
              :src="compareImg"
              alt="ApertureX Kodak Portra 400 3D LUT graded result"
              loading="eager"
              decoding="async"
              :style="{ width: '100%', height: '100%', objectFit: 'cover', opacity: gradedLoaded ? 1 : 0, transition: 'opacity .35s ease' }"
              @load="gradedLoaded = true"
              @error="gradedLoaded = false"
            />
            <div
              v-show="!gradedLoaded"
              id="compareGradedFallback"
              style="position:absolute;inset:0;background:radial-gradient(circle at 65% 35%, #FFB300 0%, #FF2A55 35%, #00E5FF 70%, #081120 100%);filter:contrast(1.18) saturate(1.3) brightness(1.05);"
            />
          </div>

          <!-- Badges -->
          <span class="compare-badge badge-after">ApertureX Film Grade (Portra 400)</span>
          <span class="compare-badge badge-before">Original Flat RAW Capture</span>

          <!-- Divider line & handle -->
          <div class="compare-line"></div>
          <div class="compare-handle" id="compareHandle">
            <svg
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              stroke-width="2.5"
            >
              <path d="m9 18-6-6 6-6M15 6l6 6-6 6" />
            </svg>
          </div>
        </div>

        <div class="compare-bar">
          <div>
            <span>Grade profile: </span>
            <strong>Pat David Kodak Portra 400 + Soft Highlight Roll-Off + Vignette</strong>
          </div>
          <div class="compare-bar-metrics">
            <span class="hud-tag">65³ 3D LUT Atlas</span>
            <span class="hud-tag hud-tag-emerald">Lossless 16-Bit TIFF Available</span>
          </div>
        </div>
      </div>
    </div>
  </section>
</template>

<script setup>
import { ref, onMounted, onUnmounted } from 'vue'
import compareImg from '../assets/stock/compare.webp'

const viewportRef = ref(null)
const comparePercent = ref(50)
const isDragging = ref(false)
const rawLoaded = ref(false)
const gradedLoaded = ref(false)

let sweepObserver = null
let sweepRaf = null

function setComparePercent(pct) {
  comparePercent.value = Math.max(0, Math.min(100, pct))
  const vp = viewportRef.value
  if (vp) {
    vp.style.setProperty('--split', comparePercent.value.toFixed(2) + '%')
  }
}

function updateCompare(clientX) {
  const vp = viewportRef.value
  if (!vp) return
  const rect = vp.getBoundingClientRect()
  if (rect.width <= 0) return
  const pos = Math.max(0, Math.min(clientX - rect.left, rect.width))
  setComparePercent((pos / rect.width) * 100)
}

function onPointerDown(e) {
  if (e.button !== undefined && e.button !== 0 && e.pointerType === 'mouse') return
  const vp = viewportRef.value
  if (!vp) return
  if (sweepRaf) {
    cancelAnimationFrame(sweepRaf)
    sweepRaf = null
  }
  isDragging.value = true
  vp.setPointerCapture?.(e.pointerId)
  updateCompare(e.clientX)
}

function onPointerMove(e) {
  if (!isDragging.value) return
  updateCompare(e.clientX)
}

function onPointerUp(e) {
  if (!isDragging.value) return
  isDragging.value = false
  viewportRef.value?.releasePointerCapture?.(e.pointerId)
}

function onKeyDown(e) {
  const step = e.shiftKey ? 10 : 2
  if (e.key === 'ArrowLeft') {
    setComparePercent(comparePercent.value - step)
    e.preventDefault()
  } else if (e.key === 'ArrowRight') {
    setComparePercent(comparePercent.value + step)
    e.preventDefault()
  } else if (e.key === 'Home') {
    setComparePercent(0)
    e.preventDefault()
  } else if (e.key === 'End') {
    setComparePercent(100)
    e.preventDefault()
  }
}

onMounted(() => {
  const vp = viewportRef.value
  if (!vp) return
  setComparePercent(50)

  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (reduceMotion || !('IntersectionObserver' in window)) return

  sweepObserver = new IntersectionObserver(
    (entries) => {
      if (!entries[0].isIntersecting) return
      sweepObserver?.disconnect()
      sweepObserver = null
      const s = performance.now()
      const step = (n) => {
        if (isDragging.value) return
        const q = Math.min(1, (n - s) / 1800)
        setComparePercent(50 + Math.sin(q * Math.PI * 2) * 34 * (1 - q * 0.65))
        if (q < 1) {
          sweepRaf = requestAnimationFrame(step)
        } else {
          sweepRaf = null
          setComparePercent(50)
        }
      }
      sweepRaf = requestAnimationFrame(step)
    },
    { threshold: 0.45 }
  )
  sweepObserver.observe(vp)
})

onUnmounted(() => {
  if (sweepObserver) sweepObserver.disconnect()
  if (sweepRaf) cancelAnimationFrame(sweepRaf)
})
</script>

<style scoped>
.compare-section {
  padding: 100px 0;
}
.compare-container {
  background: var(--bg-1);
  border: 1px solid var(--border);
  border-radius: var(--radius-xl);
  overflow: hidden;
  box-shadow: 0 40px 90px -30px rgba(0, 0, 0, 0.85);
}
.compare-viewport {
  position: relative;
  width: 100%;
  height: 520px;
  overflow: hidden;
  cursor: grab;
  user-select: none;
  -webkit-user-select: none;
  touch-action: pan-y;
}
.compare-viewport.dragging {
  cursor: grabbing;
}
.compare-viewport:focus-visible {
  outline: 3px solid var(--cyan);
  outline-offset: -3px;
}
@media (max-width: 640px) {
  .compare-viewport {
    height: 360px;
  }
}
.compare-layer {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
}
.compare-raw {
  background: radial-gradient(circle at 35% 45%, #4B5565 0%, #242B36 55%, #12151D 100%);
  filter: saturate(0.65) contrast(0.9) brightness(0.92);
  display: flex;
  align-items: center;
  justify-content: center;
}
.compare-graded {
  background: radial-gradient(circle at 65% 35%, #FFB300 0%, #FF2A55 35%, #00E5FF 70%, #081120 100%);
  filter: contrast(1.18) saturate(1.3) brightness(1.05);
  display: flex;
  align-items: center;
  justify-content: center;
  clip-path: inset(0 calc(100% - var(--split, 50%)) 0 0);
  will-change: clip-path;
}
.compare-line {
  position: absolute;
  top: 0;
  bottom: 0;
  left: var(--split, 50%);
  width: 2px;
  background: #FFFFFF;
  box-shadow: 0 0 16px rgba(0, 229, 255, 0.85), 0 0 4px #FFFFFF;
  transform: translateX(-50%);
  z-index: 15;
  pointer-events: none;
  will-change: left;
}
.compare-handle {
  position: absolute;
  top: 50%;
  left: var(--split, 50%);
  transform: translate(-50%, -50%);
  width: 44px;
  height: 44px;
  border-radius: 50%;
  background: #FFFFFF;
  color: #06090E;
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 6px 24px rgba(0, 0, 0, 0.6), 0 0 0 3px rgba(0, 229, 255, 0.5);
  z-index: 20;
  pointer-events: none;
  will-change: left;
  transition: transform 0.15s ease;
}
.compare-viewport:hover .compare-handle {
  transform: translate(-50%, -50%) scale(1.1);
}
.compare-handle svg {
  width: 22px;
  height: 22px;
}

.compare-badge {
  position: absolute;
  top: 20px;
  padding: 6px 14px;
  border-radius: 100px;
  font-family: var(--display);
  font-size: 0.76rem;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  backdrop-filter: blur(16px);
  z-index: 15;
  pointer-events: none;
}
.badge-after {
  left: 20px;
  background: rgba(0, 229, 255, 0.18);
  color: var(--cyan);
  border: 1px solid rgba(0, 229, 255, 0.4);
  box-shadow: 0 0 16px rgba(0, 229, 255, 0.2);
}
.badge-before {
  right: 20px;
  background: rgba(0, 0, 0, 0.65);
  color: var(--text-muted);
  border: 1px solid var(--border);
}

.compare-bar {
  padding: 16px 28px;
  background: rgba(14, 18, 28, 0.95);
  border-top: 1px solid var(--border-soft);
  display: flex;
  justify-content: space-between;
  align-items: center;
  flex-wrap: wrap;
  gap: 14px;
  font-size: 0.88rem;
  color: var(--text-muted);
}
.compare-bar strong {
  color: var(--text);
}
.compare-bar-metrics {
  display: flex;
  align-items: center;
  gap: 12px;
}
</style>
