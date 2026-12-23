<template>
  <div class="mq" aria-hidden="true">
    <div class="mq-track">
      <span v-for="(item, idx) in doubledItems" :key="idx">{{ item }}</span>
    </div>
  </div>
</template>

<script setup>
const items = [
  'Non-destructive',
  '100% on-device',
  'AI Creamy Bokeh',
  'Multi-core Rust',
  'Look QR',
  '200 MP tiles',
  '65³ GPU 3D LUT',
  'C2PA signed',
  'No accounts',
  'DNG export',
  'Ruby Peeks',
  '6 languages',
]

const doubledItems = [...items, ...items]
</script>

<style scoped>
.mq {
  background: linear-gradient(90deg, #00E5FF, #0099FF);
  color: #040810;
  overflow: hidden;
  white-space: nowrap;
  padding: 14px 0;
  transform: rotate(-1.2deg);
  margin: -14px -20px 0;
  position: relative;
  z-index: 7;
  will-change: transform;
}
.mq-track {
  display: inline-flex;
  gap: 44px;
  animation: mq 32s linear infinite;
  font: 800 1.32rem var(--mono);
}
.mq:hover .mq-track {
  animation-play-state: paused;
}
.mq span::after {
  content: '\2736';
  margin-left: 44px;
}
@keyframes mq {
  to {
    transform: translateX(-50%);
  }
}
@media (prefers-reduced-motion: reduce) {
  .mq-track {
    animation: none;
    display: flex;
    flex-wrap: wrap;
    gap: 12px 24px;
    justify-content: center;
    font-size: 1rem;
  }
  .mq span::after {
    content: none;
  }
}
</style>
