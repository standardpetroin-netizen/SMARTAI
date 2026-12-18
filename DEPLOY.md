# Deploying SMARTAI

The repository is `standardpetroin-netizen/SMARTAI` (public, default branch `main`).
Hostinger runs the site at `smartaisociety.com`: an Express server (`server.js`) serving
`dist/` and the Flutter bundle at `/app`.

## Normal path: push and let the host pull

```
git push origin main
```

Hostinger pulls `main` and restarts the node process. A push is only half the job: the
site keeps serving the old build until the host actually pulls. Confirm with:

```
curl -s https://smartaisociety.com/api/health
curl -s https://smartaisociety.com/api/books/settings | head -c 40   # JSON, not <!doctype html>
```

`<!doctype html>` on an API path means the running server predates that route.

## When the host stops pulling

The GitHub side is healthy in that case (the commit is on `main`, the release asset is
up) and the pull is the broken half. Fix it from hPanel:

1. hPanel -> Websites -> `smartaisociety.com` -> Advanced -> **Git**
2. Press **Deploy now** (or **Pull**), then open the deploy log if it fails.
3. If the log says the working tree has local changes, the server needs a one-time
   `git reset --hard origin/main` from its terminal, then Deploy again.
4. If the node process is still serving the old code after a clean pull, restart it:
   hPanel -> Advanced -> **Node.js** -> Restart.

## Making pushes deploy themselves again

Hostinger's Git panel shows a **deploy webhook URL** for the site. Registering that URL
as a GitHub webhook (repo -> Settings -> Webhooks, content type `application/json`,
event: push) makes every push to `main` deploy immediately instead of waiting for the
host's own schedule. Paste that URL into the chat and the hook can be created for you.

## Build recipe (what the host runs, and what to run locally)

```
npm install
npm run build                 # vite build (site) + esbuild server.ts -> server.js

cd flutter_app
flutter build web --release --base-href /app/ --pwa-strategy=none
rm -rf web_build && cp -r build/web web_build && rm -rf web_build/canvaskit
# web_build/flutter_service_worker.js is replaced by the self-destruct worker

flutter build apk --release   # ANDROID_HOME=/opt/android-sdk
```

## APK delivery

The APK is not committed to the repository. It ships as a GitHub release asset:

```
https://github.com/standardpetroin-netizen/SMARTAI/releases/latest/download/smartaisociety-2.4.0-apk.zip
```

Bump `version:` in `flutter_app/pubspec.yaml`, build, zip, then create the release with
the GitHub API and upload the asset.

## Checks before a push

```
npx tsc --noEmit
npm run build
cd flutter_app && flutter analyze && flutter test test/widget_test.dart test/ops_compliance_test.dart --concurrency=1
```
