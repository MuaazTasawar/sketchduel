<div align="center">

# ✏️ SketchDuel

**Two players, one prompt, sixty seconds. A neural network decides who drew it best.**

[![CI](https://github.com/MuaazTasawar/sketchduel/actions/workflows/ci.yml/badge.svg)](https://github.com/MuaazTasawar/sketchduel/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Flutter](https://img.shields.io/badge/Flutter-web%20%C2%B7%20Android%20%C2%B7%20iOS-02569B?logo=flutter&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-Python%203.12%2B-009688?logo=fastapi&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-Auth%20%C2%B7%20Postgres%20%C2%B7%20Realtime-3ECF8E?logo=supabase&logoColor=white)
![ONNX Runtime](https://img.shields.io/badge/AI-ONNX%20Runtime-005CED?logo=onnx&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)

[Quick start](#quick-start) · [Screenshots](#screenshots) · [Architecture](#architecture) · [API](#api-reference) · [Security](#security-model) · [Deployment](#deployment) · [Limitations](#known-limitations)

<img src="docs/images/game-desktop.png" alt="A match in progress: the prompt and countdown on top, a drawing on the canvas, and a live bar showing what the AI sees" width="900">

</div>

---

## Table of contents

1. [Overview](#overview)
2. [Highlights](#highlights)
3. [Screenshots](#screenshots)
4. [Quick start](#quick-start)
5. [How a match works](#how-a-match-works)
6. [Architecture](#architecture)
7. [Security model](#security-model)
8. [The AI judge](#the-ai-judge)
9. [API reference](#api-reference)
10. [Using your own Supabase project](#using-your-own-supabase-project)
11. [Configuration](#configuration)
12. [Deployment](#deployment)
13. [Running in production](#running-in-production)
14. [Testing and quality](#testing-and-quality)
15. [Repository layout](#repository-layout)
16. [Troubleshooting](#troubleshooting)
17. [Known limitations](#known-limitations)
18. [Roadmap](#roadmap)
19. [Project history](#project-history)
20. [License and credits](#license-and-credits)

---

## Overview

SketchDuel is a two-player drawing game. One player creates a room and shares a six-character code. The
other joins, both see the same prompt, such as *umbrella*, and both have 60 seconds to draw it. A small
neural network trained on Google's [Quick, Draw!](https://quickdraw.withgoogle.com/data) sketches looks
at each picture. The surer it is that the picture shows the prompt, the higher the score.

The app is written in Flutter, the API in FastAPI, and Supabase provides accounts, Postgres and
Realtime. The model runs inside the API on an ordinary CPU.

Most of the engineering went into fairness. The app uploads pixels and nothing else: the server owns the
prompt, the clock, the scores and the winner, and it keeps your opponent's score to itself until the
match is over.

## Highlights

- **The server is the referee.** No endpoint accepts a player id, a time, a prompt or a score.
- **Scores stay secret.** Until the match ends they sit in a private table that neither the REST API nor
  Realtime can reach.
- **Race-free by design.** Joining, scoring and finishing are single Postgres functions with row locks.
  Tests run them from many connections at once.
- **Accuracy beats speed.** The speed bonus is multiplied by the AI's confidence, so a fast scribble
  earns almost nothing.
- **No match is left hanging.** If nobody comes back to a match, a housekeeping task finishes it and
  counts the result.
- **It never fakes a verdict in production.** Without its model the API refuses to start.
- **Runs on your machine with one command.** The Docker stack needs no Supabase account.
- **Tested where it matters.** 187 backend tests (40 of them on a real Postgres), 97 Flutter tests, and a
  complete match played against the Docker stack in CI.

---

## Screenshots

All pictures show the real app, playing on the local Docker stack against the real model. The players are
demo accounts and the drawings are replayed from the Quick, Draw! dataset.

### Playing a match

| Share the code | Draw, with the AI looking on | See who won |
| :---: | :---: | :---: |
| <img src="docs/images/lobby.png" alt="The lobby with a large room code and a waiting indicator" width="260"> | <img src="docs/images/game.png" alt="The drawing screen on a phone, with the prompt, the countdown and the live AI bar" width="260"> | <img src="docs/images/result.png" alt="The result screen with both scores and how the points were earned" width="260"> |

### Home, history and leaderboard

| Home | Match history | Leaderboard |
| :---: | :---: | :---: |
| <img src="docs/images/home.png" alt="The home screen with buttons to create or join a room" width="260"> | <img src="docs/images/history.png" alt="Past matches with prompt, opponent and scores" width="260"> | <img src="docs/images/leaderboard.png" alt="The leaderboard with medals for the first three players" width="260"> |

### On a wide screen

| Result | Leaderboard |
| :---: | :---: |
| ![The result screen in a desktop browser](docs/images/result-desktop.png) | ![The leaderboard in a desktop browser](docs/images/leaderboard-desktop.png) |

---

## Quick start

You need [Docker](https://docs.docker.com/get-docker/). To build the app you also need
[Flutter](https://docs.flutter.dev/get-started/install) (developed with 3.47).

```powershell
git clone https://github.com/MuaazTasawar/sketchduel.git
cd sketchduel
docker compose up --build -d --wait
```

That starts Postgres, the Supabase sign-in service, the REST layer and the API, and applies the database
migrations. The API documentation is now at <http://localhost:8000/docs>. Let two robots play a match:

```powershell
docker compose exec api python scripts/live_smoke_test.py --api http://localhost:8000
```

Build the web app and serve it at <http://localhost:3000>:

```powershell
cd frontend
flutter build web --dart-define-from-file=env.local.json
cd ..
docker compose --profile web up -d
```

A match needs two players, so open a second, private browser window. Register an account in each, create
a room in one and enter its code in the other.

`docker compose down` stops everything. Add `-v` to delete the data as well.

> [!IMPORTANT]
> The local stack uses public passwords and keys, and listens on `127.0.0.1` only. Never expose it. It has
> no Realtime server, so the app falls back to asking for news every 3 seconds.

---

## How a match works

1. **Create and join.** Joining starts a 60-second clock on the server, for both players.
2. **Draw.** Every 5 seconds a bar shows what the AI sees and how well it fits the prompt.
3. **Hand in.** Press *Submit Drawing*, or let the timer do it. Only the first submission counts.
4. **Result.** The match ends when both drawings are in, or 5 seconds after the time is up. A missing
   drawing scores 0. Equal scores are a draw.

### Scoring

```
score = prompt_confidence × (70 + 30 × time_left / 60)        (maximum 100)
```

* `prompt_confidence` is how sure the AI is that your drawing is **the prompt**, not merely how sure it is about whatever it likes best.
* Speed is scaled by accuracy, so a fast scribble earns almost nothing.
* A blank canvas, or a submission after the deadline, scores 0.

```mermaid
flowchart TD
    S["AI probabilities for the 60 categories"] --> P["prompt_confidence<br/>the probability of the PROMPT"]
    P --> A["accuracy = prompt_confidence x 70"]
    T["time left / 60"] --> V["speed = time left x 30 x prompt_confidence"]
    P --> V
    A --> R["score = min of 100 and accuracy + speed"]
    V --> R
```

| Example | prompt_confidence | Time used | Score |
|---|---|---|---|
| A clear cat, the AI is 85 % sure it is a cat | 0.85 | 6 s | **82.45** |
| A decent cat, 60 % sure | 0.60 | 30 s | **51.00** |
| A drawing the AI reads as a dog, only 12 % sure it is a cat | 0.12 | 10 s | **11.40** |
| A butterfly drawn for the prompt "cat" (the AI loves butterflies, 99 %) | 0.00 | 1 s | **0.00** |

The last row is deliberate: drawing something easy to recognise instead of the prompt cannot pay.

<details>
<summary><b>The 45 prompts</b></summary>

apple, bicycle, bird, book, bridge, butterfly, cake, car, cat, clock, cloud, coffee cup, crown, dog, dolphin, elephant, eye, fish, flower, frog, guitar, hammer, hand, hat, house, ice cream, key, light bulb, lion, moon, mountain, mushroom, octopus, pencil, pizza, rabbit, shoe, snake, star, sun, tree, truck, umbrella, whale, zebra

</details>

<details>
<summary><b>The 60 categories the AI knows</b></summary>

apple, banana, bicycle, bird, book, bridge, bus, butterfly, cake, car, cat, chair, clock, cloud, coffee cup, computer, crown, cup, dog, dolphin, door, elephant, eye, face, fish, flower, frog, guitar, hammer, hand, hat, helicopter, house, ice cream, key, laptop, leaf, light bulb, lion, moon, mountain, mushroom, octopus, pencil, pizza, rabbit, shoe, snake, star, sun, sword, table, telephone, tree, truck, umbrella, violin, whale, windmill, zebra

</details>

---

## Architecture

### System overview

```mermaid
flowchart LR
    subgraph Client["Flutter app: web, Android, iOS"]
        UI["Screens<br/>auth, home, lobby, game,<br/>result, history, leaderboard"]
        Repo["Repositories + API client<br/>Bearer token, one refresh on 401"]
        SBC["supabase_flutter<br/>session, Realtime nudges"]
        UI --> Repo
        UI --> SBC
    end

    subgraph API["FastAPI service"]
        MW["Middleware<br/>CORS, request id, size cap,<br/>security headers, logs, metrics"]
        Routes["Routes<br/>token check, rate limits"]
        GS["game_service<br/>match rules"]
        ML["ml_service<br/>preprocess, classify, score"]
        HK["maintenance<br/>every 60 s"]
        MW --> Routes --> GS --> ML
    end

    subgraph SB["Supabase"]
        Auth["Auth"]
        PG[("Postgres<br/>tables + game functions")]
        RT["Realtime"]
        PG --> RT
    end

    Model[["quickdraw.onnx<br/>60 categories"]]
    Train["train_quickdraw.py<br/>offline, PyTorch"] -. exports .-> Model

    Repo -- "HTTPS, JSON" --> MW
    SBC -- "sign in" --> Auth
    RT -- "room changed" --> SBC
    Routes -- "verify token, cached 30 s" --> Auth
    GS -- "secret key" --> PG
    HK -- "maintain_rooms()" --> PG
    ML --> Model
```

### A whole match

```mermaid
sequenceDiagram
    autonumber
    participant A as Alice's app
    participant B as Bob's app
    participant API as FastAPI
    participant DB as Postgres

    A->>API: POST /game/room/create
    API->>DB: insert room (code, random prompt)
    API-->>A: room code and prompt
    Note over A,B: Alice sends Bob the code
    B->>API: POST /game/room/join
    API->>DB: join_room(): one winner, starts the clock
    API-->>B: active match
    DB-->>A: Realtime nudge (or the next 3 s poll)
    loop every 5 s while drawing
        A->>API: POST /game/predict
        API-->>A: what the AI sees, nothing is stored
    end
    A->>API: POST /game/score
    API->>DB: submit_score(): kept in the private table
    API-->>A: Alice's own breakdown, still active
    B->>API: POST /game/score
    API->>DB: submit_score(): both in, so finalize_room()
    API-->>B: finished, both scores
    DB-->>A: Realtime nudge
    A->>API: GET /game/room/id/...
    API-->>A: finished, both scores
```

### One submission, inside the API

```mermaid
sequenceDiagram
    autonumber
    participant App
    participant MW as Middleware
    participant R as Route
    participant G as game_service
    participant M as ml_service
    participant DB as Postgres

    App->>MW: POST /game/score (token, game id, PNG)
    MW->>MW: request id, size cap while the body streams in
    MW->>R: route
    R->>R: verify token, rate limit, validate
    R->>G: submit_drawing(player, game, PNG)
    G->>DB: get_room_for_player()
    DB-->>G: room, or "not found" for anybody else
    G->>G: elapsed = now - started_at
    G->>M: decode, preprocess, classify, score
    M-->>G: breakdown
    G->>DB: submit_score() under a row lock
    DB-->>G: room as this player may see it
    G-->>App: breakdown and room, with an X-Request-ID
```

### The life of a room

```mermaid
stateDiagram-v2
    [*] --> waiting: create
    waiting --> active: join_room()
    waiting --> [*]: nobody joined for 2 h, deleted
    active --> finished: both scores are in
    active --> finished: 65 s passed, a missing score counts as 0
    finished --> [*]
```

The 65-second rule applies whenever somebody looks at the room, and the housekeeping task applies it to
rooms that nobody looks at any more.

### Data model

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "has"
    PROFILES |o--o{ GAME_ROOMS : "player 1, player 2, winner"
    GAME_ROOMS ||--o{ GAME_SCORES : "while active"
    PROFILES ||--o{ GAME_SCORES : "earned"

    PROFILES {
        uuid id PK
        text username UK "unique ignoring case"
        text email UK "not readable with the public key"
        int total_wins
        int total_games
        float best_score
    }
    GAME_ROOMS {
        uuid id PK
        text room_code UK
        text prompt
        text status "waiting, active, finished"
        uuid player1_id FK "null once deleted"
        uuid player2_id FK "null once deleted"
        float player1_score "null until finished"
        float player2_score "null until finished"
        uuid winner_id FK "null for a draw"
        timestamptz started_at "the match clock"
        timestamptz finished_at
    }
    GAME_SCORES {
        uuid game_id PK
        uuid player_id PK
        float score "private"
    }
```

| Function | What it does, in one transaction |
| --- | --- |
| `join_room` | Lets exactly one player into a waiting room and starts the clock |
| `get_room_for_player` | Finishes the match if it is due, then returns what this player may see |
| `submit_score` | Stores a player's first score, then finishes the match if both are in |
| `finalize_room` | Decides the winner, publishes the scores and counts the statistics once |
| `maintain_rooms` | Finishes orphaned matches and deletes rooms nobody joined |

### Screens

```mermaid
flowchart LR
    Login["/login"] <--> Register["/register"]
    Login --> Home["/home"]
    Register -- "signed in" --> Home
    Home --> Create["/lobby?mode=create"]
    Home --> Join["/lobby?mode=join"]
    Home --> Board["/leaderboard"]
    Home --> History["/history"]
    Create -- "opponent joined" --> Game["/game?gameId=…"]
    Join --> Game
    Game -- "match over" --> Result["/result?gameId=…"]
    Result --> Home
    Result --> Board
```

`/game` and `/result` need nothing but the game id, so reloading the page in the middle of a round picks
the match up again with the right time left. The drawing itself is lost.

### Design decisions

| Decision | Why |
| --- | --- |
| Game rules in Postgres functions | Row locks settle races that application code cannot, whatever the number of API instances. |
| Realtime is only a nudge | The app always reads the truth from the API, and also polls. A dropped socket costs 3 seconds. |
| ONNX Runtime inside the API | One service to run, about 20 ms per drawing, no GPU. PyTorch is needed for training only. |
| Labels stored in the model file | The order of the categories cannot drift away from the weights. |
| `/health` ignores Supabase | An outage there must not make the platform restart a healthy API. `/health/ready` tells the difference. |
| An outage answers 503, never 401 | A 401 would log every player out. |

---

## Security model

| Threat | What stops it |
| --- | --- |
| A forged score, time, prompt or player | None of them is an input. Identity comes from the verified token. |
| Reading the opponent's score early | It is in `game_scores`, which has no grants, no policies and no Realtime publication. |
| Writing to the database with the public key | Every write privilege is revoked, and the game functions belong to the backend role. |
| Harvesting e-mail addresses | Column-level grants leave `email` out, and public profiles do not contain it. |
| Guessing the ids of other matches | Anybody but the two players gets the same 404 as for an id that does not exist. |
| Oversized uploads and image bombs | The size is capped while the body streams in, the pixels before decoding, and only PNG is decoded. |
| Password guessing and spam | Rate limits per address and per player. Client-sent proxy headers are ignored unless configured. |
| Leaking details in errors | Plain messages with a request id. Validation errors do not repeat the input. |
| Leaked secrets | `.env`, `env.json` and signing keys are git-ignored, and the image is built from an allow-list. |
| Vulnerable packages | Exact versions, `pip-audit` in CI and weekly Dependabot updates. |

The API container runs as an unprivileged user on a read-only file system without Linux capabilities.
Players can delete their account from the app. ONNX Runtime's usage reporting to Microsoft is switched off.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

---

## The AI judge

A small convolutional network with about 0.4 million parameters (1.6 MB) that knows 60 Quick, Draw!
categories. It was trained on 28 × 28 bitmaps, while players draw thin lines on a large canvas, so every
drawing is converted first:

```mermaid
flowchart LR
    A["Canvas PNG<br/>base64"] --> B["Decode and validate<br/>at most 4 megapixels"]
    B --> C["Ink map<br/>difference from the background<br/>or the alpha channel"]
    C --> D["Crop to the strokes<br/>pad to a square"]
    D --> E["Shrink to 224 px"]
    E --> F["Thicken the strokes<br/>max filter"]
    F --> G["28 x 28, values 0 to 1"]
    G --> H{"models/quickdraw.onnx<br/>exists?"}
    H -- yes --> I["CNN gives 60 probabilities"]
    H -- no --> J["Demo AI<br/>random answers,<br/>development only"]
    I --> K["best guess, its confidence<br/>and the probability of the PROMPT"]
    J --> K
```

The demo AI on the last branch exists for development only. Production refuses to start without the model.

### How good is it?

Measured with `scripts/evaluate_model.py` on 2,400 human drawings the model never saw, drawn on a canvas
the way the app draws them:

| Metric | Result |
|---|---|
| Top-1 accuracy (first guess is right) | **83.2 %** |
| Top-3 accuracy | **93.7 %** |
| Top-1 on the 45 game prompts only | **84.1 %** |

Strongest: chair, butterfly, bicycle (≈ 98-100 %). Weakest, with the usual confusion: violin → guitar (52 %), dog → elephant (55 %), cup → coffee cup (58 %), frog → lion (60 %), leaf → pencil (60 %). The preprocessing settings were checked with `--tune`; the defaults were the best of eight combinations tried. These strokes are clean vector drawings: shaky finger-drawn lines on a phone will do somewhat worse.

### Train your own

```powershell
cd backend
.\venv\Scripts\python.exe -m pip install -r requirements-train.txt
.\venv\Scripts\python.exe scripts\train_quickdraw.py --samples-per-class 2000 --epochs 5
.\venv\Scripts\python.exe scripts\evaluate_model.py
```

`--smoke-test` checks the setup in about a minute with fake data; delete the model it makes. The script
stores the labels in the `.onnx` file and compares the export with PyTorch. Restart the API afterwards.

---

## API reference

The base path is `/api/v1`. In development, interactive documentation is at `/docs`. Everything except
register and login needs `Authorization: Bearer <access token>`, and the player is always the owner of
that token.

| Method | Path | Body or query | Limit per minute | Purpose |
| --- | --- | --- | --- | --- |
| `POST` | `/auth/register` | `email`, `password` (8 to 72), `username` (3 to 20) | 5 per address | Create an account |
| `POST` | `/auth/login` | `email`, `password` | 10 per address | Get a token, for scripts. The app signs in with Supabase. |
| `GET` | `/auth/profile/{user_id}` | | 60 | A public profile |
| `DELETE` | `/auth/me` | | 5 | Delete your account |
| `POST` | `/game/room/create` | | 10 | Create a room |
| `POST` | `/game/room/join` | `room_code` | 20 | Join and start the clock |
| `GET` | `/game/room/id/{game_id}` | | 90 | The match as you may see it |
| `POST` | `/game/predict` | `game_id`, `drawing_data` | 30 | What does the AI see? Nothing is stored. |
| `POST` | `/game/score` | `game_id`, `drawing_data` | 10 | Hand in your drawing (base64 PNG) |
| `GET` | `/game/history` | `limit` (1 to 100) | 30 | Your finished matches |
| `GET` | `/leaderboard/top` | `limit` (1 to 100) | 30 | Ranked by wins, then best score |

Outside the base path: `GET /health` (alive), `GET /health/ready` (database and model work) and
`GET /metrics`.

Errors look like `{"detail": "..."}`.

| Status | Meaning |
| --- | --- |
| `400` | The drawing cannot be read |
| `401` | Missing or expired token |
| `404` | No such match, or you are not one of its players |
| `409` | Room full, own room, match not started, name taken |
| `413` | Body too large |
| `422` | Invalid input, with a list of fields |
| `429` | Too many requests; see `Retry-After` |
| `503` | Supabase cannot be reached; try again |

<details>
<summary><b>Example: <code>POST /game/score</code> (Alice hands in first)</b></summary>

```json
{
  "submitted": true,
  "score": 15.22,
  "accuracy_score": 10.66,
  "speed_bonus": 4.56,
  "matched": false,
  "recognized_as": "dog",
  "confidence": 0.74,
  "prompt_confidence": 0.1523,
  "blank": false,
  "late": false,
  "time_taken": 0.1,
  "model": "onnx",
  "status": "active",
  "winner_id": null,
  "is_draw": false,
  "room": {
    "id": "0dccf0af-...", "room_code": "TQXRMV", "prompt": "cloud", "status": "active",
    "player1_score": 15.22, "player2_score": null,
    "is_player1": true, "seconds_remaining": 59.9, "time_limit_seconds": 60
  }
}
```

Here the AI was 74 % sure the drawing was a dog but only 15 % sure it was the prompt (a cloud), so the score is low. Bob's score is hidden until the match finishes. Handing in again returns `"submitted": false` and changes nothing.
</details>

<details>
<summary><b>Example: <code>POST /game/predict</code> (the live bar)</b></summary>

```json
{
  "recognized_as": "cloud",
  "confidence": 0.9058,
  "prompt_confidence": 0.9058,
  "matches_prompt": true,
  "blank": false,
  "model": "onnx",
  "seconds_remaining": 41.2
}
```
</details>

<details>
<summary><b>Example: <code>GET /leaderboard/top</code></b></summary>

```json
[
  {"rank": 1, "username": "alice", "total_wins": 1, "total_games": 1, "win_rate": 100.0, "best_score": 79.29},
  {"rank": 2, "username": "bob",   "total_wins": 0, "total_games": 1, "win_rate": 0.0,   "best_score": 61.92}
]
```
</details>

---

## Using your own Supabase project

For Realtime, and for anything that is not on your own machine. You need Python 3.12 or newer.

**1. Create a project** at <https://supabase.com>. In the API key settings, copy the project URL, the
publishable (or legacy `anon`) key and the secret (or legacy `service_role`) key. For development, turn off
*Confirm email* in the e-mail provider settings, or every test account needs a real inbox.

**2. Install the backend.**

```powershell
cd backend
python -m venv venv
.\venv\Scripts\python.exe -m pip install -r requirements-dev.txt
copy .env.example .env
```

Fill in the three Supabase values in `.env`.

**3. Create the tables.** Copy the *Session pooler* connection string from the project's *Connect* dialog.

```powershell
$env:DATABASE_URL = "postgresql://..."
.\venv\Scripts\python.exe scripts\migrate.py
```

Each migration runs once, and `--status` lists them. You can also paste the files from
`backend/migrations` into the SQL editor, in order.

**4. Start the API** and play a test match with two temporary players:

```powershell
.\venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
.\venv\Scripts\python.exe scripts\live_smoke_test.py
```

**5. Start the app.** Fill in `env.json` first.

```powershell
cd frontend
copy env.example.json env.json
flutter run -d chrome --dart-define-from-file=env.json
```

| The app runs on | `API_BASE_URL` |
| --- | --- |
| The same computer | `http://localhost:8000/api/v1` |
| The Android emulator | `http://10.0.2.2:8000/api/v1` |
| A phone in your Wi-Fi | `http://<address of your computer>:8000/api/v1` |

> [!NOTE]
> **Updating from version 1?** Apply the migrations before you deploy the new API. The old API keeps
> working on the new schema, but not the other way round.

---

## Configuration

### Backend: `backend/.env`

| Variable | Default | Purpose |
| --- | --- | --- |
| `SUPABASE_URL` | required | Project URL |
| `SUPABASE_KEY` | required | Publishable or `anon` key |
| `SUPABASE_SERVICE_KEY` | required | Secret or `service_role` key. Full access: never put it in the app. |
| `SUPABASE_TIMEOUT_SECONDS` | `10` | How long to wait for the database |
| `ENVIRONMENT` | `development` | `production` means JSON logs, no `/docs`, listed origins only, and no start without the model |
| `ALLOWED_ORIGINS` | empty | Browser origins, separated by commas. `*` is refused. |
| `MODEL_PATH` | `models/quickdraw.onnx` | The classifier |
| `REQUIRE_MODEL` | on in production | Refuse to start without it |
| `DRAWING_SECONDS` | `60` | Length of a round. The app's countdown shows at most 60. |
| `SUBMIT_GRACE_SECONDS` | `5` | Extra time for slow networks |
| `MAX_DRAWING_BYTES` | `2000000` | Largest upload |
| `RATE_LIMIT_PER_MINUTE` | `30` | Limit for endpoints without their own |
| `CLIENT_IP_HEADER` | empty | Header in which your proxy puts the client's address |
| `TRUSTED_PROXY_COUNT` | `0` | Or: how many of your proxies append to `X-Forwarded-For` |
| `MAINTENANCE_INTERVAL_SECONDS` | `60` | Housekeeping interval; `0` turns it off |
| `WAITING_ROOM_TTL_MINUTES` | `120` | When a room nobody joined is deleted |
| `LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `WARNING` or `ERROR` |
| `METRICS_TOKEN` | empty | Enables `GET /metrics` |

A value that makes no sense stops the API at start-up, with a message that names it.

### App: `frontend/env.json`

`SUPABASE_URL`, `SUPABASE_ANON_KEY` (public by design) and `API_BASE_URL` (ends in `/api/v1`). They are
compiled into the app, so build again after changing them.

---

## Deployment

```mermaid
flowchart LR
    Dev["git push"] --> CI["GitHub Actions<br/>lint, tests, audit,<br/>full match on Docker"]
    CI --> M["1. migrate.py"]
    M --> DB[("Supabase")]
    CI --> A["2. API<br/>Render or any container host"]
    CI --> W["3. Web build<br/>any static host"]
    A --> DB
    Players["Players"] --> W
    Players --> A
```

> [!WARNING]
> The container and the full match are tested automatically. The steps on Render, Vercel and in the app
> stores are not: they follow the configuration in this repository but have not been tried end to end.

**1. Database.** Run `scripts/migrate.py` against the production project.

**2. API.** On Render, create a Blueprint from `backend/render.yaml` and enter the Supabase values and
`ALLOWED_ORIGINS`. Anywhere else, use the container:

```powershell
docker build -t sketchduel-api backend
docker run -d -p 8000:8000 --env-file backend/.env -e ENVIRONMENT=production sketchduel-api
```

Put it behind HTTPS and tell it where the client's address is (`CLIENT_IP_HEADER` or
`TRUSTED_PROXY_COUNT`). Otherwise all players share one sign-up limit. The Render blueprint uses
Cloudflare's `CF-Connecting-IP`; check once after deploying that sign-ups from two networks are limited
separately.

**3. Web app.** Set `API_BASE_URL` to the public address, then upload `frontend/build/web`:

```powershell
cd frontend
flutter build web --release --no-web-resources-cdn --dart-define-from-file=env.json
```

`docker/web.conf` is a starting point for nginx.

**4. Android.** Copy `android/key.properties.example` to `key.properties` and create a keystore as
described in it. Release builds only talk to `https://` addresses.

```powershell
flutter build appbundle --release --dart-define-from-file=env.json
```

---

## Running in production

- **Health.** Point the platform's restart check at `/health` and your alerts at `/health/ready`.
- **Logs.** One JSON object per line. Every response has an `X-Request-ID`, and every log line written for
  that request contains the same id.
- **Metrics.** Set `METRICS_TOKEN` and let Prometheus scrape `/metrics` with it as a bearer token.

  | Metric | Watch it for |
  | --- | --- |
  | `sketchduel_http_requests_total` | The share of 5xx answers, by route |
  | `sketchduel_http_request_seconds` | Slow routes |
  | `sketchduel_ai_seconds` | A CPU that is too small |
  | `sketchduel_drawings_scored_total` | A sudden drop of `matched`: something is wrong with the model |
  | `sketchduel_rooms_maintained_total` | Many orphaned matches: players lose their connection |

- **Scaling.** The game itself can run on any number of instances. Rate limits are counted per instance.
- **Backups.** Everything worth keeping is in Postgres. Check which backups your Supabase plan includes, or
  run `pg_dump "$env:DATABASE_URL" -Fc -f sketchduel.dump`.
- **Leaked secret key?** Replace it in the Supabase dashboard, update the API and restart it.

---

## Testing and quality

```powershell
.\scripts\verify.ps1             # lint, format, analysis and tests
.\scripts\verify.ps1 -Stack      # plus the SQL tests and a full match on Docker
.\scripts\verify.ps1 -Backend    # one side only (or -Flutter)
.\scripts\verify.ps1 -Live       # plus a match on the Supabase project in backend/.env
```

| Suite | Tests | Covers |
| --- | --- | --- |
| API | 147 | Match rules, scoring, preprocessing, model loading, limits, outages, health, metrics, accounts |
| SQL, on a real Postgres | 40 | Races, deadlocks, private scores, forfeits, access rights of the public keys |
| Flutter | 97 | Models, server clock, API client, canvas, and the sign-in, history and leaderboard screens |
| Full match | 1 | Two players from sign-up to account deletion, against the running containers |

GitHub Actions runs all of it on every pull request, together with `pip-audit` and a web build. The tests
never touch your Supabase project; only `-Live` does.

---

## Repository layout

```
sketchduel/
├── docker-compose.yml          the local stack
├── docker/                     its database, gateway and web server settings
├── backend/
│   ├── app/
│   │   ├── main.py             start-up, middleware, error answers
│   │   ├── api/routes/         auth, game, leaderboard, health
│   │   ├── core/               config, security, rate limits, logging, metrics
│   │   ├── models/             request and response schemas
│   │   └── services/           match rules, AI, housekeeping
│   ├── migrations/             001 tables, 002 atomic functions, 003 private scores
│   ├── models/                 quickdraw.onnx and how it was trained
│   ├── scripts/                migrate, train, evaluate, play a live match
│   ├── tests/
│   ├── Dockerfile
│   └── render.yaml
├── frontend/
│   ├── lib/
│   │   ├── core/               config, theme, shared widgets
│   │   ├── data/               API client, models, repositories
│   │   └── features/           auth, home, game, history, leaderboard
│   ├── test/
│   ├── env.example.json        for your Supabase project
│   └── env.local.json          for the Docker stack
├── scripts/verify.ps1          every check in one command
├── docs/images/                the screenshots above
└── .github/                    CI and Dependabot
```

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| "SketchDuel can't start" | Run the app with `--dart-define-from-file=env.json`. |
| `Field required` for `SUPABASE_URL` | Copy `backend/.env.example` to `backend/.env` and fill it in. |
| "No usable AI model" at start-up | `backend/models/quickdraw.onnx` is missing. Restore it from git or train one. |
| `Could not find the function public.get_room_for_player` in the logs | Migration 003 is missing: run `scripts/migrate.py`. |
| `profiles_username_lower_key was NOT created` | Two names differ only by case. Rename one, then run the file `003_…sql` again in the SQL editor. |
| Every sign-up answers `429` | All players seem to share one address. Set `CLIENT_IP_HEADER` or `TRUSTED_PROXY_COUNT`. |
| A CORS error in the browser | Add the exact origin of the web app to `ALLOWED_ORIGINS`. |
| "Please confirm your email first" | Follow the link in the e-mail, or turn off *Confirm email* in Supabase. |
| A phone cannot reach the API | Use your computer's address, allow port 8000 in the firewall, and use a debug build. |
| `port is already allocated` | Another program uses 3000, 8000 or 54321. Stop it or change the port in `docker-compose.yml`. |

---

## Known limitations

- **Finger drawings are not measured.** The accuracy above comes from recorded strokes drawn by code.
  Shaky lines on a phone will do somewhat worse.
- **The lobby, game and result screens have no widget tests.** They were checked in a real browser, which
  is where the screenshots come from.
- **Realtime has no automated test.** The local stack does not include it.
- **iOS and the app store builds are untested.** An Android release APK was built successfully, signed with the debug key, but not run on a phone.
- **Rate limits live in memory**, per API instance, and start again after a restart.
- **A round is 60 seconds.** A longer `DRAWING_SECONDS` works on the server, but the app counts from 60.
- **The two players must know each other.** There is no matchmaking.

## Roadmap

- [ ] Measure and improve the accuracy on real finger drawings
- [ ] Widget tests for the lobby, game and result screens
- [ ] A rematch button
- [ ] Prompt packs and a daily challenge
- [ ] Matchmaking for strangers
- [ ] A shared store for rate limits

## Project history

| Phase | What was built |
| --- | --- |
| 0 to 3 | Clean repository, atomic migrations, token security, the trained model |
| 4 to 7 | Authenticated game API, typed Flutter data layer, live AI bar |
| 8 and 9 | Flutter tests and the verification script |
| 10 | Private scores, housekeeping, account deletion and a migration runner, tested on a real Postgres |
| 11 | Patched dependencies, start-up checks, logs, metrics, readiness, outage handling |
| 12 | Container image and a local stack without a Supabase account |
| 13 | Match history, validated forms, error and empty states, responsive layout, bundled fonts |
| 14 | Release signing, and HTTPS only in Android release builds |
| 15 | CI, Dependabot, license and contribution guide |
| 16 | This README |

## License and credits

[MIT](LICENSE) © Muaaz Tasawar. Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

The model is trained on the [Quick, Draw! dataset](https://github.com/googlecreativelab/quickdraw-dataset)
by Google, used under CC BY 4.0. The [Poppins](https://fonts.google.com/specimen/Poppins) typeface is
licensed under the SIL Open Font License. Built with [Flutter](https://flutter.dev),
[FastAPI](https://fastapi.tiangolo.com), [Supabase](https://supabase.com) and
[ONNX Runtime](https://onnxruntime.ai).
