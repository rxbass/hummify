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
