<template>
  <section class="mq-stage" ref="wrapRef" aria-hidden="true">
    <!-- Counter-scrolling matte film-spec ribbon behind -->
    <div class="mq-band mq-secondary" ref="secRef">
      <div class="mq-track mq-track-reverse">
        <span v-for="(spec, idx) in doubledSpecs" :key="`s-${idx}`">
          {{ spec }}
        </span>
      </div>
    </div>

    <!-- Primary crossed optical brass editorial ribbon -->
    <div class="mq-band mq-primary" ref="priRef">
      <div class="mq-track mq-track-forward">
        <span v-for="(item, idx) in doubledItems" :key="`p-${idx}`">
          {{ item }}
        </span>
      </div>
    </div>
  </section>
</template>

<script setup>
import { ref, onMounted, onUnmounted } from 'vue'

const items = [
  'Non-destructive',
  '100% on-device',
  'Creamy AI bokeh',
  'Multi-core Rust',
  '65³ GPU 3D LUT',
  'Look QR',
  '200 MP tiles',
  'C2PA signed',
  'Ruby Peeks',
  'Zero accounts',
  '6 languages',
]

const specs = [
  'RUST 1.99 · SIMD',
  'DNG · CR2 · ARW · RW2',
  '16-BIT LINEAR TIFF',
  'ONNX RUNTIME',
  'C2PA ED25519',
  'DEPTH ANYTHING V2',
  'OKLCH 8-BAND HSL',
  'GPL-3.0 FOSS',
]

const doubledItems = [...items, ...items]
const doubledSpecs = [...specs, ...specs]

const wrapRef = ref(null)
const priRef = ref(null)
const secRef = ref(null)

let raf = null
let lastY = 0
let vel = 0
let skew = 0
let active = true
let observer = null

function tick() {
  raf = null
  if (!active || !priRef.value || !secRef.value) return
  const dy = window.scrollY - lastY
  lastY = window.scrollY
  vel += (dy - vel) * 0.14
  skew += (Math.max(-6, Math.min(6, vel * 0.18)) - skew) * 0.16

  priRef.value.style.transform = `translate3d(0, 0, 0) rotate(-1.6deg) skewX(${skew.toFixed(2)}deg)`
  secRef.value.style.transform = `translate3d(0, 0, 0) rotate(1.3deg) skewX(${(-skew * 0.7).toFixed(2)}deg)`

  if (Math.abs(vel) > 0.05 || Math.abs(skew) > 0.05) {
    raf = requestAnimationFrame(tick)
  }
}

function onScroll() {
  if (!active || raf) return
  raf = requestAnimationFrame(tick)
}

onMounted(() => {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (reduceMotion) return
  lastY = window.scrollY
  window.addEventListener('scroll', onScroll, { passive: true })
  if (wrapRef.value && 'IntersectionObserver' in window) {
    observer = new IntersectionObserver((entries) => {
      active = entries[0].isIntersecting
    })
    observer.observe(wrapRef.value)
  }
})

onUnmounted(() => {
  window.removeEventListener('scroll', onScroll)
  if (raf) cancelAnimationFrame(raf)
  observer?.disconnect()
})
</script>

<style scoped>
.mq-stage {
  position: relative;
  overflow: hidden;
  padding-block: 58px 62px;
  background: var(--bg);
}

.mq-band {
  overflow: hidden;
  white-space: nowrap;
  margin: 0 -40px;
  will-change: transform;
}

.mq-secondary {
  background: var(--surface);
  color: rgba(236, 234, 228, 0.78);
  border-top: 1px solid rgba(226, 164, 79, 0.28);
  border-bottom: 1px solid rgba(226, 164, 79, 0.28);
  padding: 11px 0;
  transform: translate3d(0, 0, 0) rotate(1.1deg);
  position: relative;
  z-index: 4;
}

.mq-primary {
  background: var(--brass);
  color: var(--brass-ink);
  padding: 14px 0;
  margin-top: 14px;
  transform: translate3d(0, 0, 0) rotate(-1.3deg);
  position: relative;
  z-index: 6;
  box-shadow: 0 18px 44px rgba(0, 0, 0, 0.45);
}

.mq-track {
  display: inline-flex;
  align-items: center;
}

.mq-track-forward {
  gap: 38px;
  animation: mq-scroll-left 32s linear infinite;
  font-family: var(--serif);
  font-style: italic;
  font-size: clamp(1.22rem, 2.2vw, 1.56rem);
  font-weight: 500;
  letter-spacing: -0.015em;
}

.mq-track-reverse {
  gap: 34px;
  animation: mq-scroll-right 38s linear infinite;
  font-family: var(--sans);
  font-size: 0.76rem;
  font-weight: 600;
  letter-spacing: 0.14em;
  font-variant-numeric: tabular-nums;
}

.mq-stage:hover .mq-track {
  animation-play-state: paused;
}

.mq-primary span::after {
  content: '◆';
  margin-left: 38px;
  font-style: normal;
  font-size: 0.52rem;
  vertical-align: middle;
  opacity: 0.52;
}

.mq-secondary span::after {
  content: '/';
  margin-left: 34px;
  color: var(--brass);
  opacity: 0.55;
}

@keyframes mq-scroll-left {
  from {
    transform: translate3d(0, 0, 0);
  }
  to {
    transform: translate3d(-50%, 0, 0);
  }
}

@keyframes mq-scroll-right {
  from {
    transform: translate3d(-50%, 0, 0);
  }
  to {
    transform: translate3d(0, 0, 0);
  }
}

@media (max-width: 720px) {
  .mq-stage {
    padding-block: 28px 30px;
  }

  .mq-primary {
    padding: 12px 0;
    margin-top: -12px;
  }
}

@media (prefers-reduced-motion: reduce) {
  .mq-band {
    transform: none !important;
    margin: 0;
  }
  .mq-primary {
    margin-top: 8px;
  }
  .mq-track {
    animation: none !important;
    display: flex;
    flex-wrap: wrap;
    justify-content: center;
    gap: 8px 20px;
    font-size: 0.96rem;
  }
  .mq-primary span::after,
  .mq-secondary span::after {
    content: none;
  }
}
</style>
