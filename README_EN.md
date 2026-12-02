# Lyrebird for Android (琴鸟晨鸣)

[中文](./README.md) | [English](./README_EN.md)

A real-time physical-modeling songbird synthesizer for Android, ported from [sha5b/M5Stack-Lyrebird](https://github.com/sha5b/M5Stack-Lyrebird) and [sha5b/Lyrebird](https://github.com/sha5b/Lyrebird). Every birdsong across **2,423 songbird species** is synthesized live on-device via C++ NDK and AAudio — no prerecorded audio samples are bundled.

## Screenshots

| Home | Chorus · Galaxy | Chorus · Spectrogram | Solo · Wiki |
| :---: | :---: | :---: | :---: |
| ![Home](./docs/screenshots/home.jpg) | ![Chorus Galaxy](./docs/screenshots/chorus_galaxy.jpg) | ![Chorus Spectrogram](./docs/screenshots/chorus_spectrogram.jpg) | ![Solo Wiki](./docs/screenshots/solo_wiki.jpg) |

## Features

- **Real-Time Physical Syrinx Synthesis (Zero Audio Samples)**
  - Native C++ implementation of the Mindlin–Laje physical syrinx oscillator (12 polyphonic voices, 44.1 kHz equal-power stereo panning), wired to Flutter through `dart:ffi` and Android AAudio.
  - Includes the full 2,423-species acoustic corpus (12,724 syllables, 2,442 songs) with click-free soft voice fade-out and lock-screen clock recovery.
- **Dawn Chorus & Solo Modes**
  - **Chorus**: Pick a random flock of `2 / 4 / 6 / 8 / 12` species singing together, shuffle flocks with one tap, inspect the active flock roster, and tap live singing-bird pills to jump straight into Solo mode.
  - **Solo**: Browse all 2,423 species with random/prev/next controls, favorites, and a virtualized bilingual search list (stays open while auditioning different birds).
- **Swipeable Galaxy / Spectrogram / Wiki Views**
  - **Galaxy**: 3D acoustic galaxy that illuminates singing species in real time.
  - **Spectrogram**: Live scrolling log-frequency contour plot (250 Hz – 10 kHz).
  - **Wiki** (Solo mode): Bird illustrations, bilingual field-guide notes, and quick links to Wikipedia and Bird Album.
  - Seamless horizontal swipe (`PageView`) synced with the frameless top bar.
- **Frameless Light Grass-Green UI & Background Playback**
  - Full-bleed morning watercolor artwork with soft top/bottom fade veils and a frosted `BackdropFilter` blur while visuals or wiki content are displayed.
  - Bilingual English / Chinese UI with authoritative Chinese names for all 2,423 species.
  - Android foreground media playback service (`LyrebirdPlaybackService`) keeps birdsong playing smoothly with the screen locked or in the background.

## Project Structure

```text
.
├── android/app/src/main/
│   ├── cpp/
│   │   ├── CMakeLists.txt          # NDK CMake build configuration
│   │   ├── lyrebird_core.{h,cpp}   # Mindlin–Laje syrinx synth & chorus scheduler
│   │   ├── audio_engine.cpp        # Android AAudio float32 stereo backend
│   │   ├── lyrebird_ffi.{h,cpp}    # C ABI exports for dart:ffi
│   │   ├── bird_data_full.h        # Full 2,423-species acoustic parameter corpus
│   │   └── upstream/               # Calibration & galaxy layout headers
│   └── kotlin/.../
│       ├── MainActivity.kt         # Notification permission & foreground service bridge
│       └── LyrebirdPlaybackService.kt  # Foreground mediaPlayback service
├── assets/
│   ├── data/species_guide.json     # 2,423-species guide slugs & offline bios
│   └── images/paused_bg.jpg        # Full-screen morning watercolor backdrop
├── lib/
│   ├── main.dart                   # Main UI, swipeable stage & playback controls
│   ├── native/lyrebird_engine.dart # dart:ffi native engine bindings
│   ├── l10n/                       # Bilingual UI strings & 2,423 Chinese species names
│   ├── data/species_guide.dart     # Offline + on-demand species guide loader
│   ├── visuals/                    # Galaxy & Spectrogram painters + palette
│   └── widgets/                    # Virtual species picker & Wiki info view
└── test/widget_test.dart           # Unit tests for pitch normalization & voice palette
```

## Build & Run

### Prerequisites

- Flutter SDK `>= 3.35` (Dart SDK `^3.9.2`)
- Android SDK (`minSdk 26` / Android 8.0+)
- Android NDK `28.2.13676358` (configured in `android/app/build.gradle.kts`)
- JDK 17+

### Commands

```bash
# Install Flutter dependencies
flutter pub get

# Run static analysis and unit tests
flutter analyze
flutter test

# Build debug APK
flutter build apk --debug

# Build release APK
flutter build apk --release

# Install onto a connected Android device (primary user)
adb install -r --user 0 build/app/outputs/flutter-apk/app-debug.apk
```

## Credits & License

- Physical syrinx model, songbird acoustic corpus, calibration tables, and galaxy layout are derived from [sha5b/Lyrebird](https://github.com/sha5b/Lyrebird) and [sha5b/M5Stack-Lyrebird](https://github.com/sha5b/M5Stack-Lyrebird). Corpus & calibration data are licensed under **CC BY-NC-SA 4.0**.
- Species illustrations and field-guide references link to [Bird Album](https://birdalbum.com/) and Wikipedia.

