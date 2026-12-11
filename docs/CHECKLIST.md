# Playback and release checklist

Automatic quality is the entry point for any compatible Classic Bluetooth pair. Soundcore Liberty 5 (A3957) on Apple silicon is the first documented hardware result. Use the same checks for each new model and firmware combination. [Supported transports and measurements](COMPATIBILITY.md)

## Completed

- [x] Build a native menu bar panel with one main action, the negotiated codec and sample rate, a 30-second transport bitrate graph, and a way to return audio to macOS.
- [x] Run the in-memory encoder check for both builds. Eight configurations passed for AAC and SBC. The extended build passed 32 across AAC, SBC, LDAC, aptX and aptX HD, including both LDAC channel modes.
- [x] Verify LDAC transmission to physical Liberty 5 earbuds at 48 kHz. In two four-second checks the sender wrote 453 and 529 packets respectively, recorded zero write failures or dropped input samples, and restored the system route after each session. These are sender-side measurements.
- [x] Publish the source, license notices and a Homebrew formula with a basic build and an extended codec option.
- [x] Install the extended build from the public Homebrew tap on the development Mac. The installed launcher passed all 32 encoder checks and the app bundle passed strict code-signature verification.

## Development checks

- [x] Simulate a microphone opening during music playback, a call already in progress, a short input interruption, a profile UID change and a return to the selected headset.
- [x] Run local encoding checks for both builds, lint the two-profile macOS workflow, audit the candidate formula and run the installed release's Homebrew test.
- [x] Check the stereo EQ with generated PCM. Verify flat bypass, gain response, headroom and channel independence. Verify the capture trim thresholds for both playback modes.
- [x] Exercise the media streamer over a local socket. Check the samples seen by its encoder, socket retries, write errors, discarded-frame counts and the reported capture queue.
- [x] Read the left, right and case levels on a connected Liberty 5. Test missing components, fragmented replies, device switching and cache expiry with recorded or synthetic data.
- [x] Exercise the panel volume path with simulated peers and inspect samples at the encoder for unity gain, attenuation and digital mute.
- [ ] Use the macOS workflow result for the exact development revision when reviewing installation and regression tests.

## Development features and acceptance

| Priority | Feature in the development build | Hardware or distribution check still needed |
| --- | --- | --- |
| P0 | Automatic or preferred codec, discovered sample rates and channel modes | Connect real LDAC, aptX HD, aptX and AAC/SBC-only pairs. Compare their advertised modes with the negotiated stream. Exercise an unavailable preference and native fallback. |
| P0 | LDAC adaptive and fixed quality targets | Try each tier at 48 kHz and, where supported, at 44.1 and 96 kHz. Compare the fixed target with the measured transport bitrate and listen for gaps. |
| P0 | Connection health and automatic reconnect | Compare queue, sender write errors and dropped frames with an audible gap. Repeat the case and sleep cycles below while a second audio output is available. |
| P0 | Volume across brands | Try an absolute-volume pair, a pair without absolute volume and a macOS-managed AAC/SBC pair. Check the panel, physical buttons, mute and call recovery at a low listening level. |
| P1 | Device profiles | Alternate two pairs, give each a different codec, EQ and playback mode, then relaunch. Each pair should recover its own settings. |
| P1 | Launch at login and release checks | Verify the permission prompt and launch after logging back in with both Homebrew and local builds. Check update reporting offline and against a published newer tag. |
| P1 | Music and Video modes, sender queue and optional headset delay report | Use a video with a synchronized flash and click. Record audible sync and any externally measured delay separately from the two estimates. |
| P2 | One-band parametric EQ | Listen at flat, cut and boost settings on two headsets. Confirm changes take effect during playback and flat reset restores the original balance. |
| P2 | Battery when reported, Liberty 5 noise cancellation and transparency controls | Check a pair with and without a battery report. Test the three noise modes and firmware response with A3957 and verify the controls stay hidden on other models. |

## Before recommending it for daily listening

| Done | Check | How to pass |
| --- | --- | --- |
| ☐ | Listen for one hour | Play a familiar playlist on Liberty 5. Record the macOS version, any audible gap, its timestamp and the sender counters. Pass when no unexplained gaps or write failures occur. |
| ☐ | Pause, reconnect and wake | Repeat play/pause, returning the earbuds to the case, and Mac sleep/wake five times each. Each cycle should restore playback on the selected route and update the panel without restarting the app. |
| ☐ | Make and finish a call | Start a call with the headset mic already active, request music mode and end the call. Also start a browser call while LDAC is active, mute/unmute, switch to a USB mic and end the call. Try a virtual mic with the manual handoff. Verify the other caller hears you and music can resume. |
| ☐ | Install on a clean Mac account | Follow the README from a fresh user account. Grant the initial permissions, connect the earbuds and play a track. Deny a permission once and check that the recovery path is understandable. |
| ☐ | Check other headphones | Try a pair advertising only AAC/SBC and physical aptX and aptX HD endpoints. Record the model, OS, negotiated codec or macOS fallback, audible playback and successful return to the previous output. |

## Interface polish

- [x] The development build includes English and Ukrainian panel strings and privacy prompts. macOS selects the language.
- [x] Include a 1280 × 640 repository-sharing image with a panel preview and example telemetry. [Social preview](social-preview.png)
- [ ] Check keyboard navigation and VoiceOver. A listener should be able to hear the device, codec, current action and bitrate, then switch routes using the keyboard.
- [ ] Check light and dark appearance, long device names, first connection, pause and disconnection. Each state should fit the panel and explain the next action.
