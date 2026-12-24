<template>
  <section id="pipeline" class="section-block">
    <div class="wrap">
      <div class="section-header">
        <h2>Built like a native darkroom engine.</h2>
        <p>
          Decoded images stay resident in Rust memory while edits mutate a tiny recipe
          in Dart. Preview grading and full-resolution export share the exact same math.
        </p>
      </div>

      <ol class="pipeline-list">
        <li v-for="(step, i) in steps" :key="step.title" class="pipeline-step">
          <span class="step-index">{{ i + 1 }}</span>
          <h3>{{ step.title }}</h3>
          <p>{{ step.desc }}</p>
        </li>
      </ol>
    </div>
  </section>
</template>

<script setup>
const steps = [
  {
    title: 'Decode',
    desc: 'EXIF-oriented JPEG, HEIC, AVIF, JPEG XL, and RAW decoding straight into Rust memory with a disk-backed cache.',
  },
  {
    title: 'Translate',
    desc: 'Read and write Adobe XMP sidecars, .lrtemplate presets, .dcp camera profiles, .cube LUTs, and Look QR cards.',
  },
  {
    title: 'Preview',
    desc: 'Bake a 17³ LUT while dragging and settle to 65³ on release, rendered smoothly on GPU with live split compare.',
  },
  {
    title: 'Refine',
    desc: 'Run Depth Anything V2 bokeh, guided edge refinement, and multi-core Rayon/SIMD spatial filters offline.',
  },
  {
    title: 'Organize',
    desc: 'Manage ratings, stacks, duplicate detection, smart collections, and offline GeoNames places in local SQLite.',
  },
  {
    title: 'Export',
    desc: 'Stream full-resolution JPEG, PNG, WebP, TIFF, or DNG with optional on-device C2PA Content Credentials.',
  },
]
</script>

<style scoped>
.pipeline-list {
  list-style: none;
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 0;
  border-top: 1px solid var(--rule);
  border-left: 1px solid var(--rule);
}

.pipeline-step {
  padding: 28px 24px 32px;
  border-right: 1px solid var(--rule);
  border-bottom: 1px solid var(--rule);
  background: transparent;
}

.step-index {
  display: inline-block;
  font-size: 0.82rem;
  font-weight: 600;
  color: var(--brass);
  margin-bottom: 14px;
}

.pipeline-step h3 {
  font-size: 1.28rem;
  color: var(--ink);
}

.pipeline-step p {
  margin-top: 8px;
  font-size: 0.92rem;
  line-height: 1.6;
  color: var(--ink-muted);
}

@media (max-width: 900px) {
  .pipeline-list {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}

@media (max-width: 560px) {
  .pipeline-list {
    grid-template-columns: 1fr;
  }
}
</style>
