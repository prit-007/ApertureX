# ApertureX Privacy Policy

**Effective date:** 2026-11-29
**Applies to:** ApertureX for Android, iOS, Windows, macOS and Linux
(`com.devparadise.aperturex`)

## The short version

ApertureX does not collect, upload, sell, rent or share your personal data.
There are no accounts, no analytics SDK, no crash reporting service, no
advertising and no AI model training on your photos. Every edit, export, log
and cache stays on your device.

## What we collect

**Nothing.** ApertureX has no server component. The developers of ApertureX
cannot see your photos, your edits, your metadata, your file names or your
usage, because none of that ever leaves your device.

## What stays on your device

| Data | Where it lives | When it is deleted |
|------|----------------|--------------------|
| Photos you open | A read-only reference to the file you chose | Never copied, never modified in place |
| Edit recipes (non-destructive) | App-private storage, per photo | When you remove the photo or clear app data |
| Exported images | The folder or location you chose | Never touched by ApertureX |
| Presets, LUTs and looks you import | App-private storage | When you clear them in the app |
| Activity and diagnostic logs | App-private storage | Rotated automatically, cleared by the "Clear" action in the Logs screen |
| Cached thumbnails and proxies | App-private cache | Evicted automatically by the OS |
| Background export queue | App-private storage (`background_exports/queue.json`) | Source files are deleted as each export finishes |

ApertureX is **non-destructive**: it never overwrites your original photo.
Your originals are only read.

## Optional network access

ApertureX ships with network access **disabled by default in spirit**: nothing
in the editing workflow needs a connection. The following features are opt-in
and user-initiated, and each one is the only thing that can trigger a request:

1. **Update check** — requests the latest release metadata from the
   GitHub Releases API (`api.github.com`) to tell you whether a newer version
   exists. It is only ever called when you tap *Check for update* in
   *Settings → About*. It sends no information about you or your device beyond
   the standard request headers any web client sends.
2. **Community preset sync** — downloads a public `presets.json` list from
   GitHub to show shared looks. It is only called when you tap the sync
   action in the Looks & Presets panel. It sends no information about you.
3. **AI plugin downloads** — downloads optional open-source neural network
   weights (ONNX) from their upstream publishers (GitHub releases,
   Hugging Face) when you explicitly ask for a plugin. The download URL is
   shown before it starts. You can also point the app at your own model file.

**No request is made for the purpose of analytics, profiling, advertising or
crash reporting.** There is no such code in the app: the dependency guard in
`app/test/core/offline_guard_test.dart` fails the build if a networking,
analytics or telemetry package is added to the dependency graph.

Because ApertureX is open source, you can verify all of this yourself — the
source is at <https://github.com/prit-007/ApertureX>.

## Android permissions

| Permission | Why it is requested |
|------------|--------------------|
| `INTERNET` | The optional network features listed above (update check, preset sync, plugin downloads). Nothing else. |
| `ACCESS_NETWORK_STATE` | Distinguishes "offline" from "server unreachable" so the app can say so honestly instead of showing a false error. |
| `POST_NOTIFICATIONS` | Shows the progress notification for a background export (Android 13+). |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC` | Keeps a long export running while the app is in the background. |
| `WAKE_LOCK` | Keeps the CPU awake so a background export finishes with the screen off. |
| `READ_MEDIA_IMAGES`, `READ_MEDIA_VISUAL_USER_SELECTED` | Lets the gallery list the photos you have chosen to expose to it (Android 13+). |
| `READ_EXTERNAL_STORAGE` | Same, on Android 10–12. Limited to API 32 and below. |
| `WRITE_EXTERNAL_STORAGE` | Saves an export to the shared photo collection on Android 9 and below. Limited to API 29 and below. |

ApertureX does **not** request `MANAGE_EXTERNAL_STORAGE` (all-files access),
`ACCESS_FINE_LOCATION`, `READ_CONTACTS`, `READ_SMS`, `CAMERA` or
`RECORD_AUDIO`. Photo access goes through the system photo picker or file
picker wherever the platform offers one, where you choose exactly which file
to open.

## Children

ApertureX is not directed at children under 13 and collects no data from
anyone, including children.

## Your rights

Since ApertureX collects no personal data and has no accounts, there is
nothing for us to hold, export, correct or delete on your behalf. To remove
everything the app stores on your device, use **Settings → Clear app data**
in your operating system's app settings, or delete the app.

## Third-party components

ApertureX bundles or links to third-party open-source components, each under
its own licence. See [`THIRD_PARTY.md`](THIRD_PARTY.md) for the full list.
Some of these components (for example the ONNX Runtime used for on-device AI)
run locally and never transmit your data.

## Changes to this policy

If this policy changes, the updated version will be committed to the project
repository with the change visible in the commit history, and the effective
date above will be updated.

## Contact

Questions about privacy can be raised as an issue on the project's issue
tracker: <https://github.com/prit-007/ApertureX/issues>

ApertureX is free software licensed under the GNU General Public License
version 3 or later. It is developed by **Developer's Paradise**.
