<template>
  <section id="changelog">
    <div class="wrap">
      <div class="section-head center">
        <span class="hud-tag">CONTINUOUS EVOLUTION</span>
        <h2>Verified Release History</h2>
        <p>
          All release artifacts are generated transparently via GitHub Actions
          with cryptographically verified checksums.
        </p>
      </div>

      <div id="releasesContainer">
        <div v-if="loading" class="releases-loading">
          <div class="spinner" aria-hidden="true"></div>
          <p style="text-align:center; font-size:0.85rem; color:var(--text-muted);">
            Fetching verified release notes from GitHub&hellip;
          </p>
        </div>
        <div v-else-if="error" class="release-error">
          <p style="text-align:center; color:var(--text-muted); margin-bottom:14px;">
            Showing {{ fallbackReleases.length }} verified release summary while GitHub API is unreachable.
          </p>
          <div v-for="(rel, i) in fallbackReleases" :key="rel.tag_name" class="cl-entry">
            <details :open="i === 0">
              <summary class="cl-toggle">
                <span>{{ rel.tag_name }} &mdash; {{ rel.date }}</span>
                <span class="arrow" aria-hidden="true">&#9662;</span>
              </summary>
              <div class="cl-body">
                <ul class="cl-items cl-added">
                  <li v-for="(item, idx) in rel.items" :key="idx">{{ item }}</li>
                </ul>
              </div>
            </details>
          </div>
          <button type="button" class="btn btn-ghost" style="margin-top:12px;" @click="fetchReleases">
            Retry Live Feed
          </button>
        </div>
        <div v-else>
          <div v-for="(rel, i) in parsedReleases" :key="rel.tag_name" class="cl-entry">
            <details :open="i === 0">
              <summary class="cl-toggle">
                <span>{{ rel.tag_name }} &mdash; {{ rel.dateLabel }}</span>
                <span class="arrow" aria-hidden="true">&#9662;</span>
              </summary>
              <div class="cl-body">
                <template v-if="rel.groups.added.length">
                  <div class="cl-group-label">Added</div>
                  <ul class="cl-items cl-added">
                    <li v-for="(item, idx) in rel.groups.added" :key="`a-${idx}`" v-html="item"></li>
                  </ul>
                </template>
                <template v-if="rel.groups.changed.length">
                  <div class="cl-group-label">Changed</div>
                  <ul class="cl-items cl-changed">
                    <li v-for="(item, idx) in rel.groups.changed" :key="`c-${idx}`" v-html="item"></li>
                  </ul>
                </template>
                <template v-if="rel.groups.fixed.length">
                  <div class="cl-group-label">Fixed</div>
                  <ul class="cl-items cl-fixed">
                    <li v-for="(item, idx) in rel.groups.fixed" :key="`f-${idx}`" v-html="item"></li>
                  </ul>
                </template>
              </div>
            </details>
          </div>
        </div>
      </div>
    </div>
  </section>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue'
import { APP_VERSION } from '../config/release'

const REPO = 'prit-007/ApertureX'
const API_URL = `https://api.github.com/repos/${REPO}/releases?per_page=6`
const CACHE_KEY = 'aperturex_releases_v2'
const CACHE_TTL_MS = 10 * 60 * 1000

const releases = ref([])
const loading = ref(true)
const error = ref(null)

const fallbackReleases = [
  {
    tag_name: APP_VERSION,
    date: 'Dec 23, 2026',
    items: [
      'AI Depth Anything V2 inversion with creamy optical bokeh & Draw Blur Layer.',
      'Faster scrubbing: 17³ scrub LUT settling to 65³, parallel base+LUT rebuilds, and multi-core Rayon/SIMD spatial kernels.',
      'Fixed editor aspect ratio, Ruby Peeks toggle, detailed ROI zoom, and redesigned Lightroom bottom sheet (0.28 / 0.42 / 0.72).',
      'Added selection haptics, modified indicator dots, richer numeric value sheet, and single-undo Focus Ring drags.',
    ],
  },
]

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (char) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  }[char]))
}

function inlineMarkdown(text) {
  return escapeHtml(text)
    .replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>')
    .replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>')
    .replace(/`([^`]+)`/g, '<code>$1</code>')
}

function parseReleaseBody(body) {
  const groups = { added: [], changed: [], fixed: [] }
  let sec = 'added'
  let cur = ''

  const flush = () => {
    if (!cur) return
    if (groups[sec]) groups[sec].push(inlineMarkdown(cur))
    cur = ''
  }

  String(body || '').split('\n').forEach((line) => {
    const t = line.trim()
    if (!t) {
      flush()
      return
    }
    if (t.startsWith('### ')) {
      flush()
      const h = t.slice(4).toLowerCase()
      if (h.includes('fixed')) sec = 'fixed'
      else if (h.includes('changed')) sec = 'changed'
      else sec = 'added'
      return
    }
    if (t.startsWith('## ') || t.startsWith('#')) {
      flush()
      return
    }
    if (t.startsWith('- ') || t.startsWith('* ')) {
      flush()
      cur = t.slice(2)
      return
    }
    if (cur) cur += ' ' + t
  })
  flush()
  return groups
}

function formatDate(iso) {
  if (!iso) return ''
  return new Date(iso).toLocaleDateString('en-US', { year: 'numeric', month: 'short', day: 'numeric' })
}

const parsedReleases = computed(() =>
  releases.value.map((rel) => ({
    tag_name: rel.tag_name,
    dateLabel: formatDate(rel.published_at),
    groups: parseReleaseBody(rel.body),
  }))
)

function readCache() {
  try {
    const cached = JSON.parse(sessionStorage.getItem(CACHE_KEY))
    if (cached && Array.isArray(cached.releases) && Date.now() - cached.savedAt < CACHE_TTL_MS) {
      return cached.releases
    }
  } catch {
    // sessionStorage unavailable
  }
  return null
}

function writeCache(rels) {
  try {
    sessionStorage.setItem(CACHE_KEY, JSON.stringify({ savedAt: Date.now(), releases: rels }))
  } catch {
    // ignore storage quota errors
  }
}

async function fetchReleases() {
  loading.value = true
  error.value = null
  const cached = readCache()
  if (cached && cached.length) {
    releases.value = cached
    loading.value = false
    return
  }
  try {
    const resp = await fetch(API_URL, { headers: { Accept: 'application/vnd.github.v3+json' } })
    if (!resp.ok) throw new Error('API error ' + resp.status)
    const data = await resp.json()
    if (!Array.isArray(data) || !data.length) throw new Error('No releases')
    releases.value = data
    writeCache(data)
  } catch (err) {
    error.value = err
  } finally {
    loading.value = false
  }
}

onMounted(() => {
  fetchReleases()
})
</script>

<style scoped>
#releasesContainer {
  max-width: 860px;
  margin: 0 auto;
}
.cl-entry {
  background: var(--bg-1);
  border: 1px solid var(--border);
  border-radius: var(--radius-m);
  margin-bottom: 16px;
  overflow: hidden;
  text-align: left;
}
.cl-toggle {
  padding: 18px 24px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  font-family: var(--display);
  font-weight: 700;
  font-size: 1.05rem;
  cursor: pointer;
  background: rgba(255, 255, 255, 0.02);
  list-style: none;
}
.cl-toggle::-webkit-details-marker {
  display: none;
}
.cl-toggle:hover {
  background: rgba(255, 255, 255, 0.05);
}
.cl-body {
  padding: 18px 24px 24px;
  border-top: 1px solid var(--border-soft);
}
.cl-group-label {
  font-family: var(--mono);
  font-size: 0.72rem;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--cyan);
  margin: 12px 0 8px;
}
.cl-group-label:first-child {
  margin-top: 0;
}
.cl-items li {
  position: relative;
  padding-left: 20px;
  margin-bottom: 8px;
  font-size: 0.9rem;
  color: var(--text-muted);
  line-height: 1.55;
}
.cl-items li::before {
  content: '•';
  position: absolute;
  left: 4px;
  color: var(--cyan);
  font-weight: 800;
}
.cl-fixed li::before {
  color: var(--emerald);
}
.cl-changed li::before {
  color: var(--amber);
}
.cl-items :deep(strong) {
  color: var(--text);
}
.cl-items :deep(code) {
  font-family: var(--mono);
  font-size: 0.88em;
  color: var(--cyan);
  background: rgba(0, 229, 255, 0.08);
  padding: 1px 4px;
  border-radius: 4px;
}
.cl-items :deep(a) {
  color: var(--cyan);
  text-decoration: underline;
}
.spinner {
  width: 24px;
  height: 24px;
  border: 3px solid rgba(0, 229, 255, 0.2);
  border-top-color: var(--cyan);
  border-radius: 50%;
  animation: spin 0.8s linear infinite;
  margin: 20px auto;
}
@keyframes spin {
  to { transform: rotate(360deg); }
}
.releases-loading {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  padding: 40px 0;
}
.release-error {
  padding: 20px 0;
  text-align: center;
}
</style>
