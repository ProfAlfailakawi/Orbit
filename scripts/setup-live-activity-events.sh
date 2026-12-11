#!/usr/bin/env bash
# One-time setup of the Live Activity heartbeat: `bash scripts/setup-live-activity-events.sh`, after the merged server is
# deployed. Safe to run again: it creates only what is missing. Cost: none. Cloud Tasks' first million operations a month are
# free; a card up for 8 hours books 32 wake-ups. No Scheduler job, no always-on CPU, no minimum instance, and no change to
# the service itself (the server derives the queue and account names, so a redeploy cannot drop them).
#
# What it creates:
#   - the queue orbit-live-heartbeat;
#   - the identity orbit-live-trigger, with no project role at all: it only signs the wake-up, and the server accepts that
#     one signer on /internal/live/heartbeat;
#   - for the runtime account: «add to this queue» and «sign as the trigger account», nothing else.
set -euo pipefail
ACCOUNT="${ACCOUNT:-volcanokw@gmail.com}"
PROJECT="${PROJECT:-orbit-one-orbit-2026}"
REGION="${REGION:-me-central1}"
SERVICE=orbit-api
QUEUE=orbit-live-heartbeat
SA_NAME=orbit-live-trigger
SA="$SA_NAME@$PROJECT.iam.gserviceaccount.com"
g() { gcloud "$@" --project="$PROJECT" --account="$ACCOUNT"; }

RUNTIME_SA="$(g run services describe "$SERVICE" --region="$REGION" --format='value(spec.template.spec.serviceAccountName)')"
test -n "$RUNTIME_SA"

g services enable cloudtasks.googleapis.com

g iam service-accounts describe "$SA" >/dev/null 2>&1 || {
  g iam service-accounts create "$SA_NAME" --display-name="Orbit Live Activity heartbeat"
  sleep 20 # a new account takes a moment to be known to IAM
}

g tasks queues describe "$QUEUE" --location="$REGION" >/dev/null 2>&1 ||
  g tasks queues create "$QUEUE" --location="$REGION" --max-attempts=2 --max-concurrent-dispatches=1 --max-dispatches-per-second=1

g tasks queues add-iam-policy-binding "$QUEUE" --location="$REGION" \
  --member="serviceAccount:$RUNTIME_SA" --role=roles/cloudtasks.enqueuer >/dev/null
g iam service-accounts add-iam-policy-binding "$SA" \
  --member="serviceAccount:$RUNTIME_SA" --role=roles/iam.serviceAccountUser >/dev/null

echo "Done. Undo with: gcloud tasks queues delete $QUEUE --location=$REGION; gcloud iam service-accounts delete $SA"
