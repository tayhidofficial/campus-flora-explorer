<p align="center">
  <a href="https://tayhidofficial.github.io/campus-flora-explorer/">
    <img src="docs/assets/readme-hero.png" alt="Campus Flora Explorer — Government Edward College, Pabna" width="100%">
  </a>
</p>

<p align="center">
  <a href="https://tayhidofficial.github.io/campus-flora-explorer/">
    <img src="assets/icon/app_icon_1024.png" alt="Campus Flora Explorer logo" width="120">
  </a>
</p>

<h1 align="center">Campus Flora Explorer</h1>

<p align="center"><b>Explore, Learn, and Document Campus Plant Diversity 🌿</b></p>

<p align="center">
  A flora exploration map of <b>Government Edward College, Pabna</b> that works
  like Google Maps — search, browse plant markers, and navigate on foot to any
  mapped plant, with verified botanical data in Bangla and English.
</p>

<p align="center">
  <a href="https://github.com/tayhidofficial/campus-flora-explorer/releases/tag/v1.1.0"><img src="https://img.shields.io/badge/release-v1.1.0-blue" alt="Latest release"></a>
  <a href="https://github.com/tayhidofficial/campus-flora-explorer/releases/download/v1.1.0/CampusFloraExplorer.apk"><img src="https://img.shields.io/badge/Download-APK-green" alt="Download APK"></a>
  <a href="https://tayhidofficial.github.io/campus-flora-explorer/"><img src="https://img.shields.io/badge/Website-Landing%20page-orange" alt="Landing page"></a>
  <a href="LICENSE.md"><img src="https://img.shields.io/badge/license-PolyForm%20Noncommercial-lightgrey" alt="License"></a>
  <a href="#privacy"><img src="https://img.shields.io/badge/No%20Ads-No%20tracking-brightgreen" alt="No Ads"></a>
</p>

<p align="center">
  <b><a href="https://github.com/tayhidofficial/campus-flora-explorer/releases/download/v1.1.0/CampusFloraExplorer.apk">⬇️ Download CampusFloraExplorer.apk (v1.1.0)</a></b>
  · <a href="https://github.com/tayhidofficial/campus-flora-explorer/releases">All releases</a>
  · <a href="https://tayhidofficial.github.io/campus-flora-explorer/">Landing page</a>
</p>

<p align="center"><b>Free • Non-commercial • No Ads</b></p>

---

## 🆕 What's new

| ✨ | Feature |
|---|---|
| 🗺️ | **Campus flora map** — OpenStreetMap + Esri satellite layers, plant markers coloured by habit (tree / shrub / herb) |
| 🧭 | **Navigate to a plant** — distance, walking time and route line from your current GPS location |
| 🔍 | **Search in three names** — Bangla (কৃষ্ণচূড়া), English (Krishnachura) and scientific (*Delonix regia*) |
| 🌸 | **Flowering now** — home statistics computed from real data, seasonal flowering list |
| 📍 | **Accounts + admin-approved contributions** — create a profile with a 6-digit email code (no password), submit plants with up to 3 photos; they appear on the map with contributor credit only after admin approval. Skip and browse without an account |
| 🔐 | **Admin-approved** — submissions are reviewed by the maintainer/verifier before they appear on the map |
| 📚 | **Authentic plant info** — GBIF taxonomy + species suggestions, Wikipedia Bangla/English descriptions, iNaturalist photos with credit, POWO links |
| ☁️ | **Online database** — approved plants live in Supabase, so every phone sees the same map; offline, the last cached data is shown and labelled, and offline submissions sync automatically |
| 🌐 | **বাংলা / English** interface toggle |
| ❤️ | Favorites, plant database, verified species pages with family, habit and seasons |

> 🌱 **Data note:** the app also ships with a clearly-marked **sample
> dataset** of common campus species (labelled “sample data” in the app).
> Real records come from the online database as they are collected on campus
> and verified by the maintainer — sample points will be replaced by
> field-verified records.

## 📸 Screenshots

<p align="center">
  <img src="docs/assets/main-interface.png" alt="Campus Flora Explorer main interface" width="320">
</p>

<p align="center"><i>Main interface — home statistics, flowering now, near you, bottom navigation</i></p>

## 🌿 Features

| | Feature | Details |
|---|---|---|
| 🏫 | **One campus, done deeply** | Government Edward College, Pabna — first-launch campus selection, remembered after that |
| 🗺️ | **Google-Maps-like map** | Pan, zoom, search bar, filter chips (All / Tree / Shrub / Herb / Flowering), satellite toggle, current-location dot |
| 🧭 | **Walking navigation** | Marker tap → bottom card with distance → Navigate shows route line + walking time (straight-line guide for now; campus path layer coming) |
| 🌳 | **Species + individual plants** | Every marker is one real plant linked to a verified species record — stats stay honest |
| 📚 | **Botanical details** | Bangla / English / scientific names, family, habit, flowering & fruiting seasons, native status, uses |
| 📍 | **Add Plant (field mode)** | Max 3 real photos (camera/gallery, compressed ≤1 MB), species picker or new species with GBIF suggestions, GPS auto-fill with accuracy, landmark dropdown + Others, quantity / Many (uncountable), condition, local name, threats, notes |
| ❤️ | **Favorites** | Save plants from the details page, persisted on device |
| 🌐 | **বাংলা / English** | Main interface labels in both languages |
| 👥 | **Accounts + admin approval** | Email-code signup/login, profile with role/avatar, My Contributions status + admin feedback, report/suggest-edit; single admin reviews Approve / Reject / Need Attention |
| ☁️ | **Online + offline** | Approved data loads from Supabase and is cached on the phone; offline the cache is shown and labelled, and offline submissions queue and sync automatically |

## 📥 Install

1. Download **[CampusFloraExplorer.apk](https://github.com/tayhidofficial/campus-flora-explorer/releases/download/v1.1.0/CampusFloraExplorer.apk)** from the [v1.1.0 release](https://github.com/tayhidofficial/campus-flora-explorer/releases/tag/v1.1.0).
2. Open the APK on your Android phone and allow install from your browser/files app if asked.
3. Open **Flora Explorer**, select **Government Edward College** (first launch only), and start exploring.
4. Allow location permission for navigation and GPS field collection — the app still works with the campus-centre fallback if you decline.

## 🛠️ Build from source

```bash
git clone https://github.com/tayhidofficial/campus-flora-explorer.git
cd campus-flora-explorer
bash setup.sh          # generates android/, patches permissions + app label
flutter pub get
flutter build apk --release --target-platform android-arm,android-arm64
```

`lib/`, `pubspec.yaml` and `docs/` are the source of truth; `android/` is
generated by `setup.sh` (same pattern as GPS Camera Pro). CI builds the APK on
every push and attaches `CampusFloraExplorer.apk` to `v*` tag releases.

**Stack:** Flutter · flutter_map (OpenStreetMap + Esri satellite) · geolocator ·
Supabase (Postgres + Row Level Security + Auth OTP) · GBIF / Wikipedia /
iNaturalist / POWO (free, key-less) · image_picker + compression ·
shared_preferences
(offline cache + submission queue behind a repository layer)

## 🗂️ Data model

| Entity | Meaning |
|---|---|
| 🌿 **Species** | The taxon — Bangla/English/scientific names, family, habit, flowering/fruiting months, description, uses |
| 🌳 **Plant** | One real plant at one GPS point on campus, linked to a species — what markers and navigation point to |
| 📷 **Observation** | One contributed plant record with up to 3 photos, quantity, condition and review status |
| 👤 **Profile** | Email-verified user (college, role, department, avatar) — owner-only by RLS |
| 🚩 **Report** | Report / suggest-edit on an approved plant, admin-approved before it takes effect |

Full plan: [docs/MVP-PLAN.md](docs/MVP-PLAN.md) ·
Interactive UI prototype: [prototype/index.html](prototype/index.html) ·
Landing page: [tayhidofficial.github.io/campus-flora-explorer](https://tayhidofficial.github.io/campus-flora-explorer/)

## 🔒 Privacy

No ads, no analytics or tracking. Your profile is visible only to you (and
the admin for review). A submitted plant — species, GPS point, photos,
landmark, notes and contributor credit — is sent to Supabase for admin
approval and becomes public once approved. Favorites/settings stay on your
device; your live location is used on-device only (only the plant point you
explicitly submit is sent). Plant information is fetched from GBIF,
Wikipedia and iNaturalist with source credit and links.

## 🛡️ Security

Security first — nobody should be able to damage the project or its data.
No secret has ever been committed to this repository (full history
audited); the app's publishable key is public by design and Row Level
Security decides what it can touch: guests read approved plants only,
signed-in users submit pending plants/reports and see only their own,
while approve/reject/hide are restricted server-side to the
maintainer. Photos live in a private, size/type-limited
bucket under each user's own pending folder, submissions are rate-limited,
and weekly backups plus a keep-alive keep data recoverable and online.
Details: [SECURITY.md](SECURITY.md) · Schema: [supabase/schema.sql](supabase/schema.sql)

## 📜 License

[PolyForm Noncommercial License 1.0.0](LICENSE.md) — free for non-commercial
use (personal, research, educational) keeping the Required Notice crediting
**Md Tayhid Hasan**. Commercial use requires prior written permission.

## 👨‍💻 Developer

<div align="center">

<img src="assets/logos/developer.png" alt="Md Tayhid Hasan" width="110">

**Md Tayhid Hasan** · @tayhidofficial

Student developer from Bangladesh with a passion for technology, research, and open-source innovation.
Creator of GPS Camera Pro and Campus Flora Explorer, combining Botany and Computer Science & Technology
to build free tools for field documentation, data collection, and digital workflows.

<a href="https://github.com/tayhidofficial"><img src="docs/assets/icon-github.png" alt="GitHub" width="52"></a>&nbsp;&nbsp;
<a href="https://www.linkedin.com/in/tayhidofficial"><img src="docs/assets/icon-linkedin.png" alt="LinkedIn" width="52"></a>&nbsp;&nbsp;
<a href="https://orcid.org/0009-0000-3300-8736"><img src="docs/assets/icon-orcid.png" alt="ORCID" width="52"></a>&nbsp;&nbsp;
<a href="https://tayhidofficial.github.io"><img src="docs/assets/icon-portfolio.png" alt="Portfolio" width="52"></a>

</div>

---

<div align="center">

Free for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE.md).
Found a bug? Please open an issue on this repository.

</div>
