#!/usr/bin/env bash
# Build the whole database from the repo in one command: migrations (which also hold the
# reference data), the handbook, a class code, an instructor token, then an end-to-end check.
#
#   scripts/bootstrap.sh local    a local Supabase stack in Docker; nothing hosted is touched
#   scripts/bootstrap.sh hosted   the project named by SUPABASE_PROJECT_REF in .env
#
# Needs the Supabase CLI and uv, Docker for local, and these in .env:
#   VOYAGE_API_KEY                     always (ingest embeds the handbook)
#   ANTHROPIC_API_KEY, TYPESAFE_API_KEY for the final check (in development a missing key
#                                      falls back to local Ollama instead)
#   SUPABASE_PROJECT_REF, SUPABASE_URL, SUPABASE_SECRET_KEY, SUPABASE_DB_PASSWORD and
#   SUPABASE_ACCESS_TOKEN              hosted only, all for the same project
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=${1:-}
APP_PORT=${APP_PORT:-8017}
APP_URL=${APP_URL:-https://clinic-assistant-mocha.vercel.app}

step() { printf '\n== %s\n' "$*"; }
env_value() { grep -E "^$1=" .env 2>/dev/null | tail -1 | cut -d= -f2-; }

case "$MODE" in
  local)
    step "Local Supabase stack"
    supabase status >/dev/null 2>&1 || supabase start
    step "Migrations (db reset drops the local database and rebuilds it)"
    supabase db reset
    # Exported variables win over .env, so every step below talks to the local stack and
    # cannot reach the hosted project.
    eval "$(supabase status -o env 2>/dev/null | grep -E '^(API_URL|SECRET_KEY)=')"
    export SUPABASE_URL="$API_URL" SUPABASE_SECRET_KEY="$SECRET_KEY"
    BASE_URL="http://127.0.0.1:$APP_PORT"
    ;;
  hosted)
    ref=$(env_value SUPABASE_PROJECT_REF)
    [ -n "$ref" ] || { echo "Set SUPABASE_PROJECT_REF in .env"; exit 1; }
    # A .env half-updated for a new project would load the handbook into the old one
    case "$(env_value SUPABASE_URL)" in
      *"$ref"*) ;;
      *) echo "SUPABASE_URL in .env is not project $ref. Update .env first."; exit 1 ;;
    esac
    echo "This rebuilds hosted project $ref: it applies any new migrations, replaces the"
    echo "handbook, sets a NEW class code (the old one stops working on the /token page) and"
    echo "mints a new instructor token. Student tokens already issued keep working."
    echo "For a NEW project, first put its SUPABASE_URL and SUPABASE_SECRET_KEY in the Vercel"
    echo "project settings and the GitHub repository secrets and redeploy, or the final check"
    echo "runs against the old project."
    read -r -p "Type the project ref to continue: " typed
    [ "$typed" = "$ref" ] || { echo "Stopped. Nothing was changed."; exit 1; }
    # The project lives in a different Supabase account than the CLI's login, so the
    # CLI uses this account's access token
    export SUPABASE_ACCESS_TOKEN="$(env_value SUPABASE_ACCESS_TOKEN)"
    export SUPABASE_DB_PASSWORD="$(env_value SUPABASE_DB_PASSWORD)"
    step "Migrations"
    supabase link --project-ref "$ref"
    supabase db push
    BASE_URL="$APP_URL"
    ;;
  *)
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac

step "Handbook: chunk, embed and load"
uv run python scripts/ingest.py

step "Class code for the /token page"
class_code=$(uv run python scripts/tokens.py class-code new)

step "Instructor token"
token=$(uv run python scripts/tokens.py mint --label "instructor $(date +%Y-%m-%d)")

if [ "$MODE" = local ]; then
  step "Starting the app on $BASE_URL"
  uv run uvicorn app.main:app --port "$APP_PORT" >/dev/null 2>&1 &
  app_pid=$!
  trap 'kill "$app_pid" 2>/dev/null' EXIT
  for _ in $(seq 30); do
    curl -sf "$BASE_URL/health/ready" >/dev/null && break
    sleep 1
  done
fi

step "Database check: $BASE_URL/health/ready"
curl -sS --fail "$BASE_URL/health/ready"
echo

step "End-to-end check: both surfaces, the way a student uses them"
BOOTCAMP_TOKEN="$token" uv run python scripts/student_smoke.py "$BASE_URL"

step "Done"
echo "Class code:        $class_code"
echo "Instructor token:  $token"
if [ "$MODE" = hosted ]; then
  echo
  echo "Save both in .env (CLASS_CODE and BOOTCAMP_TOKEN) and post the class code in Slack."
fi
