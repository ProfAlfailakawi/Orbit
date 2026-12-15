# ORBIT deployment status

ORBIT is deployed as a standalone production app at <https://orbitq8.web.app>.

- Firebase Hosting serves the React application.
- Cloud Run runs the authenticated Express API with `min-instances=0`.
- Cloud Firestore stores the persistent application state.
- The public-repository GitHub Actions workflow (`orbit-watch.yml`) checks program websites every five minutes from a standard GitHub-hosted runner, then sends the results to authenticated Cloud Run endpoints. It does not use Cloud Scheduler for site checks or fetch site pages from Cloud Run. GitHub's standard runner use is free for public repositories. The read-only GitHub monitor (`orbit-monitor.yml`) runs monthly, and the real-browser visitor (`orbit-visitor.yml`) runs weekly on Sunday. A Firestore gate also limits full GitHub scans to once every 72 hours. Opening the dashboard and its «تحديث» button still run checks on demand. The dashboard reports a stopped watch after three missed five-minute runs (`WATCH_STALE_MINUTES` in `src/core/fleetStatus.ts`).

Deploy from GitHub Actions using **Deploy ORBIT production**. The workflow runs `npm ci` and `npm run check`, deploys Cloud Run and Hosting, then verifies that the build ID served by both matches the deployed commit. It uses Workload Identity Federation; no Google service-account key or browser Firebase API key is required.

Cloud Run scales to zero, but this project remains attached to Google Cloud billing. This change adds no paid notification vendor or Cloud Scheduler site-watch job; GitHub standard runners in this public repository are free. Google Cloud usage remains subject to its current quotas and billing. See [the Arabic deployment guide](PRODUCTION-DEPLOYMENT-AR.md) for setup and cost details.
