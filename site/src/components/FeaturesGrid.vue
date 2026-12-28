<template>
  <section class="section-block" id="features">
    <div class="wrap">
      <div class="section-header">
        <h2>Quiet craft, built for real editing.</h2>
        <p>
          Rather than burying controls behind cloud upsells, every tool runs directly on
          your hardware and writes to the same non-destructive recipe.
        </p>
      </div>

      <!-- Photographic plate showcase -->
      <div class="plate-grid">
        <figure class="plate-item">
          <div class="plate-img-wrap">
            <img
              :src="maskImg"
              alt="Portrait showing shallow optical depth of field and subject masking"
              decoding="async"
            />
          </div>
          <figcaption>
            <h3>Creamy optical lens blur</h3>
            <p>
              Depth Anything V2 estimates subject distance on-device, paired with guided
              edge refinement, 7 aperture blade shapes, and a brush to paint focus by hand.
            </p>
          </figcaption>
        </figure>

        <figure class="plate-item">
          <div class="plate-img-wrap">
            <img
              :src="editorImg"
              alt="Highland mountain ridge showing fine tone curve and highlight recovery"
              decoding="async"
            />
          </div>
          <figcaption>
            <h3>Precision grading without lag</h3>
            <p>
              Scrub tone curves, 3-way color wheels, and OkLCh HSL sliders smoothly with
              a 17&sup3; live preview LUT that settles to 65&sup3; the moment you lift your finger.
            </p>
          </figcaption>
        </figure>

        <figure class="plate-item">
          <div class="plate-img-wrap">
            <img
              :src="exportImg"
              alt="Photograph prepared for export with embedded C2PA provenance"
              decoding="async"
            />
          </div>
          <figcaption>
            <h3>Open formats and provenance</h3>
            <p>
              Import Adobe XMP, .lrtemplate, .dcp, and .cube LUTs. Share grades as scannable
              Look QR cards and sign exports with on-device C2PA Content Credentials.
            </p>
          </figcaption>
        </figure>
      </div>

      <!-- Clean typographic feature ledger (no rounded card grid!) -->
      <dl class="capability-ledger">
        <div v-for="cap in capabilities" :key="cap.title" class="ledger-row">
          <dt>{{ cap.title }}</dt>
          <dd>{{ cap.desc }}</dd>
        </div>
      </dl>
    </div>
  </section>
</template>

<script setup>
import maskImg from '../assets/stock/mask.webp'
import editorImg from '../assets/stock/editor.webp'
import exportImg from '../assets/stock/export.webp'

const capabilities = [
  {
    title: 'Modular Plugin & Control Studio',
    desc: 'Bring custom math formulas or any ONNX AI model with declarative Rust pipelines—even AI image expansion—and inject sliders straight into the editor.',
  },
  {
    title: 'Customizable workspace',
    desc: 'Strip the editor down to 6 essential sliders or pin any built-in or plugin control per workflow.',
  },
  {
    title: 'Dual editing shells',
    desc: 'Switch between a Lightroom-style inspector and a Snapseed-style gesture canvas over one shared recipe.',
  },
  {
    title: 'Multi-core Rust + SIMD',
    desc: 'Sharpen, clarity, dehaze, denoise, and halation run in parallel across CPU cores with NEON and SSE intrinsics.',
  },
  {
    title: 'Broadcast scopes',
    desc: 'Inspect exposure and skin tones with a swipeable histogram, luma waveform, RGB parade, and vectorscope.',
  },
  {
    title: 'Mask algebra and Ruby Peeks',
    desc: 'Combine brush, linear, radial, color-range, luminance, depth, sky, and subject masks with instant overlay peeking.',
  },
  {
    title: 'Stylus and desktop ready',
    desc: 'Pressure-sensitive brush flow with palm rejection, crisp 100% ROI tile zoom, keyboard shortcuts, and foldable support.',
  },
  {
    title: 'HDR, panorama, and print',
    desc: 'Merge bracketed exposures with deghosting, stitch panoramas, match offline GeoNames places, and lay out PDF contact sheets.',
  },
]
</script>

<style scoped>
.plate-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: clamp(20px, 3vw, 32px);
}

.plate-item {
  margin: 0;
  display: flex;
  flex-direction: column;
  gap: 16px;
}

.plate-img-wrap {
  aspect-ratio: 4 / 5;
  overflow: hidden;
  border-radius: 4px;
  background: var(--surface);
}

.plate-img-wrap img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  object-position: center top;
  transition: transform 600ms var(--ease);
}

.plate-item:hover .plate-img-wrap img {
  transform: scale(1.025);
}

.plate-item h3 {
  font-size: 1.32rem;
  color: var(--ink);
}

.plate-item p {
  margin-top: 8px;
  font-size: 0.94rem;
  line-height: 1.62;
  color: var(--ink-muted);
}

.capability-ledger {
  margin-top: clamp(48px, 6vw, 76px);
  border-top: 1px solid var(--rule);
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  column-gap: clamp(32px, 5vw, 72px);
}

.ledger-row {
  padding-block: 22px;
  border-bottom: 1px solid var(--rule);
}

.ledger-row dt {
  font-family: var(--serif);
  font-size: 1.2rem;
  font-weight: 500;
  color: var(--ink);
}

.ledger-row dd {
  margin-top: 6px;
  font-size: 0.92rem;
  line-height: 1.6;
  color: var(--ink-muted);
}

@media (max-width: 820px) {
  .plate-grid {
    grid-template-columns: 1fr;
  }

  .plate-img-wrap {
    aspect-ratio: 4 / 3;
  }

  .capability-ledger {
    grid-template-columns: 1fr;
  }
}
</style>
