import time
import json
from pathlib import Path
from .celery_app import celery_app
from .main import PROJECTS, JOBS
from .melody import extract_melody_stub, notes_to_midi_stub
from .lyricist import generate_lyrics_stub
from .composer import compose_stub
from .renderer import render_stub

@celery_app.task(name="app.celery_tasks.enqueue_process")
def enqueue_process(job_id: str, project_id: str):
    JOBS[job_id]["status"] = "processing"
    JOBS[job_id]["step"] = "melody_extraction"
    JOBS[job_id]["progress"] = 5

    proj = PROJECTS[project_id]
    audio_path = proj["audio"]

    # Melody extraction
    notes = extract_melody_stub(audio_path)
    midi_path = notes_to_midi_stub(notes, project_id)
    proj["artifacts"]["midi"] = midi_path
    JOBS[job_id]["step"] = "lyric_generation"
    JOBS[job_id]["progress"] = 30

    # Lyric generation (call LLM)
    lyrics_json = generate_lyrics_stub(notes, proj["meta"]["mood"])
    proj["artifacts"]["lyrics"] = lyrics_json
    JOBS[job_id]["step"] = "arrangement"
    JOBS[job_id]["progress"] = 55

    # Composer / arrangement
    arrangement_midi = compose_stub(midi_path, proj["meta"]["genre"])
    proj["artifacts"]["arrangement_midi"] = arrangement_midi
    JOBS[job_id]["step"] = "render"
    JOBS[job_id]["progress"] = 80

    # Renderer (MIDI -> MP3) and optional vocals
    preview_mp3 = render_stub(arrangement_midi, lyrics_json, project_id)
    proj["artifacts"]["preview_mp3"] = preview_mp3

    JOBS[job_id]["progress"] = 100
    JOBS[job_id]["status"] = "completed"
    JOBS[job_id]["step"] = "completed"
