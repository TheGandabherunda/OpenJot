<div align="center">
  <img src="assets/app_icon.svg" alt="OpenJot Logo" width="84" height="84" />
  <h1>OpenJot</h1>
  <p>
    <strong>An offline-first, open-source journaling app with a minimal UI focused on privacy, speed, and ownership.</strong>
  </p>
  <p>
    <img src="https://img.shields.io/badge/Version-2.0.0-1C1C1E?style=flat-square" alt="Version 2.0.0" />
    <img src="https://img.shields.io/badge/Built%20with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Built with Flutter" />
    <img src="https://img.shields.io/github/license/TheGandabherunda/OpenJot?style=flat-square" alt="License" />
    <img src="https://img.shields.io/github/issues/TheGandabherunda/OpenJot?style=flat-square" alt="GitHub Issues" />
    <img src="https://img.shields.io/github/stars/TheGandabherunda/OpenJot?style=flat-square" alt="GitHub Stars" />
  </p>
  <p>
    <a href="https://shields.rbtlog.dev/org.thegandabherunda.openjot">
      <img src="https://shields.rbtlog.dev/simple/org.thegandabherunda.openjot" alt="RB Shield" />
    </a>
    <img src="https://img.shields.io/endpoint?url=https://apt.izzysoft.de/fdroid/api/v1/shield/org.thegandabherunda.openjot&label=IzzyOnDroid&style=flat-square" alt="IzzyOnDroid" />
    <a href="https://apt.izzysoft.de/packages/org.thegandabherunda.openjot">
      <img src="https://img.shields.io/badge/dynamic/json?url=https://dlstats.izzyondroid.org/iod-stats-collector/stats/basic/yearly/rolling.json&query=$.['org.thegandabherunda.openjot']&label=IzzyOnDroid%20yearly%20downloads&style=flat-square" alt="IzzyOnDroid yearly downloads" />
    </a>
  </p>
  <p>
    <a href="https://apt.izzysoft.de/packages/org.thegandabherunda.openjot">
      <img src="https://gitlab.com/IzzyOnDroid/repo/-/raw/master/assets/IzzyOnDroid.png" alt="Get it on IzzyOnDroid F-Droid" width="190" />
    </a>
  </p>
</div>

Everything you write, attach, and record stays strictly on your device—with optional AES-256-GCM encryption and encrypted offline backups.

---

## Features

- **Rich Text Journal Editor** – Write smoothly with formatted headings, lists, checklists, reflection prompts, and automatic draft handling via `flutter_quill`.
- **Rich Media Attachments** – Capture camera photos, pick gallery photos/videos, and record inline voice memos.
- **Location Tagging & Interactive Maps** – Attach places to entries and revisit locations with `flutter_map` and OpenStreetMap.
- **Expressive Animated Moods** – Track your state of mind with 7 smooth-morphing vector mood characters, customizable mood color themes, and mood-washed cards.
- **Insights, Calendar & Search** – Browse yearly entry histograms, standard/media/mood calendars, *On This Day* reminders, mood timelines, and full-text filters.
- **Strong On-Device Security** – Encrypt your local Hive database with **AES-256-GCM**, derive keys via **PBKDF2-HMAC-SHA256**, enable biometric quick-unlock or PIN app lock, and export/restore password-protected `.openjot` backups.
- **PDF Export & Migration** – Export journal entries to clean PDF files and import existing journals from **Daily You**.
- **Themes & 55 Languages** – Light, Dark, and Pitch Black modes alongside **55 bundled languages** with full **RTL** layout support.
- **OpenReflect (Beta)** – Optional, offline on-device AI reflective journaling guide powered by `llama.cpp` with on-demand, SHA-256-verified models from Hugging Face (off by default, temporary chats, relevance-gated journal awareness, and built-in regional crisis support links).

---

## Screenshots

<div align="center">
  <p>
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/01.png" width="195" alt="OpenJot home screen" />
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/02.png" width="195" alt="OpenJot insights and calendar" />
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/03.png" width="195" alt="OpenReflect on-device AI chat" />
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/04.png" width="195" alt="Bloub mood selector" />
  </p>
  <p>
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/05.png" width="195" alt="Location tagging with OpenStreetMap" />
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/06.png" width="195" alt="Distraction-free journal editor" />
    <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/07.png" width="195" alt="Daily reflection prompt" />
  </p>
</div>

---

## Privacy

OpenJot enforces a **strict no-data-collection policy**:

- Your journal entries, media attachments, encryption keys, and preferences remain **exclusively on your device**.
- No user accounts, cloud sync servers, analytics SDKs, or ad trackers.
- Network access is used solely when you open map views/place search (OpenStreetMap), opt in to download a local OpenReflect model from Hugging Face, or manually enable optional term-only topic context (Wikipedia, Wikidata, DuckDuckGo Instant Answer, Free Dictionary).
- Read the full [Privacy Policy](docs/privacy_policy.html).

---

## Technology Stack

| Layer | Libraries & Tools |
| :--- | :--- |
| **Framework & Language** | Flutter & Dart |
| **State & Navigation** | GetX (`get`) |
| **Storage & Database** | Hive (`hive`, `hive_flutter`) & SQLite import (`sqflite`) |
| **Security & Crypto** | `pointycastle` (AES-256-GCM & PBKDF2-HMAC-SHA256), `flutter_secure_storage`, `local_auth` |
| **Editor & Export** | `flutter_quill`, `markdown_quill`, `pdf`, `printing` |
| **Maps & Media** | `flutter_map`, `latlong2` (OpenStreetMap), `camera`, `photo_manager`, `record`, `audioplayers`, `video_player` |
| **Optional On-Device AI** | `llama_flutter_android` (`llama.cpp`), `background_downloader`, `crypto` (SHA-256 verification), `flutter_tts` |

---

## Getting Started

### Option 1: Install Prebuilt APK
1. Download the latest APK from [GitHub Releases](https://github.com/TheGandabherunda/OpenJot/releases) or install via [IzzyOnDroid](https://apt.izzysoft.de/packages/org.thegandabherunda.openjot).
2. Install it on your Android device and start writing.

### Option 2: Build from Source
```bash
git clone https://github.com/TheGandabherunda/OpenJot.git
cd OpenJot
flutter pub get
flutter run
```

---

## Contributing

Contributions are always welcome! You can:
- [Report bugs or request features](https://github.com/TheGandabherunda/OpenJot/issues)
- [Join discussions & share feedback](https://github.com/TheGandabherunda/OpenJot/discussions/15)
- Submit pull requests against the repository

---

## License

This project is licensed under the [Apache License 2.0](LICENSE.txt).

---

## Credits

Built with **Flutter, GetX, Hive, PointyCastle, flutter_quill, flutter_map, llama.cpp**, and the open-source community.  
Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors. Optional OpenReflect model weights downloaded from Hugging Face remain under their respective licenses (Apache-2.0, LFM Open 1.0, or Llama 3.2 Community License — Built with Llama).  
Made with care to protect your privacy.
