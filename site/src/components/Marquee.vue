<template>
  <div class="mq-wrap" aria-hidden="true">
    <div class="mq" ref="mqRef">
      <div class="mq-track">
        <span v-for="(item, idx) in doubledItems" :key="idx">{{ item }}</span>
      </div>
    </div>
  </div>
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

const doubledItems = [...items, ...items]

const mqRef = ref(null)
let raf = null
let lastY = 0
let vel = 0
let skew = 0
let active = true
let observer = null

function tick() {
  raf = null
  if (!active || !mqRef.value) return
  const dy = window.scrollY - lastY
  lastY = window.scrollY
  vel += (dy - vel) * 0.14
  skew += (Math.max(-5, Math.min(5, vel * 0.16)) - skew) * 0.16
  mqRef.value.style.transform = `rotate(-1.1deg) skewX(${skew.toFixed(2)}deg)`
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
  if (mqRef.value && 'IntersectionObserver' in window) {
    observer = new IntersectionObserver((entries) => {
      active = entries[0].isIntersecting
    })
    observer.observe(mqRef.value)
  }
})

onUnmounted(() => {
  window.removeEventListener('scroll', onScroll)
  if (raf) cancelAnimationFrame(raf)
  observer?.disconnect()
})
</script>

<style scoped>
.mq-wrap {
  overflow: hidden;
  padding-block: 14px;
  background: var(--bg);
}

.mq {
  background: var(--brass);
  color: var(--brass-ink);
  overflow: hidden;
  white-space: nowrap;
  padding: 13px 0;
  transform: rotate(-1.1deg);
  margin: 0 -24px;
  position: relative;
  z-index: 6;
  will-change: transform;
}

.mq-track {
  display: inline-flex;
  align-items: center;
  gap: 36px;
  animation: mq-scroll 34s linear infinite;
  font-family: var(--serif);
  font-style: italic;
  font-size: 1.38rem;
  font-weight: 500;
  letter-spacing: -0.01em;
}

.mq:hover .mq-track {
  animation-play-state: paused;
}

.mq span::after {
  content: '\2726';
  margin-left: 36px;
  font-style: normal;
  font-size: 0.9rem;
  opacity: 0.55;
}

@keyframes mq-scroll {
  to {
    transform: translateX(-50%);
  }
}

@media (prefers-reduced-motion: reduce) {
  .mq {
    transform: none;
    margin: 0;
  }
  .mq-track {
    animation: none;
    display: flex;
    flex-wrap: wrap;
    justify-content: center;
    gap: 10px 24px;
    font-size: 1.05rem;
  }
  .mq span::after {
    content: none;
  }
}
</style>
