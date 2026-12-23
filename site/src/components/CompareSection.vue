<template>
  <section class="section-block" id="compare">
    <div class="wrap">
      <div class="section-header">
        <h2>Before and after, on real pixels.</h2>
        <p>
          Every slider updates a 3D LUT in a GPU shader while the decoded image stays
          resident in Rust memory. Drag across the frame to compare a flat camera file
          with a Portra-inspired grade.
        </p>
      </div>

      <figure class="compare-plate">
        <div
          ref="viewportRef"
          class="compare-viewport"
          :class="{ dragging: isDragging }"
          role="slider"
          tabindex="0"
          aria-label="Before and after color grading comparison"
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
          <div class="compare-layer compare-raw">
            <img
              :src="compareImg"
              alt="Flat ungraded highland landscape RAW exposure"
              loading="eager"
              decoding="async"
              draggable="false"
            />
          </div>

          <div class="compare-layer compare-graded">
            <img
              :src="compareImg"
              alt="Graded highland landscape using ApertureX film-calibrated 3D LUT"
              loading="eager"
              decoding="async"
              draggable="false"
            />
          </div>

          <span class="plate-label plate-left">Graded</span>
          <span class="plate-label plate-right">Flat RAW</span>

          <div class="compare-rule" aria-hidden="true">
            <div class="compare-handle">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                <path d="m9 18-6-6 6-6M15 6l6 6-6 6" />
              </svg>
            </div>
          </div>
        </div>

        <figcaption class="compare-caption">
          <span>Quiraing ridge, graded with a 65&sup3; 3D LUT and soft highlight roll-off.</span>
          <span>Use arrow keys or drag anywhere across the frame.</span>
        </figcaption>
      </figure>
    </div>
  </section>
</template>

<script setup>
import { ref, onMounted, onUnmounted } from 'vue'
import compareImg from '../assets/stock/compare.webp'

const viewportRef = ref(null)
const comparePercent = ref(52)
const isDragging = ref(false)

let sweepObserver = null
let sweepRaf = null

function setPercent(pct) {
  comparePercent.value = Math.max(0, Math.min(100, pct))
  viewportRef.value?.style.setProperty('--split', `${comparePercent.value.toFixed(2)}%`)
}

function updateFromPointer(clientX) {
  const vp = viewportRef.value
  if (!vp) return
  const rect = vp.getBoundingClientRect()
  if (rect.width <= 0) return
  setPercent(((clientX - rect.left) / rect.width) * 100)
}

function onPointerDown(e) {
  if (e.button !== undefined && e.button !== 0 && e.pointerType === 'mouse') return
  if (sweepRaf) {
    cancelAnimationFrame(sweepRaf)
    sweepRaf = null
  }
  isDragging.value = true
  viewportRef.value?.setPointerCapture?.(e.pointerId)
  updateFromPointer(e.clientX)
}

function onPointerMove(e) {
  if (!isDragging.value) return
  updateFromPointer(e.clientX)
}

function onPointerUp(e) {
  if (!isDragging.value) return
  isDragging.value = false
  viewportRef.value?.releasePointerCapture?.(e.pointerId)
}

function onKeyDown(e) {
  const step = e.shiftKey ? 10 : 2
  if (e.key === 'ArrowLeft') {
    setPercent(comparePercent.value - step)
    e.preventDefault()
  } else if (e.key === 'ArrowRight') {
    setPercent(comparePercent.value + step)
    e.preventDefault()
  } else if (e.key === 'Home') {
    setPercent(0)
    e.preventDefault()
  } else if (e.key === 'End') {
    setPercent(100)
    e.preventDefault()
  }
}

onMounted(() => {
  const vp = viewportRef.value
  if (!vp) return
  setPercent(52)

  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (reduceMotion || !('IntersectionObserver' in window)) return

  sweepObserver = new IntersectionObserver(
    (entries) => {
      if (!entries[0].isIntersecting) return
      sweepObserver?.disconnect()
      sweepObserver = null
      const start = performance.now()
      const frame = (now) => {
        if (isDragging.value) return
        const t = Math.min(1, (now - start) / 1400)
        setPercent(52 + Math.sin(t * Math.PI * 2) * 18 * (1 - t))
        if (t < 1) {
          sweepRaf = requestAnimationFrame(frame)
        } else {
          sweepRaf = null
          setPercent(52)
        }
      }
      sweepRaf = requestAnimationFrame(frame)
    },
    { threshold: 0.45 }
  )
  sweepObserver.observe(vp)
})

onUnmounted(() => {
  sweepObserver?.disconnect()
  if (sweepRaf) cancelAnimationFrame(sweepRaf)
})
</script>

<style scoped>
.compare-plate {
  margin: 0;
}

.compare-viewport {
  position: relative;
  width: 100%;
  aspect-ratio: 16 / 10;
  border-radius: 4px;
  overflow: hidden;
  background: var(--surface);
  cursor: grab;
  user-select: none;
  -webkit-user-select: none;
  touch-action: pan-y;
}

.compare-viewport.dragging {
  cursor: grabbing;
}

.compare-viewport:focus-visible {
  outline: 2px solid var(--brass);
  outline-offset: 4px;
}

.compare-layer {
  position: absolute;
  inset: 0;
}

.compare-layer img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  display: block;
}

.compare-raw img {
  filter: saturate(0.58) contrast(0.86) brightness(0.94);
}

.compare-graded {
  clip-path: inset(0 calc(100% - var(--split, 52%)) 0 0);
  will-change: clip-path;
}

.compare-graded img {
  filter: contrast(1.1) saturate(1.18) brightness(1.03);
}

.plate-label {
  position: absolute;
  bottom: 16px;
  font-size: 0.78rem;
  font-weight: 500;
  letter-spacing: 0.02em;
  color: var(--ink);
  background: rgba(17, 17, 16, 0.72);
  padding: 5px 10px;
  border-radius: 3px;
  pointer-events: none;
}

.plate-left {
  left: 16px;
}

.plate-right {
  right: 16px;
}

.compare-rule {
  position: absolute;
  top: 0;
  bottom: 0;
  left: var(--split, 52%);
  width: 1px;
  background: rgba(236, 234, 228, 0.85);
  pointer-events: none;
}

.compare-handle {
  position: absolute;
  top: 50%;
  left: 50%;
  transform: translate(-50%, -50%);
  width: 38px;
  height: 38px;
  border-radius: 50%;
  background: var(--bg);
  color: var(--ink);
  border: 1px solid var(--brass);
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 6px 20px rgba(0, 0, 0, 0.45);
}

.compare-caption {
  display: flex;
  justify-content: space-between;
  gap: 16px;
  flex-wrap: wrap;
  margin-top: 14px;
  font-size: 0.85rem;
  color: var(--ink-muted);
}
</style>
