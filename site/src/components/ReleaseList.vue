<template>
  <section id="changelog" class="section-block">
    <div class="wrap">
      <div class="section-header">
        <h2>Release history</h2>
        <p>
          Notes are pulled directly from GitHub Releases so every build matches its
          published checksums and commit history.
        </p>
      </div>

      <div class="release-ledger">
        <div v-if="loading" class="release-status">Loading release notes from GitHub...</div>

        <template v-else-if="error">
          <p class="release-status">
            GitHub's API is unavailable right now. Showing the latest verified summary below.
          </p>
          <div v-for="(rel, i) in fallbackReleases" :key="rel.tag_name" class="cl-entry">
            <details :open="i === 0">
              <summary class="cl-toggle">
                <span class="cl-tag">{{ rel.tag_name }}</span>
                <span class="cl-date">{{ rel.date }}</span>
              </summary>
              <div class="cl-body">
                <ul class="cl-items">
                  <li v-for="(item, idx) in rel.items" :key="idx">{{ item }}</li>
                </ul>
              </div>
            </details>
          </div>
          <button type="button" class="btn btn-outline" style="margin-top:16px;" @click="fetchReleases">
            Retry live feed
          </button>
        </template>

        <template v-else>
          <div v-for="(rel, i) in parsedReleases" :key="rel.tag_name" class="cl-entry">
            <details :open="i === 0">
              <summary class="cl-toggle">
                <span class="cl-tag">{{ rel.tag_name }}</span>
                <span class="cl-date">{{ rel.dateLabel }}</span>
              </summary>
              <div class="cl-body">
                <template v-if="rel.groups.added.length">
                  <h4>Added</h4>
                  <ul class="cl-items">
                    <li v-for="(item, idx) in rel.groups.added" :key="`a-${idx}`" v-html="item"></li>
                  </ul>
                </template>
                <template v-if="rel.groups.changed.length">
                  <h4>Changed</h4>
                  <ul class="cl-items">
                    <li v-for="(item, idx) in rel.groups.changed" :key="`c-${idx}`" v-html="item"></li>
                  </ul>
                </template>
                <template v-if="rel.groups.fixed.length">
                  <h4>Fixed</h4>
                  <ul class="cl-items">
                    <li v-for="(item, idx) in rel.groups.fixed" :key="`f-${idx}`" v-html="item"></li>
                  </ul>
                </template>
              </div>
            </details>
          </div>
        </template>
      </div>
    </div>
  </section>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue'
import { APP_VERSION } from '../config/release'

const API_URL = 'https://api.github.com/repos/prit-007/ApertureX/releases?per_page=6'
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
      'Depth Anything V2 inversion with guided upsampling, creamy optical bokeh, and Draw Blur Layer.',
      'Faster scrubbing: 17³ live LUT settling to 65³, parallel base+LUT rebuilds, and multi-core Rayon/SIMD spatial kernels.',
      'Fixed editor aspect ratio, Ruby Peeks toggle, crisp ROI zoom, and redesigned Lightroom bottom sheet.',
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
    // ignore quota errors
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

onMounted(fetchReleases)
</script>

<style scoped>
.release-ledger {
  max-width: 820px;
  border-top: 1px solid var(--rule-strong);
}

.release-status {
  padding: 20px 0;
  color: var(--ink-muted);
  font-size: 0.94rem;
}

.cl-entry {
  border-bottom: 1px solid var(--rule);
}

.cl-toggle {
  padding: 20px 0;
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  cursor: pointer;
  list-style: none;
}

.cl-toggle::-webkit-details-marker {
  display: none;
}

.cl-tag {
  font-family: var(--serif);
  font-size: 1.35rem;
  font-weight: 500;
  color: var(--ink);
}

.cl-date {
  font-size: 0.86rem;
  color: var(--ink-muted);
}

.cl-toggle:hover .cl-tag {
  color: var(--brass);
}

.cl-body {
  padding: 0 0 24px;
}

.cl-body h4 {
  font-family: var(--sans);
  font-size: 0.82rem;
  font-weight: 600;
  color: var(--brass);
  margin: 14px 0 8px;
}

.cl-body h4:first-child {
  margin-top: 0;
}

.cl-items {
  display: grid;
  gap: 8px;
}

.cl-items li {
  position: relative;
  padding-left: 16px;
  font-size: 0.93rem;
  line-height: 1.6;
  color: var(--ink-muted);
}

.cl-items li::before {
  content: '';
  position: absolute;
  left: 0;
  top: 0.65em;
  width: 5px;
  height: 1px;
  background: var(--rule-strong);
}

.cl-items :deep(strong) {
  color: var(--ink);
  font-weight: 600;
}

.cl-items :deep(code) {
  font-family: var(--sans);
  font-size: 0.9em;
  color: var(--ink);
  background: var(--surface);
  padding: 1px 5px;
  border-radius: 3px;
}

.cl-items :deep(a) {
  color: var(--brass);
  border-bottom: 1px solid rgba(226, 164, 79, 0.35);
}
</style>
