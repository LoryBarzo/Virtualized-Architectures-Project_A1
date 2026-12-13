# Part 1 — 5G Charging Function (CHF) Backend & Traffic Pipeline

## 1. Start PostgreSQL
```bash
docker run -d --name chf-postgres \
  -e POSTGRES_USER=chf_user \
  -e POSTGRES_PASSWORD=chf_pass \
  -e POSTGRES_DB=chf_db \
  -p 5432:5432 postgres:16-alpine
