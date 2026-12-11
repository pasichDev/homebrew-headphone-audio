# Headphone and codec compatibility

Headphone Audio discovers the Classic Bluetooth audio endpoints advertised by the connected headphones. The same discovery works across brands. A streaming session needs a codec and channel configuration that both the build and the headphones support. The engine uses private macOS Bluetooth interfaces, so a successful test applies to the recorded headset firmware and macOS version. [Bluetooth SIG A2DP specification](https://www.bluetooth.com/specifications/specs/advanced-audio-distribution-profile-1-4-1/)

| Connection or feature | What to expect |
| --- | --- |
| Classic Bluetooth stereo (A2DP) | The basic build includes SBC and AAC. The extended build adds LDAC, aptX and aptX HD. SBC is mandatory for A2DP. Each other codec needs explicit support from the headphones. |
| LE Audio, wired and USB headphones | These use the macOS audio route. The app's Classic A2DP sender cannot negotiate LC3 or change a USB headset's audio format. |
| Calls and headset microphones | macOS manages the microphone and call audio. Opening a physical microphone hands control back to macOS during automatic music playback. A headset using its Bluetooth microphone can switch to a lower-bandwidth voice connection. [Apple's Bluetooth sound-quality guide](https://support.apple.com/en-us/102217) |
| Volume in an app-managed stream | The slider uses acknowledged AVRCP absolute volume when available. If a pair lacks this control or stops responding, the sender can attenuate its PCM audio down to silence before any of the supported codecs. The physical amplifier sets the upper limit. The Mac saves an explicit listening level as soon as it changes. The sender restores it before the first packet of a new session and adjusts its gain when the headset reports its amplifier level. A quieter hardware amplifier can limit the restored level. |
| Volume on the system route | On the selected Classic or LE Bluetooth output the panel uses a writable Core Audio volume control when available. The slider disappears on outputs without usable controls. |
| Battery | During a stream the panel can display the overall level supplied through the headset's hands-free connection. Liberty 5 also supplies separate component readings. Unreported components stay hidden. |
| Headset settings | The device-specific LDAC, noise cancellation, transparency and normal mode controls target soundcore Liberty 5 (A3957). |

### What Liberty 5 reports

While the panel is open, the app can request the A3957 state over its control service once every 30 seconds. Left, right and case readings have ten steps from 10% to 100%. The case value is the last level relayed by the earbuds. Each earbud has its own charging flag. The case charging status is unknown. Reading battery levels does not change any device setting. [A3957 battery mapping and state fixtures](https://github.com/Oppzippy/OpenSCQ30/blob/282fc22521a97f78f12f15e9a403dc27e09214c0/lib/src/devices/soundcore/a3957.rs#L67-L78)

The same model's protocol also describes left and right firmware versions, noise control mode, and settings for multipoint, wear detection and gaming mode. These fields describe device capabilities or settings. For example, wear detection being enabled does not tell the panel which earbud is currently in an ear. [A3957 state layout](https://github.com/Oppzippy/OpenSCQ30/blob/282fc22521a97f78f12f15e9a403dc27e09214c0/lib/src/devices/soundcore/a3957/packets/inbound/state_update.rs#L90-L122)

## Choosing a codec

Use the codec currently shown for the active stream to confirm what is playing. The compatibility list describes the capabilities announced during discovery. A requested codec on its own cannot establish support. A vendor app setting, firmware update or change to multipoint mode can change the endpoints a pair advertises. Reconnect after changing a headset setting and check discovery again.

For LDAC, the fixed encoder targets are 330, 660 and 990 kb/s at 48 or 96 kHz. The corresponding targets at 44.1 or 88.2 kHz are 303, 606 and 909 kb/s. Adaptive mode adjusts the encoder's target as the sender encounters congestion. The panel's live bitrate counts media bytes including transport headers over a short window, so it can differ from the encoder target. [Sony's LDAC overview](https://www.sony.co.jp/en/Products/LDAC/) · [LDAC encoder presets in this build](../vendor/bluebloom/Engine/CodecLDAC.m)

The engine captures rendered stereo PCM from macOS, with no Dolby Atmos decoder or access to audio-object metadata. [Apple's Core Audio tap guide](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)

## Interpreting connection health and delay

| Reading or setting | Meaning |
| --- | --- |
| Packets sent | Media packets successfully written to the Mac's Bluetooth socket in this stream. Delivery and radio retransmissions inside the controller are outside this counter. |
| Blocked writes | Times the sender found the socket busy or a nonblocking write needed another try. A retry can succeed. |
| Write failures | Local media write errors. Repeated failures together with audible gaps are worth reporting. |
| Dropped frames | Captured stereo PCM frames discarded due to overflow or by the sender while catching up. Rates convert frames to time, e.g. 480 frames at 48 kHz span 10 ms. |
| Local queue | Estimated time represented by audio waiting in the capture queue, encoder or sender. It excludes the controller, radio, headphone playback buffers, DAC and acoustic path. |
| Headset delay | Delay reported by the active Bluetooth endpoint, when supplied. An absent report leaves the value unknown. Measuring end-to-end lip sync requires comparing the picture with actual headphone sound. |
| Music and Video | Music allows more capture backlog during short stalls. Video discards stale captured frames sooner after sustained congestion. Both use the negotiated Bluetooth codec. |
| Parametric EQ | One stereo bell filter acts before encoding. Frequency selects the center and Q sets the bandwidth. Positive gain also attenuates the input to leave headroom. At 0 dB the filter passes the original PCM bytes through. |

## Hardware coverage

The recorded physical test covers **soundcore Liberty 5 (A3957), LDAC at 48 kHz on Apple silicon**. Two four-second sessions sent 453 and 529 packets and restored the system route. A separate read on a connected pair returned 90% left, 90% right and 50% case, with both earbuds reporting that they were off charge. Encoder, volume and handoff tests exercise software behavior. Hardware evidence for other headphones, long sessions, call handoff and video sync is still needed. [Test history and release checklist](CHECKLIST.md)

To report a new pair, include its model, firmware, macOS version, Mac architecture and basic or extended build. Record advertised codecs and rates, the codec actually selected, and any changed vendor sound or multipoint setting. Play a familiar track and note the time of any audible gap and the sender readings around it. For call or reconnect issues, record the selected input and output before and after the microphone closes, the Mac wakes or the earbuds leave their case. Remove Bluetooth addresses and personal device names from logs before sharing.
