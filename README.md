# Headphone Audio

Play music from your Mac through Bluetooth headphones and see which codec the headphones actually negotiated. One menu bar button starts a music session and gives you a way back to the macOS audio route. The development build follows your macOS language choice for English or Ukrainian. [Українська інструкція](README.uk.md)

<img src="docs/panel.png" width="352" alt="Headphone Audio panel in Ukrainian showing Liberty 5, LDAC at 48 kHz and a bitrate graph with example data." />

## Install with Homebrew

Requires macOS 14.2 or later, Homebrew and Apple Command Line Tools. For LDAC on soundcore Liberty 5, install the extended build.

```sh
brew tap pasichdev/headphone-audio
brew install pasichdev/headphone-audio/headphone-audio --with-extended-codecs
headphone-audio
```

If Homebrew asks you to trust the formula, run `brew trust --formula pasichdev/headphone-audio/headphone-audio` and repeat the install command. For AAC and SBC only, omit `--with-extended-codecs`. To add the extended codecs to an existing installation, use `brew reinstall pasichdev/headphone-audio/headphone-audio --with-extended-codecs`.

| Build | Available codecs | Playback |
| --- | --- | --- |
| Basic | AAC, SBC | The app streams through the system AAC encoder or the bundled SBC encoder. SBC XQ is available when the endpoint supports it. |
| Extended | LDAC, aptX HD, aptX, AAC, SBC | The app negotiates an extended codec when the headphones advertise one. Pairs advertising only AAC or SBC use the ordinary macOS audio route. |

## Listen

1. Connect your headphones and select them in the Mac's Sound output menu.
2. Open the headphone icon in the menu bar and click **Увімкнути автоматичну якість** (Enable automatic quality). macOS may request Bluetooth and system audio recording access. Allow a brief interruption while the devices negotiate.
3. Play music. The panel shows the active codec and sample rate. The 30-second graph measures data written to the Bluetooth media channel, including transport headers. The screenshot above uses example data.

The app remembers the pair after a successful connection. On **soundcore Liberty 5 (A3957)**, the extended build can also enable LDAC on the earbuds. If the earbuds advertise only AAC and SBC, click **Увімкнути LDAC на Liberty 5** (Enable LDAC on Liberty 5). The setting persists on the earbuds. The app checks the advertised codecs after reconnection.

To undo the Liberty 5 setting, connect the earbuds to an Android phone, open the soundcore app, select Liberty 5, open **Settings → Sound Mode**, switch away from LDAC and reconnect to the Mac. Returning audio to macOS changes routing for this Mac. The sound mode setting stays on the earbuds.

### Calls in the development build

When another app opens a physical microphone, Headphone Audio hands playback and the headset profile to macOS. This covers the built-in mic, Bluetooth and USB inputs. Recording and voice chat use the same signal. Music mode resumes after three continuous seconds without microphone use if the same headset is still selected. A brief mute that closes the microphone for longer can also trigger a switch.

For virtual-only microphones, or to put macOS in control before joining a meeting, choose **Return audio to macOS**. Choose **Enable automatic quality** after the meeting to re-enable automatic music mode. Headset playback buttons forward commands to the active Mac player when it supports system media controls.

### Local diagnostics in the development build

Choose **… → Record diagnostics**, reproduce the issue and choose **Stop diagnostics**. **Show log in Finder** reveals `~/Library/Logs/HeadphoneAudio/session.log`. Each recording replaces the previous one and stops at 2 MiB. Logs can contain Bluetooth addresses, device names and timing. Review the file before sharing it. The app writes text locally and never records microphone samples.

The Homebrew release 0.2.1 has the Ukrainian panel and manual return to macOS for calls. Build this checkout to try the newer call handling, diagnostics and localization.

## Build and check

The menu bar interface uses Objective-C and AppKit. The bitrate graph and bundled codec components use C. To build the basic app from a fresh checkout, run the following commands.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DHEADPHONE_EXTENDED_CODECS=OFF
cmake --build build --parallel
build/HeadphoneAudio.app/Contents/MacOS/HeadphoneAudio --check-codecs
open build/HeadphoneAudio.app
```

To run the hardware-independent regression tests, configure with `-DBUILD_TESTING=ON`, build, then run `ctest --test-dir build --output-on-failure`.

For the extended build, the Homebrew formula fetches the optional encoder sources at a pinned revision. The same in-memory test is available after installation as `headphone-audio --check-codecs`. It runs without switching the audio route. Use `--check-codecs --bundled` in a sandbox without access to the macOS AAC encoder.

The app uses a Core Audio process tap and the Blue Bloom Bluetooth engine. The engine uses private macOS Bluetooth interfaces, so compatibility needs retesting after OS updates. Physical testing so far covers short LDAC sessions on Liberty 5 with an Apple silicon Mac. See the [testing and release checklist](docs/CHECKLIST.md) for results and outstanding work.

## Licensing

The original Headphone Audio code is available under the [MIT license](LICENSE). Blue Bloom has its own [MIT license](vendor/bluebloom/LICENSE). The bundled AOSP SBC code includes an [Apache 2.0 notice](vendor/bluebloom/third_party/sbc/NOTICE). The optional build uses libldac under Apache 2.0 and libfreeaptx under LGPL 2.1 or later. Codec technology and trademarks can carry additional terms when distributing products. See the [source provenance](vendor/bluebloom/ORIGIN.md), [upstream codec notices](https://github.com/jonathanlu98/bluebloom/blob/7c4b2fa03b2e785d13d5e650a30f8751dab54c1a/third_party/README.md) and [Sony LDAC information](https://www.sony.co.jp/en/Products/LDAC/).

Homebrew builds and ad-hoc signs the app on your Mac. This installation path requires no paid Apple developer membership. Developer ID signing and notarization for distributing a prebuilt app are separate. [Apple Developer ID](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)
