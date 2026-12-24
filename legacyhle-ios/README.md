# LegacyHLE 1.0.12

## 1.0.12 controller input
- Left stick movement uses a radial deadzone and a gradual response curve for small movements.
- Right stick camera gestures preserve the remaining movement when a touch reaches the edge and reanchors.
Independent iOS 32-bit high-level emulator using the exact DeadSpaceLegacy-iOS
tag `0.92.6R8.6-IAP-b114` / commit
`53ee7655269ae29628beaff779d50a2c75f2a8e6`. The core, graphics, audio and
framework implementation are from that project (HyperHLE / touchHLE). The
runtime uses the upstream ARM interpreter or optional Dynarmic JIT, not
iDared32bit or the Dead Space-only AOT. No game binary or game IPA is bundled. This is an
independent derivative, not affiliated with the upstream teams.
The patch and new code are MPL-2.0. Original author and license notices remain.
## Usage
Import a legally obtained unencrypted ARM32 IPA with the native library
or place it into the app's Files/Games directory. Tap a game to launch.
Games share the standard per-bundle save directory, touchHLE_sandbox.
Tap X in the upper right to end the current game and return to the library.
Game-specific settings use the inherited touchHLE_options.txt, including native GameController/SDL mappings and per-bundle orientation. The optional Dead Space translated resource overlay is not mounted in the generic host.
This is a first universal build, with real-device compatibility unverified.
## Build
The GitHub Actions job checks out the pinned source, applies patch_upstream.py,
fetches the original pinned dependencies and uses the upstream macOS build
script with device-host, universal and both CPU backends. No JIT permission
or guest game is needed to compile. Requires signing / sideloading (or import into an appropriately configured
LiveContainer). This is not an App Store build.

## 1.0.1 diagnostics and compatibility
- ZIP symbolic links inside the app bundle resolve as bounded virtual aliases, not host file links. Malformed, missing or external targets are skipped with diagnostics.
- Auto and Standard use the opaque UIKit display surface for native ES1 and ES2 games unless an existing compatibility profile is selected. Compatibility retains the original compositor. The SDL video subsystem survives launcher-to-game handoff. Native ES1 position rebinds restore vertex input, including VBO offset zero. iOS ES2 preserves the OES half-float attribute token.
- Diagnostics stay on the device in Documents/host-log.txt.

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

For the HD Kart package, Auto selects 1920x1280, Standard selects 960x640 and Compatibility keeps 480x320. No game assets are bundled.



## 1.0.11: optional JIT and HD input geometry
- The device IPA builds both ARM interpreter and Dynarmic. CPU Auto uses JIT
  only when the existing host debugger authorization and full-size executable
  memory transition probe pass. Interpreter never requires JIT. Selecting JIT
  explicitly reports an unavailable grant instead of starting without permission.
- No added signing entitlements, debugger attachment or permission bypass.
  If JIT initialization itself fails, the guest starts with the interpreter.
  Runtime JIT correctness and newer iOS-specific debugger protocols still need
  on-device verification.
- Device family is selected first; use iPad-specific orientation keys only for
  the emulated iPad. Manual left/right interface orientation is available.
- For the existing UIKit surface presenter, use both landscape directions and
  invert the matching image rotation for touch. The same fitted visible image
  rectangle is published to GamepadMapper 1.3 using a window associated object.
- Existing 1.0.10 game switch, Unity/HD graphics and storage patches retained.
- JIT dependency is pinned to KlugKlugTG/dynarmic dbbbd5afffe34672df237bb23db2da49f4ec440c.
  The spinlock and block range compatibility patches are based on the public
  HyperHLE-Reborn iOS changes (54c6b5d2707b41ec06de89940321a02316939ab8);
  no special debugger-server instructions or writable executable alias path.
