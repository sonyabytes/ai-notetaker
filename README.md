# AI Notetaker

A native macOS (SwiftUI) notetaker for calls. Audio capture and transcription are **entirely on-device**; the only steps that can leave your Mac are the LLM calls for note generation (routable per feature, including to a fully local model) and — if you opt in — session sync to a Convex instance.

It records **both sides of any call** — Zoom, Meet in a browser tab, FaceTime, anything — by capturing the microphone (labeled *Me*) and system audio (labeled *Them*) as separate streams, transcribing each on-device with Apple's speech recognition, and merging them into one timeline.

## Feature → locality mapping

| Feature | Runs | Implementation |
|---|---|---|
| Audio capture (mic) | **Local** | `AVAudioEngine` — raw audio is never written to disk or sent anywhere |
| Audio capture (system / call audio) | **Local** | ScreenCaptureKit loopback (needs the Screen & System Audio Recording permission) |
| Transcription | **Local** | Apple Speech, `requiresOnDeviceRecognition` — no audio or text goes to Apple |
| Storage | **Configurable** | **Convex (default)** — syncs to your Convex instance; **Local JSON** — on-device only; BYO Postgres planned via the same `SessionStoreBackend` protocol |
| Summary | **Model** | Routed per the feature→model mapping (default: Anthropic `claude-opus-4-8`) |
| Action items | **Model** | Routed per the feature→model mapping (default: Anthropic `claude-opus-4-8`) |
| Decisions | **Model** | Routed per the feature→model mapping (default: Anthropic `claude-opus-4-8`) |
| Title generation | **Model** | Routed per the feature→model mapping (default: Anthropic `claude-haiku-4-5`) |

**Feature → model mapping.** Every AI feature is independently routable in *Settings → Feature → model mapping* to one of three providers:

- **Anthropic** — Claude API (`https://api.anthropic.com`), bring your API key
- **OpenAI-compatible** — any endpoint speaking `/chat/completions` (LM Studio, llama.cpp server, vLLM, …)
- **Ollama (local)** — keeps even note generation fully on-device

The same mapping is visible in-app under *Settings → What runs where*.

> **Privacy note:** with the default Convex storage backend, transcripts and notes leave the device to sync to *your* Convex deployment. Customers who want strict on-device operation switch storage to **Local JSON** and route all AI features to **Ollama** — then nothing ever leaves the Mac.

## Building & running

```sh
swift build              # compile
./Scripts/make-app.sh    # release build + assemble "build/AI Notetaker.app"
open "build/AI Notetaker.app"
```

Requires macOS 14+ and Xcode (or the Command Line Tools). On first record you'll be prompted for **Microphone**, **Speech Recognition**, and **Screen & System Audio Recording** permissions — the last one is what lets the app hear the other side of a call.

## Storage backends

Storage is a small protocol (`Sources/AINotetaker/Storage/SessionStore.swift`):

```swift
protocol SessionStoreBackend {
    func loadSessions() async throws -> [Session]
    func save(_ session: Session) async throws
    func delete(sessionId: String) async throws
}
```

- **Convex (default)** — the app talks to a Convex deployment over its HTTP API (`/api/query`, `/api/mutation`). Until a deployment URL is entered in Settings, the app automatically falls back to Local JSON so it works out of the box.
- **Local JSON** — one file per session under `~/Library/Application Support/AINotetaker/sessions`.
- **Postgres / other** — planned; implement `SessionStoreBackend` and register it in `SessionStore.configure`.

### Deploying the Convex backend

The server functions the app expects live in [`convex/`](convex/) (`sessions:list`, `sessions:upsert`, `sessions:remove`).

```sh
bun install
bunx convex dev      # one-time: log in, provision a dev deployment, generate convex/_generated
bunx convex deploy   # push to production
```

Then provision the shared-secret token the functions require (they **fail closed** — until `AUTH_TOKEN` is set, the deployment rejects all calls):

```sh
bunx convex env set AUTH_TOKEN "$(openssl rand -hex 32)"          # dev deployment
bunx convex env set AUTH_TOKEN --prod "$(openssl rand -hex 32)"   # production
```

Finally paste the deployment URL (`https://<deployment>.convex.cloud`) and the same token into *Settings → Storage*. The token is stored in the macOS Keychain. To rotate it, run `env set` again and paste the new value.

> Note: the token is a single shared secret suited to a personal, single-user deployment (it also appears as a function argument in the Convex dashboard's function logs). For a multi-user or customer-facing instance, replace it with real auth (`ctx.auth.getUserIdentity()` + a JWT provider).

## Architecture

```
Sources/AINotetaker/
├── App.swift                     SwiftUI entry point
├── Models.swift                  Session, TranscriptSegment, AIFeature (+ prompts)
├── AppSettings.swift             Settings, ModelRoute (feature→model mapping), FeatureCatalog
├── CaptureController.swift       Orchestrates a recording session
├── Audio/
│   ├── MicCapture.swift          AVAudioEngine mic tap ("Me")
│   └── SystemAudioCapture.swift  ScreenCaptureKit loopback ("Them")
├── Transcription/
│   └── Transcriber.swift         On-device Apple Speech, streaming, utterance segmentation
├── Storage/
│   └── SessionStore.swift        SessionStoreBackend protocol + Convex + Local JSON
├── LLM/
│   └── LLMClient.swift           Anthropic / OpenAI-compatible / Ollama over HTTP
└── UI/                           ContentView, RecordingView, SessionDetailView, SettingsView
convex/                           Convex schema + session functions (deployed by you)
```

## Known limitations

- Speaker separation is two-way only (*Me* vs *Them*) — individual remote speakers aren't diarized.
- On-device speech recognition quality depends on the language models installed with macOS; English works best.
- The Convex backend is protected by a single shared-secret token (`AUTH_TOKEN`), which is right-sized for one user syncing their own notes but is not real multi-user auth — swap in `ctx.auth.getUserIdentity()` + a JWT provider before pointing customers at a shared instance.
- API keys and the Convex token live in the macOS Keychain. Dev builds are ad-hoc signed (`swift run` / `Scripts/make-app.sh`), so macOS may re-prompt for Keychain access after a rebuild — a stable signing identity fixes that.
