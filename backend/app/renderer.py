import subprocess
from pathlib import Path

def render_stub(arrangement_midi, lyrics_json, project_id):
    out_mp3 = Path("/tmp") / f"{project_id}_preview.mp3"
    subprocess.run([
        "ffmpeg", "-y", "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
        "-t", "3", "-q:a", "9", "-acodec", "libmp3lame", str(out_mp3)
    ], check=False)
    return str(out_mp3)
