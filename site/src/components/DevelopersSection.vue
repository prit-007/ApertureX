<template>
  <section id="developers" class="section-block">
    <div class="wrap credits-grid">
      <div class="credits-lead">
        <h2>Made by people who want to own their tools.</h2>
      </div>

      <div class="credits-body">
        <p>
          ApertureX is designed and maintained by <strong>Prit Vasani</strong> at
          <strong>Developer's Paradise</strong>, an independent open-source studio focused on
          extensible, private software that runs on hardware you already own—including a
          declarative plugin &amp; math-formula architecture anyone can extend without recompiling.
        </p>
        <p>
          It stands on years of open-source work: Rust, Flutter, Dart, rawler, jpeg-encoder,
          zune-jpeg, Drift, SQLite, Depth Anything V2, YuNet, U&sup2;-NetP, and ONNX Runtime Mobile.
          Full license details live in
          <a
            href="https://github.com/prit-007/ApertureX/blob/main/THIRD_PARTY.md"
            class="text-link"
            target="_blank"
            rel="noopener"
          >THIRD_PARTY.md</a>.
        </p>
      </div>
    </div>
  </section>
</template>

<style scoped>
.credits-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1.05fr);
  gap: clamp(28px, 6vw, 84px);
  align-items: start;
}

.credits-lead h2 {
  max-width: 14ch;
}

.credits-body {
  display: grid;
  gap: 16px;
  font-size: 1rem;
  line-height: 1.7;
  color: var(--ink-muted);
  max-width: 56ch;
}

.credits-body strong {
  color: var(--ink);
  font-weight: 600;
}

@media (max-width: 820px) {
  .credits-grid {
    grid-template-columns: 1fr;
  }

  .credits-lead h2 {
    max-width: none;
  }
}
</style>
