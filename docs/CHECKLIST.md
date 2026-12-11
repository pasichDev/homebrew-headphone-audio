# Playback and release checklist

The first public build targets a listener who wants to connect headphones, press one button and play music. The first hardware target is soundcore Liberty 5 (A3957) on Apple silicon.

## Completed

- [x] Build a native menu bar panel with one main action, the negotiated codec and sample rate, a 30-second transport bitrate graph, and a way to return audio to macOS. [Panel preview](panel.png)
- [x] Run the in-memory encoder check for both builds. Eight configurations passed for AAC and SBC. The extended build passed 32 across AAC, SBC, LDAC, aptX and aptX HD, including both LDAC channel modes.
- [x] Verify LDAC transmission to physical Liberty 5 earbuds at 48 kHz. In two four-second checks the sender wrote 453 and 529 packets respectively, recorded zero write failures or dropped input samples, and restored the system route after each session. These are sender-side measurements.
- [x] Publish the source, license notices and a Homebrew formula with a basic build and an extended codec option.
- [x] Install the extended build from the public Homebrew tap on the development Mac. The installed launcher passed all 32 encoder checks and the app bundle passed strict code-signature verification.

## Development checks

- [x] Simulate a microphone opening during music playback, a call already in progress, a short input interruption, a profile UID change and a return to the selected headset.
- [x] Run local encoding checks for both builds, lint the two-profile macOS workflow, audit the candidate formula and run the installed release's Homebrew test.
- [ ] Run the workflow on GitHub after publishing the development changes.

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
- [ ] Check keyboard navigation and VoiceOver. A listener should be able to hear the device, codec, current action and bitrate, then switch routes using the keyboard.
- [ ] Check light and dark appearance, long device names, first connection, pause and disconnection. Each state should fit the panel and explain the next action.
