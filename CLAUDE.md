# CLAUDE.md — Offline real-time translator (RTranslator fork)

Context file for Claude Code. Put it in the root of the fork repository.

## Goal

A personal Android app that **listens to live speech, translates it offline, and speaks the translation into headphones**, close to real time, with the phone staying in a pocket.

- Main direction: **Romanian → English**. Optional: **Romanian → Russian**.
- No internet required at runtime. Personal use only, nothing commercial.
- Why not the existing tools: Google Translate needs internet. Samsung's on-device translator doesn't speak the live conversation aloud.

## Hardware

- **Phone:** Samsung Galaxy S24, 8 GB RAM. The exact variant isn't confirmed: European S24/S24+ usually ship with Exynos 2400, the S24 Ultra with Snapdragon 8 Gen 3 (SM8650).
- **Headphones:** Shokz OpenRun (bone conduction, open-ear, BT 5.1, dual noise-cancelling mic).
  - Using the headset mic switches Bluetooth to HFP/SCO. Measured: narrowband audio (almost no energy above 4 kHz), and the headset gates pauses to digital silence.
  - Open-ear: the user hears the original speech live, and the translation plays on top of it.
  - Some TTS leaks out of the headset, so there is a risk of a feedback loop.

## Base project and decisions

- **Upstream:** https://github.com/niedev/RTranslator (Apache-2.0, Java, ~38k LOC, native C++ parts built with NDK/CMake, git submodules + LFS).
  - Default branch `v3.00`, head `ae96b00` (2026-10-25).
  - The `development` branch is 35 commits ahead of `v3.00` (latest `c98d9f1`, 2026-12-14, "Improved Whisper inference stability and performance"). Consider merging it.
- **Workflow:** public GitHub fork of upstream, `upstream` remote, work on feature branches. No secrets in the repo (see Pitfalls).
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

**Official RTranslator 3.0.0-beta2 on the S24 (2026-12-14):** WalkieTalkie ro→en with Whisper-small + Performance looks okay at first glance. Real-world testing (noise, longer sessions) is still pending.

## Roadmap

1. Fork upstream. Merge `codaing/headset-live`, then consider merging upstream `development`. Change `applicationId`. Build and install on the S24.
2. **Use the headset mic in WalkieTalkie.** Port `ConversationAudioRouter`, use `Recorder(..., true, ...)`, and add a setting for headset vs phone mic. Measure whether SCO gives mSBC 16 kHz or CVSD 8 kHz.
3. **One-way listen mode** (ro only): source = Romanian, TTS = English. Hide the second-language mic.
4. **Echo handling:**
   - Rely on headset AEC in SCO mode.
   - Otherwise drop VAD segments that overlap active TTS playback.
   - Keep the TTS volume moderate.
5. **Optional: a direct Whisper `translate` path for ro → en** (skip Mozilla MT) to cut latency and compounding errors. Keep the MT path for ro → ru.
6. **Tuning:** VAD thresholds for the narrowband headset mic, max segment length, queue size, TTS speed.
7. **Background robustness:** foreground service type `microphone`, and Samsung battery optimization set to "Unrestricted".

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

## Git cheat sheet

```bash
git clone https://github.com/<user>/RTranslator.git && cd RTranslator
git remote add upstream https://github.com/niedev/RTranslator.git
git remote add codaing  https://github.com/codaing/RTranslator.git
git remote add sarai    https://github.com/saraihosseini81-netizen/RTranslator.git
git fetch upstream && git fetch codaing headset-live && git fetch sarai v3.00
git checkout -b live-headset upstream/v3.00
git merge codaing/headset-live
git submodule update --init --recursive && git lfs pull
# later: git fetch upstream && git merge upstream/v3.00   (or upstream/development)
```

## Working conventions for Claude Code

- Keep changes small and isolated (new classes and preferences rather than rewriting upstream files), so upstream merges stay easy.
- Gate new behaviour behind settings with upstream-compatible defaults.
- Log audio routing (mic source, SCO state, sample rate) and per-utterance timings (VAD end → ASR → MT → TTS start) to measure latency on the device.
- The user communicates in Russian. Code, comments and commits are in English.
