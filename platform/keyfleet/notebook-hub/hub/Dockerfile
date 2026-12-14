# syntax=docker/dockerfile:1@sha256:87999aa3d42bdc6bea60565083ee17e86d1f3339802f543c0d03998580f9cb89
# The hub image: marimohub's own server image built from source at the pinned
# commit (apps/server/Dockerfile), with the Fly compute library added at
# /etc/marimohub/fly-compute.mjs. Build context: notebook-hub/.

# --- build stage: marimohub at the pin, plus compute-fly as a workspace package ---
FROM node:24.22.1-slim@sha256:55fb5f5a527ea2c5c4a95f963e48ef90aa38c7b346054fdc8ee9957a2b55d205 AS build
ENV CI=true
# python3 with packaging runs the pyproject check in python-check.patch's tests.
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates python3 python3-packaging \
 && rm -rf /var/lib/apt/lists/*
RUN corepack enable
# Both come from marimohub/pin.env (scripts/build-images.sh passes them).
ARG MARIMOHUB_REPO
ARG MARIMOHUB_COMMIT
WORKDIR /repo
RUN git init --quiet \
 && git remote add origin "$MARIMOHUB_REPO" \
 && git fetch --quiet --depth 1 origin "$MARIMOHUB_COMMIT" \
 && git checkout --quiet --detach FETCH_HEAD
COPY marimohub/pnpm-lock.patch /tmp/pnpm-lock.patch
RUN git apply /tmp/pnpm-lock.patch
# A catalog write that lands but is retried by the storage client keeps its snapshot
# (the catalog is read before deleting); without it the hub could delete the snapshot
# its own catalog names.
COPY marimohub/catalog-commit.patch /tmp/catalog-commit.patch
RUN git apply /tmp/catalog-commit.patch
# A failed storage call's log line carries the store's HTTP status, request ids and
# tries, so a refused write can be traced with the store.
COPY marimohub/storage-errors.patch /tmp/storage-errors.patch
RUN git apply /tmp/storage-errors.patch
# Deleted-notebook cleanup works on 16 notebooks at a time, so a project with
# thousands of notebooks finishes inside the maintenance deadline.
COPY marimohub/sweep-concurrency.patch /tmp/sweep-concurrency.patch
RUN git apply /tmp/sweep-concurrency.patch
# A read the store cancels with 408 (Tigris RequestCanceled) is retried like any
# other brief store failure. Writes are not retried after a 408, though the storage
# client still retries them after server errors and timeouts.
COPY marimohub/storage-read-retry.patch /tmp/storage-read-retry.patch
RUN git apply /tmp/storage-read-retry.patch
# The app pool sweep works on 16 pools at a time and passes over a deleted
# notebook's empty pool, so a purged project's thousands of pools finish inside
# both loop deadlines.
COPY marimohub/app-pool-sweep.patch /tmp/app-pool-sweep.patch
RUN git apply /tmp/app-pool-sweep.patch
# A store call that fails names its call and object key in its log line, and the
# storage client's own retries wait 1, 2, 4 and 8 seconds between five tries.
COPY marimohub/storage-calls.patch /tmp/storage-calls.patch
RUN git apply /tmp/storage-calls.patch
# A lease write that landed but was retried by the storage client and refused still
# wins (the lease is read back for this attempt's own holder and expiry), and a loop
# refused its lease logs who holds it and until when, so a lockout is never silent.
COPY marimohub/maintenance-lock-landed.patch /tmp/maintenance-lock-landed.patch
RUN git apply /tmp/maintenance-lock-landed.patch
# Each notebook's upload and thumbnail cleanup runs hourly under its own lease
# instead of in every five-minute maintenance cycle, and reads thumbnail.json only
# when an image is over a day old.
COPY marimohub/notebook-prune-hourly.patch /tmp/notebook-prune-hourly.patch
RUN git apply /tmp/notebook-prune-hourly.patch
# A super admin lists every notebook machine the hub holds a record of, sessions and
# job runs alike, with when each started and ended; Keyfleet reads it every hour to
# count each fleet's notebook hours.
COPY marimohub/notebook-machines.patch /tmp/notebook-machines.patch
RUN git apply /tmp/notebook-machines.patch
# A pyproject.toml whose requires-python leaves out the image's Python stops setup
# with a reason naming both, and uv sync stays on the image's Python, so neither it
# nor a .python-version file can replace the environment that holds marimo.
COPY marimohub/python-check.patch /tmp/python-check.patch
RUN git apply /tmp/python-check.patch
# A failed or timed-out run records where it stopped: the stage, the exit status and
# the error sentence for anyone who reads the run, and the last lines of that stage's
# output, with secrets removed, only for the run's starter and the notebook's author.
COPY marimohub/run-failure.patch /tmp/run-failure.patch
RUN git apply /tmp/run-failure.patch
# A run's page and logs name how the run ended, so Keyfleet's copy of the page
# records whether it came from a run that succeeded.
COPY marimohub/run-page-status.patch /tmp/run-page-status.patch
RUN git apply /tmp/run-page-status.patch
# A project's notebook list takes updated_after, so Keyfleet's hourly read for its
# Atlas asks only for the notebooks saved since its last read.
COPY marimohub/notebooks-updated-after.patch /tmp/notebooks-updated-after.patch
RUN git apply /tmp/notebooks-updated-after.patch
# A workspace file read answers its stored ETag, and a write with If-Match lands only
# while the file still has it (the store's conditional put, for notebook.py and
# pyproject.toml too); otherwise 412 with the current ETag.
COPY marimohub/workspace-revision.patch /tmp/workspace-revision.patch
RUN git apply /tmp/workspace-revision.patch
# A workspace listing answers each file's stored ETag, the one its read answers, and
# with recursive=true lists every file at any depth, so Keyfleet records what a run
# ran from in one read.
COPY marimohub/workspace-listing.patch /tmp/workspace-listing.patch
RUN git apply /tmp/workspace-listing.patch
# A run start with an Idempotency-Key looks the key up, enqueues and records the run
# under the job's claim, so two identical starts sent at once make one run and both
# answer it.
COPY marimohub/run-start-once.patch /tmp/run-start-once.patch
RUN git apply /tmp/run-start-once.patch
# The job scheduler skips unscheduled, disabled and not-yet-due jobs using the
# catalog snapshot instead of locking and reading S3 for every job every minute,
# and a mutation-lease renewal that landed before a retried conflict still wins.
COPY marimohub/job-scheduler-due-check.patch /tmp/job-scheduler-due-check.patch
RUN git apply /tmp/job-scheduler-due-check.patch
# A single transient Tigris 408 RequestCanceled blip in a background loop logs at
# warn (with storage metadata) and escalates to error on two or more consecutive
# failures, so one-off store cancels do not page Sentinel while sustained outages do.
COPY marimohub/loop-transient-408-warn.patch /tmp/loop-transient-408-warn.patch
RUN git apply /tmp/loop-transient-408-warn.patch
# Preview cleanup lists active preview markers first and returns early when none
# exist, avoiding a missing-key GetObject on _system/preview-cleanup-cursor.json
# every five minutes while reusing the first page when active previews exist.
COPY marimohub/preview-cleanup-empty-skip.patch /tmp/preview-cleanup-empty-skip.patch
RUN git apply /tmp/preview-cleanup-empty-skip.patch
# A lease write that landed before a 408 RequestCanceled or TimeoutError still
# wins once verified on read-back, preventing 10-15 minute self-lockouts.
COPY marimohub/maintenance-lock-uncertain-write.patch /tmp/maintenance-lock-uncertain-write.patch
RUN git apply /tmp/maintenance-lock-uncertain-write.patch
# Tigris global buckets can serve stale cached reads during regional failover;
# sending X-Tigris-Consistent: true on Tigris endpoints enforces strong
# read-after-write consistency across regions.
COPY marimohub/storage-tigris-consistent.patch /tmp/storage-tigris-consistent.patch
RUN git apply /tmp/storage-tigris-consistent.patch
# Per-job 30-day history pruning runs at most hourly and scans jobs in parallel
# (BUCKET_SCAN_CONCURRENCY=16), warning on transient 408 store cancels while
# stale run markers still prune every five-minute maintenance tick.
COPY marimohub/job-prune-concurrency-hourly.patch /tmp/job-prune-concurrency-hourly.patch
RUN git apply /tmp/job-prune-concurrency-hourly.patch
# Non-fatal boot preflight timeouts, best-effort lease releases, and single-pool
# app-pool sweep blips caused by transient Tigris 408/TimeoutError log at warn
# while fatal preflight and non-transient errors continue logging at error.
COPY marimohub/transient-408-warn-remaining.patch /tmp/transient-408-warn-remaining.patch
RUN git apply /tmp/transient-408-warn-remaining.patch
# Periodic best-effort GC, preview, reconciliation, and job-marker sweeps log
# transient Tigris 408/TimeoutError blips at warn (preserving storage metadata)
# because the next scheduled tick retries automatically; non-transient errors
# continue logging at error.
COPY marimohub/sweep-transient-408-warn.patch /tmp/sweep-transient-408-warn.patch
RUN git apply /tmp/sweep-transient-408-warn.patch
# Treat transient Tigris 503 SlowDown / ServiceUnavailable blips the same as 408
# across sweeps, loops, and leases (warn on single blip, escalate on consecutive
# loop failures), and map transient store errors on HTTP routes to 503
# SERVICE_UNAVAILABLE instead of 500 so HubClient.wait_while_away snoozes cleanly.
COPY marimohub/transient-503-slowdown.patch /tmp/transient-503-slowdown.patch
RUN git apply /tmp/transient-503-slowdown.patch
# Walk error cause chains in isTransientStoreError so wrapped DomainErrors
# (such as IdentityService.loadSuspension throwing UnavailableError with a
# Tigris 408/503 cause) log at warn instead of paging Sentinel as error.
COPY marimohub/wrapped-transient-store-warn.patch /tmp/wrapped-transient-store-warn.patch
RUN git apply /tmp/wrapped-transient-store-warn.patch
COPY compute-fly packages/compute-fly
RUN pnpm install --frozen-lockfile
RUN pnpm exec vp run --filter @marimo-hub/web --filter @marimo-hub/server build
# marimohub's catalog tests, with the three catalog-commit.patch adds and the
# maintenance-lock-landed.patch lease tests.
RUN cd packages/core && pnpm exec vp test run src/services/catalog/
# The notebook, workspace, preview and thumbnail tests, with the sweep-concurrency.patch
# add, the notebook-prune-hourly.patch adds, the workspace-revision.patch stale-write
# tests and the preview-cleanup-empty-skip.patch add, and the storage client's tests,
# with the storage-read-retry.patch and storage-tigris-consistent.patch adds.
RUN cd packages/core && pnpm exec vp test run src/services/content/NotebookService.test.ts src/services/content/NotebookWorkspaceService.test.ts src/services/content/ThumbnailService.test.ts src/services/content/PreviewStore.test.ts
RUN cd packages/storage-s3 && pnpm exec vp test run
# The server's loop and startup tests, with the lease and hourly prune adds, and the
# Cloudflare example's tests for its lease calls.
RUN cd apps/server && pnpm exec vp test run src/backgroundLoops.test.ts src/cron.test.ts src/cron.tracing.test.ts src/bootstrap.test.ts
RUN cd examples/cloudflare-worker && pnpm exec vp test run src/index.test.ts
# The app pool tests, with the app-pool-sweep.patch add, the notebook-machines.patch
# route tests and the notebooks-updated-after.patch, workspace-revision.patch and
# workspace-listing.patch notebook route tests, with the API description they add to.
RUN cd packages/api && pnpm exec vp test run src/createApi.test.ts src/routes/sessions.appPool.test.ts src/routes/admin.machines.test.ts src/routes/notebooks.test.ts src/openapi.spec.test.ts
# The python-check.patch pyproject tests, the run-failure.patch redaction, run
# record, access and generated-description tests, the run-page-status.patch route
# test and the run-start-once.patch concurrent start test.
RUN cd packages/core && pnpm exec vp test run src/services/runtime/marimoLaunch.test.ts src/services/jobs/ src/schema.test.ts src/specs/internal-schemas.spec.test.ts
RUN cd packages/api && pnpm exec vp test run src/routes/jobs.test.ts src/mcp/jobs.test.ts
RUN cd packages/client && pnpm exec vp test run src/schema.drift.test.ts
RUN cd packages/compute-fly && pnpm exec vp pack

# --- runtime: as marimohub's server image, plus the compute library ---
FROM node:24.22.1-slim@sha256:55fb5f5a527ea2c5c4a95f963e48ef90aa38c7b346054fdc8ee9957a2b55d205 AS runtime
WORKDIR /app
ENV NODE_ENV=production \
    PORT=3000 \
    MARIMOHUB_STATIC_ROOT=./public \
    MARIMOHUB_COMPUTE_BACKEND=library \
    MARIMOHUB_COMPUTE_LIBRARY=/etc/marimohub/fly-compute.mjs \
    MARIMOHUB_SANDBOX_EXPOSURE=proxy
ARG MARIMOHUB_VERSION=dev
ARG MARIMOHUB_IMAGE
ENV MARIMOHUB_VERSION=$MARIMOHUB_VERSION \
    MARIMOHUB_IMAGE=$MARIMOHUB_IMAGE
COPY --from=build /repo/apps/server/dist ./dist
COPY --from=build /repo/packages/web/dist ./public
COPY --from=build /repo/packages/compute-fly/dist/index.mjs /etc/marimohub/fly-compute.mjs
# Drop privileges for the runtime process.
USER node
EXPOSE 3000
CMD ["node", "dist/index.mjs"]
