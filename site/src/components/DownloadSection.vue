<template>
  <section id="download" class="section-block">
    <div class="wrap">
      <div class="download-head">
        <div>
          <h2>Get ApertureX {{ version }}</h2>
          <p class="lede">
            Signed universal APK for Android 8.0+, plus per-ABI packages, desktop bundles,
            and full source code. Verified via GitHub Actions.
          </p>
        </div>

        <div class="download-primary-actions">
          <a :href="universalApkUrl" class="btn btn-primary" target="_blank" rel="noopener">
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" aria-hidden="true">
              <path d="M12 4v12m0 0-4.5-4.5M12 16l4.5-4.5M5 20h14" />
            </svg>
            <span>Download Universal APK</span>
          </a>
          <a :href="releasesUrl" class="text-link" target="_blank" rel="noopener">
            All release assets
          </a>
        </div>
      </div>

      <table class="download-table" aria-label="ApertureX builds by platform">
        <thead>
          <tr>
            <th scope="col">Platform</th>
            <th scope="col">Package</th>
            <th scope="col">Notes</th>
            <th scope="col"><span class="sr-only">Download link</span></th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="item in builds" :key="item.file">
            <td class="col-platform">{{ item.platform }}</td>
            <td class="col-file">{{ item.file }}</td>
            <td class="col-note">{{ item.note }}</td>
            <td class="col-link">
              <a :href="item.href" class="text-link" target="_blank" rel="noopener">
                Download
              </a>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>

<script setup>
import {
  APP_VERSION,
  ARM64_APK_URL,
  ARMV7_APK_URL,
  LATEST_RELEASE_URL,
  RELEASES_URL,
  SOURCE_TARBALL_URL,
  UNIVERSAL_APK_URL,
  X86_64_APK_URL,
} from '../config/release'

const version = APP_VERSION
const universalApkUrl = UNIVERSAL_APK_URL
const releasesUrl = RELEASES_URL

const builds = [
  {
    platform: 'Android Universal',
    file: 'app-release.apk',
    note: 'Recommended. Includes ARM64, ARMv7, and x86_64.',
    href: UNIVERSAL_APK_URL,
  },
  {
    platform: 'Android ARM64',
    file: 'app-arm64-v8a-release.apk',
    note: 'Smallest download for modern phones and tablets.',
    href: ARM64_APK_URL,
  },
  {
    platform: 'Android ARMv7',
    file: 'app-armeabi-v7a-release.apk',
    note: 'For older 32-bit Android hardware.',
    href: ARMV7_APK_URL,
  },
  {
    platform: 'Android x86_64',
    file: 'app-x86_64-release.apk',
    note: 'For Chromebooks and desktop emulators.',
    href: X86_64_APK_URL,
  },
  {
    platform: 'Windows x64',
    file: 'aperturex-windows-x64.zip',
    note: 'Windows 10/11 portable bundle with keyboard shortcuts.',
    href: LATEST_RELEASE_URL,
  },
  {
    platform: 'macOS Universal',
    file: 'aperturex-macos-universal.zip',
    note: 'Apple Silicon (M1–M4) and Intel Macs.',
    href: LATEST_RELEASE_URL,
  },
  {
    platform: 'Linux x86_64',
    file: 'aperturex-linux-x64.tar.gz',
    note: 'Self-contained GTK3 archive with Rust engine.',
    href: LATEST_RELEASE_URL,
  },
  {
    platform: 'iOS sideload',
    file: 'aperturex-ios-release.zip',
    note: 'Archive for AltStore or TrollStore sideloading.',
    href: LATEST_RELEASE_URL,
  },
  {
    platform: 'Source code',
    file: `${APP_VERSION}.tar.gz`,
    note: 'Complete GPL-3.0 source with reproducible scripts.',
    href: SOURCE_TARBALL_URL,
  },
]
</script>

<style scoped>
.download-head {
  display: flex;
  justify-content: space-between;
  align-items: flex-end;
  gap: 32px;
  flex-wrap: wrap;
  margin-bottom: 40px;
}

.download-head .lede {
  margin-top: 12px;
}

.download-primary-actions {
  display: flex;
  align-items: center;
  gap: 20px;
  flex-wrap: wrap;
}

.download-table {
  width: 100%;
  border-collapse: collapse;
  border-top: 1px solid var(--rule-strong);
  font-size: 0.94rem;
}

.download-table th {
  text-align: left;
  font-weight: 500;
  font-size: 0.8rem;
  color: var(--ink-faint);
  padding: 14px 12px 14px 0;
  border-bottom: 1px solid var(--rule);
}

.download-table td {
  padding: 16px 12px 16px 0;
  border-bottom: 1px solid var(--rule);
  vertical-align: middle;
}

.col-platform {
  font-weight: 600;
  color: var(--ink);
  white-space: nowrap;
}

.col-file {
  color: var(--ink-muted);
  font-size: 0.88rem;
}

.col-note {
  color: var(--ink-muted);
}

.col-link {
  text-align: right;
  padding-right: 0;
  white-space: nowrap;
}

.sr-only {
  position: absolute;
  width: 1px;
  height: 1px;
  overflow: hidden;
  clip: rect(0 0 0 0);
}

@media (max-width: 720px) {
  .download-table thead {
    display: none;
  }

  .download-table,
  .download-table tbody,
  .download-table tr,
  .download-table td {
    display: block;
    width: 100%;
  }

  .download-table tr {
    padding: 16px 0;
    border-bottom: 1px solid var(--rule);
  }

  .download-table td {
    border: none;
    padding: 2px 0;
  }

  .col-link {
    text-align: left;
    margin-top: 8px;
  }
}
</style>
