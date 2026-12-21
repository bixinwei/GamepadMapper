# Original H5GG LiveContainer compatibility build

Source: H5GG/H5GG at b47b56676c89124362bd11aa3aaf95b02c07ca22 (MIT; bundled ldid AGPL source remains at that upstream commit). The user's binary's embedded Chinese and English HTML matched the upstream files verbatim ignoring trailing newline. Build from upstream with a small inspectable patch, preserving the original H5GG native floating UI, HTML, JS API and JJMemoryEngine. The default address upper limit is the only HTML change. It is expanded from 0x200000000 to 0x800000000000.

- Original region mapping and scan predicates remain. Readable prefixes of regions are processed in bounded chunks; when there is an unreadable page, subsequent blocks are still scanned. Failed remaps attempt safe copy fallback. Refinement retries the original candidate address when the old mapping is not available, never reads beyond a truncated region.
- Same-process only; writes only to ordinary writable non-executable memory. No cross-process target or permission escalation.
- Automatic real in-process memory self-test when the original h5ggEngine creates its instance; report in Documents/H5GG-SelfTest.txt and available via h5gg.selfTest(). Native macOS jobs run the same actual engine on real mapped memory, test 100→125 refresh/refine and verify write/readback, including addresses on both sides of an unreadable guard page. A second test begins within a region: an earlier match outside the requested start address must not suppress valid subsequent matches. macOS tests are not an iOS device test.
- Unmodified upstream binary/source and patch are available in GitHub. To rebuild, check out upstream at the pinned commit as upstream/, then run h5gg-original/build.sh on macOS with Xcode. Runtime compatibility with iOS 27 and a particular guest engine needs device testing.


## v8.0 (custom LiveContainer build; not an official upstream release)
- Preserve original popup layout and interfaces. Text input with decimal keyboard hint avoids the original number→text type change resetting the caret; open and type-select place the caret at the end. Version label and numeric API version 8.0.
- If refinement returns zero, show how many old candidates were readable, invalid, or excluded by the requested range. Do not silently replace results with a fresh search. Latest diagnostics also saved to H5GG-SearchDiagnostics.txt; read-only, unmapped, encoded, relocated or different-width values can still be absent.
- Native Mach self-test adds real address relocation, inaccessible old page, and narrowed range tests. Fix stale out-of-range candidate groups while keeping aligned original scan. A JS test checks initial caret placement and stale timers; actual iOS keyboard behavior still requires device verification.

## v8.1 (custom LiveContainer build)
- Attach the built-in floating menu to the existing game UIWindow, not a second UIWindow; no orientation, root controller, window frame, level or key-window changes. Host migration follows normal game windows. Main built-in menu opens offline.
- Optional lock on an individual result, with lock marker and Unlock All. The independent serial timer samples every 50 ms and rewrites only changed values; maximum 16 non-overlapping values, same-process writable non-executable memory only. Unlocking or backgrounding clears holds; no saved raw addresses. Changed/unreadable mappings are dropped. Addresses reused inside an unchanged allocation cannot be identified reliably; do not leave locks enabled while changing levels or loading saves.
- Native test exercises initial write, game-style overwrite, restoration, unrelated address isolation, unlock, and read-only mapping invalidation. UIKit behavior must be verified on an actual guest game.


## v8.2: investigate locks that work in some games but not others
- Production strict GCD timer checks every 8 ms (best effort, not a real-time guarantee), not 50 ms. Only active, explicit same-process writable, non-executable addresses are checked and differing values are restored. Still no code patching or memory protection changes.
- Compare VM backing object identity, tag and offset at the address; tolerate a split/merge with unchanged identity. Capture the mapping after the first successful write instead of before. Unmapped, changed or unwritable mappings are dropped. An address reused inside an unchanged allocation still cannot be reliably recognized.
- Refresh individual locked rows using immediate reconciliation and actual typed read-back; show the target separately if a concurrent writer wins, never fabricate a locked value. New lock status shows active count, restore count, drops and detailed timer ticks, competing writes, immediate mismatches and read/write errors. Tap the status line for details. Foreground session only, clear on background.
- Native test runs the actual asynchronous dispatch source against eight repeated real Mach writes, checks refresh read-back and verifies unlock stops restoration. Separate JS tests exercise lock row rendering. Neither test proves stability in every engine or the user's iOS 27.0.1 device.

## v8.4: remove saved pointer tracking
- Restores the v8.2 feature set, with version 8.4: original search, refine, refresh, edit, explicit temporary per-address locks, diagnostics, caret and single-window fixes.
- Removes the v8.3 Save item/automatic modification UI, native pointer chain scanning/verification API, all tracker timers and startup loading. Existing saved-item configuration files are inert and are not read or deleted. No automatic cross-level edits.
- The explicit foreground-only address locks are unchanged from v8.2; note the existing address-reuse limitation. Builds test actual native memory search/refine and the async lock implementation, both HTML cursor and lock behavior, and absence of all v8.3 tracking integration.
- Tag the H5GG menu, floating button and native modal roots with an overlay identifier. GamepadMapper 1.2 uses the tag to bypass touch coordinate repair for H5GG; old H5GG FloatMenu/FloatButton roots also have a legacy class fallback. No second game window or layout change.

## v8.5: keep locks when switching to the background
- Install the application lifecycle observers on the main thread before exposing the lock API. Will-resign-active and did-enter-background pause explicit address locks instead of erasing them. Timer and locked refresh paths cannot restore values while paused. Existing lock records and checkboxes remain selected.
- On did-become-active, validate each retained mapping and immediately resume the valid holds in the same process. Invalid or unwritable mappings drop as before. Manual unlock remains effective even during a pause. No raw addresses saved across game/process restarts, and no pointer tracker.
- Native regression tests exercise the actual timer, pause and resume, read-back without background writes, invalidation while paused and manual unlock. iOS notification delivery still requires real-device verification.

## v8.6: explicit big-endian guest-memory support
- Add a bilingual byte-order selector: native little endian (default) and big endian for Xbox 360 guest memory. Explicit I/U16/32/64BE and F32/64BE types preserve byte order per result/lock. I8/U8 are unchanged.
- Native numeric input/output is converted only at the engine boundary; scans and refinements decode guest bytes, typed reads decode them, writes encode them, and locks compare/restore the same typed values using the existing lifecycle. Individual result edits use the stored type, not the current selector. Bulk writes skip candidates of a different byte order.
- No hard-coded Xbox guest-memory base: scans include same-process readable/writable non-executable VM mappings in the supplied host address range, including shared mappings. A mapped guest-RAM fixture exercises aliases, BE search and refine, native decoy, reads, writes and lock restoration. Real XeniOS/Dead Space device testing is still required; games can store values in unusual types, relocated or encoded data.

## v8.7: direct endian-mode buttons
- Replace the native HTML select (which may fail to present its picker inside LiveContainer) with two inline touch buttons. Selected mode stays highlighted; explicit tapping the opposite mode clears stale search results, not active locks. Programmatic row type selection does not clear results.
- Bilingual JS regression tests execute both buttons' actual inline click handlers, verify state/type changes, and confirm user versus programmatic behavior. No change to the successfully tested v8.6 native endian memory implementation.
