# Resono

Resono is a macOS menu bar app for LDAC, aptX HD and aptX playback. Select your Bluetooth headphones and start automatic quality with one click. The panel shows the negotiated codec, sample rate and live transport bitrate. The interface is available in English and Ukrainian. [Ukrainian guide](README.uk.md)

<img src="docs/social-preview.png" width="640" alt="Sound and Connection tabs of the menu bar panel with a simulated LDAC session." />

The image shows the menu bar controls with illustrative data. **Open Resono window** in the **…** menu shows the same session in a full window with a sidebar: listening session, device profile, compatibility and audio settings. The app has a Dock icon while that window is open.

<img src="docs/window.png" width="640" alt="The Resono window with the listening session page: bitrate graph, codec choices and connection health, with illustrative data." />

## Install with Homebrew

Requires macOS 14.2 or later, Homebrew and Apple Command Line Tools. These commands install the stable release with all five codecs.

```sh
brew tap pasichdev/resono
brew install --with-extended-codecs pasichdev/resono/headphone-audio
headphone-audio
```

Omit `--with-extended-codecs` for AAC and SBC only. If Homebrew requests trust, run `brew trust --formula pasichdev/resono/headphone-audio` and repeat the installation. To update an existing stable installation, run `brew update` and then `brew upgrade headphone-audio`. Existing installations can keep the original `pasichdev/headphone-audio` tap.

| Build | Available codecs | Playback |
| --- | --- | --- |
| Basic | AAC, SBC | The app streams through the system AAC encoder or the bundled SBC encoder. SBC XQ is available when the endpoint supports it. |
| Extended | LDAC, aptX HD, aptX, AAC, SBC | Automatic uses the macOS audio route for pairs advertising only AAC/SBC. Explicitly selecting an advertised AAC or SBC codec allows that pair to use the app's sender and EQ. |

## Listen

1. Connect your headphones and select them in the Mac's Sound output menu.
2. Open the headphone icon in the menu bar and choose **Enable automatic quality**. Grant Bluetooth and system audio recording access if macOS asks. Expect a brief interruption during negotiation.
3. Start playback. The graph shows the last 30 seconds of data written to the Bluetooth media channel, including transport headers. **Return audio to macOS** restores the system route.

### Sound and connection details

| Control | What it does |
| --- | --- |
| **Volume** | Drag the slider in the main panel during playback. The app adjusts the headset's own volume when it acknowledges the command, or adjusts the audio before encoding. On a macOS-managed Bluetooth output the slider uses the system volume control when available. |
| **Battery** | Liberty 5 shows the last reported levels for Left, Right and Case, with a charging indicator on either earbud when reported. Other headsets can show one overall reading during a stream. Unavailable readings stay hidden. |
| **Connection details → Sound → Codec** | Stay on Automatic or prefer a codec discovered on this pair. The main panel shows the actual result. |
| **LDAC quality** | Choose Adaptive or a fixed target. At 48/96 kHz the fixed levels are 330, 660 and 990 kb/s. |
| **Playback mode** | Music tolerates a longer capture queue during congestion. Video trims stale audio sooner. |
| **Parametric EQ** | Set center frequency, gain and Q for one stereo band before encoding. Reset EQ restores flat playback. |
| **Connection** | Inspect the last advertised codecs, rates and channel modes. During a stream, check packets sent, write errors, buffer-full events, dropped frames and the estimated sender queue. Headset delay appears when reported. |

The Mac remembers codec preference, LDAC quality, EQ, playback mode and your chosen playback volume separately for each pair. When the headphones are disconnected, the panel shows the last saved profile. You can edit the saved codec, LDAC quality, EQ and playback mode there. The volume slider shows the last chosen level and becomes adjustable when the pair is selected again. The panel also remembers the open tab and whether details were expanded. Automatic playback can resume once the remembered pair is the selected output again. [Compatibility and measurement guide](docs/COMPATIBILITY.md) · [Testing checklist](docs/CHECKLIST.md)

### Headset controls

On **soundcore Liberty 5 (A3957)** with its control service available, the extended build can offer **Enable LDAC on Liberty 5** when the earbuds advertise only AAC and SBC. This writes a persistent setting to the earbuds and checks the endpoints after reconnection. The panel also offers **… → Noise control** for noise cancellation, transparency and normal listening on this model. These new mode controls await a physical listening test.

To undo the Liberty 5 setting, connect the earbuds to an Android phone, open the soundcore app, select Liberty 5, open **Settings → Sound Mode**, switch away from LDAC and reconnect to the Mac. Returning audio to macOS changes routing for this Mac. The sound mode setting stays on the earbuds.

### Calls

When another app opens a physical microphone, Resono hands playback and the headset profile to macOS. This covers the built-in mic, Bluetooth and USB inputs. Recording and voice chat use the same signal. Music mode resumes after three continuous seconds without microphone use if the same headset is still selected. A brief mute that closes the microphone for longer can also trigger a switch. If a program listens all the time, such as dictation or a voice assistant, turn on **Keep music while a microphone is in use** in the **…** menu. Calls then use another microphone until you turn it off.

For virtual-only microphones, or to put macOS in control before joining a meeting, choose **Return audio to macOS**. Choose **Enable automatic quality** after the meeting to re-enable automatic music mode.

### Login, updates and diagnostics

The **…** menu offers **Launch at login** and a manual check for tagged GitHub releases. Optional automatic checks run approximately daily while the app is open. The release dialog links to release notes and provides Homebrew upgrade instructions.

Choose **… → Record diagnostics**, reproduce the issue and choose **Stop diagnostics**. **Show log in Finder** reveals `~/Library/Logs/HeadphoneAudio/session.log`. Each recording replaces the previous one and stops at 2 MiB. Logs can contain Bluetooth addresses, device names and timing. Review the file before sharing it. The app writes text locally and never records microphone samples.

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

The app uses a Core Audio process tap and the Blue Bloom Bluetooth engine. The engine uses private macOS Bluetooth interfaces, so compatibility needs retesting after OS updates.

## Licensing

The original Resono code is available under the [MIT license](LICENSE). Blue Bloom has its own [MIT license](vendor/bluebloom/LICENSE). The bundled AOSP SBC code includes an [Apache 2.0 notice](vendor/bluebloom/third_party/sbc/NOTICE). The optional build uses libldac under Apache 2.0 and libfreeaptx under LGPL 2.1 or later. Codec technology and trademarks can carry additional terms when distributing products. See the [source provenance](vendor/bluebloom/ORIGIN.md), [upstream codec notices](https://github.com/jonathanlu98/bluebloom/blob/7c4b2fa03b2e785d13d5e650a30f8751dab54c1a/third_party/README.md) and [Sony LDAC information](https://www.sony.co.jp/en/Products/LDAC/).

Homebrew builds and ad-hoc signs the app on your Mac. This installation path requires no paid Apple developer membership. Developer ID signing and notarization for distributing a prebuilt app are separate. [Apple Developer ID](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)
