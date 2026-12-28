# Experimental Android reader

This prototype runs the Linux x86-64 Assemblium 0.10.1 engine under QEMU user mode on arm64 Android. The Android activity displays Markdown as selectable text and up to 100 links. Tap A to opt into Android WebView for interactive sites. W switches back. No VNC, desktop session or local server is required.

## Scope and limitations

- The reader starts a process per navigation. Inactive tabs retain navigation URLs in memory and reload when selected. Form state and scroll position are lost. Bookmarks and up to 100 history entries persist in local preferences. Tabs do not survive process death.
- HTTPS only. Search queries go to Google. Reader DNS uses Google Public DNS (8.8.8.8 and 8.8.4.4) and a bundled CA file. This can differ from Android's private DNS settings. WebView has its own cookies, storage and JavaScript. Clearing the URL history does not clear WebView data.
- This is a development experiment for trusted test pages. QEMU runs in the app's security context. Its guest sandbox has not been validated on Android. Avoid credentials and sensitive content. No claims about speed or memory relative to other browsers.
- Test configuration: Pixel 8 Pro, Android API 37, arm64 Termux QEMU 10.2.1. Other ABIs, library layouts and 16 KB devices are untested. Staging rewrites fixed-length library strings in private copies and is sensitive to package changes. Prefer a dedicated Android runtime build before release.

## Local build in arm64 Termux

Use Bash, Python 3, OpenJDK, qemu-user-x86-64, ldd, ca-certificates, aapt2, zip, zipalign and apksigner. Set ANDROID_JAR and RES_JAR to absolute paths to the Android 35 and 30 platform android.jar files respectively. Set R8_JAR to the absolute path to R8 8.7.18. Use the Linux x86-64 executable from the upstream v0.10.1 release. The script verifies the extracted executable's SHA-256.

```sh
cd android
bash build.sh /absolute/path/to/assemblium
apksigner sign --ks /path/to/your.keystore --out reader.apk reader-unsigned.apk
apksigner verify --verbose reader.apk
adb install -r reader.apk
```

Use a local development key. The source tree does not include runtime binaries, certificates or signing material. Before distributing builds, review the corresponding source and redistribution requirements of QEMU, its dependencies, the CA bundle and Assemblium. This prototype is for local builds only.

## Smoke checks

1. Start the app. Select Google and check for text in reader mode. To launch the same test directly, run `adb shell am start -S -W -n local.witcue.assemblium/.Main --ez testGoogle true`. Check `adb logcat -s AsmPerf` for status and reader elapsed time. This interval ends after view creation, before the frame is drawn.
2. Bookmark a page, open a second tab by holding the tab count, return to the first tab, and verify back and forward navigation.
3. Switch to WebView, then back to A. Verify reader navigation still works. Check the app's PSS with `adb shell dumpsys meminfo local.witcue.assemblium`. Account separately for the short-lived guest process and WebView renderer when comparing memory.
