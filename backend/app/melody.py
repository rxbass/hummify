import librosa
import numpy as np
from pathlib import Path
import pretty_midi

def extract_melody_stub(audio_path):
    y, sr = librosa.load(audio_path, sr=22050, mono=True)
    # crude pitch extraction (librosa piptrack)
    pitches, magnitudes = librosa.piptrack(y=y, sr=sr)
    notes = []
    # naive selection: take max energy pitch per frame
    for t in range(pitches.shape[1]):
        index = magnitudes[:, t].argmax()
        pitch = pitches[index, t]
        if pitch > 0:
            notes.append({"time_idx": t, "freq": float(pitch)})
    # convert to simple note list (not quantized)
    return notes

def notes_to_midi_stub(notes, project_id):
    pm = pretty_midi.PrettyMIDI()
    inst = pretty_midi.Instrument(program=0)
    for i, n in enumerate(notes):
        if n["freq"] <= 0:
            continue
        pitch = int(round(librosa.hz_to_midi(n["freq"])))
        start = i * 0.1
        end = start + 0.3
        note = pretty_midi.Note(velocity=80, pitch=pitch, start=start, end=end)
        inst.notes.append(note)
    pm.instruments.append(inst)
    out_path = Path("/tmp") / f"{project_id}_melody.mid"
    pm.write(str(out_path))
    return str(out_path)
