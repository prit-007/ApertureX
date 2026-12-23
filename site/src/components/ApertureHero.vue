<template>
  <header class="hero pin" id="top" ref="heroRef">
    <div class="stick" ref="stickRef">
      <div class="hero-ambient"></div>
      <div class="hero-grid-bg"></div>

      <!-- Bokeh particle canvas -->
      <canvas id="fx" class="hero-fx" aria-hidden="true" ref="fxRef"></canvas>

      <!-- Scroll flash -->
      <div class="flash" ref="flashRef"></div>

      <!-- Orbiting capability pills -->
      <div class="orb" aria-hidden="true">
        <span v-for="pill in primaryOrb" :key="pill.label" :style="{ '--a': pill.angle + 'deg' }">
          <b>{{ pill.label }}</b>
        </span>
      </div>
      <div class="orb o2" aria-hidden="true">
        <span v-for="pill in secondaryOrb" :key="pill.label" :style="{ '--a': pill.angle + 'deg' }">
          <b>{{ pill.label }}</b>
        </span>
      </div>

      <!-- Iris + aperture blades -->
      <div class="iris" ref="irisRef">
        <img
          id="photo"
          ref="photoRef"
          :src="irisImageSrc"
          alt="ApertureX high-dynamic-range portrait and color grading iris preview"
          class="photo"
          width="600"
          height="600"
          loading="eager"
          decoding="async"
          fetchpriority="high"
          draggable="false"
        />

        <svg
          class="aperture-svg"
          viewBox="-200 -200 400 400"
          preserveAspectRatio="xMidYMid slice"
          aria-hidden="true"
        >
          <defs>
            <linearGradient id="apertureGrad" x1="0" y1="0" x2="1" y2="1">
              <stop offset="0" stop-color="#1b2438" />
              <stop offset="1" stop-color="#0b0f1a" />
            </linearGradient>
          </defs>
          <g id="blades" ref="bladesRef">
            <blade v-for="n in 8" :key="n" :angle="(n - 1) * 45" />
          </g>
          <circle r="196" fill="none" stroke="#00E5FF" stroke-width="2" opacity="0.45" />
        </svg>
      </div>

      <!-- Hero content -->
      <div class="hcopy hero-content" ref="contentRef" id="hcopy">
        <div class="hero-badge-wrap">
          <span class="hud-tag">NEW {{ version }}</span>
          <span class="hud-tag hud-tag-amber">GPL-3.0 FOSS</span>
          <span class="hud-tag hud-tag-emerald">100% ON-DEVICE</span>
          <span class="hud-tag hud-tag-cyan">F-DROID READY</span>
        </div>

        <h1 class="hero-title">
          Pro Photo Editing.<br />
          <span class="gradient-text">Zero Cloud. Zero Subscriptions.</span>
        </h1>

        <p class="lead">
          The open-source alternative to Lightroom &amp; Snapseed. Two pro UI shells over one
          non-destructive recipe, a multi-core <strong>Rust + SIMD engine</strong>,
          <strong>AI Depth Anything V2 creamy bokeh</strong>,
          <strong>65&sup3; GPU 3D LUTs</strong>, and <strong>C2PA provenance</strong> —
          100% private, offline, and free forever.
        </p>

        <div class="hero-cta">
          <a
            :href="universalApkUrl"
            class="btn btn-primary hero-cta-primary"
            target="_blank"
            rel="noopener"
          >
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" aria-hidden="true">
              <path d="M12 3v13m0 0-4-4m4 4 4-4M5 21h14" />
            </svg>
            <span>Download Free APK ({{ version }})</span>
          </a>
          <a href="#compare" class="btn btn-ghost">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
              <circle cx="12" cy="12" r="10" />
              <polygon points="10 8 16 12 10 16 10 8" />
            </svg>
            Try Live Demo
          </a>
          <a
            :href="repoUrl"
            class="btn btn-ghost"
            target="_blank"
            rel="noopener"
          >
            <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
              <path d="M12 0C5.37 0 0 5.37 0 12c0 5.31 3.435 9.795 8.205 11.385.6.105.825-.255.825-.57 0-.285-.015-1.23-.015-2.235-3.015.555-3.795-.735-4.035-1.41-.135-.345-.72-1.41-1.23-1.695-.42-.225-1.02-.78-.015-.795.945-.015 1.62.87 1.845 1.23 1.08 1.815 2.805 1.305 3.495.99.105-.78.42-1.305.765-1.605-2.67-.3-5.46-1.335-5.46-5.925 0-1.305.465-2.385 1.23-3.225-.12-.3-.54-1.53.12-3.18 0 0 1.005-.315 3.3 1.23.96-.27 1.98-.405 3-.405s2.04.135 3 .405c2.295-1.56 3.3-1.23 3.3-1.23.66 1.65.24 2.88.12 3.18.765.84 1.23 1.905 1.23 3.225 0 4.605-2.805 5.625-5.475 5.925.435.375.81 1.095.81 2.22 0 1.605-.015 2.895-.015 3.3 0 .315.225.69.825.57A12.02 12.02 0 0 0 24 12c0-6.63-5.37-12-12-12z" />
            </svg>
            Source Code
          </a>
        </div>

        <ul class="hero-proof-strip" aria-label="Key highlights">
          <li><strong>Android 8.0+</strong> &amp; Desktop builds</li>
          <li><strong>0</strong> trackers or sign-ups</li>
          <li><strong>55+</strong> pro film presets</li>
          <li><strong>6</strong> UI languages</li>
        </ul>
      </div>

      <!-- Every pixel stays yours -->
      <div class="rev2" ref="rev2Ref" aria-hidden="true">
        <p class="big">Every pixel stays yours.</p>
        <div class="ch">
          <span>200 MP tiles</span>
          <span>16-bit TIFF</span>
          <span>Creamy AI bokeh</span>
        </div>
      </div>

      <!-- Aperture f-stop readout -->
      <div class="fstop" aria-hidden="true">
        <span>Aperture <b ref="fvalRef" id="fval">f/16</b></span>
        <span>Scroll to open</span>
      </div>
    </div>
  </header>
</template>

<script setup>
import { ref, onMounted, onUnmounted, nextTick } from 'vue'
import Blade from './Blade.vue'
import irisImg from '../assets/stock/iris.webp'
import { APP_VERSION, REPO_URL, UNIVERSAL_APK_URL } from '../config/release'

const heroRef = ref(null)
const stickRef = ref(null)
const irisRef = ref(null)
const photoRef = ref(null)
const contentRef = ref(null)
const rev2Ref = ref(null)
const fvalRef = ref(null)
const bladesRef = ref(null)
const fxRef = ref(null)
const flashRef = ref(null)

const version = APP_VERSION
const repoUrl = REPO_URL
const universalApkUrl = UNIVERSAL_APK_URL
const irisImageSrc = irisImg

const primaryOrb = [
  { label: 'Rust + SIMD', angle: 0 },
  { label: 'AI Bokeh', angle: 90 },
  { label: 'C2PA', angle: 180 },
  { label: 'Look QR', angle: 270 },
]

const secondaryOrb = [
  { label: 'Broadcast Scopes', angle: 0 },
  { label: 'Steal Look', angle: 60 },
  { label: 'Ruby Peeks', angle: 120 },
  { label: 'LaMa Eraser', angle: 180 },
  { label: '0 trackers', angle: 240 },
  { label: 'GPL-3.0', angle: 300 },
]

const apertureStops = [16, 11, 8, 5.6, 4, 2.8, 2, 1.4, 1.2]

let heroEl, stickEl, contentEl, rev2El, fvalEl, photoEl, flashEl
let bladeEls = []
let scrollRaf = null
let targetP = 0
let currentP = 0
let flashWas = false
let lastFStopIdx = -1
let reducedMotion = false
let pageHidden = false

// Canvas bokeh state
let fxEl, fxCtx, fxW = 0, fxH = 0, fxD = 1
let fxPx = 0, fxPy = 0, fxTx = 0, fxTy = 0
let fxRaf = null, fxVis = true
let lastY = 0, fxVel = 0, fxSkew = 0
let mqEl = null
const FX_COL = ['0,229,255', '255,179,0', '255,42,85', '255,255,255']
const FX_P = []
let fxObserver = null

const smoothstep = (p) => p * p * (3 - 2 * p)

function applyApertureFrame(p) {
  const e = smoothstep(p)
  const translateX = (e * 210).toFixed(2)
  const rotateDeg = (e * -24).toFixed(2)

  for (let i = 0; i < bladeEls.length; i++) {
    bladeEls[i].setAttribute(
      'transform',
      `translate(${translateX},0) rotate(${rotateDeg} 95 0)`
    )
  }

  if (photoEl) {
    photoEl.style.transform = `scale(${Math.min(1.45, 0.62 + e * 0.83).toFixed(4)})`
  }

  const hp = Math.min(1, p * 2.2)
  const ho = Math.max(0, Math.min(1, 1 - Math.max(0, (p - 0.25) * 3)))
  if (contentEl) {
    contentEl.style.opacity = ho.toFixed(3)
    contentEl.style.pointerEvents = ho < 0.15 ? 'none' : ''
    contentEl.style.transform = `translate3d(0,${(-hp * 60).toFixed(2)}px,0) scale(${(1 - hp * 0.08).toFixed(4)})`
  }

  const q = Math.max(0, Math.min(1, (p - 0.5) * 3))
  if (rev2El) {
    rev2El.style.opacity = q.toFixed(3)
    rev2El.style.transform = `translate3d(0,${((1 - q) * 40).toFixed(2)}px,0)`
  }

  if (fvalEl) {
    const idx = Math.min(8, Math.round(p * 8))
    if (idx !== lastFStopIdx) {
      lastFStopIdx = idx
      fvalEl.textContent = `f/${apertureStops[idx]}`
    }
  }

  if (flashEl) {
    const on = p > 0.5
    if (on !== flashWas) {
      flashWas = on
      flashEl.classList.remove('go')
      requestAnimationFrame(() => flashEl?.classList.add('go'))
    }
  }
}

function tickAperture() {
  scrollRaf = null
  const delta = targetP - currentP
  if (reducedMotion || Math.abs(delta) < 0.0008) {
    currentP = targetP
    applyApertureFrame(currentP)
    return
  }
  currentP += delta * 0.18
  applyApertureFrame(currentP)
  scrollRaf = requestAnimationFrame(tickAperture)
}

function readScrollTarget() {
  if (!heroEl) return
  const r = heroEl.getBoundingClientRect()
  const travel = Math.max(1, r.height - window.innerHeight)
  targetP = reducedMotion ? 0 : Math.max(0, Math.min(1, -r.top / travel))
  if (!scrollRaf) scrollRaf = requestAnimationFrame(tickAperture)
}

// Canvas bokeh
function fxSize() {
  if (!fxEl) return
  const r = fxEl.getBoundingClientRect()
  fxD = Math.min(2, window.devicePixelRatio || 1)
  fxW = fxEl.width = Math.max(1, Math.round(r.width * fxD))
  fxH = fxEl.height = Math.max(1, Math.round(r.height * fxD))
  fxEl.style.width = r.width + 'px'
  fxEl.style.height = r.height + 'px'
}

function fxMk() {
  return {
    x: Math.random() * fxW,
    y: Math.random() * fxH,
    r: (2 + Math.random() * 8) * fxD,
    vy: -(0.08 + Math.random() * 0.32) * fxD,
    vx: (Math.random() - 0.5) * 0.18 * fxD,
    a: 0.08 + Math.random() * 0.32,
    c: FX_COL[Math.floor(Math.random() * FX_COL.length)],
    z: 0.3 + Math.random() * 1.15,
    ph: Math.random() * 6.28,
    ring: Math.random() < 0.42,
  }
}

function fxStart() {
  if (fxRaf || reducedMotion || pageHidden || !fxVis || !fxCtx) return
  lastY = window.scrollY
  fxRaf = requestAnimationFrame(fxLoop)
}

function fxStop() {
  if (!fxRaf) return
  cancelAnimationFrame(fxRaf)
  fxRaf = null
}

function fxLoop(t) {
  fxRaf = null
  if (!fxCtx || !fxVis || pageHidden) return

  const dy = window.scrollY - lastY
  lastY = window.scrollY
  fxVel += (dy - fxVel) * 0.12

  if (mqEl && Math.abs(fxVel) > 0.02) {
    fxSkew += (Math.max(-6, Math.min(6, fxVel * 0.2)) - fxSkew) * 0.15
    mqEl.style.transform = `rotate(-1.2deg) skewX(${fxSkew.toFixed(2)}deg)`
  }

  fxPx += (fxTx - fxPx) * 0.08
  fxPy += (fxTy - fxPy) * 0.08
  if (stickEl) {
    stickEl.style.setProperty('--px', fxPx.toFixed(4))
    stickEl.style.setProperty('--py', fxPy.toFixed(4))
  }

  fxCtx.clearRect(0, 0, fxW, fxH)
  const boost = 1 + Math.min(12, Math.abs(fxVel) * 0.55)

  for (let i = 0; i < FX_P.length; i++) {
    const p = FX_P[i]
    p.y += p.vy * boost * p.z
    p.x += p.vx + Math.sin(t / 1600 + p.ph) * 0.22 * fxD
    if (p.y < -20 * fxD) {
      p.y = fxH + 20 * fxD
      p.x = Math.random() * fxW
    }
    if (p.x < -20 * fxD) p.x = fxW + 10 * fxD
    if (p.x > fxW + 20 * fxD) p.x = -10 * fxD

    const ox = fxPx * -56 * p.z * fxD
    const oy = fxPy * -56 * p.z * fxD
    const al = p.a * (0.72 + 0.28 * Math.sin(t / 950 + p.ph))

    fxCtx.beginPath()
    fxCtx.arc(p.x + ox, p.y + oy, p.r * p.z, 0, 6.283)
    if (p.ring) {
      fxCtx.strokeStyle = `rgba(${p.c},${al.toFixed(3)})`
      fxCtx.lineWidth = 1.2 * fxD
      fxCtx.stroke()
    } else {
      fxCtx.fillStyle = `rgba(${p.c},${(al * 0.7).toFixed(3)})`
      fxCtx.fill()
    }
  }

  fxRaf = requestAnimationFrame(fxLoop)
}

function onPointerMove(e) {
  if (!stickEl) return
  const r = stickEl.getBoundingClientRect()
  fxTx = (e.clientX - r.left) / r.width - 0.5
  fxTy = (e.clientY - r.top) / r.height - 0.5
}

function onPointerLeave() {
  fxTx = 0
  fxTy = 0
}

function onVisibilityChange() {
  pageHidden = document.hidden
  if (pageHidden) fxStop()
  else fxStart()
}

onMounted(async () => {
  await nextTick()

  heroEl = heroRef.value
  stickEl = stickRef.value
  photoEl = photoRef.value
  contentEl = contentRef.value
  rev2El = rev2Ref.value
  fvalEl = fvalRef.value
  flashEl = flashRef.value
  fxEl = fxRef.value
  mqEl = document.querySelector('.mq')

  if (bladesRef.value) {
    bladeEls = Array.from(bladesRef.value.querySelectorAll('polygon.blade'))
  }

  reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches

  readScrollTarget()
  currentP = targetP
  applyApertureFrame(currentP)

  window.addEventListener('scroll', readScrollTarget, { passive: true })
  window.addEventListener('resize', readScrollTarget, { passive: true })
  document.addEventListener('visibilitychange', onVisibilityChange)

  if (reducedMotion) {
    if (fxEl) fxEl.style.display = 'none'
    return
  }

  if (stickEl) {
    stickEl.addEventListener('pointermove', onPointerMove, { passive: true })
    stickEl.addEventListener('pointerleave', onPointerLeave, { passive: true })
  }

  fxSize()
  if (fxEl) {
    fxCtx = fxEl.getContext('2d', { alpha: true })
    const count = window.innerWidth < 760 ? 14 : 30
    FX_P.length = 0
    for (let i = 0; i < count; i++) FX_P.push(fxMk())
    window.addEventListener('resize', fxSize, { passive: true })
    fxStart()
  }

  if (stickEl && 'IntersectionObserver' in window) {
    fxObserver = new IntersectionObserver((entries) => {
      fxVis = entries[0].isIntersecting
      if (fxVis) fxStart()
      else fxStop()
    })
    fxObserver.observe(stickEl)
  }
})

onUnmounted(() => {
  window.removeEventListener('scroll', readScrollTarget)
  window.removeEventListener('resize', readScrollTarget)
  window.removeEventListener('resize', fxSize)
  document.removeEventListener('visibilitychange', onVisibilityChange)
  if (stickEl) {
    stickEl.removeEventListener('pointermove', onPointerMove)
    stickEl.removeEventListener('pointerleave', onPointerLeave)
  }
  if (scrollRaf) cancelAnimationFrame(scrollRaf)
  fxStop()
  if (fxObserver) fxObserver.disconnect()
})
</script>

<style scoped>
.aperture-svg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  overflow: visible;
}
.hero-cta-primary {
  box-shadow: 0 12px 32px -10px rgba(0, 229, 255, 0.55);
}
.hero-proof-strip {
  display: flex;
  flex-wrap: wrap;
  justify-content: center;
  gap: 8px 20px;
  margin-top: 14px;
  padding: 0;
  list-style: none;
  font-size: 0.8rem;
  color: var(--text-muted);
}
.hero-proof-strip li {
  display: inline-flex;
  align-items: center;
  gap: 5px;
}
.hero-proof-strip strong {
  color: var(--text);
  font-family: var(--mono);
  font-weight: 700;
}
.hcopy,
.rev2,
.photo {
  will-change: transform, opacity;
}
</style>
