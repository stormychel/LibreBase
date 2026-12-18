<div align="center">

<img src="iOS/LibreBase/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="120" alt="LibreBase icon" />

# LibreBase

**An independent, open-source iOS app that connects your QardioBase smart scale to Apple Health.**

When Qardio Inc. shut down in 2025 — app delisted, servers dark — the scales kept working over Bluetooth. LibreBase is a small SwiftUI client that talks to the scale directly and logs your weight into HealthKit, so your data never depends on a vendor again.

![platform](https://img.shields.io/badge/platform-iOS-blue)
![swift](https://img.shields.io/badge/Swift-5-orange)
![license](https://img.shields.io/badge/license-MIT-green)
![tested](https://img.shields.io/badge/tested-QardioBase%201%20only-orange)

<a href="https://buymeacoffee.com/stormychel"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-support-FFDD00?logo=buymeacoffee&logoColor=black" alt="Buy me a coffee" /></a>

</div>

> **Compatibility:** works with the **original QardioBase (1st generation, model B100)** and the **QardioBase 2 (B200)**. **QardioBase X** is verified by a tester. **Have another Qardio Base?** Please try LibreBase and tell us how it went — email **librebaseapp@michelstorms.dev** or send a capture log (see [Contributing](#contributing)). Your reports help us support more scales.

---

## TestFlight

While I work with Apple on having this allowed to be on the iOS App Store, I will [provide this TestFlight link](https://testflight.apple.com/join/HDt1gpjR) - please share your feedback while testing, your input will be of tremendous help!

Important note: this app will always remain free and an Android version may be coming if there's enough interest.

---

## Features

- **Direct Bluetooth LE** connection to the QardioBase — no account, no cloud, no Qardio app required.
- **Automatic weigh-in.** Step on the scale; the reading appears and is saved to Apple Health.
- **Apple Health integration.** Weight is written to HealthKit's Body Mass.
- **In-app BMI** computed from your height (read from and synced back to Apple Health), with a unit-aware picker. The scale's own BMI is deliberately *not* used — see [BMI & units](#bmi--units).
- **Units.** Weight shows kg or lb: Automatic (your region) or a fixed choice in the app; the watch follows the unit set in the Health app. Height shows cm or ft/in based on your region. Canonical metric values are always what's stored in Health.
- **Battery and connection status** at a glance, with a one-tap reconnect.
- **Recon mode** — an optional BLE capture log for inspecting the scale's GATT services and payloads, useful for supporting new hardware.

## Requirements

- iPhone running iOS 26.5 or later.
- A **QardioBase (1st generation, B100)** or **QardioBase 2 (B200)** smart scale. QardioBase X is verified by a tester; see [Supported hardware](#supported-hardware).
- To build and run on a device: Xcode 26+ and an Apple Developer account (HealthKit requires a provisioned device, not the simulator, for real data).

## Build & run

```bash
git clone https://github.com/stormychel/LibreBase.git
cd LibreBase/iOS
open LibreBase.xcodeproj
```

1. Select the **LibreBase** scheme and your device.
2. Set your own signing team (Signing & Capabilities → Team). The bundle id is `com.michelstorms.LibreBase`; change it to your own.
3. Build and run. On first launch, grant the Bluetooth and Health permissions when prompted.
4. Step on the scale.

## How it works

The app is intentionally small — three types:

| File | Responsibility |
|------|----------------|
| `ScaleClient.swift` | CoreBluetooth: scans for the scale, connects, discovers services, parses weight, and exposes connection/battery state. |
| `Health.swift` | A thin HealthKit wrapper: authorization, saving weight, and reading/writing height. |
| `ContentView.swift` | The single SwiftUI screen: live reading, BMI, height picker, toggles, and recon log. |

### Reading weight

The QardioBase is discovered by name and advertised service, then connected. LibreBase reads the weight from whichever of two paths the unit exposes:

1. **Standard BLE Weight Measurement** (`0x2A9D`) — the SIG-spec'd payload, normalized to kilograms (handling the imperial flag).
2. **Qardio proprietary result** — after the scale signals "done", LibreBase reads characteristic `B24F98BE-…`, which returns a plain-JSON final measurement.

In both cases weight is normalized to **kilograms internally** and only converted for display.

### BMI & units

BMI is **computed in-app**, never taken from the scale. The scale can only report BMI if it knows your height, and that height could previously only be set through the now-discontinued Qardio app — so for most users it is stale, belongs to another person, or is absent entirely. Instead, LibreBase:

- reads your height from Apple Health to seed the value automatically,
- lets you adjust it with a wheel picker (cm, or ft/in by locale), and
- writes any edit back to Health, so the two never diverge.

BMI is then `weight / height²`, shown only once a height is known, and saved to Apple Health with each weigh-in (Health doesn't work it out itself).

### Recon mode

Toggling **Recon mode** makes the client discover *every* service and characteristic and log each payload as hex. This is how the protocol below was mapped, and it's the starting point for adding support for other models.

## Privacy

LibreBase has no servers, no analytics, and no network code. Everything happens on-device over Bluetooth and through HealthKit. Your weight and height never leave your phone except where *you* sync HealthKit via iCloud. The app declares `ITSAppUsesNonExemptEncryption = false` (it uses no encryption beyond the OS).

## Supported hardware

| Model | Status |
|-------|--------|
| QardioBase (1st gen, B100) | ✅ Tested — weight → Health works |
| QardioBase 2 (B200) | ✅ Verified by a tester — same profile as the B100 |
| QardioBase X (BX00) | ✅ Verified by a tester — standard SIG profile with a User Data consent step; weight, body fat, water, muscle and pulse reach the app and Apple Health (#41) |

Body composition comes from the scale's own result JSON: **body fat %** and the **lean body mass** derived from it are saved to Apple Health; water, muscle and bone are shown in the app only (HealthKit has no types for them). It is skipped when the scale reports an implausible impedance — weigh in barefoot.

On a shared scale, LibreBase saves only the weigh-ins of one on-scale user (the first one it sees; change it under **Save weigh-ins for** on the main screen), so other household members' weights don't land in your Apple Health.

## Roadmap

- **QardioBase X** support.
- Weigh-in history view in-app.
- ~~Contribute a **QardioBase driver to [openScale](https://github.com/oliexdev/openScale)** on the Android side.~~ Done by the community: [openScale PR #1557](https://github.com/oliexdev/openScale/pull/1557) adds QardioBase / QardioBase 2 support (in review upstream). Android users, follow that PR.

## Contributing

Issues and PRs welcome — especially capture logs from a QardioBase 2 or X (use Recon mode and paste the log). If you're adding a model or decoding body composition, the [protocol notes](#appendix-reverse-engineering-notes) below are the place to start.

## License

[MIT](LICENSE) © Michel Storms. Note: [openScale](https://github.com/oliexdev/openScale) is GPL — treat its impedance formulas as a *reference*, not copy-paste, in this permissively-licensed app.

## Acknowledgements

- **LibreArm** — the open-source QardioArm revival that proved the approach (BLE reverse-engineering + HealthKit, approved on the App Store as a wellness app).
- **[openScale](https://github.com/oliexdev/openScale)** (oliexdev) — the reference open-source scale project and its "how to support a new scale" workflow.
- **[@wedsa5](https://github.com/wedsa5)** — reverse-engineered the QardioBase 2 for openScale ([PR #1557](https://github.com/oliexdev/openScale/pull/1557)); the state values, padded result JSON and connect-time result read noted below come from that work.
- **Nordic nRF Connect / nRF Sniffer** and Apple **PacketLogger** — the BLE recon and capture tooling.

---

## Appendix: reverse-engineering notes

These are the findings behind the implementation, kept for anyone supporting new hardware or decoding body composition.

### QardioBase B100 GATT profile

The tested unit does **not** expose the standard Weight Scale (`0x181D`) or Body Composition (`0x181B`) services. It exposes Device Info, Battery, and a custom Qardio service:

| UUID | Meaning observed |
|------|------------------|
| `A78AF805-8F3F-4E8F-A964-318B768BC38C` | control/state notify: `00` idle, `01` configuration mode, `02` ready, `03` measuring, `06` done (result ready), `0C` going to sleep (the scale then disconnects) |
| `9F3F4E1B-37D7-4F95-B374-CF585D808BEB` | noisy engineering/debug stream; also the command channel (`00 00 <cmd> [args]`, replies `00 00 <cmd> <value>`) |
| `B24F98BE-9CD4-4F82-B935-01F18F104EDE` | final measurement JSON; read after state `06`. Once read, further reads fail until the next weigh-in |
| `1EC92A15-14E0-43E7-A990-CB37000990BA` | calibration JSON |

### QardioBase X GATT profile

The X (`Model Number String` = `BX00`) exposes none of the B100 vendor service. It speaks the standard Bluetooth SIG stack instead:

| Service | Characteristics |
|---------|-----------------|
| Weight Scale `181D` | `2A9D` measurement [notify,indicate], `2A9E` feature (`27 00 00 00`: timestamp, multiple users, BMI, weight resolution **0.05 kg**) |
| Body Composition `181B` | `2A9C` measurement [notify,indicate], `2A9B` feature (`ff 23 00 00`: mass resolution 0.05 kg) |
| User Data `181C` | `2A8C` gender, `2A80` age, `2A85` date of birth, `2A8E` height, Database Change Increment, **User Control Point** `2A9F`, `2AFF` |
| Current Time `1805` | `2A2B` [read,write,notify] — reads 1970 on a scale the Qardio app never set |
| Vendor | `FFE1`/`FFE2`, `FFF1`/`FFF2`, service `8018` (`8020`–`8023`) — all-zero reads, purpose unknown |

Two captures show the scale connecting and then staying silent, with every User Data field reading `ff` (no user selected). LibreBase therefore writes the current time, then runs the User Data consent flow on the User Control Point — **Register New User** (`01` + a consent code; the scale answers `20 01 01 <index>`) once per scale, then **Consent** (`02 <index> <code>`) on every connection — before expecting `2A9D`/`2A9C` indications. This is implemented from the spec and the captures; whether the X accepts it is unverified. If you have an X, a "Report your scale" capture from a build with this flow shows the control-point responses.

Masses are decoded at the resolution the feature characteristics advertise, not the spec's 0.005 kg default — the X's raw weight is in 0.05 kg units, so the default reads 10× too low (#54). If the scale refuses Register New User with "operation failed", its user slots are most likely all taken, e.g. by profiles the Qardio app created (#58).

### Final measurement JSON

After state `06`, reading `B24F98BE-…` returns plain UTF-8 JSON. This is the reliable source LibreBase uses. A B100 result, and a QardioBase 2 (B200) one:

```json
{"weight":"76.0","bmi":"19.3","z":"2031","fat":"57","tbw":"31","bmc":"3","mt":"9","sm":"17"}
{"id":"…","weight":"71.4","bmi":"24.7","z":"574","fat":"22","tbw":"50","bmc":"4","mt":"14","sm":"37","algorithm":"0","user":"daddy","userid":"…"}
```

| Field | Meaning | Used |
|-------|---------|------|
| `weight` | kg | ✅ |
| `z` | foot-to-foot impedance (Ω) | gate: outside 200–1200 the composition is discarded (the B100 sample above, `z` 2031, is noise) |
| `fat` | body fat % | ✅ shown, saved to Health |
| `tbw` | total body water % | shown |
| `sm` | skeletal muscle % | shown |
| `bmc` | bone mineral content % | shown |
| `mt` | unconfirmed | ignored |
| `algorithm` | body-composition model the scale used | ignored |
| `user` / `userid` | on-scale user the weigh-in was attributed to (B200) | ✅ filters whose weigh-ins are saved |
| `bmi` | from a height stored on the scale | ignored (see [BMI & units](#bmi--units)) |

The B200 exposes the same three characteristics as the B100 (`A78AF805-…` `read,write,notify`; `9F3F4E1B-…` `write,writeNR,notify`; `B24F98BE-…` `read`) and no standard `181D`/`181B` service.

Notes from the openScale QardioBase 2 driver (see Acknowledgements):

- The JSON can be padded with trailing NUL bytes; strip them before parsing.
- The scale may already be at state `06` when the link comes up (it measures while the phone is still connecting), so LibreBase reads the state once on connect as well as subscribing to it.
- On the QardioBase 2, `id` ends in the weigh-in time as 10 digits of Unix seconds (the scale clock, set by the app over the command channel), and `user`/`userid` name the on-scale profile; a guest weigh-in has neither. `bmc` is most likely bone mass in whole **kg** rather than a percentage (inferred: the official app never displayed it). `mt` is Qardio's own "muscle" share of body weight, not skeletal muscle.
- Profiles, time sync, select-user and reset all go through the command channel; the openScale driver documents the commands if LibreBase ever manages on-scale users.

### Decoding the engineering stream (optional)

You do **not** need this if you read the JSON, but for reference: the `9F3F…` stream carries raw load-cell frames, and `1EC9…` exposes calibration:

```json
{"0":"0","50":"5945","100":"11888","150":"17836","z":"523"}
```

That's ≈ `118.907` raw counts per kg, with `z` a millikilogram offset (`523` → `+0.523 kg`). A known-good frame for an expected `87.4–87.7 kg` weigh-in:

```text
21 70 28 10
raw = littleEndian(bytes[1...2]) = 0x2870 = 10352
kg  = raw / 118.907 + 0.523 = 87.6 kg
```

Many of the engineering stream's 16-bit windows are false positives and can repeat between users — prefer the JSON characteristic.

### Capturing a new device

1. Enable **Recon mode** in the app and step on the scale — the log shows every service, characteristic, and payload.
2. For deeper captures, an **nRF52840 dongle + nRF Sniffer** (into Wireshark, filter `btatt`) records the live link with best fidelity.
3. Note your exact model and serial; QardioBase 2 / X may differ in services or firmware.

> Reverse-engineering hardware you own from a defunct vendor for interoperability is broadly defensible, but this is engineering documentation, not legal advice.
