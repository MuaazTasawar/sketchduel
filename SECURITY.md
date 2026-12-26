# Security policy

## Reporting a vulnerability

Please do **not** open a public issue. Use
[Report a vulnerability](https://github.com/MuaazTasawar/sketchduel/security/advisories/new) on GitHub
and include the steps to reproduce it. Only the latest version on `main` is supported.

## What counts

Anything that lets a player see or change what the server should keep from them: the opponent's score
before the match is over, another player's e-mail address, a score, winner or statistic, or access to
somebody else's match or account.

## Not vulnerabilities

- The Supabase **anon / publishable** key in the web app. It is public by design; the database rules
  protect the data. The **service-role / secret** key is a different matter: if you ever see it in the
  app or the repository, please report it.
- The passwords and keys in `docker-compose.yml` and `frontend/env.local.json`. They only open the
  local development stack.
- Drawing something with the help of another program. The AI judges the picture, not who made it.
