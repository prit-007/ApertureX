<template>
  <section class="section-block" id="why">
    <div class="wrap why-grid">
      <div class="why-lead">
        <h2>Your Darkroom. Your Math. Your AI.</h2>
      </div>

      <div class="why-body">
        <p>
          Most mobile editors lock you into a monthly subscription, a fixed set of sliders,
          and a black-box cloud pipeline. You wait years for a new effect, and your edits
          disappear the day you stop paying.
        </p>
        <p>
          ApertureX flips the model: GPL-3.0, 100% offline, and modular down to the math.
          Build your own tone formulas or plug in any ONNX AI model through the built-in
          Plugin &amp; Control Studio—your sliders inject straight into both Lightroom and
          Snapseed shells and run identically in Rust preview and export.
        </p>

        <dl class="fact-row">
          <div>
            <dt>License</dt>
            <dd>GPL-3.0</dd>
          </div>
          <div>
            <dt>Cloud accounts</dt>
            <dd>None</dd>
          </div>
          <div>
            <dt>Film presets</dt>
            <dd>55+</dd>
          </div>
          <div>
            <dt>UI languages</dt>
            <dd>6</dd>
          </div>
        </dl>
      </div>
    </div>
  </section>
</template>

<style scoped>
.why-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1.05fr);
  gap: clamp(32px, 6vw, 84px);
  align-items: start;
}

.why-lead h2 {
  max-width: 15ch;
}

.why-body {
  display: grid;
  gap: 18px;
  font-size: 1.03rem;
  line-height: 1.7;
  color: var(--ink-muted);
  max-width: 56ch;
}

.fact-row {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 20px;
  margin-top: 16px;
  padding-top: 24px;
  border-top: 1px solid var(--rule);
}

.fact-row dt {
  font-size: 0.8rem;
  color: var(--ink-faint);
}

.fact-row dd {
  margin-top: 4px;
  font-family: var(--serif);
  font-size: 1.65rem;
  font-weight: 500;
  color: var(--ink);
}

@media (max-width: 820px) {
  .why-grid {
    grid-template-columns: 1fr;
  }

  .why-lead h2 {
    max-width: none;
  }

  .fact-row {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
}
</style>
