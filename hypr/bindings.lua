-- Omarchy (Hyprland Lua config) binds for this repo: paste into ~/.config/hypr/bindings.lua.
-- `o` is Omarchy's bind helper there.
-- Where the sound goes: the kivan.sound picker (~/.config/omarchy/plugins/kivan.sound). Hold
-- SUPER + SHIFT and tap R: the first tap opens it on the row after the current one (laptop,
-- WiiM over Wi-Fi, AirPods Pro, piano on the WiiM Line In), each tap moves down; letting go
-- of Super or Shift switches (wiim-cast). Both go to the shell as global shortcuts, so they
-- arrive in order. The release binds pass through (non-consuming) and the picker ignores them
-- unless it was opened by the chord. The bar's Receiver icon opens it too.
o.bind("SUPER + SHIFT + R", "Sound picker (hold Super+Shift, tap R to move, let go to switch)", hl.dsp.global("kivan:sound-next"))
for _, key in ipairs({ "Super_L", "Super_R", "Shift_L", "Shift_R" }) do
  o.bind(key, "Sound picker: switch on letting go", hl.dsp.global("kivan:sound-commit"),
    { release = true, transparent = true, ignore_mods = true, non_consuming = true })
end

-- Have the piano play a piece: search the library (MAESTRO, piano-midi.de, ~/Music/midi), Enter plays it on the
-- FP-10 over Bluetooth MIDI, heard through the WiiM (kivan.pianoplay, ~/.local/bin/piano-play).
o.bind("SUPER + SHIFT + P", "Piano player: search a piece, the piano plays it", { panel = "kivan.pianoplay" })
