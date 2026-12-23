<template>
  <div class="aperturex">
    <a href="#content" class="skip-link">Skip to content</a>

    <Layout>
      <template #default>
        <main id="content">
          <ApertureHero />
          <Marquee />
          <HeroSpecs />
          <HeroRoadway />
          <PitchSection />
          <CompareSection />
          <FeaturesGrid />
          <ScreensDemo />
          <PipelineSection />
          <DownloadSection />
          <ReleaseList />
          <DevelopersSection />
        </main>
      </template>
    </Layout>
  </div>
</template>

<script setup>
import { nextTick, onMounted, onUnmounted } from 'vue'
import Layout from './components/Layout.vue'
import ApertureHero from './components/ApertureHero.vue'
import Marquee from './components/Marquee.vue'
import HeroSpecs from './components/HeroSpecs.vue'
import HeroRoadway from './components/HeroRoadway.vue'
import PitchSection from './components/PitchSection.vue'
import CompareSection from './components/CompareSection.vue'
import FeaturesGrid from './components/FeaturesGrid.vue'
import ScreensDemo from './components/ScreensDemo.vue'
import PipelineSection from './components/PipelineSection.vue'
import DownloadSection from './components/DownloadSection.vue'
import ReleaseList from './components/ReleaseList.vue'
import DevelopersSection from './components/DevelopersSection.vue'

let revealObserver = null

function splitHeadingWords() {
  document.querySelectorAll('.section-head h2, .download-box h2').forEach((heading) => {
    if (heading.dataset.split === 'true') return
    const text = heading.textContent.trim()
    if (!text) return

    heading.dataset.split = 'true'
    heading.setAttribute('aria-label', text)
    heading.textContent = ''

    const words = text.split(/\s+/)
    words.forEach((word, index) => {
      const wrap = document.createElement('span')
      wrap.className = 'w'
      wrap.setAttribute('aria-hidden', 'true')

      const inner = document.createElement('span')
      inner.style.setProperty('--k', index)
      inner.textContent = word
      wrap.appendChild(inner)

      heading.appendChild(wrap)
      if (index < words.length - 1) {
        heading.appendChild(document.createTextNode(' '))
      }
    })
  })
}

onMounted(async () => {
  await nextTick()

  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (reduceMotion) return

  splitHeadingWords()

  const revealTargets = document.querySelectorAll(
    '.section-head, .bento-card, .flow-step, .trust-card, .download-box, .hero-spec-card, .pitch-card, .interactive-demo, .caption-box'
  )

  if (!('IntersectionObserver' in window)) {
    revealTargets.forEach((el) => el.classList.add('is-visible'))
    return
  }

  revealObserver = new IntersectionObserver(
    (entries) => {
      for (let i = 0; i < entries.length; i++) {
        if (entries[i].isIntersecting) {
          entries[i].target.classList.add('is-visible')
          revealObserver.unobserve(entries[i].target)
        }
      }
    },
    { rootMargin: '0px 0px -30px 0px', threshold: 0.05 }
  )

  revealTargets.forEach((el, index) => {
    el.classList.add('reveal')
    el.style.transitionDelay = Math.min((index % 5) * 35, 140) + 'ms'
    revealObserver.observe(el)
  })
})

onUnmounted(() => {
  if (revealObserver) {
    revealObserver.disconnect()
    revealObserver = null
  }
})
</script>

<style scoped>
.aperturex {
  min-height: 100vh;
  display: flex;
  flex-direction: column;
}
.skip-link {
  position: fixed;
  top: 10px;
  left: 50%;
  transform: translate(-50%, -160%);
  z-index: 200;
  background: var(--cyan);
  color: #040810;
  font-family: var(--display);
  font-weight: 800;
  padding: 10px 18px;
  border-radius: 100px;
  transition: transform 0.2s ease;
}
.skip-link:focus {
  transform: translate(-50%, 0);
}
</style>
