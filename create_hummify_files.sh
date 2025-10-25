#!/usr/bin/env bash
set -euo pipefail

echo "Creating Hummify starter scaffold files..."

# docker-compose.yml
cat > docker-compose.yml <<'EOF'
version: "3.8"
services:
  postgres:
    image: postgres:15
    environment:
      POSTGRES_USER: hummify
      POSTGRES_PASSWORD: hummify
      POSTGRES_DB: hummify_db
    volumes:
      - pgdata:/var/lib/postgresql/data
    ports:
      - "5432:5432"

  redis:
    image: redis:7
    ports:
      - "6379:6379"

  minio:
    image: minio/minio:RELEASE.2025-01-01T00-00-00Z
    command: server /data
    environment:
      MINIO_ROOT_USER: minioadmin
      MINIO_ROOT_PASSWORD: minioadmin
    volumes:
      - miniodata:/data
    ports:
      - "9000:9000"

  backend:
    build:
      context: ./backend
      dockerfile: Dockerfile
    env_file:
      - ./backend/.env.example
    depends_on:
      - redis
      - postgres
      - minio
    ports:
      - "8000:8000"
    volumes:
      - ./backend:/app

  worker:
    build:
      context: ./backend
      dockerfile: Dockerfile
    command: celery -A app.celery_app worker --loglevel=info -Q hummify
    env_file:
      - ./backend/.env.example
    depends_on:
      - redis
      - postgres
      - minio
    volumes:
      - ./backend:/app

volumes:
  pgdata:
  miniodata:
EOF

# backend/Dockerfile
mkdir -p backend
cat > backend/Dockerfile <<'EOF'
FROM python:3.11-slim

WORKDIR /app

COPY ./requirements.txt /app/requirements.txt
RUN pip install --upgrade pip && pip install -r /app/requirements.txt

COPY . /app

ENV PYTHONUNBUFFERED=1

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--reload"]
EOF

# backend/requirements.txt
cat > backend/requirements.txt <<'EOF'
fastapi==0.101.0
uvicorn[standard]==0.22.0
pydantic==2.5.1
python-multipart==0.0.6
aiofiles==23.1.0
sqlalchemy==2.1.0
databases==0.6.0
psycopg2-binary==2.9.7
celery==5.3.1
redis==4.6.0
minio==7.1.0
librosa==0.10.0.post2
numpy==1.26.0
pretty_midi==0.3.21
soundfile==0.12.1
requests==2.31.0
python-dotenv==1.0.0
# crepe: use a compatible installation for your environment; this is a placeholder
crepe==0.0.1
EOF

# backend/.env.example
cat > backend/.env.example <<'EOF'
DATABASE_URL=postgresql+psycopg2://hummify:hummify@postgres:5432/hummify_db
REDIS_URL=redis://redis:6379/0
MINIO_ENDPOINT=minio:9000
MINIO_ACCESS_KEY=minioadmin
MINIO_SECRET_KEY=minioadmin
MINIO_BUCKET=hummify
OPENAI_API_KEY=sk-REPLACE_WITH_YOUR_KEY
EOF

# .gitignore
cat > .gitignore <<'EOF'
__pycache__/
.venv/
venv/
env/
node_modules/
*.pyc
*.pyo
*.pyd
*.wav
*.mp3
*.mid
*.sqlite3
.env
backend/.env
EOF

# README.md
cat > README.md <<'EOF'
# Hummify — Starter Scaffold

This repo contains a starter scaffold for **Hummify** (backend + docker-compose) so you can run a local dev stack quickly.

Run:

\`\`\`bash
docker-compose up --build
\`\`\`

API endpoints:
- \`POST /api/projects\` — create project
- \`POST /api/projects/{project_id}/upload\` — upload audio
- \`POST /api/projects/{project_id}/process\` — start processing
- \`GET /api/jobs/{job_id}/status\` — get job status
- \`GET /api/projects/{project_id}/download\` — download preview mp3
EOF

# backend/app/ files
mkdir -p backend/app

# backend/app/__init__.py
cat > backend/app/__init__.py <<'EOF'
# package marker
__all__ = []
EOF

# backend/app/main.py
cat > backend/app/main.py <<'EOF'
import uuid
import os
from fastapi import FastAPI, UploadFile, File, BackgroundTasks, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel
from pathlib import Path
from app.celery_tasks import enqueue_process

APP_DIR = Path(__file__).resolve().parent
UPLOAD_DIR = APP_DIR / "uploads"
UPLOAD_DIR.mkdir(parents=True, exist_ok=True)

app = FastAPI(title="Hummify MVP Backend")

# In-memory stores for MVP (replace with DB)
PROJECTS = {}
JOBS = {}

class ProjectCreate(BaseModel):
    title: str = "Untitled"
    mood: str = "neutral"
    genre: str = "acoustic"

@app.post("/api/projects")
async def create_project(p: ProjectCreate):
    pid = str(uuid.uuid4())
    PROJECTS[pid] = {"meta": p.dict(), "audio": None, "artifacts": {}, "status": "created"}
    return {"project_id": pid, "upload_url": f"/api/projects/{pid}/upload"}

@app.post("/api/projects/{project_id}/upload")
async def upload_audio(project_id: str, file: UploadFile = File(...)):
    if project_id not in PROJECTS:
        raise HTTPException(status_code=404, detail="Project not found")
    filename = f"{project_id}_{file.filename}"
    save_path = UPLOAD_DIR / filename
    with open(save_path, "wb") as f:
        f.write(await file.read())
    PROJECTS[project_id]["audio"] = str(save_path)
    return {"status": "uploaded", "path": str(save_path)}

@app.post("/api/projects/{project_id}/process")
async def process_project(project_id: str, background_tasks: BackgroundTasks):
    if project_id not in PROJECTS:
        raise HTTPException(status_code=404, detail="Project not found")
    job_id = str(uuid.uuid4())
    JOBS[job_id] = {"project_id": project_id, "status": "queued", "step": None, "progress": 0}
    enqueue_process.delay(job_id, project_id)
    return {"job_id": job_id, "status": "queued"}

@app.get("/api/jobs/{job_id}/status")
async def get_status(job_id: str):
    job = JOBS.get(job_id)
    if not job:
        raise HTTPException(status_code=404, detail="Job not found")
    return job

@app.get("/api/projects/{project_id}")
async def get_project(project_id: str):
    if project_id not in PROJECTS:
        raise HTTPException(status_code=404, detail="Project not found")
    return PROJECTS[project_id]

@app.get("/api/projects/{project_id}/download")
async def download_preview(project_id: str):
    proj = PROJECTS.get(project_id)
    if not proj:
        raise HTTPException(status_code=404, detail="Project not found")
    mp3 = proj["artifacts"].get("preview_mp3")
    if not mp3:
        raise HTTPException(status_code=404, detail="No preview ready")
    return FileResponse(mp3, media_type="audio/mpeg", filename="preview.mp3")
EOF

# backend/app/celery_app.py
cat > backend/app/celery_app.py <<'EOF'
from celery import Celery
import os

redis_url = os.getenv("REDIS_URL", "redis://redis:6379/0")
celery_app = Celery("hummify", broker=redis_url, backend=redis_url)
celery_app.conf.task_routes = {"app.celery_tasks.*": {"queue": "hummify"}}
EOF

# backend/app/celery_tasks.py
cat > backend/app/celery_tasks.py <<'EOF'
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
EOF

# backend/app/melody.py
cat > backend/app/melody.py <<'EOF'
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
EOF

# backend/app/lyricist.py
cat > backend/app/lyricist.py <<'EOF'
import os
import openai
openai.api_key = os.getenv("OPENAI_API_KEY")

def generate_lyrics_stub(notes, mood="neutral"):
    prompt = f"Write 4 singable short lines (2 phrases) with mood: {mood} and simple language."
    resp = openai.ChatCompletion.create(
        model="gpt-4",
        messages=[{"role":"system","content":"You are a songwriter."},
                  {"role":"user","content":prompt}],
        max_tokens=120,
        n=1,
        temperature=0.8
    )
    text = resp["choices"][0]["message"]["content"]
    return {"raw": text}
EOF

# backend/app/composer.py
cat > backend/app/composer.py <<'EOF'
from pathlib import Path
def compose_stub(midi_path, genre="acoustic"):
    # For MVP we just echo the midi file path or call MusicGen externally.
    # Replace this with MusicGen call or HF inference later.
    out_path = Path("/tmp") / f"arrangement_{Path(midi_path).stem}.mid"
    Path(out_path).write_text("MIDI placeholder")
    return str(out_path)
EOF

# backend/app/renderer.py
cat > backend/app/renderer.py <<'EOF'
import subprocess
from pathlib import Path

def render_stub(arrangement_midi, lyrics_json, project_id):
    out_mp3 = Path("/tmp") / f"{project_id}_preview.mp3"
    subprocess.run([
        "ffmpeg", "-y", "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
        "-t", "3", "-q:a", "9", "-acodec", "libmp3lame", str(out_mp3)
    ], check=False)
    return str(out_mp3)
EOF

# backend/README.md
cat > backend/README.md <<'EOF'
# Backend (Hummify) — Starter

This folder contains the FastAPI backend stubs and Celery tasks for the Hummify starter scaffold.

Key files:
- `main.py` — FastAPI endpoints
- `celery_app.py` — celery app instance
- `celery_tasks.py` — pipeline task (stubbed)
- `melody.py` — melody extraction (librosa stub)
- `lyricist.py` — LLM wrapper stub (OpenAI)
- `composer.py` / `renderer.py` — placeholder renderers

Replace stubs with real CREPE / MusicGen / Suno integrations as you progress.
EOF

echo "All files created. Run:"
echo "  git add . && git commit -m \"chore: add Hummify starter scaffold\" && git push origin main"
