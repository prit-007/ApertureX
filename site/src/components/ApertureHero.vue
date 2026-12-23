<template>
  <header class="hero-pin" id="top" ref="heroRef">
    <div class="hero-stick" ref="stickRef">
      <div class="hero-ambient" aria-hidden="true"></div>
      <div class="hero-vignette" aria-hidden="true"></div>

      <!-- Precision optical lens stage (strictly 1:1 circular) -->
      <div class="aperture-stage" ref="stageRef" aria-hidden="true">
        <!-- Fixed outer lens housing + engraved rotating f-stop dial -->
        <svg class="lens-dial-svg" viewBox="-260 -260 520 520">
          <defs>
            <radialGradient id="barrelGlow" cx="50%" cy="50%" r="50%">
              <stop offset="86%" stop-color="#191917" stop-opacity="0" />
              <stop offset="93%" stop-color="#22211e" stop-opacity="0.92" />
              <stop offset="100%" stop-color="#141412" stop-opacity="0.98" />
            </radialGradient>
          </defs>

          <!-- Machined outer barrel track -->
          <circle cx="0" cy="0" r="250" fill="url(#barrelGlow)" />
          <circle cx="0" cy="0" r="250" fill="none" stroke="rgba(236, 234, 228, 0.14)" stroke-width="1" />
          <circle cx="0" cy="0" r="222" fill="none" stroke="rgba(226, 164, 79, 0.28)" stroke-width="1" />

          <!-- Rotating f-stop ring -->
          <g ref="dialRef" class="dial-rotor">
            <!-- Fine knurled degree ticks -->
            <line
              v-for="t in dialTicks"
              :key="t.deg"
              x1="0"
              :y1="t.major ? -224 : -227"
              x2="0"
              y2="-233"
              :stroke="t.major ? 'rgba(236, 234, 228, 0.5)' : 'rgba(236, 234, 228, 0.16)'"
              :stroke-width="t.major ? '1.2' : '0.8'"
              :transform="`rotate(${t.deg})`"
            />
            <!-- Engraved f-stop numerals along top arc -->
            <g
              v-for="stop in stopMarks"
              :key="stop.label"
              :transform="`rotate(${stop.deg})`"
            >
              <line
                x1="0"
                y1="-222"
                x2="0"
                y2="-231"
                stroke="#e2a44f"
                stroke-width="1.4"
              />
              <text
                x="0"
                y="-236"
                text-anchor="middle"
                fill="rgba(236, 234, 228, 0.82)"
                font-size="11.5"
                font-weight="600"
                letter-spacing="0.04em"
                class="dial-text"
              >
                {{ stop.label }}
              </text>
            </g>
            <!-- Subtle bottom rangefinder distance engraving -->
            <text
              x="0"
              y="243"
              text-anchor="middle"
              fill="rgba(236, 234, 228, 0.34)"
              font-size="9.5"
              letter-spacing="0.18em"
              class="dial-text"
            >
              APERTUREX · 50MM · RUST ENGINE
            </text>
          </g>

          <!-- Fixed 12 o'clock brass optical index diamond -->
          <polygon points="0,-257 4.5,-250 0,-245 -4.5,-250" fill="#e2a44f" />
        </svg>

        <!-- Inner circular glass frame -->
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

          <!-- Soft inner exposure veil that opens to pure radiance -->
          <div class="aperture-exposure-veil" ref="veilRef"></div>

          <!-- Curved anodized iris blades -->
          <svg class="aperture-blades-svg" viewBox="-200 -200 400 400">
            <defs>
              <linearGradient id="bladeMetal" x1="0" y1="0" x2="1" y2="1">
                <stop offset="0%" stop-color="#2a2925" />
                <stop offset="52%" stop-color="#171715" />
                <stop offset="100%" stop-color="#0d0d0c" />
              </linearGradient>
              <linearGradient id="glassSheen" x1="0" y1="0" x2="1" y2="1">
                <stop offset="0%" stop-color="rgba(236, 234, 228, 0.2)" />
                <stop offset="35%" stop-color="rgba(226, 164, 79, 0.08)" />
                <stop offset="100%" stop-color="rgba(236, 234, 228, 0)" />
              </linearGradient>
            </defs>
            <g ref="bladesRef">
              <g v-for="n in 8" :key="n" :transform="`rotate(${(n - 1) * 45})`">
                <path
                  class="blade"
                  d="M 88,-178 Q 52,0 92,190 L 258,190 L 258,-178 Z"
                  fill="url(#bladeMetal)"
                  stroke="rgba(226, 164, 79, 0.22)"
                  stroke-width="1.15"
                />
              </g>
            </g>
            <!-- Subtle coated prime glass reflection arc -->
            <path
              ref="sheenRef"
              d="M -148,-92 A 174 174 0 0 1 82,-154"
              fill="none"
              stroke="url(#glassSheen)"
              stroke-width="14"
              stroke-linecap="round"
            />
          </svg>
        </div>
      </div>

      <!-- Initial hero copy (lifts cleanly as the iris swings open) -->
      <div class="hero-copy" ref="copyRef">
        <p class="hero-eyebrow">
          <span class="eyebrow-dot"></span>
          <span>50mm · f/1.2 · On-device Rust engine</span>
        </p>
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

      <!-- Second editorial reveal inside the wide-open aperture -->
      <div class="hero-reveal" ref="revealRef" aria-hidden="true">
        <span class="reveal-rule"></span>
        <p class="reveal-line">Every pixel stays yours.</p>
        <div class="reveal-specs">
          <span>200 MP tiles</span>
          <span class="spec-sep">·</span>
          <span>16-bit TIFF</span>
          <span class="spec-sep">·</span>
          <span>Zero trackers</span>
        </div>
        <span class="reveal-rule"></span>
      </div>

      <!-- Bottom engraved f-stop readout + focus throw progress bar -->
      <div class="fstop-bar" aria-hidden="true">
        <span class="fstop-readout">
          Aperture <strong ref="fvalRef">f/16</strong>
        </span>
        <div class="focus-throw">
          <span class="focus-throw-fill" ref="progressRef"></span>
        </div>
        <span class="scroll-cue" ref="cueRef">Scroll to open</span>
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
const veilRef = ref(null)
const bladesRef = ref(null)
const dialRef = ref(null)
const sheenRef = ref(null)
const copyRef = ref(null)
const revealRef = ref(null)
const fvalRef = ref(null)
const progressRef = ref(null)
const cueRef = ref(null)

const apertureStops = [16, 11, 8, 5.6, 4, 2.8, 2, 1.4, 1.2]
const stopMarks = apertureStops.map((s, i) => ({
  label: String(s),
  deg: -56 + i * 14,
}))

// 72 knurled barrel ticks skipping the main engraved f-stop arc labels
const dialTicks = Array.from({ length: 72 }, (_, idx) => {
  const deg = idx * 5
  const signed = deg > 180 ? deg - 360 : deg
  return { deg, major: deg % 15 === 0, signed }
}).filter((t) => Math.abs(t.signed) > 62)

let bladeEls = []
let scrollRaf = null
let targetP = 0
let currentP = 0
let lastFStopIdx = -1
let reducedMotion = false

const smoothstep = (p) => p * p * (3 - 2 * p)

function applyFrame(p) {
  const e = smoothstep(p)

  // Move curved blades completely past r=200 at f/1.2 (zero dark tips inside frame)
  const translateX = (24 + e * 212).toFixed(2)
  const rotateDeg = (-8 - e * 24).toFixed(2)
  for (let i = 0; i < bladeEls.length; i++) {
    bladeEls[i].setAttribute(
      'transform',
      `translate(${translateX},0) rotate(${rotateDeg} 95 0)`
    )
  }

  // Rotate engraved f-stop barrel so the active stop locks under the 12 o'clock brass index
  if (dialRef.value) {
    const dialAngle = (56 - e * 112).toFixed(2)
    dialRef.value.setAttribute('transform', `rotate(${dialAngle})`)
  }

  // Subtle coated glass highlight shift
  if (sheenRef.value) {
    sheenRef.value.setAttribute('opacity', (0.45 + e * 0.4).toFixed(2))
  }

  // Strictly circular edge-to-edge fill with gentle optical zoom settle
  if (photoRef.value) {
    const sc = (1.12 - e * 0.12).toFixed(4)
    photoRef.value.style.transform = `scale(${sc})`
  }

  // Open the soft veil so the photograph blooms into natural light
  if (veilRef.value) {
    const veilAlpha = (0.34 * (1 - e)).toFixed(3)
    veilRef.value.style.opacity = veilAlpha
  }

  // Gently scale the entire lens barrel from 0.88 → 1.0 as it opens
  if (stageRef.value) {
    const lensScale = (0.88 + e * 0.12).toFixed(4)
    stageRef.value.style.transform = `translate3d(-50%, -50%, 0) scale(${lensScale})`
  }

  // Foreground copy lifts smoothly out in the first half
  const copyOut = Math.max(0, Math.min(1, 1 - Math.max(0, (p - 0.1) * 2.6)))
  const copyLift = (Math.min(1, p * 1.9) * 56).toFixed(2)
  if (copyRef.value) {
    copyRef.value.style.opacity = copyOut.toFixed(3)
    copyRef.value.style.pointerEvents = copyOut < 0.15 ? 'none' : ''
    copyRef.value.style.transform = `translate3d(-50%, calc(-50% - ${copyLift}px), 0)`
  }

  // Second editorial reveal enters softly once the iris opens wide
  const q = Math.max(0, Math.min(1, (p - 0.56) * 2.8))
  if (revealRef.value) {
    revealRef.value.style.opacity = q.toFixed(3)
    revealRef.value.style.transform = `translate3d(-50%, calc(-50% + ${((1 - q) * 24).toFixed(2)}px), 0)`
  }

  if (progressRef.value) {
    progressRef.value.style.transform = `scaleX(${Math.max(0.03, p).toFixed(3)})`
  }

  if (cueRef.value) {
    cueRef.value.textContent = p > 0.86 ? 'Wide open' : 'Scroll to open'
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
  currentP += delta * 0.14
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
    bladeEls = Array.from(bladesRef.value.querySelectorAll('path.blade'))
  }

  readScroll()
  if (!reducedMotion && targetP === 0) {
    // Graceful architectural entrance settling into f/16
    currentP = 0.22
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
  height: 235vh;
  background: var(--bg);
}

.hero-stick {
  position: sticky;
  top: 64px;
  height: calc(100vh - 64px);
  min-height: 560px;
  overflow: hidden;
  display: flex;
  align-items: center;
  justify-content: center;
}

.hero-ambient {
  position: absolute;
  inset: 0;
  background: radial-gradient(
    circle at 50% 48%,
    rgba(226, 164, 79, 0.1) 0%,
    rgba(226, 164, 79, 0.03) 34%,
    transparent 64%
  );
  pointer-events: none;
  z-index: 0;
}

.hero-vignette {
  position: absolute;
  inset: 0;
  background: radial-gradient(
    ellipse 64% 64% at 50% 48%,
    transparent 24%,
    rgba(17, 17, 16, 0.42) 62%,
    rgba(17, 17, 16, 0.94) 100%
  );
  pointer-events: none;
  z-index: 2;
}

/* Mathematically locked 1:1 circular prime lens */
.aperture-stage {
  position: absolute;
  left: 50%;
  top: 48%;
  transform: translate3d(-50%, -50%, 0);
  width: min(86vmin, 720px);
  aspect-ratio: 1 / 1;
  z-index: 1;
  will-change: transform;
}

.lens-dial-svg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  pointer-events: none;
  filter: drop-shadow(0 28px 80px rgba(0, 0, 0, 0.72));
}

.dial-text {
  font-family: var(--sans);
  font-variant-numeric: tabular-nums;
}

.aperture-frame {
  position: absolute;
  inset: 7.31%;
  border-radius: 50%;
  overflow: hidden;
  background: var(--surface);
  clip-path: circle(50% at 50% 50%);
  box-shadow:
    inset 0 0 0 1px rgba(236, 234, 228, 0.16),
    inset 0 0 42px rgba(0, 0, 0, 0.55);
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

.aperture-exposure-veil {
  position: absolute;
  inset: 0;
  border-radius: 50%;
  background: #111110;
  opacity: 0.34;
  pointer-events: none;
}

.aperture-blades-svg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  pointer-events: none;
}

/* Foreground typography */
.hero-copy {
  position: absolute;
  left: 50%;
  top: 48%;
  transform: translate3d(-50%, -50%, 0);
  z-index: 4;
  width: min(92vw, 640px);
  text-align: center;
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 32px 28px;
  background: radial-gradient(
    ellipse at center,
    rgba(17, 17, 16, 0.86) 0%,
    rgba(17, 17, 16, 0.45) 58%,
    transparent 82%
  );
  will-change: transform, opacity;
}

.hero-eyebrow {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  margin-bottom: 16px;
  padding: 5px 12px;
  border-radius: 999px;
  border: 1px solid rgba(226, 164, 79, 0.32);
  background: rgba(17, 17, 16, 0.65);
  font-size: 0.75rem;
  font-weight: 500;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--brass);
}

.eyebrow-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: var(--brass);
}

.hero-copy h1 {
  text-shadow: 0 4px 32px rgba(0, 0, 0, 0.72);
}

.hero-lede {
  margin-top: 18px;
  color: rgba(236, 234, 228, 0.9);
  text-shadow: 0 2px 16px rgba(0, 0, 0, 0.78);
}

.hero-actions {
  display: flex;
  align-items: center;
  justify-content: center;
  flex-wrap: wrap;
  gap: 18px 24px;
  margin-top: 28px;
}

.hero-meta {
  margin-top: 18px;
  font-size: 0.84rem;
  color: rgba(236, 234, 228, 0.74);
  text-shadow: 0 2px 12px rgba(0, 0, 0, 0.85);
}

/* Second reveal inside the open prime glass — hairline darkroom rule */
.hero-reveal {
  position: absolute;
  left: 50%;
  top: 48%;
  transform: translate3d(-50%, -50%, 0);
  z-index: 3;
  text-align: center;
  opacity: 0;
  pointer-events: none;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 14px;
  width: min(88vw, 560px);
  padding: 20px 18px;
  background: radial-gradient(
    ellipse at center,
    rgba(17, 17, 16, 0.56) 0%,
    rgba(17, 17, 16, 0.18) 65%,
    transparent 90%
  );
  will-change: transform, opacity;
}

.reveal-rule {
  width: 68px;
  height: 1px;
  background: rgba(226, 164, 79, 0.7);
}

.reveal-line {
  font-family: var(--serif);
  font-style: italic;
  font-size: clamp(2.1rem, 4.6vw, 3.4rem);
  font-weight: 500;
  line-height: 1.08;
  color: var(--ink);
  text-shadow: 0 4px 28px rgba(0, 0, 0, 0.75);
}

.reveal-specs {
  display: flex;
  justify-content: center;
  align-items: center;
  flex-wrap: wrap;
  gap: 6px 12px;
  font-size: 0.82rem;
  font-weight: 500;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--brass);
  text-shadow: 0 2px 12px rgba(0, 0, 0, 0.9);
}

.spec-sep {
  opacity: 0.5;
}

/* Bottom engraved f-stop readout + focus throw bar */
.fstop-bar {
  position: absolute;
  bottom: 24px;
  left: var(--gutter);
  right: var(--gutter);
  z-index: 5;
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 18px;
  font-size: 0.82rem;
  color: var(--ink-muted);
  pointer-events: none;
}

.fstop-readout {
  white-space: nowrap;
}

.fstop-readout strong {
  color: var(--brass);
  font-weight: 600;
  margin-left: 6px;
  font-variant-numeric: tabular-nums;
}

.focus-throw {
  flex: 1;
  max-width: 240px;
  height: 1.5px;
  background: rgba(236, 234, 228, 0.14);
  overflow: hidden;
  border-radius: 1px;
}

.focus-throw-fill {
  display: block;
  width: 100%;
  height: 100%;
  background: var(--brass);
  transform-origin: left center;
  transform: scaleX(0.03);
}

.scroll-cue {
  white-space: nowrap;
  color: var(--ink-muted);
}

@media (max-width: 720px) {
  .hero-pin {
    height: 190vh;
  }

  .aperture-stage {
    width: min(90vw, 410px);
  }

  .focus-throw {
    max-width: 96px;
  }

  .fstop-bar {
    bottom: 16px;
    font-size: 0.76rem;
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

  .hero-reveal,
  .focus-throw,
  .scroll-cue {
    display: none;
  }
}
</style>
