# CLAUDE.md — Offline real-time translator (RTranslator fork)

Context file for Claude Code, at the root of the fork repository. **Start with "Plan and status" below. It says what is done and what comes next.**

## Goal

A personal Android app that **listens to live speech, translates it offline, and speaks the translation into headphones**, close to real time, with the phone staying in a pocket.

- Main direction: **Romanian → English**. Romanian → Russian is deferred: maybe later, and not mentioned in the README for now.
- No internet required at runtime. Personal use only, nothing commercial.
- Why not the existing tools: Google Translate needs internet. Samsung's on-device translator doesn't speak the live conversation aloud.

## Hardware

- **Phone:** Samsung Galaxy S24 **SM-S921B** (Exynos 2400, `s5e9945`), 8 GB RAM, arm64-v8a, Android 17 (API 37), One UI 9.0. Confirmed via adb on 2026-12-14.
- **Headphones:** Shokz OpenRun (bone conduction, open-ear, BT 5.1, dual noise-cancelling mic).
  - Using the headset mic switches Bluetooth to HFP/SCO. Measured: narrowband audio (almost no energy above 4 kHz), and the headset gates pauses to digital silence.
  - Open-ear: the user hears the original speech live, and the translation plays on top of it.
  - Some TTS leaks out of the headset, so there is a risk of a feedback loop.

## Base project and decisions

- **Upstream:** https://github.com/niedev/RTranslator (Apache-2.0, Java, ~38k LOC, native C++ parts built with NDK/CMake, git submodules; the `development` branch uses no Git LFS files).
  - Default branch `v3.00`, head `ae96b00` (2026-10-25).
  - **Our base is upstream `development`** (`c98d9f1`, 2026-12-14, "Improved Whisper inference stability and performance"). It is 35 commits ahead of `v3.00` and adds:
    - Whisper stability and speed fixes;
    - a **translator queue for WalkieTalkie** (`213cf3d`);
    - support for 16 KB memory pages;
    - error handling when models fail to load.
- **Our fork:** https://github.com/syu/LiveTranslator. Work happens on branch `live-headset` (tracks `origin/live-headset`). GitHub's default branch there is still `v3.00`; the user may switch it.
- **Workflow:** feature branches, small commits, push only when the user says so. Commits use the noreply email `164963+syu@users.noreply.github.com`, set in the global git config. No secrets in the repo (see Pitfalls).
- **`applicationId` is `io.github.syu.livetranslator`** (upstream: `nie.translator.rtranslator`), so the build installs next to the official app. The Java `namespace` stays `nie.translator.rtranslator`.
- **App name "LiveTranslator" and a distinct launcher icon** come from `app/src/fork/res`, added to the debug and release source sets in `app/build.gradle`. Upstream `res/` files are not modified.
- **Mode:** WalkieTalkie (single phone). Conversation mode needs two phones.
- **Translation model in the app: "Performance" (Mozilla/Bergamot).**
  - It supports Romanian, and it is fast.
  - Each model pairs English with one language, so ro→ru pivots through English and quality drops.
  - "Quality" (Tencent HY-MT 1.5 1.8B) does **not** support Romanian, so don't use it.
  - "Versatility" (Madlad 3B int4) supports ro and translates ro→ru directly, but it is likely too slow for live use.
- **Upstream already supports the headset mic, but only in Conversation mode.**
  - Conversation: `ConversationService.java:280` → `new Recorder(..., true, ...)`.
  - WalkieTalkie hardcodes the phone mic: `WalkieTalkieService.java:414` → `new Recorder(global, false, mVoiceCallback, null, global.getVad())`.
  - `Recorder.java` records with `MediaRecorder.AudioSource.MIC` and handles SCO via `startBluetoothSco()` when `useBluetoothHeadset` is true.
- **Upstream behaviour to change:**
  - WalkieTalkie stops listening while TTS speaks, then resumes ("talk in turns").
  - It auto-detects between two languages.
  - The end of a phrase is detected by silence (Silero VAD + amplitude threshold).
  - Upstream 2.1 added an option for manual mic control in WalkieTalkie.

## Useful forks (reviewed 2026-12-14)

### 1. `codaing/RTranslator`, branch `headset-live` (best match, cleanest)

5 commits, ~500 LOC, directly on top of upstream `v3.00` (0 commits behind):

```
cc8bac5 Diagnose APK installation with alignment checks and Android emulator install test
4fc86e9 Fix Gradle XML parser compatibility on JDK 17
6996775 Add one-way headset translation with Whisper language filtering
79703d6 Build optimized release APK instead of debug APK
aa84a6d Add continuous headset translation and configurable audio segments
```

What it adds:

- **Settings:** "Continuous headset listening (experimental)", "Headset source language" (auto / first only / second only), and "Maximum recording length" (3–29 s, forces a cut even without pauses).
- **`WalkieTalkieService`:** keeps the mic on during TTS (`keepMicDuringTTS()` / `shouldDeactivateMicDuringTTS()`).
  - Audio chunks go into a queue, `MAX_PENDING_AUDIO_CHUNKS = 12`; when the queue is full, the oldest chunk is dropped with a toast.
  - One ASR → translate job runs at a time.
- **`Recognizer`:** `recognizeFiltered(...)` forces the Whisper source language.
- **`Global`:** new prefs `maxSpeechLengthSeconds`, `headsetSourceMode`, `headsetListeningEnabled`.
- **CI:** `.github/workflows/headset-apk.yml` (JDK 17, Android SDK/NDK/CMake, submodules + LFS). It builds the APK on push to `headset-live`.
- **Gap:** it still uses the **phone mic** (`new Recorder(global, false, ...)`).
- Not yet tested on a device by us.
- **Merging it into `development` conflicts** (trial merge, 2026-12-14):
  - 2 hunks in `WalkieTalkieService.java` and 2 in `Recognizer.java`.
  - The automatically merged parts won't compile either: `development` changed `Recognizer`'s `DataContainer` from `String languageCode` to `CustomLocale language`, and `notifyResult` now takes a `CustomLocale`.
  - `development` also has its own WalkieTalkie translator queue (`translator.translateQueued(...)`), which overlaps codaing's chunk queue.
  - **Decision: port codaing's features by hand onto our branch, don't `git merge`.** Its CI workflow and gradle.properties changes aren't needed.

### 2. `saraihosseini81-netizen/RTranslator`, branch `v3.00` (headset mic routing; borrow selectively)

43 commits, ~8.5k LOC, Persian-focused with many experiments and docs. **Do not merge wholesale.** Take only:

- `app/src/main/java/nie/translator/rtranslator/voice_translation/ConversationAudioRouter.java`: routes WalkieTalkie to the BT headset via `AudioManager.setCommunicationDevice()`, falling back to legacy `startBluetoothSco()`.
- The related commits:
  - `ebcfe04` Add conversation audio routing for WalkieTalkie Bluetooth headsets
  - `96a09a7` Fix ConversationAudioRouter NPE by initializing after Service attach
  - `fd6516f` … SCO mic source … (mixed with Persian ASR changes, so cherry-pick by hand)
  - `40e684d` Enable continuous VAD finalization for WalkieTalkie manual language microphones
  - `5bac506` Fix built-in loudspeaker volume and reduce incomplete ASR cuts
- Its WalkieTalkie uses `new Recorder(global, true, ...)` plus `refreshAudioRoute()`.
- It also has a speech queue and `LanguageAwareTts` (`USAGE_VOICE_COMMUNICATION` while on SCO).

### Not useful for this goal

- `reknottycat` (CN model mirrors, NPU experiments, single-device captions).
- `AbuelgasimMohamedSaeed` ("Live Translator": Friday khutbah subtitles, online Groq mode, phone-audio capture; ideas only).
- `guocheng1378` (Lao/Thai, MMS-TTS, old v2.x base).
- `woheller69` (F-Droid "RTranslator Open", v2.x).

Only the newest ~300 of ~877 forks were scanned exhaustively.

## Test results so far (desktop, sherpa-onnx Whisper int8, 2 CPU cores)

The user recorded two Romanian clips: phone mic, and the Shokz mic with the speaker 1 m away, in a quiet room.

| Model | Phone mic → EN | Shokz @1 m → EN | Time per 8–17 s clip |
|---|---|---|---|
| tiny | partly wrong | **hallucination loop** on silence | 0.2–1 s |
| small | correct meaning | correct meaning | 1–2 s |
| medium | best | best | 3–6 s |

Takeaways:

- **Whisper small in `translate` task (ro → en directly) is the sweet spot.** No separate MT step is needed for English.
- **Whisper translates only into English.** ro → ru needs transcribe (ro) → MT, and Romanian transcription was weaker (likely accent), e.g. "zapisare" instead of "înregistrare".
- **A VAD is mandatory.** Long silence makes Whisper hallucinate.
- **The Shokz mic is usable in a quiet room. Not yet tested in noise**, where its beamforming suppresses voices other than the wearer's. This is the main open risk.

**Samsung Interpreter on the S24 (tested 2026-12-14), baseline to beat:**

- Listening mode shows text only, with no audio output.
- Translation starts only after the speaker has finished.
- It stops listening while it speaks the translation.

**Our fork build (`io.github.syu.livetranslator`, still upstream behaviour) on the S24 (2026-12-14):** installs next to the official app, downloads models, and translates ru → en fine in WalkieTalkie. ro → en hasn't been checked by ear yet: the user doesn't speak Romanian yet, so test with Romanian audio played from another device.

**Official RTranslator 3.0.0-beta2 on the S24 (2026-12-14):** WalkieTalkie ro→en with Whisper-small + Performance looks okay at first glance. Real-world testing (noise, longer sessions) is still pending.

## Plan and status (updated 2026-12-14)

Each phase ends with something the user tests on the S24. Move on only when it works. Commit per phase, and push only when the user asks.

| Phase | What | Status |
|---|---|---|
| 0 | Baseline on phone: official RTranslator APK, Samsung Interpreter | ✅ done |
| 1 | Repo setup: fork, remotes, `live-headset` from upstream `development`, submodules | ✅ done |
| 2 | First build: own app id/name/icon, provider fix, install on S24 | ✅ done (ru→en verified) |
| 3 | **Continuous listening**: port codaing's features by hand | ⏭ **next** |
| 4 | Headset (Shokz) mic in WalkieTalkie | pending |
| 5 | One-way ro→en listen mode + direct Whisper translate | pending |
| 6 | Echo handling, tuning, background robustness | pending |
| B | Fallback ASR: Parakeet v3 via sherpa-onnx | only if Whisper fails |

### Phase 3: continuous listening (next)

Goal: WalkieTalkie keeps listening while the translation is being spoken. Recorded chunks queue up, and old ones are dropped instead of lagging forever.

- Port by hand from `codaing/headset-live` (remote `codaing`, already fetched; see `git show aa84a6d` and `git show 6996775`):
  - keep the mic on during TTS (`keepMicDuringTTS()` / `shouldDeactivateMicDuringTTS()`);
  - pending audio chunk queue (`MAX_PENDING_AUDIO_CHUNKS = 12`, drop the oldest);
  - "Maximum recording length" setting (3–29 s), in `Recorder` / `Global`;
  - source-language filter / forced Whisper language (`recognizeFiltered(...)` in `Recognizer`), adapted to `development`'s `CustomLocale` API;
  - new settings in `preferences.xml`, `SettingsFragment` and `Global`, off by default.
- Fit this with `development`'s existing translator queue (`translateQueued`) instead of duplicating it.
- Add per-utterance timing logs (VAD end → ASR done → MT done → TTS start).
- **User test:** continuous ro→en with the **phone mic**. Play Romanian audio from another device (news or podcasts with subtitles, or the earlier desktop test clips) and check that no phrases are lost while TTS speaks.

### Phase 4: headset mic

- Port `ConversationAudioRouter.java` (251 lines) from `sarai/v3.00` (commits listed above) and use `new Recorder(global, true, ...)` in WalkieTalkie.
- Add a setting for headset mic vs phone mic.
- Log the mic source, SCO state, sample rate, and whether SCO gives mSBC 16 kHz or CVSD 8 kHz.
- **User test:** Shokz OpenRun. Read logs via `adb logcat`.

### Phase 5: one-way mode and direct Whisper translate

- **One-way listen mode:** source = Romanian, TTS = English, second-language mic hidden.
- **Direct Whisper ro→en translation:**
  - `Recognizer.java` hardcodes `TRANSCRIBE_TOKEN_ID = 50359` in the decoder prompt `{START, lang, TRANSCRIBE, NO_TIMESTAMPS}`. Whisper's translate task token is **50358**.
  - So the direct path is mostly swapping that token behind a setting and skipping the Mozilla MT step. It uses the same Whisper-small model.
  - Keep the MT path for other directions.
- **User test:** compare latency and quality of the two paths.

### Phase 6: echo, tuning, background

- **Echo:**
  - Rely on headset AEC in SCO mode.
  - Otherwise drop VAD segments that overlap TTS playback.
  - Keep the TTS volume moderate.
- **Tuning:** VAD thresholds for the narrowband headset mic, max segment length, queue size, TTS speed.
- **Background:** foreground service type `microphone`; the user sets Samsung battery optimization to "Unrestricted".
- **User test:** real-world use in noise. This is the main open risk.

### Fallback B: Parakeet ASR (only if Whisper-small is too slow or hallucinates on the phone)

- **NVIDIA `parakeet-tdt-0.6b-v3`:**
  - 25 European languages including **ro, ru, uk**, with automatic language detection.
  - It's a transducer model, so no Whisper-style hallucination loops on silence.
  - A sherpa-onnx int8 bundle exists (~640 MB encoder).
  - It only transcribes, so keep the Bergamot MT step.
  - Risk: sherpa-onnx ships its own onnxruntime `.so`, which may clash with the app's onnxruntime 1.32.
- `nvidia/canary-1b-v2` does ro→en speech translation directly, but it has 1B parameters and no sherpa-onnx support was found. Not pursued.

### Known non-issues / later

- **"Not 16 KB compatible" warning on install:**
  - Harmless: the S24 runs with 4 KB pages (`getconf PAGE_SIZE` = 4096). Don't enable the "Boot with 16 KB page size" developer option.
  - The only unaligned library is `libdjl_tokenizer.so` (`ai.djl.android:tokenizer-native:0.33.0`, used by `Tokenizer.java` and `LanguageDetector.java`). Recheck when merging upstream.
- **Upstream sync:** `git fetch upstream && git merge upstream/development`. The README intro and the FileProvider change may conflict; keep both sides.

## Pitfalls / constraints

- **Feedback:** the open-ear headset leaks, and on the loudspeaker the mic will hear the TTS.
- **Latency:** Whisper is chunked, not streaming, so expect ~1–3 s after the end of a phrase, plus ~0.2 s of BT. Translating partial phrases gives unstable output.
- **Overlap:** the speaker keeps talking while TTS plays, so the queue grows. Drop old chunks or shorten instead of lagging forever.
- **HFP/SCO:** mono, 8–16 kHz, and A2DP music quality is lost while it is active. Fine for speech.
- **Android:**
  - Background mic needs a foreground service with type `microphone`.
  - Samsung aggressively kills background apps.
  - Audio from phone calls and most apps cannot be captured.
- **Battery/heat:** ASR + MT + TTS running continuously.
- **Models:**
  - Total size is >1 GB.
  - NLLB is non-commercial (fine here).
  - Google's ML Kit GenAI Speech Translation API is on-device but needs Gemini Nano, Android 15+, and specific chips (S25+ listed; S24 is not confirmed). It has no documented Romanian support and outputs text only, so it is not used.
- **Secrets:** never commit the signing keystore, passwords, API keys, or personal test recordings; use GitHub Actions Secrets. Optionally use a `users.noreply.github.com` commit email.
- **License:** Apache-2.0. Keep LICENSE/NOTICE and mark modified files; commit history is enough.

## Local build and install (Windows)

- SDK pieces: `tools/setup-android-sdk.ps1` (NDK 28.0.12674087, CMake 3.22.1). `local.properties` holds `sdk.dir` and is gitignored.
- Use JDK 21 (`%USERPROFILE%\.jdks\jbr-21.0.11`, downloaded by Android Studio). The JDK 25 bundled with Android Studio is too new for Gradle 8.12.
- Build only arm64: `gradlew.bat assembleDebug -Pandroid.injected.build.abi=arm64-v8a`. The first build takes ~15 min (native code); later builds take seconds.
  - The APK ends up in `app/build/intermediates/apk/debug/app-debug.apk` and is marked test-only.
  - Install it with `adb install -r -t`.
- The FileProvider authority is `${applicationId}.gallery.provider`. Upstream hardcoded `com.gallery.RTranslator.2.0.provider`, which blocked installing next to the official app.

## Git cheat sheet

Local repo: `D:\Projects\LiveTranslation`, branch `live-headset`. Remotes:

- `origin` = github.com/syu/LiveTranslator
- `upstream` = niedev/RTranslator
- `codaing` = codaing/RTranslator (`headset-live`)
- `sarai` = saraihosseini81-netizen/RTranslator (`v3.00`)

Fresh setup on another machine:

```bash
git clone -b live-headset https://github.com/syu/LiveTranslator.git && cd LiveTranslator
git remote add upstream https://github.com/niedev/RTranslator.git
git remote add codaing  https://github.com/codaing/RTranslator.git
git remote add sarai    https://github.com/saraihosseini81-netizen/RTranslator.git
git fetch upstream && git fetch codaing headset-live && git fetch sarai v3.00
git submodule update --init --recursive
# upstream sync: git fetch upstream && git merge upstream/development
```

## Working conventions for Claude Code

- Keep changes small and isolated (new classes and preferences rather than rewriting upstream files), so upstream merges stay easy.
- Gate new behaviour behind settings with upstream-compatible defaults.
- Log audio routing (mic source, SCO state, sample rate) and per-utterance timings (VAD end → ASR → MT → TTS start) to measure latency on the device.
- The user currently writes in English (sometimes Russian); reply in their language. Code, comments and commits are in English.
- The phone (S24) has USB debugging enabled and this PC authorized. Use the adb at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`; it is not on PATH.
- Write files under `%LOCALAPPDATA%` (the Android SDK) only through the user's Terminal panel (`run_in_terminal`). The app's own shell writes go to a private copy.
