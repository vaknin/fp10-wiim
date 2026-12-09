# fp10-wiim

A Roland FP-10 digital piano, a WiiM Amp Pro and an [Omarchy](https://omarchy.org) laptop,
run as one sound system, entirely over the local network and Bluetooth (no WiiM Home app):

- **`wiim-cast`** sends the laptop's sound where you pick: the laptop's speakers, the WiiM over
  Wi-Fi (a PipeWire sink streamed to the amp, with its delay held at ~0.7 s), AirPods, or
  **piano mode**: the amp on Line In at a fixed gain, so the FP-10's own knob is the volume.
- **`piano-play`** has the FP-10 itself play MIDI pieces over Bluetooth MIDI, heard through
  the amp. It searches a classical library (MAESTRO and piano-midi.de, ~1,600 pieces), plays
  with live pause and tempo (10-300 %), and has a radio: when a piece ends, a similar one
  follows, mostly by the same composer.
- Two Omarchy shell plugins: **`kivan.sound`**, the sound picker (hold Super+Shift, tap R,
  let go), and **`kivan.pianoplay`**, the piano player (Super+Shift+P).

Each script's docstring is its full design: how the stream, the delay, the modes, the MIDI
player and the radio work, and why.

## Why play MIDI on the piano rather than the laptop

Your hands and the MIDI go through the same instrument and the same Line In: slow a piece
down and play along, or play one hand while it plays the other. For listening alone, a good
software piano on the laptop would sound as good.

## Hardware this assumes

- WiiM Amp Pro on a fixed LAN address (`AMP_IP` in `bin/wiim-cast`), its Line In fed from the
  FP-10's headphone out.
- Roland FP-10, paired and trusted over Bluetooth (`PIANO` in `bin/piano-play`). Its
  Auto Off (default 30 min) switches it off mid-listening: set it to Disabled on the piano.
- AirPods (`EARBUDS` in `bin/wiim-cast`), optional.

Change those constants for your own devices.

## Install

```sh
./install.sh            # links bin/, plugins/ and the WirePlumber override into place
piano-play index        # builds the library (~1 min; downloads piano-midi.de once)
```

`piano-play index` reads MAESTRO from `~/.local/share/piano-play/lib/maestro-v3.0.0`
([download](https://magenta.tensorflow.org/datasets/maestro), CC BY-NC-SA 4.0); piano-midi.de
(CC BY-SA, Bernd Krueger) is fetched. Neither is in this repo.

Then add the binds in `hypr/bindings.lua` to `~/.config/hypr/bindings.lua`, and the two
plugins to `plugins` in `~/.config/omarchy/shell.json`.

`wireplumber/no-bluez-midi.conf` turns off PipeWire's Bluetooth MIDI monitor: it races
bluetoothd for the piano and swallows the notes. bluetoothd's own MIDI plugin serves it.

Needs: Python 3 with numpy and PyGObject, PipeWire, BlueZ, alsa-utils, Omarchy's shell.

## License

MIT
