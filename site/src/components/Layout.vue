<template>
  <div class="layout">
    <header class="site-nav" :class="{ scrolled }">
      <div class="wrap nav-inner">
        <a href="#top" class="nav-brand" @click="scrollToTop">
          <img :src="appIcon" alt="ApertureX" width="26" height="26" />
          <span>ApertureX</span>
        </a>

        <nav class="nav-links" aria-label="Primary">
          <a href="#compare" :class="{ active: activeNav === 'compare' }">Compare</a>
          <a href="#screens" :class="{ active: activeNav === 'screens' }">Workflow</a>
          <a href="#pipeline" :class="{ active: activeNav === 'pipeline' }">Engine</a>
          <a href="#changelog" :class="{ active: activeNav === 'changelog' }">Releases</a>
        </nav>

        <div class="nav-actions">
          <a :href="universalApkUrl" class="nav-download" target="_blank" rel="noopener">
            Download {{ version }}
          </a>
          <button
            type="button"
            class="menu-toggle"
            aria-label="Toggle navigation menu"
            aria-controls="mobile-drawer"
            :aria-expanded="drawerOpen"
            @click="toggleDrawer"
          >
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true">
              <path v-if="!drawerOpen" d="M4 7h16M4 17h16" />
              <path v-else d="M6 6l12 12M18 6L6 18" />
            </svg>
          </button>
        </div>
      </div>
    </header>

    <nav
      id="mobile-drawer"
      class="mobile-drawer"
      :class="{ open: drawerOpen }"
      aria-label="Mobile navigation"
    >
      <a href="#compare" @click="closeDrawer">Compare</a>
      <a href="#why" @click="closeDrawer">Why ApertureX</a>
      <a href="#screens" @click="closeDrawer">Workflow</a>
      <a href="#features" @click="closeDrawer">Capabilities</a>
      <a href="#pipeline" @click="closeDrawer">Engine</a>
      <a href="#changelog" @click="closeDrawer">Releases</a>
      <a href="#developers" @click="closeDrawer">Credits</a>
      <a
        :href="universalApkUrl"
        class="btn btn-primary"
        target="_blank"
        rel="noopener"
        @click="closeDrawer"
      >
        Download {{ version }}
      </a>
    </nav>

    <div class="layout-main">
      <slot />
    </div>

    <footer class="site-footer">
      <div class="wrap footer-inner">
        <div class="footer-brand">
          <img :src="appIcon" alt="ApertureX" width="24" height="24" />
          <div>
            <strong>ApertureX</strong>
            <p>Built by Prit Vasani at Developer's Paradise. Free software under GPL-3.0.</p>
          </div>
        </div>

        <div class="footer-links">
          <a :href="repoUrl" target="_blank" rel="noopener">GitHub</a>
          <a :href="releasesUrl" target="_blank" rel="noopener">Releases</a>
          <a :href="`${repoUrl}/blob/main/docs/ROADMAP.md`" target="_blank" rel="noopener">Roadmap</a>
          <a :href="`${repoUrl}/blob/main/THIRD_PARTY.md`" target="_blank" rel="noopener">Licenses</a>
          <a :href="`${repoUrl}/blob/main/PRIVACY.md`" target="_blank" rel="noopener">Privacy</a>
          <a :href="`${repoUrl}/blob/main/CONTRIBUTING.md`" target="_blank" rel="noopener">Contribute</a>
        </div>
      </div>
    </footer>
  </div>
</template>

<script setup>
import { ref, onMounted, onUnmounted } from 'vue'
import appIcon from '../assets/app_icon_nav.webp'
import { APP_VERSION, REPO_URL, RELEASES_URL, UNIVERSAL_APK_URL } from '../config/release'

const scrolled = ref(false)
const drawerOpen = ref(false)
const activeNav = ref('')
const version = APP_VERSION
const repoUrl = REPO_URL
const releasesUrl = RELEASES_URL
const universalApkUrl = UNIVERSAL_APK_URL

function scrollToTop(e) {
  e.preventDefault()
  window.scrollTo({ top: 0, behavior: 'smooth' })
}

function toggleDrawer() {
  drawerOpen.value = !drawerOpen.value
}

function closeDrawer() {
  drawerOpen.value = false
}

onMounted(() => {
  const sections = ['compare', 'screens', 'pipeline', 'changelog']
  const sectionEls = sections.map((id) => document.getElementById(id)).filter(Boolean)
  let ticking = false

  const update = () => {
    ticking = false
    scrolled.value = window.scrollY > 12
    let current = ''
    for (let i = 0; i < sectionEls.length; i++) {
      if (sectionEls[i].getBoundingClientRect().top <= 160) {
        current = sectionEls[i].id
      }
    }
    activeNav.value = current
  }

  const onScroll = () => {
    if (ticking) return
    ticking = true
    requestAnimationFrame(update)
  }

  const onEsc = (e) => {
    if (e.key === 'Escape' && drawerOpen.value) closeDrawer()
  }

  window.addEventListener('scroll', onScroll, { passive: true })
  window.addEventListener('resize', onScroll, { passive: true })
  window.addEventListener('keydown', onEsc)
  update()

  onUnmounted(() => {
    window.removeEventListener('scroll', onScroll)
    window.removeEventListener('resize', onScroll)
    window.removeEventListener('keydown', onEsc)
  })
})
</script>

<style scoped>
.layout {
  min-height: 100vh;
  display: flex;
  flex-direction: column;
}

.layout-main {
  flex: 1;
}

.site-nav {
  position: sticky;
  top: 0;
  z-index: 90;
  height: 64px;
  display: flex;
  align-items: center;
  border-bottom: 1px solid transparent;
  background: rgba(17, 17, 16, 0.82);
  backdrop-filter: blur(12px);
  -webkit-backdrop-filter: blur(12px);
  transition: border-color var(--dur-fast) var(--ease), background-color var(--dur-fast) var(--ease);
}

.site-nav.scrolled {
  border-bottom-color: var(--rule);
  background: rgba(17, 17, 16, 0.94);
}

.nav-inner {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 24px;
}

.nav-brand {
  display: inline-flex;
  align-items: center;
  gap: 10px;
  font-family: var(--sans);
  font-weight: 600;
  font-size: 0.98rem;
  letter-spacing: -0.01em;
  color: var(--ink);
}

.nav-brand img {
  border-radius: 6px;
}

.nav-links {
  display: flex;
  align-items: center;
  gap: 28px;
  font-size: 0.9rem;
  color: var(--ink-muted);
}

.nav-links a {
  transition: color var(--dur-fast) var(--ease);
}

.nav-links a:hover,
.nav-links a.active {
  color: var(--ink);
}

.nav-actions {
  display: flex;
  align-items: center;
  gap: 12px;
}

.nav-download {
  font-size: 0.86rem;
  font-weight: 600;
  color: var(--brass-ink);
  background: var(--brass);
  padding: 8px 16px;
  border-radius: 5px;
  transition: background-color var(--dur-fast) var(--ease);
}

.nav-download:hover {
  background: #eab466;
}

.menu-toggle {
  display: none;
  width: 38px;
  height: 38px;
  align-items: center;
  justify-content: center;
  color: var(--ink);
  border: 1px solid var(--rule);
  border-radius: 5px;
}

.mobile-drawer {
  display: none;
}

@media (max-width: 780px) {
  .nav-links,
  .nav-download {
    display: none;
  }

  .menu-toggle {
    display: inline-flex;
  }

  .mobile-drawer {
    position: fixed;
    top: 64px;
    left: 0;
    right: 0;
    z-index: 85;
    display: flex;
    flex-direction: column;
    gap: 18px;
    padding: 24px var(--gutter) 32px;
    background: var(--bg);
    border-bottom: 1px solid var(--rule);
    transform: translateY(-120%);
    opacity: 0;
    pointer-events: none;
    transition: transform var(--dur) var(--ease), opacity var(--dur-fast) var(--ease);
  }

  .mobile-drawer.open {
    transform: translateY(0);
    opacity: 1;
    pointer-events: auto;
  }

  .mobile-drawer a:not(.btn) {
    font-size: 1.05rem;
    color: var(--ink);
    padding: 4px 0;
  }
}

.site-footer {
  border-top: 1px solid var(--rule);
  padding-block: 44px 52px;
}

.footer-inner {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 32px;
  flex-wrap: wrap;
}

.footer-brand {
  display: flex;
  align-items: flex-start;
  gap: 12px;
  max-width: 380px;
}

.footer-brand img {
  border-radius: 5px;
  margin-top: 2px;
}

.footer-brand strong {
  font-size: 0.95rem;
  font-weight: 600;
  color: var(--ink);
}

.footer-brand p {
  margin-top: 4px;
  font-size: 0.85rem;
  color: var(--ink-muted);
}

.footer-links {
  display: flex;
  flex-wrap: wrap;
  gap: 12px 24px;
  font-size: 0.88rem;
  color: var(--ink-muted);
}

.footer-links a:hover {
  color: var(--ink);
}
</style>
