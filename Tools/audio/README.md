# Fruit Stack audio

Render every SFX and the looping music into `FruitStack/Resources/Audio/` (needs only numpy; macOS `afconvert` or ffmpeg is used for the AAC encode):

    python3 -m venv Tools/audio/.venv && Tools/audio/.venv/bin/pip install numpy && Tools/audio/.venv/bin/python Tools/audio/synth.py

Use `--sfx` or `--music` to render one group only. Output is deterministic (fixed seeds). The lossless music master goes to `Tools/audio/build/`, which is gitignored.
