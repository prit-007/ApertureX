# Store screenshots

Capture real device screenshots here as `1.png`, `2.png`, ... (portrait,
1080x1920 or similar) before the fdroiddata submission. At least two
screenshots are expected by the F-Droid listing guidelines.

## Automated capture

With an Android device connected to `adb`:

```sh
cd app && flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
cd .. && tool/ci/capture_store_screenshots.sh
```

The script launches ApertureX and pulls the current screen with
`adb exec-out screencap`. Use `--device <adb-serial>` when more than one
device is connected and `--out <dir>` to write somewhere else.

F-Droid expects plain `1.png`, `2.png`, ... — rename the captured files
before submitting.
