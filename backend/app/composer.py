from pathlib import Path
def compose_stub(midi_path, genre="acoustic"):
    # For MVP we just echo the midi file path or call MusicGen externally.
    # Replace this with MusicGen call or HF inference later.
    out_path = Path("/tmp") / f"arrangement_{Path(midi_path).stem}.mid"
    Path(out_path).write_text("MIDI placeholder")
    return str(out_path)
