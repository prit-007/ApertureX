<template>
  <header class="hero-pin" id="top" ref="heroRef">
    <div class="hero-stick" ref="stickRef">
      <div class="hero-vignette" aria-hidden="true"></div>

      <!-- Centered circular aperture lens -->
      <div class="aperture-stage" ref="stageRef" aria-hidden="true">
        <div class="aperture-ring"></div>
        <div class="aperture-frame">
          <img
            :src="irisImageSrc"
            alt="Alpine lake rowboats framed inside the ApertureX circular lens aperture"
            class="aperture-photo"
            ref="photoRef"
            loading="eager"
            decoding="async"
            fetchpriority="high"
            draggable="false"
          />

          <svg
            class="aperture-blades-svg"
            viewBox="-200 -200 400 400"
          >
            <defs>
              <linearGradient id="apertureGrad" x1="0" y1="0" x2="1" y2="1">
                <stop offset="0" stop-color="#22221f" />
                <stop offset="1" stop-color="#0f0f0e" />
              </linearGradient>
            </defs>
            <g ref="bladesRef">
              <g v-for="n in 8" :key="n" :transform="`rotate(${(n - 1) * 45})`">
                <polygon
                  class="blade"
                  points="82,-165 230,-165 230,185 82,185"
                  fill="url(#apertureGrad)"
                  stroke="rgba(226, 164, 79, 0.14)"
                  stroke-width="1.2"
                />
              </g>
            </g>
          </svg>
        </div>
      </div>

      <!-- Initial hero copy (fades smoothly as the aperture opens) -->
      <div class="hero-copy" ref="copyRef">
        <h1>A darkroom that fits in your pocket.</h1>
        <p class="lede hero-lede">
          Free, open-source photo editing built on a compiled Rust engine.
          RAW curves, creamy optical lens blur, and 3D LUT color grading —
          all kept on your device.
        </p>

        <div class="hero-actions">
          <a :href="universalApkUrl" class="btn btn-primary" target="_blank" rel="noopener">
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" aria-hidden="true">
              <path d="M12 4v12m0 0-4.5-4.5M12 16l4.5-4.5M5 20h14" />
            </svg>
            <span>Download {{ version }}</span>
          </a>
          <a :href="repoUrl" class="text-link" target="_blank" rel="noopener">
            View source on GitHub
          </a>
        </div>

        <p class="hero-meta">
          GPL-3.0 for Android 8.0+, iOS, Linux, macOS, and Windows.
          No accounts, no cloud, no trackers.
        </p>
      </div>

      <!-- Second reveal inside the fully opened frame -->
      <div class="hero-reveal" ref="revealRef" aria-hidden="true">
        <p class="reveal-line">Every pixel stays yours.</p>
        <div class="reveal-specs">
          <span>200 MP tiles</span>
          <span>16-bit TIFF</span>
          <span>Zero trackers</span>
        </div>
      </div>

      <!-- Subtle engraved f-stop readout -->
      <div class="fstop-bar" aria-hidden="true">
        <span>Aperture <strong ref="fvalRef">f/16</strong></span>
        <span class="scroll-cue">Scroll to open</span>
      </div>
    </div>
  </header>
</template>

<script setup>
import { ref, onMounted, onUnmounted, nextTick } from 'vue'
import irisImg from '../assets/stock/iris.webp'
import { APP_VERSION, REPO_URL, UNIVERSAL_APK_URL } from '../config/release'

const version = APP_VERSION
const repoUrl = REPO_URL
const universalApkUrl = UNIVERSAL_APK_URL
const irisImageSrc = irisImg

const heroRef = ref(null)
const stickRef = ref(null)
const stageRef = ref(null)
const photoRef = ref(null)
const bladesRef = ref(null)
const copyRef = ref(null)
const revealRef = ref(null)
const fvalRef = ref(null)

const apertureStops = [16, 11, 8, 5.6, 4, 2.8, 2, 1.4, 1.2]

let bladeEls = []
let scrollRaf = null
let targetP = 0
let currentP = 0
let lastFStopIdx = -1
let reducedMotion = false

const smoothstep = (p) => p * p * (3 - 2 * p)

function applyFrame(p) {
  const e = smoothstep(p)

  // Move blades cleanly past r=200 when wide open so ZERO dark clipping hides the photo.
  // Start slightly open at p=0 so the lens looks architectural and invites scrolling.
  const translateX = (28 + e * 165).toFixed(2)
  const rotateDeg = (-6 + e * -22).toFixed(2)
  for (let i = 0; i < bladeEls.length; i++) {
    bladeEls[i].setAttribute(
      'transform',
      `translate(${translateX},0) rotate(${rotateDeg} 95 0)`
    )
  }

  // Fill the circular aperture edge-to-edge at every scroll position (no egg shape!)
  if (photoRef.value) {
    const sc = (1.0 + (1 - e) * 0.1).toFixed(4)
    photoRef.value.style.transform = `scale(${sc})`
  }

  if (stageRef.value) {
    // Expand the circular lens softly from 0.86 → 1.0 as it opens
    const lensScale = (0.86 + e * 0.14).toFixed(4)
    stageRef.value.style.transform = `translate3d(-50%, -50%, 0) scale(${lensScale})`
  }

  // Copy lifts out cleanly during the first half of the scroll
  const copyOut = Math.max(0, Math.min(1, 1 - Math.max(0, (p - 0.12) * 2.5)))
  const copyLift = (Math.min(1, p * 1.8) * 52).toFixed(2)
  if (copyRef.value) {
    copyRef.value.style.opacity = copyOut.toFixed(3)
    copyRef.value.style.pointerEvents = copyOut < 0.15 ? 'none' : ''
    copyRef.value.style.transform = `translate3d(-50%, calc(-50% - ${copyLift}px), 0)`
  }

  // Second reveal arrives smoothly inside the opened frame
  const q = Math.max(0, Math.min(1, (p - 0.52) * 2.8))
  if (revealRef.value) {
    revealRef.value.style.opacity = q.toFixed(3)
    revealRef.value.style.transform = `translate3d(-50%, calc(-50% + ${((1 - q) * 28).toFixed(2)}px), 0)`
  }

  if (fvalRef.value) {
    const idx = Math.min(apertureStops.length - 1, Math.round(p * (apertureStops.length - 1)))
    if (idx !== lastFStopIdx) {
      lastFStopIdx = idx
      fvalRef.value.textContent = `f/${apertureStops[idx]}`
    }
  }
}

function tick() {
  scrollRaf = null
  const delta = targetP - currentP
  if (reducedMotion || Math.abs(delta) < 0.0008) {
    currentP = targetP
    applyFrame(currentP)
    return
  }
  currentP += delta * 0.16
  applyFrame(currentP)
  scrollRaf = requestAnimationFrame(tick)
}

function readScroll() {
  const el = heroRef.value
  if (!el) return
  const r = el.getBoundingClientRect()
  const travel = Math.max(1, r.height - window.innerHeight)
  targetP = reducedMotion ? 1 : Math.max(0, Math.min(1, -r.top / travel))
  if (!scrollRaf) scrollRaf = requestAnimationFrame(tick)
}

onMounted(async () => {
  await nextTick()
  reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches

  if (bladesRef.value) {
    bladeEls = Array.from(bladesRef.value.querySelectorAll('polygon.blade'))
  }

  // Start slightly open (f/4-ish visual) at top of page so the photo feels alive,
  // then open completely wide on scroll to f/1.2.
  readScroll()
  if (!reducedMotion && targetP === 0) {
    currentP = 0.25
    targetP = 0.0
    applyFrame(0.0)
  } else {
    currentP = targetP
    applyFrame(currentP)
  }

  window.addEventListener('scroll', readScroll, { passive: true })
  window.addEventListener('resize', readScroll, { passive: true })
})

onUnmounted(() => {
  window.removeEventListener('scroll', readScroll)
  window.removeEventListener('resize', readScroll)
  if (scrollRaf) cancelAnimationFrame(scrollRaf)
})
</script>

<style scoped>
.hero-pin {
  position: relative;
  height: 225vh;
  background: var(--bg);
}

.hero-stick {
  position: sticky;
  top: 64px;
  height: calc(100vh - 64px);
  min-height: 540px;
  overflow: hidden;
  display: flex;
  align-items: center;
  justify-content: center;
}

.hero-vignette {
  position: absolute;
  inset: 0;
  background: radial-gradient(
    ellipse 62% 62% at 50% 48%,
    rgba(226, 164, 79, 0.07) 0%,
    rgba(17, 17, 16, 0.35) 55%,
    rgba(17, 17, 16, 0.92) 100%
  );
  pointer-events: none;
  z-index: 2;
}

/* Mathematically locked 1:1 circular lens aperture — NEVER egg-shaped */
.aperture-stage {
  position: absolute;
  left: 50%;
  top: 48%;
  transform: translate3d(-50%, -50%, 0);
  width: min(82vmin, 660px);
  aspect-ratio: 1 / 1;
  padding: 16px;
  z-index: 1;
  will-change: transform;
}

.aperture-ring {
  position: absolute;
  inset: 0;
  border-radius: 50%;
  border: 1px solid var(--rule-strong);
  box-shadow:
    inset 0 0 0 5px rgba(25, 25, 23, 0.92),
    inset 0 0 0 6px rgba(226, 164, 79, 0.32),
    0 28px 90px rgba(0, 0, 0, 0.65);
  pointer-events: none;
}

.aperture-frame {
  position: relative;
  width: 100%;
  height: 100%;
  border-radius: 50%;
  overflow: hidden;
  background: var(--surface);
  clip-path: circle(50% at 50% 50%);
}

.aperture-photo {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  object-position: center;
  border-radius: 50%;
  transform-origin: center center;
  will-change: transform;
}

.aperture-blades-svg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  pointer-events: none;
}

/* Initial foreground copy */
.hero-copy {
  position: absolute;
  left: 50%;
  top: 48%;
  transform: translate3d(-50%, -50%, 0);
  z-index: 4;
  width: min(92vw, 720px);
  text-align: center;
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 28px 24px;
  background: radial-gradient(
    ellipse at center,
    rgba(17, 17, 16, 0.72) 0%,
    rgba(17, 17, 16, 0.25) 60%,
    transparent 82%
  );
  will-change: transform, opacity;
}

.hero-copy h1 {
  text-shadow: 0 4px 28px rgba(0, 0, 0, 0.65);
}

.hero-lede {
  margin-top: 20px;
  color: rgba(236, 234, 228, 0.88);
  text-shadow: 0 2px 16px rgba(0, 0, 0, 0.7);
}

.hero-actions {
  display: flex;
  align-items: center;
  justify-content: center;
  flex-wrap: wrap;
  gap: 18px 24px;
  margin-top: 30px;
}

.hero-meta {
  margin-top: 18px;
  font-size: 0.85rem;
  color: rgba(236, 234, 228, 0.74);
  text-shadow: 0 2px 12px rgba(0, 0, 0, 0.8);
}

/* Second reveal once the aperture opens */
.hero-reveal {
  position: absolute;
  left: 50%;
  top: 48%;
  transform: translate3d(-50%, -50%, 0);
  z-index: 3;
  text-align: center;
  opacity: 0;
  pointer-events: none;
  padding: 20px 28px;
  border-radius: 6px;
  background: rgba(17, 17, 16, 0.62);
  backdrop-filter: blur(8px);
  -webkit-backdrop-filter: blur(8px);
  border: 1px solid rgba(236, 234, 228, 0.14);
  will-change: transform, opacity;
}

.reveal-line {
  font-family: var(--serif);
  font-size: clamp(1.9rem, 4.2vw, 3.1rem);
  font-weight: 500;
  line-height: 1.1;
  color: var(--ink);
}

.reveal-specs {
  margin-top: 14px;
  display: flex;
  justify-content: center;
  flex-wrap: wrap;
  gap: 10px 22px;
  font-size: 0.85rem;
  font-weight: 500;
  color: var(--brass);
}

/* Bottom engraved f-stop readout */
.fstop-bar {
  position: absolute;
  bottom: 24px;
  left: var(--gutter);
  right: var(--gutter);
  z-index: 5;
  display: flex;
  justify-content: space-between;
  align-items: center;
  font-size: 0.84rem;
  color: var(--ink-muted);
  pointer-events: none;
}

.fstop-bar strong {
  color: var(--brass);
  font-weight: 600;
  margin-left: 6px;
  font-variant-numeric: tabular-nums;
}

.scroll-cue {
  color: var(--ink-muted);
}

@media (max-width: 720px) {
  .hero-pin {
    height: 185vh;
  }

  .aperture-stage {
    width: min(86vw, 380px);
    padding: 10px;
  }

  .fstop-bar {
    bottom: 16px;
    font-size: 0.78rem;
  }
}

@media (prefers-reduced-motion: reduce) {
  .hero-pin {
    height: auto;
  }

  .hero-stick {
    position: relative;
    top: 0;
    height: 92vh;
  }

  .hero-reveal {
    display: none;
  }

  .scroll-cue {
    display: none;
  }
}
</style>
