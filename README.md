# Lens

[![CI](https://github.com/Rnamrata/chatbot-frontend/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/Rnamrata/chatbot-frontend/actions/workflows/ci.yml)

Lens is the frontend for two local AI services: ask questions about your own documents (**Document Q&A**) and get an automated review of a code file (**Code Review**). Everything runs on your computer with Ollama, so your files stay with you.

It is an Angular 22 app that talks to:

- [llm-chatbot](https://github.com/Rnamrata/llm-chatbot), a Flask server on `:5001` that does retrieval-augmented answers with Ollama and Chroma, and
- [code-review-backend](https://github.com/Rnamrata/code-review-backend), a Node service on `:4000` that runs ESLint, Ruff, PMD, a secret scan and an AI reviewer with rule cards for Python, JavaScript, TypeScript and Java.

```
Angular (Lens, :4200)
   │  HTTP, JSON + multipart
   ▼
llm-chatbot / Flask (:5001) ── Ollama (llama3.2, qwen2.5-coder:7b, nomic-embed-text)
   │                    └──── Chroma vector store (chunks, reviews, findings)
   ▼
code-review-backend / Node (:4000)
```

The browser only talks to Lens's own address: `/api/...` is passed on to Flask (by the dev server with `npm start`, by nginx in the container), and Flask forwards reviews to the Node service.

## Table of Contents

- [Status](#status)
- [Prerequisites](#prerequisites)
- [Running everything](#running-everything)
- [Scripts](#scripts)
- [Testing](#testing)
- [Continuous integration](#continuous-integration)
- [Project structure](#project-structure)
- [Design](#design)
- [Known limitations](#known-limitations)

## Status

| Phase | Scope | State |
|---|---|---|
| 1. Foundation | Theme tokens, light and dark themes, shell, routing, mode switch, connection status | Done |
| 2. Document Q&A | Chat, markdown answers, sources and passage panel, welcome and offline states | Done |
| 3. Sources | Add files, YouTube videos and web pages; sources table, remove, old-data cleanup | Done |
| 4. Code review | Start screen, in-progress view, code viewer with folding, findings, severity filter, Ask Lens | Done |
| 5. History | Search, type filter, date groups, pin and delete, clear old chats, sidebar Recent | Done |
| 6. Phone and polish | Phone layouts (drawer, Sources chooser, findings first), keyboard and screen reader fixes, contrast check in light and dark | Done |
| 7. Testing | Component tests for every screen, smoke test against llm-chatbot, the review service and Ollama | Done |
| 8. Sources in the chat | A chat's own sources ("Answering from" chips, the + dialog, links added on send, files dropped on the chat), Sources as a library (search, select, start a chat with these, delete), plain explanations when adding fails, AI findings marked as needing a check, Code Review always opens a new review | Done |
| 9. Explain why | An opened finding shows why it matters and a source to read (the card's fix stands in when the check gave no suggestion); Ask Lens answers end with that source; links in answers open in a new tab | Done |
| 10. Source overviews | "Summarize this" answers at once from an overview of each source (what it is, then its key topics), written in the background when the source is added; a question sent while a file is still being added waits for it; "Summarizing *book.pdf* · 0:12" while an overview is still being written; the Sources library shows each overview, or offers to write one | Done |
| 11. Containers | Lens served by nginx, one compose file for all three services (Kiri or Docker Desktop), health checks, backups | Done |
| 12. Monitoring | An optional Prometheus and Grafana profile for the review service | Done |
| 13. Releases and a Linux server | Images published by CI, promotion to `stable` after an approval, a Linux server that updates itself and rolls back, Lens working over plain `http` from another machine | Done |


## Prerequisites

- **Node.js 24 (LTS).** Angular 22 supports Node 22, 24 and 26+. Odd-numbered versions such as 25 print `EBADENGINE` warnings. With nvm: `nvm install 24 && nvm alias default 24`.
- **Ollama** with the three models Lens uses: `llama3.2` for document answers (or another model set in llm-chatbot's `LLM_MODEL`, such as `gemma3:4b`), `qwen2.5-coder:7b` for code reviews and Ask Lens, and `nomic-embed-text` for search:

  ```bash
  ollama pull llama3.2
  ```

  ```bash
  ollama pull qwen2.5-coder:7b
  ```

  ```bash
  ollama pull nomic-embed-text
  ```

- **llm-chatbot** and **code-review-backend** cloned and installed, following their READMEs. The Sources screen needs an llm-chatbot version with the `/sources` endpoints (llm-chatbot PR #6), and Code Review needs the full review details and refusal handling (llm-chatbot PR #7), and History needs saved sessions (llm-chatbot PR #8). A chat's own sources need llm-chatbot PR #14, "Why it matters" on findings needs llm-chatbot PR #16 with code-review-backend PR #27, and source overviews need the llm-chatbot version that adds them (its `/sources/{id}/overview` and `/chat/progress` endpoints). All of these are in each project's `master`.

## Running everything

Start the services in this order, each in its own terminal.

1. **Ollama.** If the Ollama app is open, it is already running; `ollama serve` then reports `address already in use`, which is fine.

   ```bash
   ollama serve
   ```

2. **llm-chatbot** on `:5001`. Use the project's virtual environment, not a global or Anaconda Python, which won't have its packages.

   ```bash
   cd ../llm-chatbot && source .venv/bin/activate && python main.py
   ```

3. **code-review-backend** on `:4000`. Only Code Review needs it; Document Q&A works without it. Java files are checked by PMD, which needs Java: `brew install pmd` brings both (or set `PMD_ENABLED=false` in its `.env`). Its AI reviewer is off unless its `.env` has `LLM_ENABLED=true`; without it, every file gets only its linter (Ruff, ESLint or PMD) and the secret scan.

   ```bash
   cd ../code-review-backend && npm run dev
   ```

4. **Lens** on `:4200`.

   ```bash
   npm install
   ```

   ```bash
   npm start
   ```

Open http://localhost:4200. The sidebar footer shows "All connected" when all three services are up, or a Connections card naming the one that is down.

Lens calls llm-chatbot at `/api` on its own address (`src/app/core/api.ts`). `npm start` passes `/api/...` on to `http://localhost:5001` (`proxy.conf.json`), so the browser only ever talks to Lens, and llm-chatbot's `CORS_ORIGINS` setting doesn't come into it.

### In containers (Kiri or Docker)

`compose.yaml` runs all three projects in containers, with Lens as the single front door: http://localhost:4200 serves the app, and its nginx passes `/api/...` on to llm-chatbot. llm-chatbot and code-review-backend publish no ports; they are reached only through Lens, or by name inside Docker's network. Each service has a health check, and Lens starts once llm-chatbot answers.

- **Ollama** stays outside, for the GPU: on the Mac by default. Set `OLLAMA_URL` to use another one, for example `OLLAMA_URL=http://192.168.1.20:11434 docker compose up -d`.
- **Data:** llm-chatbot reads its `.env` and uses its own `chroma_db/`, `data/` and `uploads/` in `../llm-chatbot`, so it sees the same sources and chats as a local run.

#### Quick start with Kiri

[Kiri](https://github.com/libracoder/kiri) is a lightweight Docker runtime for the Mac; the usual `docker compose` commands work with it.

1. **Install Kiri**, then open the Kiri app once. It creates the `kiri` Docker context the commands below use.

   ```bash
   brew install --cask libracoder/kiri/kiri
   ```

2. **Open the Ollama app** and check it has the models (`ollama list`): the chat model named by `LLM_MODEL` in llm-chatbot's `.env`, `qwen2.5-coder:7b` for reviews and `nomic-embed-text` for search. `ollama pull <name>` adds a missing one.
3. **Have llm-chatbot next to this folder** (`../llm-chatbot`) with its `.env`: the containers use its settings and its data.
4. **Stop any local runs** (`npm start`, the Flask server on 5001, the review service on 4000), so two copies don't work on the same data.
5. **Get the latest images and start:**

   ```bash
   docker --context kiri compose pull
   ```

   ```bash
   docker --context kiri compose up -d
   ```

6. **Wait until all three are healthy** (about half a minute), then open http://localhost:4200.

   ```bash
   docker --context kiri compose ps
   ```

To stop everything:

```bash
docker --context kiri compose down
```

The containers restart on their own whenever Kiri is running, until you stop them with `down`. Kiri and Ollama both need to be open while you use Lens this way.

`pull` gets the images CI published (`ghcr.io/rnamrata/chatbot-frontend`, `ghcr.io/rnamrata/llm-chatbot` and `ghcr.io/rnamrata/code-review-backend`; the `edge` tag is the latest `master`). To update, run `pull` and `up -d` again. To build the images from your own copies instead, use `up --build -d`.

Leave out `--context kiri` to use Docker Desktop. A first local build takes a few minutes. YouTube transcription runs on the container's CPU, so it is slower than in a local run.

**Backups.** `scripts/backup.sh` saves llm-chatbot's `chroma_db/` and `data/` (sources, chats and overviews) to `backups/lens-<date>.tar.gz`; `--with-uploads` adds the original files. It pauses llm-chatbot for the second or two the copy takes, after which its health check may show "unhealthy" until the next check (up to 30 s). To restore, stop everything, move the old folders aside and unpack the archive into `../llm-chatbot`.

```bash
DOCKER_CONTEXT=kiri bash scripts/backup.sh
```

#### Monitoring

An optional `monitoring` profile adds [Prometheus](https://prometheus.io) and [Grafana](https://grafana.com) for the review service. Prometheus reads code-review-backend's `/metrics` every 15 s, inside Docker's network, and keeps 15 days of data. Grafana opens on a dashboard, **Code review service**: whether the service is up, reviews per minute, review and analyzer times, analyzer failures, findings by severity and source, HTTP requests and 429s, and the Node process's memory and event-loop lag.

```bash
docker --context kiri compose --profile monitoring up -d
```

Then open http://localhost:3030 (Grafana, read-only without a login) or http://localhost:9090 (Prometheus). Both listen on this machine only. The panels only move while reviews run, so run one in Lens to see data.

If 3030 or 9090 is already taken, choose other ports with `GRAFANA_PORT` and `PROMETHEUS_PORT`, on the command line (`GRAFANA_PORT=3031 docker --context kiri compose --profile monitoring up -d`) or in a `.env` file next to `compose.yaml`.

Stop with the same flag; without it, `down` leaves Prometheus and Grafana running:

```bash
docker --context kiri compose --profile monitoring down
```

The data source and dashboard come from files in `monitoring/`, so change the dashboard there rather than in Grafana. Collected data is kept in the `prometheus-data` and `grafana-data` volumes between runs.

#### On a Linux server

The same compose file runs Lens on a Linux machine (tested on Ubuntu 26.04 on an Intel laptop, CPU only). Docker runs natively there, without Kiri or Docker Desktop. The steps differ from the Mac in a few places:

1. **Docker:** install Docker Engine with the compose plugin, then `sudo usermod -aG docker $USER` and log in again (or reboot) so `docker` works without `sudo`.
2. **Ollama** runs on the host, outside Docker, and must listen on all addresses so the containers can reach it through `host.docker.internal` (compose maps that name on Linux). Keeping the models loaded saves a reload of up to a minute on the first question after a pause:

   ```bash
   curl -fsSL https://ollama.com/install.sh | sh
   sudo mkdir -p /etc/systemd/system/ollama.service.d
   printf '[Service]\nEnvironment="OLLAMA_HOST=0.0.0.0:11434"\nEnvironment="OLLAMA_KEEP_ALIVE=-1"\nEnvironment="OLLAMA_MAX_LOADED_MODELS=3"\n' | sudo tee /etc/systemd/system/ollama.service.d/override.conf
   sudo systemctl daemon-reload && sudo systemctl restart ollama
   ollama pull gemma3:4b && ollama pull nomic-embed-text && ollama pull qwen2.5-coder:7b
   ```

   With all three models loaded, Ollama uses about 9 GB; on a 16 GB machine that leaves enough for the containers.
3. **The three repositories side by side**, as on the Mac (`chatbot-frontend`, `llm-chatbot`, `code-review-backend` in one folder), because compose mounts `../llm-chatbot` for its data. To move your sources and chats over, copy llm-chatbot's `.env`, `chroma_db/`, `data/` and `uploads/` from the Mac with `rsync`.
4. **Start it** from `chatbot-frontend`: `docker compose pull && docker compose up -d`, then open `http://<server address>:4200` from another machine. On a Mac, allow the browser under System Settings > Privacy & Security > Local Network first, or the page won't load.

Over plain `http` from another machine, the browser treats Lens as an insecure page and hides some APIs (`crypto.randomUUID`, the clipboard). Lens falls back to its own (`src/app/shared/new-id.ts`, `copy-text.ts`), so everything works without HTTPS.

#### Updating a server automatically

A server can follow production instead of every merge: it runs the `stable` images, which change only when you approve a promotion (see [Continuous integration](#continuous-integration)), and updates itself.

```bash
sudo bash deploy/install.sh
```

This sets `LENS_IMAGE_TAG=stable` in a `.env` next to `compose.yaml` and installs a systemd timer that runs [`deploy/lens-update.sh`](deploy/lens-update.sh) 2 minutes after boot and then every 5 minutes. Each run asks the registry whether a `stable` image changed (a few kilobytes; layers are downloaded only after a real promotion). If one did, it restarts only those services and waits up to 5 minutes for them to be healthy. If they aren't, it **rolls back**: the previous images run again, and the failed image is never tried again, until a newer one is promoted. It waits while Ollama isn't answering, since the review service can't be healthy without it.

The server doesn't need to stay on. GitHub never contacts it, so a server that's off fails nothing; when it starts, it catches up to the latest approved images in one step.

```bash
bash deploy/lens-status.sh          # what runs (service, health, commit), the next check, the last updates
journalctl -t lens-update -f        # follow the updates as they happen
bash deploy/lens-update.sh          # check now, without waiting for the timer
sudo bash deploy/install.sh --remove   # stop updating automatically (Lens keeps running)
```

Each check also starts Lens if it isn't running, so to stop Lens on the server, stop the timer first. Both start again at the next boot:

```bash
sudo systemctl stop lens-update.timer && docker compose down
```

## Scripts

| Command | What it does |
|---|---|
| `npm start` | Dev server at http://localhost:4200 with live reload |
| `npm run build` | Production build into `dist/` |
| `npm test` | Unit tests with Vitest, in watch mode (press `q` to quit) |
| `npx ng test --watch=false` | Run the tests once |
| `npm run smoke` | Full run against the running services (see Testing) |

## Testing

**Component and service tests** (`npx ng test --watch=false`) need no servers. Each screen is rendered with Angular's `TestBed`, with HTTP answered by `HttpTestingController` and the connection status faked (`src/app/testing/test-helpers.ts`). They cover:

- Chat: the composer (Enter, Shift + Enter, when Send is off), the message list (sources, passages, pending and failed answers), the page (first question, starter questions, no sources, Ollama down)
- A chat's sources: the "Answering from" chips, the + dialog (choosing, searching, uploading), a pasted link added before its question, a link that fails and is tried again, a link kept as text, files dropped on the chat, a question that waits for a file still being added (and not for one that failed), "Summarizing …" while an overview is written
- Sources: the library (search, select, select all, start a chat with these, delete after asking, empty state), each source's overview (open it, write one, try again), file and link checks, plain explanations for failed adds
- Code review: the start screen (unsupported files, upload, service down), the review page (summary, filter, findings, Ask Lens, partial and missing reviews), findings marked as from the AI reviewer, "Why it matters" with its source link, the code viewer, severity filter and warning banner
- Answers: markdown and code blocks, links that open in a new tab, tildes kept as text (never strikethrough)
- History: groups, search, filters, pin, delete, clear old chats, empty state, the full title on a shortened one
- Layout: the drawer and skip link, the connection card, the mode switch, theme and status services
- Shared helpers: ids and copying to the clipboard, on secure pages and over plain `http`

**Smoke test** (`npm run smoke`) is the full run against the real services. Start Ollama, llm-chatbot and code-review-backend first, then:

```bash
npm run smoke
```

It makes the same calls Lens makes, in order: health, add a text file to Sources, ask about it, a follow-up, History (listing, pin, reload), a code review with its reload and an Ask Lens question, a refused `.go` file, then deletes everything it added. It takes a minute or two, as the answers come from Ollama. A failed step is marked ✗ and makes the run fail; checks on what the model wrote are marked ⚠ only, since its wording varies. Use `npm run smoke -- --keep` to keep the test source and chats, or `--base <url>` for another chat server.

## Continuous integration

GitHub Actions ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs on every pull request into `master` and every push to `master`. On Node 24 it runs `npm ci`, `npm run build` and the tests once. It also builds the Docker image and smoke-tests it (`scripts/docker-smoke-test.sh`); after a merge into `master` it publishes the image for amd64 and arm64 as `ghcr.io/rnamrata/chatbot-frontend:edge`, then pulls the published image by its digest and smoke-tests it again, and a version tag such as `v0.1.0` also publishes `0.1.0`, `0.1` and `latest`. A third job checks the monitoring profile: the Prometheus config with `promtool`, the dashboard JSON, and that plain `compose up` still starts only the three services. Every image published from `master` is also tagged with its commit, `sha-<short id>`.

**Promoting to production.** [`.github/workflows/promote.yml`](.github/workflows/promote.yml), in this repository and in llm-chatbot and code-review-backend, moves the image's `stable` tag after a successful CI run on `master`. It runs in the `production` environment, whose required reviewer must approve it first (Actions > the waiting run > Review deployments), so nothing reaches production without that approval. It re-tags the image CI already tested, for both platforms, instead of building it again, so it finishes in seconds. Only the newest waiting promotion is kept. To roll production back, run the workflow by hand (Actions > Promote to production > Run workflow) with an older commit. Servers set up with `deploy/install.sh` follow `stable` (see [Updating a server automatically](#updating-a-server-automatically)).

Run the same checks locally before opening a pull request:

```bash
npm ci && npm run build && npx ng test --watch=false
```

## Project structure

```
src/app/
  core/       API_BASE_URL, theme, layout, page header, activity (tells History to reload), connection status (polls /health)
  shared/     Icon set, Lens logo, Lens avatar, newId and copyText (they also work over plain http)
  layout/     App shell, sidebar, mode switch, theme toggle, connection status card
  features/
    chat/     Document Q&A: page, service, messages, markdown answers, sources, composer, welcome, the chat's sources (chips, + dialog)
    sources/  Sources library: page, service, table (with each source's overview), file and link checks, explanations for failed adds
    review/   Code review: start screen, review page, code viewer, findings, severity filter, Ask Lens, service
    history/  History: page, service, date groups, search, pin and delete; also feeds the sidebar's Recent
  testing/    Test helpers: a fake connection status, typing into fields, finding buttons by text
scripts/smoke.mjs          Smoke test: full run against llm-chatbot, the review service and Ollama
scripts/docker-smoke-test.sh  Checks a built image: nginx serves the app and its routes (CI runs it)
scripts/backup.sh          Backs up llm-chatbot's data (see Backups)
Dockerfile, nginx.conf     The image: build with Node, serve with nginx, pass /api on to llm-chatbot
compose.yaml               All three services together, plus the optional monitoring profile
monitoring/                Prometheus config, and Grafana's data source and dashboard (the monitoring profile)
.github/workflows/ci.yml   CI: install, build and test, then publish the image
.github/workflows/promote.yml  Promote to production: moves the stable tag after an approval
deploy/                    A Linux server that follows production: install.sh, lens-update.sh (update, roll back), lens-status.sh
docs/superpowers/          Design notes and plans written before larger changes
```

Conventions:

- Standalone components, signals for state (no store library), zoneless change detection and lazy-loaded routes.
- File names follow the Angular 22 scaffold: `sidebar.ts`, not `sidebar.component.ts`.
- Colours, fonts and radii are CSS custom properties in `src/styles.css`, with light and dark values. Use the tokens instead of raw colours.
- Each feature keeps its own service (`ChatService`, `SourcesService`, `ReviewService`, `HistoryService`).

## Design

The UI follows the "Chatbot & Code Review UI" design canvas, Direction A ("Refined navy"): navy sidebar, blue only for the main action and current selection, Space Grotesk headings, Inter body text and JetBrains Mono for code. Every screen has light and dark versions, and under 768 px the sidebar becomes a drawer.

Accessibility:

- A "Skip to content" link appears on the first Tab.
- On phones the drawer works like a menu: focus moves into it, the page behind can't be reached, and Escape or Close menu puts focus back on the menu button.
- After a navigation that leaves focus nowhere (a closed drawer, a deleted row), focus moves to the new page's title.
- Text meets WCAG AA contrast (4.5:1) in both themes, including code on highlighted lines.

## Known limitations

### What to expect from the answers

Answers and reviews come from small models running on your computer. They are useful, but check anything that matters. The [llm-chatbot](https://github.com/Rnamrata/llm-chatbot#-limitations) and [code-review-backend](https://github.com/Rnamrata/code-review-backend#limitations) READMEs say more.

- **Documents:** an answer uses the passages that match best, so a detail elsewhere in a long source can be missed. "Summarize this" gives an overview of the main topics. Answers can mix up sources or credit something to the wrong party, and video transcripts can misspell names.
- **Code review:** linter findings are reliable. Findings marked **AI · check it** can be wrong or on a nearby line, their severity is rough, and some logic bugs are missed.
- **Ask Lens** explains the findings it is given, so it tends to agree with a wrong one. The source link under an answer is sometimes missing.
- **Speed** depends on your machine: answers take seconds, a review with the AI reviewer up to about a minute, longer right after Ollama loads a model. Without a GPU it is much slower: on a CPU-only laptop an Ask Lens answer took over two minutes.

### Other limitations

Some of these come from what llm-chatbot returns today, others from Lens keeping some state only in the browser tab:

- **No login.** Lens has no accounts: anyone who can open its address sees every source and chat, and can add or delete them. On your own computer that is only you; on a server, keep it to a network you trust.
- **What can be added:** PDF, TXT and Markdown files up to 20 MB, YouTube videos and web pages. Code review takes one Python, JavaScript, TypeScript or Java file at a time, up to 1 MB.
- **Citations** are numbered source chips under each answer. The design puts them inside the text, but answers carry no citation markers.
- **Source passages** show the first 200 characters of the matching chunk without a highlight, because Flask sends no match position or page number.
- **Suggested questions** are three fixed starters on an empty chat. Lens shows the server's suggestions once `/chat` returns `suggested_questions`.
- **Chats from before llm-chatbot PR #8** were only kept in memory and are gone. Newer ones are saved in its `data/sessions.json` and survive a restart.
- **Old vector data:** chunks stored by an earlier llm-chatbot version have no type and are effectively unsearchable. They show on the Sources screen as "Older data without details · Outdated". If answers only cite code-review files or "Unknown source", remove that row and add your documents again.
- **Adding a source that is already there** reuses it: the same link, or the same file with the same content. To refresh a link that changed, delete it in Sources first. Deleting a source removes it from search and from every chat that used it; the uploaded file stays in llm-chatbot's `uploads/` folder.
- **A link sent with a question** shows on that question until the page is reloaded; after that the question shows as text, and the source stays in the chat's "Answering from" list.
- **Reviews in progress live in the tab.** "Stop waiting" only stops the screen; llm-chatbot still finishes and stores the review. If you leave the page before it finishes, open it from History or Recent once it's done.
- **"Run the review again"** only works in the tab where the file was chosen, because the browser keeps the file in memory.
- **Reviews stored before llm-chatbot PR #7** have no category, source or suggestion on their findings, so those details don't show. Reviews stored before llm-chatbot PR #16 have no "Why it matters" or source.
- **Sources added before overviews existed** (llm-chatbot PR #18) have none until someone asks for a summary in a chat or clicks **Summarize** in the Sources library; it takes about 5–20 seconds.
