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
