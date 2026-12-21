# LegacyHLE cloud regression tests

This isolated branch uses the pinned DeadSpaceLegacy-iOS b114 core and original ARMv7 GLES 1/2 fixtures (no commercial game data). A single iOS simulator runs every graphics/audio case, re-installing only the host and restarting only its app process.

The smoke script prefers iPhone 16 Pro Max on the latest available iOS runtime, falling back to another Pro Max or iPhone if necessary. It looks for a dedicated `LegacyHLE-Automated-QA` device of that model in the selected runtime, reuses it when present, and skips the boot operation when already booted. By default it leaves that simulator running even on failure. Set `LEGACYHLE_QA_KEEP_SIMULATOR=0` only when cleanup is explicitly wanted. Unrelated simulators are never shut down. The result records the device UUID and whether it was already booted.

GitHub-hosted macOS runners are temporary VMs: leaving the simulator booted does not keep the same VM alive across Actions jobs. The build cache preserves reusable compiler output and dependencies instead. To retain a running device across separate jobs, the same script must execute on a persistent Mac runner with the appropriate iOS runtime and exclusive access to the dedicated QA device. No permanent Mac has been provisioned.

The test inspects actual screenshots, first and thirtieth guest presents, successful AudioUnit setup, non-silent decoded PCM, valid sample rate, OpenAL source state and consumed buffers. These checks do not prove that speakers emitted audible sound, or that any specific commercial game is compatible.
