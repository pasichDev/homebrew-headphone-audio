Blue Bloom audio engine and codec dependencies from
[jonathanlu98/bluebloom](https://github.com/jonathanlu98/bluebloom/tree/7c4b2fa03b2e785d13d5e650a30f8751dab54c1a).
The MIT license and upstream codec notices accompany the sources.
Headphone Audio uses the engine's Core Audio process tap and the paired device selected by macOS.
The local returnToSystemOnStop option requests ordinary system reconnection after an active session.

Local changes also negotiate LDAC dual-channel endpoints and forward headphone playback controls to the current macOS media player. The public source tree omits libldac and libfreeaptx. The optional Homebrew build obtains them from the upstream revision above. The included SBC encoder and decoder keep the notices under third_party/sbc.

The independently implemented Liberty 5 control uses the A3957 device protocol described by
[OpenSCQ30](https://github.com/Oppzippy/OpenSCQ30/blob/master/lib/src/devices/soundcore/a3957.rs)
and [Kyōmei](https://github.com/kakushindev/kyomei-core).

The sender forwards the acknowledged AVRCP volume to the panel and applies a separate software gain to PCM before encoding when headset volume control is unavailable.

The [engine patch](../../docs/bluebloom.patch) contains the source changes relative to the pinned revision, including asynchronous process-tap preparation and cleanup, selection across multiple advertised endpoints, per-configuration delay reports, sender telemetry, and the capture queue and EQ hooks used by the playback panel. The DSP implementation lives in the application’s src/AudioProcessing.c. To check the patch against a pristine checkout of that revision, run `git -C /path/to/bluebloom apply --check /absolute/path/to/docs/bluebloom.patch`. To check it against the vendored files, run `git apply --reverse --check --directory=vendor/bluebloom docs/bluebloom.patch` from the Headphone Audio repository.
