# verify/ — local verification scaffold

Opt-in, per repo. These tools make the **Verify** step safe on your machine: the app runs against
a *disposable* datastore with prod credentials neutralized, so a mis-set `DATABASE_URL` can't touch
production.

## Pieces (installed to `~/.claude/bin`)

- **`verify-env`** — run the verify command with prod-capable creds stripped:
  ```sh
  verify-env -- npm run test:integration
  eval "$(verify-env --export)"        # or apply to the current shell
  ```
  Drops cloud creds (redirects `CLOUDSDK_CONFIG`, unsets `GOOGLE_APPLICATION_CREDENTIALS`/`VERCEL_TOKEN`/AWS),
  non-local DB connection vars (`PG*`, `*_URL`…), and live secret tokens — while keeping test/install
  creds (`sk_test_*`, `NPM_TOKEN`) so installs and test-mode payments still work.

- **`db-sentinel`** — prove a datastore is disposable before a destructive op:
  ```sh
  db-sentinel plant "$TEST_DATABASE_URL"          # once, on the throwaway DB
  db-sentinel guard "$TEST_DATABASE_URL" -- npm run db:reset   # runs only if proven ephemeral
  ```
  Refuses unless the `__harness_ephemeral` marker is present **and** the host is on the ephemeral
  allowlist **and** the URL isn't `PROD_DATABASE_URL`.

- **`docker-compose.example.yml`** — a RAM-backed throwaway Postgres on a non-default port.

## Typical local verify flow

```sh
docker compose -f verify/docker-compose.yml up -d
db-sentinel plant "postgres://test:test@localhost:55432/app_test"
verify-env -- sh -c 'db-sentinel guard "$TEST_DATABASE_URL" -- npm run migrate && npm run test:integration'
docker compose -f verify/docker-compose.yml down -v
```

Config env vars: `PROD_DATABASE_URL`, `HARNESS_PROD_URLS`, `HARNESS_EPHEMERAL_HOSTS`.
