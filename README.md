# ZT-300AB Meter

| Windows | Android |
|---|---|
| ![ZT-300AB Meter Windows](images/preview-windows.jpg) | ![ZT-300AB Meter Android](images/preview-android.jpg) |

## English

### What is it and what can you use it for?

**ZT-300AB Meter** is a clean, offline desktop (Windows) and mobile (Android) companion app for the **ZOYI / BSIDE ZT-300AB** Bluetooth Low Energy multimeter. It replaces incomplete or poorly translated vendor apps with a fast, ad-free tool that works without cloud accounts.

**Real-life use cases:**
- **Battery charging / discharging logs:** Connect to your multimeter on a Windows PC or Android phone, watch the voltage curve live, and record hours of samples locally.
- **Spotting brief spikes or drops:** Use the time-window selector (`30 s` to `15 min` or `All`) and the interactive zoom slider / mouse wheel to inspect a few seconds of data inside a long recording.
- **Bench measurements (V, A, Ω, F, Hz, °C/°F):** Large digital readout, automatic unit scaling (`mV` -> `V`, `kΩ` -> `Ω`), session MIN/MAX/AVG statistics, and an optional absolute-value alert threshold.
- **Cross-device CSV workflow:** Record on your Android phone in the garage, export to CSV, and open the CSV on your Windows workstation to zoom and export a PNG chart.

> **Safety notice:** This software only displays and logs frames sent by the meter. Always follow the multimeter's physical safety ratings. It has not been certified for safety-critical or medical applications.

### Features (v0.2.0)

- **BLE discovery & auto-reconnect:** Scans for `BDM*` / `FFF0` devices and remembers the last meter.
- **Responsive layout:** Two-column workstation layout on desktop (`1180x820` default, resizable) and single-column layout on phones.
- **Interactive chart (`fl_chart`):** `30 s`, `1 min`, `5 min`, `15 min`, `All` views, `RangeSlider` zoom, mouse-wheel zoom and drag-pan, pause/freeze without losing data when probes are disconnected, and tooltip clamping inside the chart area.
- **Export & Import:** One-click **Export PNG**, **Export CSV**, and **Import CSV** (supports both `;` and `,` delimiters), plus background session recording (`JSON Lines`) with **Session History**.
- **Temperature & modes:** Supports DC/AC, resistance, capacitance, frequency, diode, continuity, hold, rel, overload (`OL`), and thermocouple temperature (`°C` / `°F`).
- **PL / EN & Dark / Light themes:** Instant language and theme toggle.

### Method 1: Ready-to-use binaries (Releases)

1. Download the latest release asset from the **Releases** page:
   - Windows: `zt300ab-meter-windows-portable.zip` (extract to a folder and run `zt300ab_meter.exe`).
   - Android: `zt300ab-meter-android.apk` (install on your phone and grant Bluetooth permissions).
2. Turn on Bluetooth on the meter (long-press the BLE button) and on your PC/phone.
3. Click **Find meter**, then **Connect**.

### Method 2: Build from source

1. Install Flutter SDK, Visual Studio Build Tools (C++ desktop workload for Windows), and Android SDK / JDK 17 (for Android).
2. Run `scripts/build.ps1 -Target windows`, `-Target android`, or `-Target all`.
3. For release Android signing, create `android/key.properties` (ignored by Git) pointing to your `.jks` keystore; without it, Gradle falls back to the debug key.

### Method 3: AI Agent Setup (Prompt & Go)

> Help me build and verify ZT-300AB Meter from this repository for my Windows PC or Android phone. First check my Flutter/Windows/Android toolchain, explain required Bluetooth permissions in plain language, and only build or sign when I confirm.

---

## Polski

### Do czego służy i kiedy się przydaje?

**ZT-300AB Meter** to lekka, działająca w 100% offline aplikacja dla **Windows** i **Androida** do obsługi multimetru Bluetooth **ZOYI / BSIDE ZT-300AB**. Zastępuje niepełne lub słabo przetłumaczone chińskie aplikacje przejrzystym narzędziem bez chmury i reklam.

**Przykłady zastosowań z życia:**
- **Obserwacja ładowania lub rozładowania ogniw:** podłącz miernik do komputera lub telefonu, obserwuj krzywą napięcia na żywo i nagrywaj długie sesje lokalnie na dysk.
- **Wyłapywanie krótkich pików i spadków:** włącz okno `30 s` - `15 min` lub `Całość` i zawęź suwakiem zakresu (lub kółkiem myszy) kilka sekund z całego pomiaru.
- **Praca na stanowisku (V, A, Ω, F, Hz, °C/°F):** duży odczyt cyfrowy, automatyczne przeliczanie przedrostków (`mV` -> `V`, `kΩ` -> `Ω`), statystyki `MIN`/`MAX`/`AVG` oraz alarm przekroczenia progu.
- **Praca między telefonem a komputerem:** nagraj sesję na Androidzie w garażu, wyeksportuj do CSV i wczytaj plik na komputerze z Windowsem, żeby dokładnie obejrzeć wykres lub zapisać go jako PNG.

> **Uwaga bezpieczeństwa:** Aplikacja wyłącznie odbiera i zapisuje dane wysyłane przez multimetr. Zawsze przestrzegaj kategorii bezpieczeństwa i limitów samego miernika.

### Stan testów (v0.2.0)

- **Zweryfikowane na fizycznym ZT-300AB:** automatyczne łączenie BLE na Windows i Androidzie, pomiary napięcia DC, prądu i rezystancji, wykres na żywo, zoom, eksport/import CSV między Androidem i Windowsem oraz eksport PNG.
- **Wymaga dalszych testów:** długie nagrywanie na Androidzie przy zablokowanym ekranie (silnik BLE nadal działa po stronie aktywności Fluttera), część rzadziej używanych trybów (np. pojemność, częstotliwość, ujemne temperatury).

### Sposób 1: Gotowe paczki (Releases)

1. Pobierz gotowy plik ze strony **Releases**:
   - Windows: `zt300ab-meter-windows-portable.zip` (rozpakuj do folderu i uruchom `zt300ab_meter.exe`).
   - Android: `zt300ab-meter-android.apk` (zainstaluj na telefonie i przyznaj uprawnienia Bluetooth).
2. Włącz Bluetooth w mierniku oraz w komputerze/telefonie.
3. Kliknij **Szukaj miernika**, a następnie **Połącz**.

### Sposób 2: Budowanie ze źródeł

1. Zainstaluj Flutter SDK, Visual Studio Build Tools (pakiet C++ dla Windows) oraz Android SDK / JDK 17 (dla Androida).
2. Uruchom `scripts/build.ps1 -Target windows`, `-Target android` lub `-Target all`.
3. Do podpisu release APK utwórz lokalnie plik `android/key.properties` (ignorowany przez Git) wskazujący Twój plik `.jks`; bez niego Gradle użyje klucza debug.

### Sposób 3: Instalacja przez Agenta AI (Prompt & Go)

> Pomóż mi zbudować i przetestować projekt ZT-300AB Meter z tego repozytorium na moim Windowsie lub Androidzie. Najpierw sprawdź zainstalowane narzędzia (Flutter, C++, Android SDK), wyjaśnij prostym językiem uprawnienia Bluetooth i zbuduj paczkę dopiero po moim potwierdzeniu.

---

- Protocol research and mapping: [docs/protocol-research.md](docs/protocol-research.md)
- Third-party decoder attribution and licence: [docs/LICENSE-libreble.txt](docs/LICENSE-libreble.txt)
- Pre-release review notes: [docs/review.md](docs/review.md)
