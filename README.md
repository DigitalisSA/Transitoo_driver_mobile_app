# Transitoo Driver App

> **Driver-Facing Transport & Delivery Application** — A Flutter-based mobile client for Transitoo drivers. Enables drivers to go online, accept delivery/transport requests, navigate with voice-guided turn-by-turn directions, manage earnings via a wallet, complete KYC verification, and track trips in real time.

---

## 📖 Table of Contents

- [Overview](#overview)
- [Features](#features)
- [System Design](#system-design)
- [Flutter Architecture](#flutter-architecture)
- [Folder Structure](#folder-structure)
- [Tech Stack](#tech-stack)
- [Services & API Integration](#services--api-integration)
- [Authentication & Role Gating](#authentication--role-gating)
- [Background Location Tracking](#background-location-tracking)
- [Driving Mode & Voice Navigation](#driving-mode--voice-navigation)
- [Real-Time Notifications](#real-time-notifications)
- [Localization & Internationalization](#localization--internationalization)
- [Theme & Design System](#theme--design-system)
- [Getting Started](#getting-started)
- [Project Conventions](#project-conventions)
- [License](#license)

---

## 📱 Overview

The **Transitoo Driver App** is the driver-facing mobile application of the Transitoo platform — a multi-service transport and mobility ecosystem. Built with **Flutter** (Dart SDK ^3.7.0), it empowers drivers to manage their availability, accept incoming delivery/transport requests, navigate to pickup and drop-off points with voice guidance, track earnings through an integrated wallet, and complete KYC (Know Your Customer) document verification.

The app communicates with seven backend microservices (Driver Service, Vehicle Service, IAM/Auth Service, Profiler Service, Orders Service, Wallet Service, Notification Service) over REST APIs, maintains a persistent background location heartbeat via a native Android foreground service, and delivers order alerts via local notifications and audio cues.

---

## ✨ Features

| Category | Features |
|----------|----------|
| **Authentication** | Email/password login with OTP 2FA support, role-based access control (DRIVER / DRIVER_FREELANCE only), token persistence, logout with vehicle cache cleanup |
| **Availability & Tracking** | Set online/offline status, background GPS tracking via Android foreground service, 5-second heartbeat to driver service, live location updates while online |
| **Request Management** | Incoming order request alerts (audio + visual), accept/reject dispatch, multi-request alert modal, order pickup and delivery completion, order cancellation with reasons |
| **Navigation** | Voice-guided turn-by-turn navigation (flutter_tts), localized instructions (EN/FR), route polyline rendering, custom map markers, OSM-based mapping (flutter_map) |
| **Earnings & Wallet** | Wallet balance lookup, deposit transactions, points configuration, wallet onboarding flow, transaction history |
| **KYC Verification** | Document upload (photos/gallery), KYC status check, document verification flow, KYC status screen |
| **Vehicle Management** | Vehicle profile, document tiles, photo gallery, identity card, specifications grid, status card, vehicle cache management |
| **Profile** | Driver profile view and edit, profile screen with personal details |
| **Notifications** | Local notifications, order alert sounds (audioplayers), real-time notification service |
| **Localization** | English and French support, localized background service notifications, TTS voice language switching |

---

## 🏗️ System Design

The driver app follows a **layered architecture** optimized for driver workflows: background location tracking persists even when the app is killed, while the foreground UI handles request acceptance, navigation, and earnings.

```
┌─────────────────────────────────────────────────────────────────┐
│                     PRESENTATION LAYER                          │
│  (lib/screens/ + lib/core/widgets/)                             │
│  Screens → Widgets → setState / LanguageService notifier        │
└─────────────────────────────────────────────────────────────────┘
                              ↕
┌─────────────────────────────────────────────────────────────────┐
│                     BUSINESS LOGIC LAYER                        │
│  (lib/core/services/)                                           │
│  AuthService · BackgroundLocationService · DrivingModeService · │
│  OrderService · TripService · WalletService · VehicleService ·  │
│  KycService · NotificationService · LocationService · ...       │
└─────────────────────────────────────────────────────────────────┘
                              ↕
┌─────────────────────────────────────────────────────────────────┐
│                     DATA / NETWORK LAYER                        │
│  REST APIs (http) · SharedPreferences · Geolocator ·            │
│  flutter_background_service · flutter_tts · audioplayers        │
└─────────────────────────────────────────────────────────────────┘
                              ↕
┌─────────────────────────────────────────────────────────────────┐
│                     EXTERNAL SERVICES                           │
│  TDS (Driver) · TOS (Orders) · TVS (Vehicle) · TIAM (IAM) ·    │
│  TPS (Profiler) · TWS (Wallet) · TNOT (Notification)            │
│  Flutter Background Service · OpenStreetMap (OSM)               │
└─────────────────────────────────────────────────────────────────┘
```

### Key Design Decisions

1. **Background foreground service** — `flutter_background_service` runs a native Android foreground service that sends GPS location updates every 5 seconds (heartbeat) even when the app is backgrounded or screen is locked. Required by the backend before a driver can be set to AVAILABLE.
2. **Role-based access control** — `AuthService.login()` enforces that only `DRIVER` or `DRIVER_FREELANCE` roles can use the app; all other roles are rejected with an account-locked error.
3. **State management via LanguageService** — Locale changes trigger a full `MaterialApp` rebuild via `StatefulWidget.setState()` listening on `LanguageService.instance.localeNotifier`.
4. **Driving mode voice navigation** — `DrivingModeService` uses `flutter_tts` for turn-by-turn voice guidance with localized instructions (EN keeps OSRM English text; FR is rebuilt from maneuver fields). Uses QUEUE_FLUSH so TTS never overlaps or blocks GPS ticks.
5. **Direct HTTP service pattern** — Each domain service (`OrderService`, `TripService`, `WalletService`, etc.) makes direct `http` calls with bearer token auth; no centralized ApiClient wrapper.
6. **Token persistence** — Auth token stored in `SharedPreferences` (not encrypted secure storage), cleared on logout along with vehicle cache.
7. **KYC gate** — Post-login flow checks KYC status and routes drivers to document upload if verification is incomplete.

---

## 📂 Folder Structure

```
driver_app/
├── android/                  # Android platform project (Gradle, build config)
├── assets/
│   └── images/               # Static image assets
├── ios/                      # iOS platform project (Xcode, CocoaPods)
├── linux/, macos/, windows/  # Desktop platform projects
├── lib/
│   ├── main.dart             # App entry point, location permission, language init,
│   │                        # background service config, MaterialApp build
│   ├── core/
│   │   ├── constants/
│   │   │   └── api_constants.dart   # All REST endpoints & timeouts (TDS, TVS, TIAM,
│   │   │                             TPS, TOS, TWS, TNOT)
│   │   ├── l10n/
│   │   │   └── app_localizations.dart   # Generated localization (EN/FR)
│   │   ├── models/
│   │   │   ├── driver_request.dart      # Incoming request model
│   │   │   ├── order_details.dart       # Order detail model
│   │   │   └── vehicle_model.dart       # Vehicle data model
│   │   ├── services/
│   │   │   ├── auth_service.dart             # Login (OTP), role gate, token mgmt
│   │   │   ├── background_location_service.dart # Android FG service + GPS heartbeat
│   │   │   ├── device_service.dart           # Device info collection
│   │   │   ├── driver_service.dart           # Driver profile & online status
│   │   │   ├── driving_mode_service.dart     # Voice nav + TTS driving mode
│   │   │   ├── geocoding_service.dart        # Reverse geocoding
│   │   │   ├── home_data_service.dart        # Home screen data
│   │   │   ├── kyc_cache_service.dart        # KYC document caching
│   │   │   ├── kyc_service.dart              # KYC status & document upload
│   │   │   ├── language_service.dart         # Locale management (EN/FR)
│   │   │   ├── location_service.dart         # Location helpers
│   │   │   ├── navigation_service.dart       # Global navigator key
│   │   │   ├── notification_service.dart     # Local notifications
│   │   │   ├── order_alert_sound_service.dart# Order alert audio cues
│   │   │   ├── order_service.dart            # Accept/pickup/deliver/cancel orders
│   │   │   ├── points_gate_service.dart      # Wallet points gating
│   │   │   ├── request_address_resolver.dart # Address resolution for requests
│   │   │   ├── request_manager.dart          # Incoming request state
│   │   │   ├── request_queue_manager.dart    # Request queue handling
│   │   │   ├── route_service.dart            # Route/polyline computation
│   │   │   ├── stats_service.dart            # Driver statistics
│   │   │   ├── trip_service.dart             # Trip lifecycle management
│   │   │   ├── user_service.dart             # User/session data persistence
│   │   │   ├── vehicle_service.dart          # Vehicle CRUD & cache
│   │   │   └── wallet_service.dart           # Wallet balance & deposits
│   │   ├── theme/
│   │   │   ├── app_colors.dart        # Fleet Precision design palette
│   │   │   └── app_typography.dart
│   │   ├── utils/
│   │   │   └── currency_formatter.dart
│   │   └── widgets/
│   │       ├── bottom_nav_bar.dart
│   │       ├── custom_button.dart
│   │       ├── custom_input_field.dart
│   │       ├── main_layout.dart
│   │       ├── multi_request_alert_modal.dart
│   │       ├── points_gate_modal.dart
│   │       ├── request_alert_modal.dart
│   │       ├── request_map_screen.dart
│   │       ├── map/
│   │       │   ├── osm_map_styles.dart
│   │       │   └── pro_map_markers.dart
│   │       └── vehicle/
│   │           ├── vehicle_document_tile.dart
│   │           ├── vehicle_empty_state.dart
│   │           ├── vehicle_error_state.dart
│   │           ├── vehicle_hero_card.dart
│   │           ├── vehicle_identity_card.dart
│   │           ├── vehicle_loading_skeleton.dart
│   │           ├── vehicle_photo_gallery.dart
│   │           ├── vehicle_specifications_grid.dart
│   │           └── vehicle_status_card.dart
│   └── screens/
│       ├── splash_screen.dart
│       ├── login_screen.dart
│       ├── otp_verification_screen.dart
│       ├── post_login_loading_screen.dart
│       ├── home_screen.dart
│       ├── kyc_status_screen.dart
│       ├── kyc_upload_screen.dart
│       ├── profile_screen.dart
│       ├── vehicle_screen.dart
│       ├── wallet_screen.dart
│       ├── wallet_onboarding_screen.dart
│       ├── photo_viewer_screen.dart
│       └── active_delivery_screen.dart
├── pubspec.yaml              # Flutter dependencies & assets
├── analysis_options.yaml     # Dart analyzer lint rules (flutter_lints)
├── fiel.json                 # Firebase configuration
├── README.md
└── .gitignore
```
---

## 🛠️ Tech Stack

| Layer | Technology | Version | Purpose |
|-------|-----------|---------|---------|
| **Framework** | Flutter SDK | stable | Cross-platform UI toolkit |
| **Language** | Dart | ^3.7.0 | Application logic |
| **State Management** | setState + LanguageService | — | Locale-driven UI rebuilds |
| **HTTP Client** | http | ^1.6.0 | REST API calls |
| **Maps** | flutter_map | ^8.3.0 | OpenStreetMap rendering |
| **Maps (Geo)** | latlong2 | ^0.9.1 | LatLng coordinates |
| **Maps (Polyline)** | flutter_polyline_points | ^3.1.0 | Route polyline decoding |
| **Local Storage** | shared_preferences | ^2.5.3 | Token & driver state persistence |
| **Background Location** | flutter_background_service | ^5.1.0 | Native Android foreground GPS service |
| | flutter_background_service_android | ^6.3.1 | Android-specific background service |
| **Push / Local Notifications** | flutter_local_notifications | ^19.5.0 | Heads-up & order alert notifications |
| **Location** | geolocator | ^14.0.2 | GPS position & permissions |
| **Network Info** | network_info_plus | ^7.0.0 | Connectivity status |
| **Device Info** | device_info_plus | ^12.4.0 | Device identification |
| **Media** | image_picker | ^1.2.1 | Photo / document selection |
| **URLs** | url_launcher | ^6.3.2 | Open links / phone |
| **Voice Navigation** | flutter_tts | ^4.2.0 | Text-to-speech driving directions |
| **Audio Alerts** | audioplayers | ^6.1.0 | Order request sound cues |
| **Utilities** | uuid | ^4.5.3 | Unique identifiers |
| | google_fonts | ^6.3.2 | Inter font family |
| | flutter_lucide | ^1.11.0 | Icon set |
| | intl | (via l10n) | Localization formatting |
| **Localization** | flutter_localizations | sdk | Flutter built-in i18n |
| **Dev Linting** | flutter_lints | ^5.0.0 | Recommended Dart lint rules |

---

## 🔌 Services & API Integration

The app integrates with seven backend microservices. All endpoints are centralized in `lib/core/constants/api_constants.dart`.

| Service | Base URL | Responsibility |
|---------|----------|----------------|
| **TDS (Driver Service)** | `https://tds.digitalissa.com` | Driver profile, online status, availability, device registration |
| **TVS (Vehicle Service)** | `https://tvs.digitalissa.com` | Vehicle CRUD, details, documents |
| **TIAM (IAM Service)** | `http://tiam.digitalissa.com` | Driver login, KYC documents |
| **TPS (Profiler Service)** | `https://tps.digitalissa.com` | Driver KYC document status check |
| **TOS (Orders Service)** | `https://tos.digitalissa.com` | Order lifecycle (assign, pickup, deliver, cancel) |
| **TWS (Wallet Service)** | `https://tws.digitalissa.com` | Wallet balance, deposits, points config |
| **TNOT (Notification Service)** | `https://tnot.digitalissa.com` | Client notifications (order accepted) |

### Key Service Responsibilities

- **`AuthService`** — Email/password login with optional OTP 2FA, role gating (DRIVER / DRIVER_FREELANCE only), token persistence in SharedPreferences, logout cleanup.
- **`BackgroundLocationService`** — Configures and manages the Android foreground service; sends GPS location heartbeat every 5 seconds to the driver device endpoint; persists credentials and online state.
- **`OrderService`** — Fetch orders, assign driver to order, get order details, cancellation reasons, cancel/reject orders, mark pickup and delivery.
- **`TripService`** — Trip lifecycle management for active deliveries.
- **`WalletService`** — Wallet balance lookup, deposit transactions, points configuration.
- **`KycService`** — KYC status check, document upload for driver verification.
- **`VehicleService`** — Vehicle profile management, photo gallery, document tiles.
- **`DrivingModeService`** — Voice-guided turn-by-turn navigation with flutter_tts, localized maneuver instructions.
- **`NotificationService`** — Local notifications for order alerts and status changes.
- **`OrderAlertSoundService`** — Audio cues for incoming order requests using audioplayers.

---

## 🔐 Authentication & Role Gating

- **Login flow**: Email/password authentication against TIAM (`/login`), with optional OTP two-factor authentication. The server may return `requiresOtp: true` if a verification code is needed.
- **Role-based access control**: Only drivers with role `DRIVER` or `DRIVER_FREELANCE` are permitted to use the app. Any other role is rejected with an `account_locked` error and an actionable message.
- **Token persistence**: Auth token stored in `SharedPreferences`; loaded on app start to restore session.
- **Error taxonomy**: All HTTP and network errors are categorized into user-friendly types (`network_unreachable`, `server_timeout`, `invalid_credentials`, `too_many_attempts`, `account_locked`, `server_error`, `unknown`) so the UI never exposes raw status codes or HTML error pages.
- **Logout**: Stops the background location service, clears the auth token, clears the user session, and invalidates the vehicle cache so the next driver never sees the previous driver's vehicle data.

---

## 📍 Background Location Tracking

The driver app runs a **native Android foreground service** (`flutter_background_service`) that continuously tracks the driver's GPS location even when the app is backgrounded or the screen is locked.

### How it works

1. **Configuration** (`BackgroundLocationService.configure()`) — Initializes the notifications plugin, creates a localized notification channel, and configures the background service plugin with entry points for Android and iOS.
2. **Heartbeat** — Once started, the service sends a GPS location update to the driver device endpoint every **5 seconds**, even when stationary. Significant-movement updates are throttled to 10 seconds to conserve battery.
3. **Backend requirement** — The driver service requires at least one device heartbeat before accepting `availability=AVAILABLE`. A foreground heartbeat is sent immediately when the driver goes online.
4. **MIUI/EMUI safety** — The foreground notification title/content is set **once** on service connect (not on every location update) to avoid triggering a second `startForeground()` that can crash on Xiaomi/EMUI devices.
5. **Localization** — Notification strings (title, content, channel name, description) are loaded from `AppLocalizations` based on the persisted language preference, working even in background isolates without a `BuildContext`.
6. **Lifecycle** — Start/stop is driven by the driver's online/offline toggle; logout stops the service and clears credentials.

---

## 🗣️ Driving Mode & Voice Navigation

The `DrivingModeService` provides voice-guided, turn-by-turn navigation for active deliveries using `flutter_tts`.

### Capabilities

- **Step-by-step guidance** — Consumes a list of `RouteStep` objects (from `RouteService`) and announces each maneuver as the driver approaches.
- **Distance-based announcements** — Triggers voice cues at configurable thresholds (1 km, 500 m, 200 m, 100 m, 50 m) based on remaining step distance.
- **Localized instructions** — English keeps OSRM's native English maneuver text; French is rebuilt from maneuver fields (`maneuverType`, `maneuverModifier`, `roadName`) so screen text and voice output always match.
- **TTS configuration** — Speech rate 0.52, volume 1.0, pitch 1.0, `awaitSpeakCompletion(false)` to prevent pipeline blocking. Uses `QUEUE_FLUSH` so each new utterance replaces any in-progress speech — never overlaps.
- **Throttling** — Non-force announcements are rate-limited to one per 3 seconds to avoid spamming the driver.
- **Mute support** — A mute flag silences ongoing announcements without ending the navigation session.
- **Arrival detection** — When the driver reaches within 25 meters of the final `arrive` step, the session ends and the `onArrival` callback notifies the screen to exit driving mode.

### Language switching

`setLanguage('fr-FR')` / `setLanguage('en-US')` configures the TTS engine voice; `displayInstruction()` returns localized text for the on-screen maneuver card.

---

## 📬 Real-Time Notifications

The driver app uses local notifications and audio cues to alert drivers of incoming orders and status changes.

- **`NotificationService`** — Manages local notifications for order updates and driver status changes.
- **`OrderAlertSoundService`** — Plays audio cues via `audioplayers` when a new order request arrives, ensuring the driver hears the alert even when focused on the road.
- **`multi_request_alert_modal.dart` / `request_alert_modal.dart`** — Full-screen modal overlays that present incoming dispatch requests with accept/reject actions.
- **Background service notification** — The foreground location service maintains a persistent notification so the system does not kill the GPS tracking process.

---

## 🌐 Localization & Internationalization

- **Supported locales**: English (`en`) and French (`fr`).
- **Provider**: `LanguageService` (singleton) holds the active locale and exposes a `ValueNotifier` (`localeNotifier`) that the `TransitooDriverApp` StatefulWidget listens to, triggering a full `MaterialApp` rebuild on language change.
- **Delegates**: `AppLocalizations.delegate` plus Flutter's global Material, Widgets, and Cupertino localizations.
- **Translations**: All strings managed in generated `lib/core/l10n/app_localizations.dart`.
- **Background isolate support**: The background location service reads the persisted `app_language` preference and constructs `AppLocalizations(Locale(code))` directly, so notification text stays localized even without a `BuildContext`.
- **TTS language**: `flutter_tts` voice is set to `fr-FR` or `en-US` matching the selected language.

---

## 🎨 Theme & Design System

The app follows the **Fleet Precision** design system, centralized in `lib/core/theme/`:

- **Primary brand color**: Deep Navy (`0xFF071B4D`)
- **Secondary / action color**: Fleet Green (`0xFF1FAF38`)
- **Accent / alert color**: Nav Orange (`0xFFFF7A00`)
- **Typography**: Inter body text + Manrope headlines (via `google_fonts`)
- **Material Design 3** with custom `ColorScheme.fromSeed`
- **Surface palette**: Layered surface colors for elevation and depth
- All colors are defined as `static const` in `AppColors` to guarantee consistency across screens.

---

## 🚀 Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.7.0+)
- Dart SDK (bundled with Flutter)
- Android Studio / Xcode (for platform builds)
- A Firebase project with `fiel.json` configuration
- Android emulator or physical device with location services enabled (required for background GPS tracking)

### Installation

```bash
# 1. Clone the repository
git clone <repository-url>
cd driver_app

# 2. Install dependencies
flutter pub get

# 3. Verify Flutter setup
flutter doctor

# 4. Run the app
flutter run
```

### Supported Platforms

- Android (minimum SDK per `build.gradle.kts`) — primary target with full background service support
- iOS
- Web, Linux, macOS, Windows (project configured, primarily developed for mobile)

### Build for Release

```bash
flutter build apk --release      # Android APK
flutter build ios --release      # iOS (requires macOS + Xcode)
flutter build web --release      # Web
```

### Android-Specific Notes

- The app uses `flutter_background_service` which requires a foreground service notification. Ensure `POST_NOTIFICATIONS` permission is granted on Android 13+.
- Location permission (`ACCESS_FINE_LOCATION`) is required at runtime; the app requests it on startup and opens app settings if permanently denied.
- Background location tracking works best on physical devices; emulators may have limited GPS simulation.

---

## 📐 Project Conventions

When contributing to this project, please follow these conventions:

1. **API endpoints**: Add all new endpoints to `lib/core/constants/api_constants.dart` — never hardcode URLs in services.
2. **Authentication**: Only `DRIVER` and `DRIVER_FREELANCE` roles are allowed; enforce the role gate in `AuthService.login()`.
3. **Background service**: When modifying location tracking behavior, ensure the foreground notification title/content is set only once on connect (not per GPS tick) to avoid MIUI/EMUI crashes.
4. **Driving mode**: Never block GPS ticks — TTS uses `QUEUE_FLUSH` and fire-and-forget invocation; `_processing` flag prevents overlapping work.
5. **State management**: Locale changes trigger a full `MaterialApp` rebuild via `LanguageService.instance.localeNotifier` + `setState()`.
6. **Error handling**: Categorize errors into the `AuthService` error taxonomy; never show raw status codes or HTML to the user.
7. **Translations**: All user-facing strings go through `AppLocalizations`; background service strings must work without a `BuildContext`.
8. **Lint rules**: The project uses `package:flutter_lints/flutter.yaml`. Run `flutter analyze` before committing.
9. **Commit messages**: Use conventional commits (e.g., `feat:`, `fix:`, `chore:`, `docs:`).

---

## 📄 License

This project is part of the Transitoo platform. All rights reserved.

---

*Generated for the Transitoo Driver App — Flutter driver client for transport & delivery services.*
