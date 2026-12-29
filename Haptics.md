# Haptics (Logitech MX Master 4)

Mac Mouse Fix can optionally send haptic waveforms to the Logitech MX Master 4 over HID++ when configured gestures complete. Haptics are **off by default** (opt-in) and do not affect unsupported mice. Only the MX Master 4 is currently known to expose the supported HID++ Haptic Feedback feature (`0x19B0`); detection is feature-based, and devices without that feature are ignored and receive no haptic configuration writes.

This file documents the implemented protocol, the configuration/UI integration, and—just as importantly—which parts are verified. **Mac Mouse Fix has not yet been verified against a physical MX Master 4 in this repository.** The protocol implementation is cross-checked against independent reverse-engineering projects and covered by synthetic unit tests.

## User-visible behavior

* The **Haptics** tab is shown only when the helper has found a connected device that exposes feature `0x19B0` and advertises at least one waveform. If the helper is disabled, the tab is hidden because support cannot be detected. If support changes while the app is open, the tab is shown/hidden dynamically.
* Reading raw HID reports on macOS requires **Input Monitoring** permission for **Mac Mouse Fix Helper** (`System Settings > Privacy & Security > Input Monitoring`). When a directly connected MX Master 4 is present and permission hasn't been decided yet, the helper requests it and keeps retrying until it is granted; no prompt is shown for unsupported mice. If the prompt was dismissed, or when using a Bolt/Unifying receiver (where the receiver's product ID can't identify the paired mouse before opening HID++), enable Input Monitoring manually for Mac Mouse Fix Helper (not the main app) and restart the app.
* The status bar menu also includes a **Haptics** toggle once a supported device is detected. It is hidden for unsupported devices.
* The **Haptics** tab has:
  * A global on/off switch.
  * Per-gesture checkboxes for Spaces, Mission Control, Scroll & Navigate, and Click & Drag.
  * Per-gesture waveform dropdowns (`Use Default` follows the global waveform).
  * A global intensity slider (`0...100`, default `50`).
  * A global default waveform/effect selector.
* Defaults:
  * `Haptics.enabled = false`
  * `Haptics.intensity = 50`
  * `Haptics.waveform = 0` (`Sharp State Change`)
  * `Haptics.gestureWaveforms.* = -1` (use default waveform)
  * All four gesture checkboxes are enabled, but they remain inactive until the global switch is on.
* Ordinary clicks, scrolling, and canceled drags do not trigger haptics. Only successful completion of one of the selected gesture outcomes does.
* If the selected waveform ID is not advertised by the device’s capability mask, the helper falls back to a supported waveform from the known catalog. The UI explains this.

## Configuration and migration

The configuration is a new top-level section:

```xml
<key>Haptics</key>
<dict>
    <key>enabled</key>
    <false/>
    <key>intensity</key>
    <integer>50</integer>
    <key>waveform</key>
    <integer>0</integer>
    <key>gestureWaveforms</key>
    <dict>
        <key>spaces</key>
        <integer>-1</integer>
        <key>missionControl</key>
        <integer>-1</integer>
        <key>twoFingerSwipe</key>
        <integer>-1</integer>
        <key>fakeDrag</key>
        <integer>-1</integer>
    </dict>
    <key>gestures</key>
    <dict>
        <key>spaces</key>
        <true/>
        <key>missionControl</key>
        <true/>
        <key>twoFingerSwipe</key>
        <true/>
        <key>fakeDrag</key>
        <true/>
    </dict>
</dict>
```

`Haptics.gestureWaveforms.<outcome>` overrides the global `Haptics.waveform` for one gesture outcome. `-1` (or a missing/invalid value) falls back to the global waveform.

`default_config.plist` has `Constants.configVersion = 26`. `Config.m` migrates existing configs from `24` to `25` by copying the default `Haptics` section into the user config, and from `25` to `26` by adding the default `Haptics.gestureWaveforms` overrides. Since `Haptics.enabled` is false and all overrides default to `-1`, these migrations do not change behavior.

`HapticsConfig` caches and validates the section on the helper config run loop. The HID++ worker receives immutable snapshots and does not read `Config` directly. `triggerOutcome:` resolves the per-outcome waveform through `HapticsConfig.waveformIDForOutcome:` before queueing it to the worker.

## Gesture integration

Haptic requests are emitted only from the non-cancelled deactivation path of modified drags:

| Gesture outcome | Config key | Source |
| --- | --- | --- |
| Horizontal dock swipe | `spaces` | `ModifiedDragOutputThreeFingerSwipe.m` |
| Vertical dock swipe | `missionControl` | `ModifiedDragOutputThreeFingerSwipe.m` |
| Scroll & Navigate / two-finger swipe | `twoFingerSwipe` | `ModifiedDragOutputTwoFingerSwipe.m` |
| Fake drag / Click & Drag | `fakeDrag` | `ModifiedDragOutputFakeDrag.m` |

The trigger call is non-blocking: it validates cached config on `configRunLoop()` and hands a timestamped request to the HID++ worker. It never waits for HID I/O on the input/gesture thread. Only the newest pending trigger is kept, and triggers older than 0.75 seconds are dropped, so a reconnect/probing backlog cannot vibrate long after a gesture.

## HID++ protocol implementation

`Shared/Haptics/HIDPPProtocol.{h,m}` is an IOKit-free protocol codec. `Helper/Core/Haptics/HapticsController.{h,m}` owns a dedicated non-blocking IOKit worker thread/run loop and an `IOHIDManager`.

### Framing

HID++ 2.0 reports use:

* Short report ID `0x10`: 7 bytes total, 3 payload bytes.
* Long report ID `0x11`: 20 bytes total, 16 payload bytes.
* Header: `[reportID, deviceIndex, featureIndex, (function << 4) | softwareID]`.

The implementation defaults to long reports. This matches direct Bluetooth behavior reported by `mx-haptics`, where macOS declares only the 20-byte HID++ report. The software ID is `0x0A`; software ID `0` is treated as a notification and never matches a request.

### Discovery

1. Match Logitech vendor ID `0x046D`.
2. Keep interfaces that look like HID++ interfaces:
   * Vendor primary usage page `>= 0xFF00`, or
   * MX Master 4 product ID `0xB042` (macOS bridges BLE mouse and vendor HID++ collections into one `IOHIDDevice`, so its primary usage page is a mouse).
3. Prefer devices whose report descriptor declares report ID `0x11` when macOS exposes the descriptor.
4. Resolve feature `0x19B0` through Root (`0x0000`, function `0x00`) rather than hard-coding a runtime feature index.
5. For the direct MX Master 4 interface, probe device index `0xFF`. For receiver-shaped interfaces, probe pairing slots `1...6`, then `0xFF`.
6. Confirm support by Root feature lookup, then read capabilities/config/status. Unknown or non-MX devices that do not expose `0x19B0` are released without writing to them.

Device open failures are logged and that interface is not used. Removal unregisters/unschedules the device, closes it if it was opened, drops its in-flight request, and either clears or re-targets the active device.

When a handshake finds a device with a non-zero waveform capability mask, the helper reports haptics support to the main app. The main app uses this to show the Haptics tab only for supported mice. It can also query the current state with `getHapticsSupport` on startup.

### Haptic feature `0x19B0`

| Function | Wire byte | Request | Reply |
| --- | ---: | --- | --- |
| getCapabilities | `0x00` | empty | bytes 4..7 are a big-endian waveform mask |
| getConfig | `0x10` | empty | `flags`, `intensity`, `(step << 4) | count` |
| setConfig | `0x20` | `flags`, `intensity`, `0x00` | resulting config |
| getStatus | `0x30` | empty | byte 0 is `0` when playback is allowed |
| playWaveform | `0x40` | waveform ID | echoes waveform ID |

Flags:

* Bit 0: firmware haptic playback enabled.
* Bit 1: power-saving mode.
* All other bits are unknown and are preserved on writes.

When MMF haptics are disabled, the worker does not write firmware config merely because a supported device was found. Once MMF has written config during a connection, disabling MMF haptics writes the disabled bit while preserving other flags. This avoids clobbering settings that Logi Options+ may have configured.

### Error replies

Both reply shapes are handled:

* HID++ 2.0: `featureIndex = 0xFF`; the function/software byte carries the request’s feature index; `payload[0]` repeats the request transaction byte; `payload[1]` is the error code.
* HID++ 1.0/receiver error: short report with feature byte `0x8F`; remaining layout mirrors the above.

## Tests

From the repository root:

```bash
clang -fobjc-arc -fmodules -framework Foundation -IShared/Haptics \
  Tests/Haptics/HapticsProtocolTests.m Shared/Haptics/HIDPPProtocol.m \
  -o /tmp/HapticsProtocolTests && /tmp/HapticsProtocolTests
```

The standalone Objective-C harness checks:

* Request/wire framing and round-tripping.
* Request validation.
* Successful-reply matching and notification rejection.
* HID++ 2.0 and receiver error replies/error codes.
* Big-endian waveform capability mask offsets and waveform fallback.
* Config parsing, enabled-bit clearing, and preservation of unknown/power-save flags.
* Status parsing and gesture config keys.

## Verification status

### Verified in this repository

* **Synthetic protocol tests:** framing, error decoding, capability parsing, waveform fallback, and config-flag preservation (see above).
* **Build verification:** App and Helper compile in Release with the new sources, storyboard scene, and localization catalogs.
* **Behavior by code review:** no haptics for ordinary clicks/scrolling, no firmware writes for unsupported devices, and no blocking HID I/O on gesture threads.

### Cross-checked from independent reverse-engineering projects

The following protocol facts agree across `mx4-sdk`, Solaar, OpenLogi/logi-tune-linux, mx4_linux, and/or logiops notes. They are treated as reliable software cross-checks, **not** as verification by Mac Mouse Fix:

* Vendor ID `0x046D`, MX Master 4 Bluetooth/WPID product ID `0xB042`.
* HID++ long report ID `0x11` (20 bytes) and short report ID `0x10` (7 bytes).
* Direct Bluetooth device index `0xFF`; Bolt/Unifying receiver pairing slots `1...6`.
* Haptic feature ID `0x19B0`, function layout, waveform capability mask location, and config layout.
* The known waveform catalog IDs `0x00...0x0E` and `0x1B`.
* The MX Master 4 BLE report descriptor declares the long report, and macOS may expose mouse and vendor HID++ collections in one `IOHIDDevice`.

### Externally reported hardware behavior, not verified here

* `mx-haptics` reports that raw HID enumeration/writing over BLE needed **Input Monitoring** permission and that direct BLE playback worked on a real MX Master 4 after granting it. MMF’s helper already requires Accessibility for normal operation, but Accessibility alone is not sufficient for `IOHIDDeviceOpen` on the MX Master 4 — Input Monitoring is separate. The helper now requests ListenEvent access for MX Master 4 and retries opening the HID manager automatically once it is granted.
* Local builds must be signed with an Apple signing identity and hardened runtime, and installed in `/Applications`. Ad-hoc signed or unsigned helpers fail to launch through `SMAppService` with `Launch Constraint Violation` on recent macOS (observed on macOS 27.3.1). Sign the whole app bundle (including the embedded helper and frameworks) with the same valid identity.
* `mx4-sdk`/community projects report Bolt receiver slot behavior and a real capability example (`0x08007FFF`). We have not confirmed this on a local Bolt receiver.

### Not yet verified on real hardware

An isolated `IOHIDManager` probe confirmed that macOS exposes the MX Master 4 as product ID `0xB042` with the 20-byte HID++ report descriptor, and that `IOHIDDeviceOpen` requires Input Monitoring. Actual gesture-triggered vibration was not yet hardware-verified by Mac Mouse Fix, so the following still requires a manual check after granting permission:

* Actual vibration of any waveform.
* Human-feel semantics of waveform names. The names are community reverse-engineering; `mx-haptics` explicitly says most were guesses, and `mx4-sdk` traces them to Solaar/community catalogs. The UI labels should be treated as descriptive, not measured.
* The real capability mask of a user’s firmware, including whether bit `0x1B` is always advertised.
* Behavior over Logi Bolt or an older Unifying receiver.
* Behavior over macOS USB/Bluetooth paths not covered by the references.
* Exact Input Monitoring/Accessibility permission interactions for MMF Helper.
* Timing feel of gesture-triggered haptics under real click-and-drag usage.

First hardware bring-up should:

1. Launch the built app/helper with debug logging.
2. Confirm the Root lookup finds feature `0x19B0` and record the returned runtime feature index.
3. Record `getCapabilities`, `getConfig`, and `getStatus` replies before writing config.
4. Test each connection method separately (direct Bluetooth, Bolt, and any wired/direct transport).
5. Play waveforms manually and correct the catalog/labels based on felt behavior.
6. Verify that disabled-by-default startup leaves existing firmware config untouched.

## References and attribution

The HID++ protocol details and macOS IOKit approach were informed by these open-source projects:

- [dwjordan/mx-haptics](https://github.com/dwjordan/mx-haptics) — MIT License, Copyright (c) 2026 Dave Jordan. Used as a reference for the macOS BLE/HID++ approach, Input Monitoring requirement, waveform catalog, and long-report behavior.
- [citren0/mx4-sdk](https://github.com/citren0/mx4-sdk) — MIT License, Copyright (c) 2026 citren0. Used as a cross-check for the `0x19B0` feature layout, error replies, capability masks, and receiver slot behavior.
- `lukasfri/mx4notifications`, Solaar, OpenLogi, logi-tune-linux, mx4_linux, and logiops were consulted as community protocol cross-checks; no source code from these projects was copied into Mac Mouse Fix.

The MIT notices for the two directly referenced MIT projects are retained in [ThirdPartyNotices.md](ThirdPartyNotices.md) and below:

```text
MIT License

Copyright (c) 2026 Dave Jordan (mx-haptics)
Copyright (c) 2026 citren0 (mx4-sdk)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
