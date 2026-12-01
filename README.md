# <img src="assets/app_icon.svg" alt="OpenJot Logo" width="32" height="32" style="vertical-align: middle; margin-right: 8px;"> OpenJot

<p align="center">
  <img src="https://img.shields.io/badge/Built%20with-Flutter-02569B?style=flat-square&logo=flutter&logoColor=white">
  <img src="https://img.shields.io/github/license/TheGandabherunda/OpenJot?style=flat-square">
  <img src="https://img.shields.io/github/issues/TheGandabherunda/OpenJot?style=flat-square">
  <img src="https://img.shields.io/github/stars/TheGandabherunda/OpenJot?style=flat-square">
</p>

<p align="center">
  <a href="https://shields.rbtlog.dev/org.thegandabherunda.openjot">
    <img src="https://shields.rbtlog.dev/simple/org.thegandabherunda.openjot" alt="RB shield">
  </a>
  <img src="https://img.shields.io/endpoint?url=https://apt.izzysoft.de/fdroid/api/v1/shield/org.thegandabherunda.openjot&label=IzzyOnDroid&style=flat-square">
  <a href="https://apt.izzysoft.de/packages/org.thegandabherunda.openjot">
    <img src="https://img.shields.io/badge/dynamic/json?url=https://dlstats.izzyondroid.org/iod-stats-collector/stats/basic/yearly/rolling.json&query=$.['org.thegandabherunda.openjot']&label=IzzyOnDroid%20yearly%20downloads&style=flat-square" alt="IzzyOnDroid yearly downloads">
  </a>
</p>

<p>
  <a href="https://apt.izzysoft.de/packages/org.thegandabherunda.openjot">
    <img src="https://gitlab.com/IzzyOnDroid/repo/-/raw/master/assets/IzzyOnDroid.png" alt="Get it on IzzyOnDroid F-Droid" width="200">
  </a>
</p>

**OpenJot** is an open-source journaling app built with a minimal UI, focused on privacy and simplicity.  
Everything is stored securely on your device—never in the cloud.

---

## Features

- **Rich Text Editor** – Create beautifully formatted journal entries with `flutter_quill`.
- **Media Attachments** – Add images, videos, and audio recordings.
- **Location Tagging** – Keep track of where each memory was created.
- **Secure & Private** – Data is stored locally with AES-256-GCM encrypted Hive storage and can be protected with biometrics and encrypted backups.
- **Export & Share** – Save or share entries as clean, well-formatted PDF files.
- **Modern Interface** – A clean, minimal design with animated mood characters and customizable mood colors.
- **Language Support** – Supports **55 languages** with full RTL support.

---

## Screenshots

<div style="display: flex; overflow-x: auto; gap: 16px; padding: 16px;">
  <img src="screenshots/1.png" width="220" />
  <img src="screenshots/2.png" width="220" />
  <img src="screenshots/3.png" width="220" />
  <img src="screenshots/4.png" width="220" />
  <img src="screenshots/5.png" width="220" />
  <img src="screenshots/6.png" width="220" />
</div>

---

## Privacy

OpenJot has a **strict no data collection policy**.  
Your journal entries, media, and preferences remain **only on your device**.  
No servers. No analytics. No compromise.

---

## Technology Stack

- **Flutter** – Cross-platform framework
- **Dart** – Programming language
- **GetX** – State management and routing
- **Hive** – Lightweight and secure local NoSQL database
- **flutter_quill** – Rich text editor
- **flutter_map** – Mapping and location visualization (using **OpenStreetMap**)

---

## Getting Started

1. Download the latest APK from the [Releases Page](https://github.com/TheGandabherunda/OpenJot/releases).
2. Install it on your Android device.
3. Open **OpenJot** and start writing.

---

## Contributing

Contributions are welcome.  
You can:
- Report issues
- Suggest new features
- Submit pull requests

---

## License

This project is licensed under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0).

---

## Credits

Built with **Flutter, GetX, Hive, flutter_quill, flutter_map**, and the open-source community.  
Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors.  
Made with care to protect your privacy.
