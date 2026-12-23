<template>
  <div class="aperturex">
    <a href="#content" class="skip-link">Skip to content</a>

    <Layout>
      <main id="content">
        <ApertureHero />
        <Marquee />
        <CompareSection />
        <PitchSection />
        <ScreensDemo />
        <FeaturesGrid />
        <PipelineSection />
        <DownloadSection />
        <ReleaseList />
        <DevelopersSection />
      </main>
    </Layout>
  </div>
</template>

<script setup>
import Layout from './components/Layout.vue'
import ApertureHero from './components/ApertureHero.vue'
import Marquee from './components/Marquee.vue'
import CompareSection from './components/CompareSection.vue'
import PitchSection from './components/PitchSection.vue'
import ScreensDemo from './components/ScreensDemo.vue'
import FeaturesGrid from './components/FeaturesGrid.vue'
import PipelineSection from './components/PipelineSection.vue'
import DownloadSection from './components/DownloadSection.vue'
import ReleaseList from './components/ReleaseList.vue'
import DevelopersSection from './components/DevelopersSection.vue'
</script>

<style scoped>
.aperturex {
  min-height: 100vh;
  display: flex;
  flex-direction: column;
}
</style>
