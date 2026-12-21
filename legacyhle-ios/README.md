# LegacyHLE 1.0.3
Independent iOS 32-bit high-level emulator using the exact DeadSpaceLegacy-iOS
tag `0.92.6R8.6-IAP-b114` / commit
`53ee7655269ae29628beaff779d50a2c75f2a8e6`. The core, graphics, audio and
framework implementation are from that project (HyperHLE / touchHLE). The
runtime is the project's own ARM interpreter, not iDared32bit or the
Dead Space-only AOT. No game binary or game IPA is bundled. This is an
independent derivative, not affiliated with the upstream teams.
The patch and new code are MPL-2.0. Original author and license notices remain.
## Usage
Import a legally obtained unencrypted ARM32 IPA with the native library
or place it into the app's Files/Games directory. Tap a game to launch.
Games share the standard per-bundle save directory, touchHLE_sandbox.
To switch games, close and reopen the host (one real Environment per process).
Game-specific settings use the inherited touchHLE_options.txt, including native GameController/SDL mappings and per-bundle orientation. The optional Dead Space translated resource overlay is not mounted in the generic host.
This is a first universal build, with real-device compatibility unverified.
## Build
The GitHub Actions job checks out the pinned source, applies patch_upstream.py,
fetches the original pinned dependencies and uses the upstream macOS build
script with device-host, universal and cpu-interpreter. No JIT or guest game
needed. Requires signing / sideloading (or import into an appropriately configured
LiveContainer). This is not an App Store build.

## 1.0.1 diagnostics and compatibility
- ZIP symbolic links inside the app bundle resolve as bounded virtual aliases, not host file links. Malformed, missing or external targets are skipped with diagnostics.
- Auto selects a composition/native GLES1 compatibility profile for Zombie Infection; Standard and Compatibility can be manually selected. The SDL video subsystem survives launcher-to-game handoff. Real device behavior is not yet confirmed.
- Send appears both on the library and guest view. Logs are sanitized and sent to the repository's public Issues. Long-press Send to store a repository-scoped Issues write token in the device Keychain for direct uploads. With no token, Send opens a prefilled issue draft. No secret is compiled into the public IPA. No logs are sent without a Send tap.

## 1.0.2 real-device diagnostics
- GitHub Issues #2 and #3 confirmed PCM submissions at 0 Hz. Resolve unspecified guest audio rates using valid stream, global, hardware, then 44.1 kHz fallback. The mixer bus path also rejects invalid rates.
- Preserve the selected game identity, profile and log starting offset. Report the current-process EAGL present count and important first/last startup, graphics, audio and error breadcrumbs even when the draft URL must be compact.
- This fixes a verified invalid-rate code path, but is not a claim that every black screen is resolved.

## 1.0.3 ARM VFP correctness
- Correct core-register transfers to and from odd-numbered floating-point registers. The original decoder incorrectly treated the low single-register index bit as an opcode bit.
- Restrict the NEON 32-bit lane fallback to its own coprocessor encoding.
- Add regression tests covering all 32 single registers and the scalar color conversion sequence.
- Isolate the fixed-function presenter from guest multitexture state, preserving active server/client texture units, auxiliary enables and the original unit-zero binding. Preserve original GL_FIXED array types in GL2 state queries.
- Auto selects composition for Resident Evil VS Mercenaries (Chinese bundle) and Zombie Infection. Compatibility no longer forces a single native GLES1 driver; the normal renderer negotiation is retained.
