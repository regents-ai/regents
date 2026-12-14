> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

Start with your computer, then choose a model that fits its memory. **On Apple silicon, Cloak uses MLX for supported MLX models and llama.cpp with Metal for GGUF models. Windows and Linux use llama.cpp for GGUF.** Speech recognition and spoken playback have separate engines.

## Inference matrix: what runs on your computer

This table describes Cloak's built-in desktop routes and current packaging. A route works only when your installed release includes the matching runtime, the model is supported, and the device has enough memory. Check the [download page](/cloak/download) for the release available on your platform.

| Your computer | Local chat engine and model files | Acceleration in the standard package | What to check |
| --- | --- | --- | --- |
| **Mac with Apple silicon** | **MLX** through Cloak's `vmlx` worker for supported MLX models; **llama.cpp** for GGUF | **Metal**, using the Apple GPU and unified memory | Install the engine offered for the selected model. The current Mac app requires Apple silicon; this is not an Intel Mac support claim. |
| **Windows 11, x64** with NVIDIA, AMD or Intel graphics | **llama.cpp** with GGUF | **Vulkan** when the packaged runtime finds a usable GPU and driver; **CPU fallback** otherwise | Check the running engine status. An NVIDIA GPU does not by itself mean Cloak is using CUDA. |
| **Linux, x64 or ARM64** with a compatible GPU | **llama.cpp** with GGUF | The default release workflow packages **Vulkan with CPU fallback**; a CPU-only package is also possible | Check the package, GPU driver and running engine status. CUDA and ROCm require a compatible installed runtime; they are not promised by the default package. |

**CUDA and ROCm:** Cloak's shared runtime can use these backends when the required engine libraries and a working device are present. Linux has staging options for CUDA and ROCm on x64. That does not establish that every published installer includes them or that every supported GPU has been tested. Use the backend reported by the running model, rather than a GPU brand or a benchmark from another machine.

**CPU fallback** keeps a compatible model usable without GPU acceleration. It does not make an oversized model fit: allow memory for the weights, conversation context and the rest of your applications. Start with a smaller model if loading fails or the computer becomes unresponsive.

## On Mac, does “local AI” mean MLX?

Often, yes. **MLX** is the framework used by Cloak's main Apple silicon model worker. **Metal** is Apple's GPU interface, also used by the separate **llama.cpp** route. A GGUF file does not become an MLX model just because it is on a Mac.

Cloak also has a specialized **nanoattention** worker for selected Mac models. Let the model's supported engine determine the route. The optional managed **mlx-serve** integration has separate release and runtime-pack requirements; it is not a reason to replace a working built-in engine. See [Models & Studio](/docs/cloak/local/models) for installation, imports and engine availability.

## Choose where a request runs

| Route | Where the model runs | Works without an internet connection? |
| --- | --- | --- |
| **Built-in Local Chat** | On this computer, using the installed model and engine | **Yes**, after all required files are installed. Image input may need an additional model file. |
| **An external local server**, such as Ollama or LM Studio | Wherever that server is configured to run the model | **Only if the complete route is local.** A server on `127.0.0.1` can still forward a request elsewhere. |
| **Cloud AI** | At the selected provider | **No.** Your local MLX, Metal, Vulkan, CUDA or ROCm backend does not determine the provider's inference speed. |
| **A connected app through Cloak Incognito** | The local or cloud route you selected for that app | **Depends on the route.** Select a local model and verify the connected app's own network requirements. |

Choose a built-in model for the simplest offline setup. If you already have a model running in another local server, follow [Local Servers](/docs/cloak/local/models#auto-discovery-of-external-local-servers-127-0-0-1). Cloak labels external servers separately because their configuration is outside its built-in worker controls.

## Voice uses separate engines

Dictation turns sound into text; a chat model answers; text-to-speech turns the reply into sound. Improving one stage does not automatically improve the other two.

| Platform | Speech recognition: your voice to text | Spoken playback: text to voice |
| --- | --- | --- |
| **Apple silicon Mac** | Apple **SpeechAnalyzer / SpeechTranscriber**, requiring **macOS 26 or later** and the relevant speech assets | **Supertonic 3 through CoreML**, with its voice model installed |
| **Windows** | Local **Windows Speech / System.Speech** for live microphone dictation and imported audio; the current backend uses an installed **English recognizer** | Downloadable **Supertonic 3 through ONNX**, plus Windows system speech |
| **Linux** | **Offline speech recognition is not yet available** in Cloak's desktop transcription backend | Downloadable **Supertonic 3 through ONNX** |

Installing a local chat model does not install speech recognition or a voice model. Check microphone access, speech assets and playback separately before relying on voice offline. The [Voice Notes guide](/docs/cloak/local/voice-notes) explains the available controls.

## Prepare once, then use it offline

1. **Install Cloak and the required engine.** Open **Local → Models** and use the catalog for your device. Download the model, any required image projector, and any voice assets while a connection is available.
2. **Start a small local chat.** Confirm the selected model and running engine. On Windows and Linux, **Installed** means the files are on disk; **Serving** means the model is running.
3. **Prepare your files.** Add only the folders you want through [Local Access](/docs/cloak/local/access). Download any [Offline Data packs](/docs/cloak/local/offline-data) you need.
4. **Test while disconnected.** Turn on **Strict Offline Session**, send a short prompt, open a local file and try voice separately if you need it. A saved model listing alone is not proof that the model can answer offline.

To compare performance, use the same model, quantization, context length and task on your own device. Measure time to a useful reply and memory use as well as generation speed. See [Cloak Benchmarks](/docs/cloak/local/benchmarks). A faster inference engine does not by itself make a model more accurate or add a missing voice capability.

## What is not a built-in option today

**Loopy** and **Fish Realtime1-Mini** are evaluation candidates, not bundled Cloak choices described by this matrix. Loopy's published results apply to particular models and hardware. Fish's audio understanding is a different job from lightweight dictation or text-to-speech. Neither should be assumed available because a related model architecture or API is supported.

Use the currently supported engine for your installed model. New engines belong in this guide only when their download, supported hardware, memory requirements and fallback behavior are documented for an actual Cloak release.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents**

- Record the operating system, CPU architecture, GPU, app version, model and quantization, installed engine build, active backend, context limit and connection setting. Distinguish a catalog entry, an installed file and a running model.
- The current Windows staging source packages the llama.cpp Vulkan distribution. The Linux release workflow offers Vulkan or CPU packages; its separate staging script also has x64 CUDA and ROCm options. Backend detection or an enum entry is not evidence that a published installer carries the corresponding libraries.
- Mac engine dispatch is owned by `app/Sources/CloakSupervisor/Supervisor.swift`. Desktop llama.cpp startup and device probing are owned by `core/crates/cloak-door/src/llama_runtime.rs`. Packaging is owned by `windows/scripts/stage-llama.py`, `scripts/linux/stage-llama.py` and `.github/workflows/linux-release.yml` in the Cloak repository.
- Keep built-in workers, external loopback servers and cloud providers distinct. Do not infer verified on-device execution from a loopback address alone. Do not describe Loopy, Fish, or an unpublished runtime pack as an available release feature.

</details>
