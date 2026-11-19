<!-- ═══════════════════════════════════════════════════════════════════════
     SOCIAL MATE — README
     README artwork:
       assets/docs/readme/social_mate_banner.png                  → widescreen hero banner
       assets/docs/readme/social_mate_logo.png                    → transparent square app illustration
       Showcase screenshots → GitHub-hosted image attachments
     ═══════════════════════════════════════════════════════════════════════ -->

<p align="center">
  <img
    src="assets/docs/readme/social_mate_banner.png"
    alt="Social Mate — Connect · Share · Discover · Belong"
    width="100%"
    style="width:100%; box-shadow:0 8px 32px rgba(0,0,0,0.25);"
  />
</p>

<h1 align="center" style="display:flex; align-items:center; justify-content:center; gap:8px;">
  <img
    src="assets/docs/readme/social_mate_logo.png"
    alt="Social Mate community illustration"
    width="52"
    height="52"
    style="display:block;"
  />
  Social Mate
</h1>

<p align="center">
  <b>A production-grade, real-time social platform built with Flutter.</b><br/>
  Chat · Group & WebRTC Calls · Stories · Reels · Multi-Model AI · Offline-First
</p>

<!-- Tier 1 — Core Stack -->
<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.7%2B-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Supabase-Realtime%20·%20Auth%20·%20Storage%20·%20PG-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white" alt="Supabase" />
  <img src="https://img.shields.io/badge/Firebase-FCM%20·%20Crashlytics-FFCA28?style=for-the-badge&logo=firebase&logoColor=black" alt="Firebase" />
  <img src="https://img.shields.io/badge/LiveKit-WebRTC%20SFU-7C3AED?style=for-the-badge&logo=webrtc&logoColor=white" alt="LiveKit" />
  <img src="https://img.shields.io/badge/BLoC-Cubit-1E88E5?style=for-the-badge" alt="BLoC / Cubit" />
  <img src="https://img.shields.io/badge/AI%20Gateway-Gemini%20·%20Groq%20·%20OpenRouter-FF6F00?style=for-the-badge&logo=googlegemini&logoColor=white" alt="Multi-AI Gateway" />
  <img src="https://img.shields.io/badge/Cloudinary-CDN-3448C5?style=for-the-badge&logo=cloudinary&logoColor=white" alt="Cloudinary" />
  <img src="https://img.shields.io/badge/Shorebird-Code%20Push-1BC4C4?style=for-the-badge" alt="Shorebird Code Push" />
</p>

<!-- Tier 2 — Engineering Metrics -->
<p align="center">
  <img src="https://img.shields.io/badge/Features-29-brightgreen?style=flat-square" alt="29 Features" />
  <img src="https://img.shields.io/badge/Themes-12-blueviolet?style=flat-square" alt="12 Themes" />
  <img src="https://img.shields.io/badge/Cache-Hive%20Snapshots-orange?style=flat-square" alt="Hive" />
  <img src="https://img.shields.io/badge/HTTP-Dio-5C2D91?style=flat-square" alt="Dio" />
  <img src="https://img.shields.io/badge/Android%2014%2B-Foreground%20Service-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Foreground Service" />
  <img src="https://img.shields.io/badge/Architecture-Clean%20Layered-informational?style=flat-square" alt="Clean Architecture" />
  <img src="https://img.shields.io/badge/Offline--First-Yes-success?style=flat-square" alt="Offline-First" />
  <img src="https://img.shields.io/badge/Languages-English%20·%20Arabic-lightgrey?style=flat-square" alt="English and Arabic" />
  <img src="https://img.shields.io/badge/Platform-Android--first-lightgrey?style=flat-square" alt="Platforms" />
</p>

<!-- Quick Navigation -->
<p align="center">
  <a href="#-overview"><b>[ 📖 Overview ]</b></a> ·
  <a href="#-showcase"><b>[ 📸 Showcase ]</b></a> ·
  <a href="#-features"><b>[ ✨ Features ]</b></a> ·
  <a href="#%EF%B8%8F-architecture"><b>[ 🏗️ Architecture ]</b></a> ·
  <a href="#-platform-infrastructure"><b>[ 🛰️ Platform Infrastructure ]</b></a> ·
  <a href="#-calls-engine"><b>[ 📞 Calls Engine ]</b></a> ·
  <a href="#-ai-gateway"><b>[ 🤖 AI Gateway ]</b></a> ·
  <a href="#%EF%B8%8F-tech-stack"><b>[ 🛠️ Tech Stack ]</b></a> ·
  <a href="#-getting-started"><b>[ 🚀 Getting Started ]</b></a> ·
  <a href="#%EF%B8%8F-roadmap"><b>[ 🗺️ Roadmap ]</b></a>
</p>

---

## 📖 Overview

**Social Mate** is a full-featured social platform that combines the best of a social feed, a messenger, a short-video app, and an AI assistant in a single Flutter codebase. It is engineered around three principles:

| Principle | What it means in practice |
| --- | --- |
| **Real-time by default** | Supabase Realtime for chat, presence, calls, and posts; LiveKit SFU for audio/video; dual-path call signaling (Realtime + FCM). |
| **Resilient & offline-first** | Hive-backed local snapshots render chats, groups, and posts instantly, even without a connection; every non-critical startup step fails safely. |
| **Modular & maintainable** | Feature-first architecture: **29 self-contained modules** on top of a shared `core/` layer, with privacy-first observability, analytics, and performance pipelines. |

---

## 📸 Showcase

> All captures are **frameless, high-DPI, rounded-corner UI cards**.

### 🌱 Core Experience

<table align="center">
  <tr>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/2bb6b9fc-0bbe-42db-bde8-8c4df1c4afc0" alt="Authentication &amp; Password Strength" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Authentication</b><br/>Password strength meter</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/f3c318ed-485d-402b-b641-d9ca9013b75f" alt="Home Feed" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Home Feed</b><br/>Stories carousel &amp; posts</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/1c011987-bce1-4acf-a702-28b968ce710f" alt="Discover People" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Discover People</b><br/>Mutual friends &amp; connection cards</sub>
    </td>
  </tr>
</table>

### 💬 Real-Time Communication

<table align="center">
  <tr>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/49ed695b-c5e0-4b84-8fdc-a9c86ee8c993" alt="1-on-1 Chat" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>1-on-1 Chat</b><br/>Waveform voice notes &amp; stickers</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/e1e7a148-3970-44e9-b5d2-b8895b0ecc59" alt="Group Chat" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Group Chat</b><br/>Mentions &amp; shared media</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/71a91939-7d1f-4bd4-85f0-18e439b8b451" alt="Dynamic Call Message Bubbles" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Call Message Bubbles</b><br/>Ongoing · Ended · Missed</sub>
    </td>
  </tr>
</table>

### 📞 Calling System (WebRTC)

<table align="center">
  <tr>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/45b11108-8b6a-47ad-9d01-b19a5511bfee" alt="Incoming Call UI" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Incoming Call</b><br/>Lock-screen / ambient orbit</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/67fb59c4-ca57-45bd-a733-df84f4d29e5b" alt="Live Video Call" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Live Video Call</b><br/>Adaptive stage &amp; PiP overlay</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/7d640a77-53bc-4b8b-ad1d-ed8d78dfe58c" alt="Members Ringing Sheet" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Members Ringing Sheet</b><br/>Ring offline members</sub>
    </td>
  </tr>
</table>

### 🎬 Multimedia & AI

<table align="center">
  <tr>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/df7fe8b6-5476-42a5-9c82-c865d7a12125" alt="Reels Feed" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Reels</b><br/>Short-form vertical video</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/ac27c8d1-cb87-4906-9d0d-0bdff2f387a7" alt="Standalone AI Chat" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>AI Chat</b><br/>Multi-model streaming &amp; image prompt</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/52560c3d-1d96-43a7-b0af-ba2958ba6dcf" alt="Custom Sticker Studio" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Sticker Studio</b><br/>Design &amp; share packs</sub>
    </td>
  </tr>
</table>

### 🎨 Customization & Security

<table align="center">
  <tr>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/99c7d3cb-fd29-4a32-8ac8-47e6134d1eda" alt="Themes Picker" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>12+ Themes</b><br/>Ocean, Sunset, Midnight, Emerald…</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/7e78a654-8f90-4a65-a3e4-5f47d3115c90" alt="App Lock" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>App Lock</b><br/>Biometric gate</sub>
    </td>
    <td align="center" width="33%">
      <img src="https://github.com/user-attachments/assets/f19bd8e8-bc96-4edf-93b2-2ca935be3ad0" alt="Notification Center" width="240" style="border-radius:14px; box-shadow:0 4px 20px rgba(0,0,0,0.12);" /><br/>
      <sub><b>Notification Center</b><br/>Unified activity inbox</sub>
    </td>
  </tr>
</table>

## ✨ Features

Social Mate ships **29 modular features**, each a self-contained module under `lib/features/`.

| # | Module (`lib/features/…`) | Highlights |
| :-: | --- | --- |
| 1 | **`auth`** | Supabase Auth with email/password, live password-strength meter, **Google** (native `google_sign_in` → Supabase ID-token), **Facebook** and **Microsoft** (Supabase OAuth, Microsoft on Android), password-recovery deep links |
| 2 | **`two_factor`** | TOTP two-factor authentication (QR + secret enrollment), recovery codes, challenge screen, local lockout store, disable flow |
| 3 | **`splash`** | Theme-aware splash that routes by session state (including a pending 2FA challenge) |
| 4 | **`home`** | Main shell and current-user data; hosts the feed with the interleaved Reels rail |
| 5 | **`posts`** | Real-time posts stream, post themes for text posts, media/file attachments, full-screen media viewer, per-post audience selection |
| 6 | **`stories`** | Text (gradient), image & video stories, viewer sheet, reaction fountain, direct chat replies |
| 7 | **`reels`** | Full-screen vertical player for **YouTube-sourced** reels (`youtube_player_iframe`), categories & channels, onboarding, preferences, search, interleaved home rail |
| 8 | **`comments`** | Nested threaded comments, voice comments, GIF comments, sheet & inline views |
| 9 | **`reactions`** | Animated emoji reactions with fountain effects |
| 10 | **`profile`** | Profile view, pinned post, chronological posts, media stats |
| 11 | **`discover`** | People recommendations from mutual friends and mutual groups |
| 12 | **`social_graph`** | Connection requests, accept/reject, follow/unfollow, friendship status, content privacy (Public · Friends · Private) and custom audience picker |
| 13 | **`blocked_users`** | Dedicated management UI plus server-level filtering |
| 14 | **`search`** | App-wide search, including Reels search (`search_reels` RPC) |
| 15 | **`single_chats`** | Real-time 1-on-1 messaging, typing & recording presence, star/pin, replies, voice notes, link previews |
| 16 | **`group_chats`** | Group messaging, @mentions with live search, shared-media drawer, group management |
| 17 | **`chat_forwarding`** | Forward one or many messages to people **and** groups in a single action, with `forwarded_from_*` metadata and a forwarded header |
| 18 | **`gifs`** | Giphy-powered trending/search picker (PG-13 rating), loop-limited GIF playback, GIF message bubbles |
| 19 | **`stickers`** | Sticker Studio: create, upload, and download packs with **public / friends / private** visibility and a creation quota |
| 20 | **`single_calls`** | 1-on-1 audio/video calls over LiveKit with `calls`-table signaling + FCM |
| 21 | **`group_calls`** | Group audio/video calls, targeted "ring" of members, heartbeat-based liveness, members sheet |
| 22 | **`ai_chat`** | Standalone multi-model AI chat: Markdown + code blocks, typewriter animation, persistent session drawer (Hive), model selector, usage tracking, voice dictation (`speech_to_text`), image attachments |
| 23 | **`ai_assistant`** | Caption autocomplete (Arabic / English / Auto), spell check, reply & comment suggestions, chat summaries (Short · Detailed · By Topic), tone/length preferences, quota card |
| 24 | **`notifications`** | Unified in-app notification center backed by FCM + Supabase |
| 25 | **`settings`** | 12 themes, English/Arabic language, biometric app lock, AI preferences, email/password management, account deletion with verification |
| 26 | **`reports`** | Report posts, comments, stories, messages, group messages, and users with 9 reason categories via a `submit_report` RPC |
| 27 | **`feedback`** | In-app feedback (bug, feature, inquiry, rating, appreciation, other) with optional image/voice attachment, status tracking, admin replies, and a rate-limit quota |
| 28 | **`support`** | Searchable Help & FAQ (English/Arabic JSON assets), Privacy Policy, Terms of Service |
| 29 | **`about_us`** | Product story, mission, feature grid, team, social links, and version footer |

<details>
<summary><b>🧩 Deep dive: Real-Time Chat & Multimedia Messaging</b></summary>

<br/>

- **Unified Attachment Sheet:** one bottom sheet for images, videos, documents, audio, GIFs, and stickers.
- **Voice notes:** chunked recording (`record`), live waveform rendering, playback via `audioplayers`.
- **Rich messaging tools:** in-line @mentions with live suggestions, smart link previews (`link-preview` Edge Function), message forwarding (`chat_forwarding`), star/pin, and a conversation shared-media drawer.
- **Reactions & stickers:** animated emoji reactions with fountain effects; the Sticker Studio lets users design and share public, friends-only, or private packs.

</details>

<details>
<summary><b>🖼️ Deep dive: Rich Media Editing & External Ingestion</b></summary>

<br/>

- **Image editor:** `pro_image_editor` behind a single `MediaEditorService` entry point used by staging screens; edits are optional and return `null` on cancel.
- **Video trimming:** `pro_video_editor` renders trimmed clips to a temp file (`VideoTrimmer`), with temp-file cleanup handled by `MediaCleanupService`.
- **Voice dictation:** `speech_to_text` powers hands-free input in the standalone AI Chat (live partial results, auto-resume between segments).
- **External sharing receiver:** `receive_sharing_intent` lets users share text, images, and media from other apps into Social Mate (cold-start and warm-start aware, only routed when a full session exists).
- **Deep linking:** `app_links` handles verified Android App Links on the project's Firebase Hosting domain and the `socialapp://` scheme used for OAuth callbacks. `IncomingLinkClassifier` separates auth callbacks from content links and plain shares so they never collide.

</details>

<details>
<summary><b>🎞️ Deep dive: Stories, Reels & Feed</b></summary>

<br/>

- **Stories:** text (gradient), image, and video stories; interactive viewer sheet; reaction fountain; direct chat replies.
- **Reels:** YouTube-sourced short videos played through a single active `YoutubePlayerController` (retired controllers are disposed in the background), served by a balanced-feed RPC with category preferences and an interleaver for the home rail.
- **Home feed:** real-time posts stream, post themes for text posts, full-screen media viewer, nested threaded comments with voice support.

</details>

<details>
<summary><b>🛡️ Deep dive: Social Graph, Discovery, Safety & Privacy</b></summary>

<br/>

- **Discover People:** recommendations based on mutual friends and mutual groups.
- **Connection lifecycle:** send, accept/reject, follow, unfollow, friendship status tracking.
- **Audience control:** per-content privacy (Public, Friends, Private) plus a custom audience picker for posts.
- **Blocked users:** dedicated UI plus server-level filtering.
- **Reporting:** a reusable report sheet targeting posts, comments, stories, messages, group messages, and users.
- **Biometric security & 2FA:** app-wide biometric gate (`local_auth`) and TOTP two-factor authentication with recovery codes.

</details>

<details>
<summary><b>🎨 Deep dive: Dynamic Theming Engine</b></summary>

<br/>

Twelve themes: **Ocean, Sunset, Forest, Midnight, Royal Gold, Ice Glass, Lavender, Carbon, Emerald, Nordic, Cyber Grape, Sahara.**
Each theme adapts primary colors, backgrounds, splash animations, and the app logo. The UI ships in **English and Arabic** with RTL-aware layout, and user-generated text direction is handled separately by `BidiTextHelper`.

</details>

---

## 🏗️ Architecture

### 1. Feature-First Architecture

```text
lib/
├── main.dart / app.dart  # Entry point, error zones, root providers
├── di/                   # Service & cubit providers
├── l10n/                 # Generated English / Arabic localizations
├── core/                 # Cross-cutting infrastructure (see below)
└── features/             # 29 self-contained business modules
    └── <feature>/
        ├── cubits/       # State management (BLoC / Cubit)
        ├── services/     # Data access & business logic
        ├── models/       # Entities & DTOs
        ├── views/        # Screens
        └── widgets/      # Feature-local components
```

Module internals vary slightly (some add `repository/`, `data/`, `helpers/`, or `utils/`), but the cubit → service/repository → Supabase flow is consistent. `core/` hosts the shared infrastructure:

| `lib/core/…` | Responsibility |
| --- | --- |
| `bootstrap/` | Three-phase startup, session data cleaner |
| `cache/` | Hive manager, snapshot store, media cache, eviction |
| `observability/` | Crash reporting facade, error classification, realtime diagnostics |
| `performance/` · `analytics/` · `infrastructure/` | Performance tracing, product analytics, service-health telemetry |
| `updates/` | Shorebird OTA update engine |
| `guards/` · `services/feature_flags/` | Remote app control gate, feature-flag engine |
| `services/` | Cloudinary, LiveKit tokens, FCM, call foreground service, permissions, network status |
| `notifications/` | Local/push notification dispatch, channels, tap handling, campaign pushes |
| `share_intent/` · `deep_link/` · `link/` | Incoming shares, deep links, link previews |
| `media_editor/` · `attachment/` · `audio/` | Image/video editing, attachment sheet, voice recording |
| `presence/` · `connectivity/` · `session/` | Presence, connectivity banner, session scope/guard |
| `design/` · `themes/` · `localization/` | Design tokens, 12 themes, English/Arabic |

### 2. Three-Phase Startup Bootstrap Pipeline

| Phase | Entry point | Responsibilities |
| :-: | --- | --- |
| **1** | `initializeCriticalBeforeRunApp()` | Bounded image cache, portrait lock, foreground-task communication port, back-button blocker for the remote-control gate, **Firebase Core**, **Observability** (Crashlytics + incident + session-crash reporters), then **Supabase + Hive + Settings in parallel**, then `ServiceHealthCoordinator.start()` |
| **2** | `runApp(buildApp())` | Immediate UI mount; `StartupTracker` records `main()` → first frame |
| **3** | `startCoreServicesBootstrap()` | Performance telemetry session, then `initializeCoreServices()`: stale call-busy flag reset, cold-start notification detection, share-intent + deep-link init, **Remote App Control**, **Feature Flags**, auth recovery/link handlers, cross-account cache guard, presence, realtime channel sampler, auth listener, product analytics, notifications and permission prompts |

Every non-critical step runs through a `_safely` wrapper that reports failures to Observability without blocking startup. `main.dart` installs the Flutter, platform, and zone error handlers **before** Firebase exists; `Observability` buffers early crashes until the real reporter is attached.

### 3. Offline-First & Cache Invalidation

- **`HiveCacheManager`**: in-flight future guard (no duplicate opens) and safe box opening with recovery from corrupted boxes; nine named boxes cover media cache, cache metadata, data snapshots, story reactions, reels preferences, starred messages, AI preferences, and AI chat sessions/messages.
- **`LocalSnapshotStore`**: JSON snapshots with an in-memory decoded cache for instant offline rendering of chats, groups, and posts; unreadable entries are dropped and an unopenable box is reset.
- **Tenant isolation:** `_guardAgainstCrossAccountCacheLeak` compares the cached owner id with the signed-in user at startup and clears all snapshots on mismatch; `SessionDataCleaner` wipes session data on sign-out.
- **Media cache eviction:** per-folder TTLs (stories 24 h, chats/groups 3 days, posts 7 days, avatars 30 days, default 1 day) and a 300 MB cap with LRU eviction down to 80 %.

### 4. Observability & Health Telemetry

- Centralized **`Observability`** facade that queues early crashes until Crashlytics is connected, fed by a composite of Crashlytics, incident, and session-crash reporters.
- **Error classification** with fixed policies (fatal, handled, network-as-breadcrumb, expected business errors ignored) and a **`TelemetryScrubber`** that keeps PII out of reports; user ids are hashed before being attached.
- **`RealtimeDiagnostics`** and **`RealtimeChannelSampler`** detect duplicate subscriptions, **zombie Supabase Realtime channels** after account switches, and channel pressure.
- RenderFlex overflows are reported as deduplicated non-fatal `layoutOverflow` events instead of crashes.

---

## 🛰️ Platform Infrastructure

Production-operations tooling that lives in `lib/core/`. All of it is **fail-safe by design**: it never throws into feature code and never blocks startup.

### 📦 Over-The-Air Updates (Shorebird Code Push)

`lib/core/updates/` wraps `shorebird_code_push` in `ShorebirdUpdateService`, with `UpdateCubit` as an optional presentation layer.

| Capability | Implementation |
| --- | --- |
| **Patch lifecycle** | State machine: `Initial → Checking → Available → Downloading → ReadyToInstall → ConfirmedRunning` (or `Failed`); a downloaded patch applies on the **next cold start**, the app is never restarted automatically |
| **Server-controlled policy** | `get_update_policy()` RPC: telemetry on/off, auto-check on/off, staging track on/off, block-during-calls, minimum check interval (default 60 min, bounds 5–1440); safe defaults apply if the server is unreachable |
| **Release tracks** | `stable` and `staging` (`SHOREBIRD_TRACK` build define); staging falls back to stable unless the policy enables it |
| **Safety rules** | No-op in debug builds and non-`shorebird release` builds; skips checking/downloading while the user is in a call; every call has timeouts |
| **Telemetry** | `patch_available`, `patch_downloaded`, `patch_installed`, `confirmed_running`, `update_failed` via `record_update_telemetry`, using a random per-install id and an offline ring buffer persisted to `SharedPreferences`; a patch is only "confirmed" after surviving 15 s without a crash |

> **Integration status:** in this codebase snapshot the engine is fully implemented and unit-structured, but `ShorebirdUpdateService.initialize()` and `UpdateCubit` are not yet invoked from the bootstrap pipeline or the DI providers. Releases are built with `shorebird release` (see [Getting Started](#-getting-started)); wiring the auto-check is tracked in the [Roadmap](#️-roadmap).

### 🩺 Service Health Coordinator

`ServiceHealthCoordinator` (`lib/core/infrastructure/`) is a passive, PII-free observer that aggregates one sample per service per minute and ships it through the `record_service_telemetry_batch` RPC.

| Signal source | What is measured |
| --- | --- |
| **Supabase Realtime** | Subscription state transitions, channel errors, reconnects per minute, liveness |
| **Cloudinary** | Upload success/failure and duration (user cancels are ignored) |
| **LiveKit** | Token acquisition result/latency and unexpected connection drops (benign disconnect reasons are filtered) |
| **AI Gateway** | Result, latency, and `degraded` (provider fallback); quota/validation errors count as healthy |
| **Hive cache** | Init time, box resets after corruption recovery, liveness |

Supabase DB, Supabase Auth, and FCM health are measured **server-side**; the client enum mirrors all eight service keys so both sides cannot drift. Samples are held in a bounded in-memory batcher (200 samples, 50 per batch, flushed every 60 s and on app pause; queue dropped while offline; nothing persisted), carry no user id, topic, URL, or payload, and support per-session sampling.

### ⏱️ Performance Monitoring & Tracing

`lib/core/performance/`:

- **`StartupTracker`**: cold (`main()` → first frame) and warm (resume → next frame) startup latency.
- **`SessionManager`**: random per-launch session id reported via `session_heartbeat`, with crash detection (live or discovered on next launch) and a **main-isolate stall detector** (≥ 5 s freeze, an ANR proxy).
- **`PerformanceHttpClient`**: wraps the HTTP client passed to `Supabase.initialize`, recording duration and outcome per request under low-cardinality names such as `rpc:get_feed` or `rest:posts` (no ids, query strings, or file names). HTTP < 500 counts as a reliable response; ≥ 500, timeouts, and connection errors are failures.
- **`PerformanceTracker`**: categories `api_rpc`, `upload`, `call_connect`, `message_delivery`; bounded queue (100) that preserves failures over successes, 30 s flush, exponential back-off, and "slow operation" breadcrumbs.

### 📊 Product Analytics & Offline Spooling

`lib/core/analytics/` is a privacy-first client with an offline queue:

- **Allow-listed events only** (`app_session_started`, `onboarding_completed`, `user_registered`, `profile_completed`, `first_message_sent`, `first_group_joined`, `first_post_created`, `meaningful_activation_achieved`, `feature_used`); there is no API for free text, names, emails, or message/post content.
- **Anonymous identity:** `SHA-256` of a random per-install token; the session id rotates per foreground session with a 30 s grace period.
- **Persistent queue:** written to `SharedPreferences` on every change, batches of 20, flushed every 30 s and on background, 200-event cap (oldest dropped), exponential back-off with jitter, de-duplication by event id, and `trackOnce` for lifecycle events.
- **Privacy switch:** disabling analytics stops collection, empties the queue, and rotates the anonymous id.

### 🛑 Remote App Control

`SystemControlService` + `SystemControlGate` fetch `get_app_system_status` on startup, resume, auth changes, and a 5-minute foreground poll, and can show a **maintenance screen** (with per-user bypass), a **forced-update dialog**, a **suspension screen**, and a broadcast **banner**. It fails open, so an offline cold start is never blocked.

### 🚩 Feature Flag Engine

`FeatureFlagService` + the pure-Dart `FeatureFlagEvaluator` provide client-side evaluation of flags fetched from `get_app_feature_flags`:

1. Kill switch → 2. enabled → 3. schedule window → 4. platform and environment targeting → 5. app-version range → 6. server-side whitelist → 7. deterministic percentage rollout (`sha256(salt:flag:identifier)` bucket 1–100, identical on every platform) → 8. default fallback.

Flags refresh on bootstrap, resume, sign-in/out, and a 5-minute poll; the last good payload is persisted so evaluation is fail-open offline, and the schedule window uses a server-corrected clock.

> **Integration status:** the engine is initialized during bootstrap and ready to use via `FeatureFlagService.instance.isEnabled`, but no feature module is gated by a flag yet.

---

## 📞 Calls Engine

A production-grade audio/video engine built on **LiveKit (WebRTC SFU)**.

| Capability | Implementation |
| --- | --- |
| **Media transport** | LiveKit rooms with `adaptiveStream` and `dynacast` enabled; join tokens are minted by the `generate-livekit-token` Edge Function (the LiveKit secret never ships in the client) |
| **Dual signaling** | Supabase Realtime (the `calls` / `group_calls` tables streamed to the callee, plus a per-user `ring_group_call` broadcast channel) **and** Firebase FCM pushes for background/terminated states |
| **Busy protection** | `IncomingCallNavigationGuard` holds a synchronous busy registry and mirrors it into `SharedPreferences` so the background FCM isolate also refuses to ring (stale flags expire after 4 h); `CallCubit` auto-rejects new calls while busy without disturbing the active one |
| **Android foreground service** | `flutter_foreground_task` keeps the call alive in the background; tapping the "Ongoing Call" notification expands the minimized call |
| **Picture-in-Picture** | `CallPipCubit` + overlay for a floating, minimized call window while browsing the app |
| **Group calls** | Adaptive participant stage with active-speaker highlight, targeted "ring" of members who have not joined, heartbeat-based liveness (stale after 2 minutes) |
| **Stale-call hygiene** | Ringing calls older than 45 s are filtered out, and a user's leftover ringing/accepted calls are cleaned up on start and before dialing |

### Call Message Bubbles

Calls are recorded in the conversation as call messages whose state moves through **ringing → ongoing → ended**, or **missed** when a call is rejected or never answered, so history stays consistent across devices.

### Call Signaling Flow (1-on-1)

```mermaid
sequenceDiagram
    autonumber
    actor Caller
    actor Callee
    participant DB as Supabase (calls table + Realtime)
    participant FCM as Firebase FCM
    participant LiveKit as LiveKit SFU

    Caller->>DB: Upsert call row (status: ringing)
    Caller->>FCM: Call push via send-notification (background / terminated)

    par Active App Flow
        DB-->>Callee: Realtime stream (ringing, < 45 s old)
    and Background Flow
        FCM-->>Callee: Incoming-call notification
    end

    Note over Callee: IncomingCallNavigationGuard (busy check)

    alt Callee Accepts
        Callee->>DB: status = accepted
        DB-->>Caller: Realtime status update
        Caller->>LiveKit: Join room (token from generate-livekit-token)
        Callee->>LiveKit: Join room (token from generate-livekit-token)
    else Callee Busy / Declines
        Callee->>DB: status = rejected
        DB-->>Caller: Call ended (shown as missed)
    end
```

Group calls follow the same pattern with a `group_calls` row, a `call` message in the group chat, an FCM dispatch to members, and the `ring_group_call` broadcast for re-ringing users who are already online.

---

## 🤖 AI Gateway

All AI features go through a single Supabase **Edge Function (`ai-gateway`)** that the app calls with an `action` and a payload.

- **Providers:** Google Gemini · Groq (Llama) · OpenRouter. The user's chosen model is sent as `preferred_provider`; the gateway reports back which provider and model actually answered.
- **Fallback awareness:** responses carry a `degraded` flag when a fallback provider answered, which feeds the service-health pipeline.
- **Multimodal:** image + text input; the client tracks vision capability per provider (Groq is treated as text-only).
- **Quota & usage:** quota snapshots and token counts are returned to the client (`AiUsageSnapshot`, usage cubit/card).
- **Language-aware:** the UI language is sent as the `x-user-language` header.

### Gateway Actions

`autocomplete_caption` · `spell_check` · `reply_suggestion` · `comment_suggestions` · `chat_summary_short` · `chat_summary_detailed` · `chat_summary_topic`

### In-App AI Experiences

| Experience | Details |
| --- | --- |
| **Caption autocomplete** | Configurable language: Arabic, English, or Auto |
| **Comment & reply suggestions** | Tone and length preferences |
| **Chat summarization** | Short, Detailed, By-Topic |
| **Standalone AI Chat** | Markdown and code-block rendering, typewriter animation, persistent session drawer (Hive), model selector, usage/quota card, image attachments, voice dictation |

> The Edge Function source is not part of this repository snapshot; the description above reflects the client contract.

---

## 🛠️ Tech Stack

| Layer | Technology |
| --- | --- |
| **Framework** | Flutter 3.x · Dart `^3.7.2` |
| **State management** | `flutter_bloc` (BLoC / Cubit) |
| **Backend** | Supabase (`supabase_flutter`): Postgres, Realtime, Auth (incl. MFA), Storage, Edge Functions, RPCs |
| **Authentication** | Supabase Auth · `google_sign_in` · `flutter_facebook_auth` · Supabase OAuth (Facebook, Microsoft) |
| **Push & crash reporting** | `firebase_messaging` · `firebase_crashlytics` · `flutter_local_notifications` |
| **Real-time media** | `livekit_client` (WebRTC SFU) · `flutter_foreground_task` |
| **AI** | Gemini · Groq · OpenRouter via the `ai-gateway` Edge Function · `speech_to_text` |
| **Networking** | `dio` (uploads, downloads, GIFs, link previews) · `http` (wrapped by `PerformanceHttpClient`) |
| **Media CDN** | Cloudinary (unsigned uploads via Dio) |
| **Media editing & capture** | `pro_image_editor` · `pro_video_editor` · `record` · `audioplayers` · `video_player` · `youtube_player_iframe` · `video_thumbnail` · `gal` |
| **Local storage** | Hive (`hive`, `hive_flutter`) · `shared_preferences` |
| **OTA updates** | `shorebird_code_push` (Shorebird) |
| **Deep links & sharing** | `app_links` · `receive_sharing_intent` · `share_plus` |
| **Security** | `local_auth` biometrics · TOTP 2FA |
| **UI** | `lottie` · `shimmer` · `flutter_markdown_plus` · `flutter_highlight` · `story_view` · `flutter_staggered_grid_view` |
| **Localization** | `flutter_localizations` · `intl` · English & Arabic (IBM Plex Sans Arabic, Inter) |
| **Testing & tooling** | `flutter_test` · `bloc_test` · `mocktail` · `fake_async` · `integration_test` · `build_runner` |

---

## 🚀 Getting Started

### Prerequisites

| Requirement | Version / Notes |
| --- | --- |
| Flutter SDK | 3.x stable with Dart `^3.7.2` (CI pins Flutter `3.44.3`) |
| Android | `minSdk 24`, `targetSdk 36`, JDK 17 for Gradle builds |
| iOS | Code paths and tooling configuration exist (icons, splash, notification options), but Firebase iOS registration, Apple Sign-In, and CI builds are Android-only at present |
| Supabase project | Auth (with MFA), Realtime, Storage, Edge Functions, and the RPCs/tables the client calls |
| Firebase project | FCM + Crashlytics (`google-services.json`, `lib/firebase_options.dart`) |
| LiveKit | Credentials configured **server-side** for the `generate-livekit-token` Edge Function |
| Cloudinary account | Cloud name & unsigned upload preset |
| Giphy API key | For the GIF picker |

### Environment Reference

Secrets are injected at build time with `--dart-define-from-file=.env` and read by `AppSecrets` (never commit real values):

| Key | Description |
| --- | --- |
| `SUPABASE_URL` | Your Supabase project URL |
| `SUPABASE_ANON_KEY` | Public anon key for client access |
| `CLOUDINARY_CLOUD_NAME` | Cloudinary cloud identifier |
| `CLOUDINARY_UPLOAD_PRESET` | Unsigned upload preset for media |
| `FCM_PROJECT_ID` | Firebase project id used for push delivery |
| `GIPHY_API_KEY` | Giphy key for the GIF picker |

Optional build-time defines: `APP_ENV`, `APP_VERSION`, `BUILD_NUMBER`, `COMMIT_SHA`, `SHOREBIRD_TRACK`, `PERF_TELEMETRY` (enable performance telemetry in debug), and `STORE_URL` (forced-update target).

> ⚠️ `.env.example` and `AppSecrets` still contain legacy `ZEGO_*` entries that no code path uses; LiveKit is the calling engine.

### Backend Contract

The client expects these **Edge Functions**: `ai-gateway`, `generate-livekit-token`, `send-notification`, `link-preview`, `delete-media-asset`. It also relies on Supabase RPCs such as `get_app_system_status`, `get_app_feature_flags`, `get_update_policy`, `record_update_telemetry`, `record_service_telemetry_batch`, `log_performance_batch`, `session_heartbeat`, `log_analytics_events`, `get_balanced_reels_feed`, `search_reels`, `submit_report`, and `get_my_feedback_quota`. Database migrations and Edge Function sources are not included in this repository snapshot.

### Setup Steps

**1. Clone the repository**

```bash
git clone https://github.com/Ahmedatef5O5/Social-Media-App.git
cd Social-Media-App
```

**2. Install dependencies**

```bash
flutter pub get
```

**3. Configure Firebase**

Place `google-services.json` in `android/app/` and generate `lib/firebase_options.dart` (see `firebase.json` for the registered project configuration).

**4. Provision the backend**

Create the Supabase project, deploy the Edge Functions and database objects listed under [Backend Contract](#backend-contract), and configure the LiveKit and AI-provider secrets as Edge Function secrets.

**5. Add secrets**

```bash
cp .env.example .env   # then fill in the keys from the table above
```

**6. Run or build**

```bash
flutter run --dart-define-from-file=.env

flutter build apk --release --split-per-abi --dart-define-from-file=.env
flutter build appbundle --release --dart-define-from-file=.env
```

**7. (Optional) Release with Shorebird for OTA patching**

```bash
shorebird release android --artifact=apk -- --dart-define-from-file=.env --dart-define=APP_ENV=production
```

### Quality Gates & CI

| Stage | What runs |
| --- | --- |
| **CI (`ci.yml`)** | `dart format` check → `flutter analyze --no-fatal-infos` → `flutter test --coverage` + critical-path coverage gate (`tool/check_coverage.dart`) → Android build validation |
| **Release (`release.yml`)** | Manual workflow that re-runs the gates and builds signed AAB / split APKs; Play Store upload is intentionally not automated |
| **Dependabot** | Weekly grouped `pub` and GitHub Actions updates |

Tests live in `test/` (analytics, cache eviction, deep links, feature flags, system control, service health, observability, performance, presence, AI chat, auth, 2FA, reels pool, and more) plus `integration_test/critical_flows_test.dart`.

---

## 🗺️ Roadmap

- [x] 29 core feature modules
- [x] LiveKit calling engine with dual signaling and foreground service
- [x] Multi-provider AI gateway
- [x] Offline-first snapshot cache with tenant isolation
- [x] Observability, performance, analytics, and service-health pipelines
- [x] Remote app control (maintenance, forced update, suspension, banner)
- [x] CI quality gates with critical-path coverage
- [ ] Wire the Shorebird updater into the bootstrap pipeline (engine implemented)
- [ ] Gate feature rollouts with the feature-flag engine (engine implemented)
- [ ] Apple Sign-In and iOS Firebase configuration
- [ ] Automated Play Store upload

---

<p align="center">
  Made with ❤️ using Flutter · <b>Social Mate</b> — Connect · Share · Discover · Belong
</p>
