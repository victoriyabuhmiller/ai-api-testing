# ai-api-testing

API regression for the public [Swagger Petstore](https://petstore.swagger.io/) (Swagger 2.0, v1.0.7).

- Base URL: `https://petstore.swagger.io/v2`
- Spec: https://petstore.swagger.io/v2/swagger.json

## What is tested

`collections/petstore-collection.json` is a Postman Collection v2.1 that runs the pet lifecycle:

1. **Create pet** – `POST /pet` → 200
2. **Get pet** – `GET /pet/{petId}` → 200, data matches what was created
3. **Update pet** – `PUT /pet` → 200
4. **Get pet** – `GET /pet/{petId}` → 200, data reflects the update
5. **Delete pet** – `DELETE /pet/{petId}` → 200 (cleanup)
6. **Verify deletion** – `GET /pet/{petId}` → 404

Every request checks the status code per the OpenAPI docs, the response body against the Pet JSON schema, content type, response time, and consistency of the data between steps.

Notes:
- The v2 spec documents only error codes for `POST`/`PUT`/`DELETE` (405/404); success is asserted as 200 based on actual behavior.
- `baseUrl` is a collection variable; override it to test another environment.
- `petId` is generated in the pre-request script of step 1 (unique, no fixed test data) and removed at the end of the run.
- The collection deletes the pet it created. Petstore is a shared public demo, so occasional flakiness is possible.

## How to run

Postman: import `collections/petstore-collection.json` and use the Collection Runner.

CLI (requires Node.js):

```sh
npx newman run collections/petstore-collection.json \
  --reporters cli,json \
  --reporter-json-export results/results.json
```

Override the base URL (note: the v3 service uses different response messages, so some checks may need adjusting):

```sh
npx newman run collections/petstore-collection.json --env-var baseUrl=https://petstore3.swagger.io/api/v3
```

## CI and reports

The workflow `.github/workflows/newman.yml` ("API regression (Newman)") runs in the cloud on GitHub Actions:

| Trigger | Jira check | Result |
|---|---|---|
| Push to `main` changing `collections/**`, the workflow or `.github/scripts/**` | no | regression runs |
| Manual run (**Actions → API regression (Newman) → Run workflow**), `jira_gate` off (default) | no | regression runs |
| Manual run with `jira_gate` on | yes | regression runs only if Jira has matching tickets (use it to test the gate logic) |

There is currently **no schedule**. The weekly run (Mondays 07:00 UTC, gated by Jira) was removed. To bring it back, add this under `on:` in the workflow and add `github.event_name == 'schedule' ||` to the `jira-gate` `if:` condition:

```yaml
  schedule:
    - cron: '0 7 * * 1'
```

Scheduled runs only start from the default branch (`main`).

### Jira gate

The `jira-gate` job runs before `newman` on manual runs with `jira_gate`. It looks for tickets in Jira project `KAN` with this JQL (the label and status names were checked against the live project):

```
project = KAN AND labels = "api-testing" AND status = "Ready for QA" ORDER BY key
```

What it does (`.github/scripts/jira-gate.sh`):

1. Fails if the `JIRA_EMAIL` or `JIRA_API_TOKEN` secret is missing. A run without secrets is red, never silently skipped.
2. Checks the login with `GET /rest/api/3/myself` and fails unless it returns HTTP 200 with a real Atlassian `accountId`. Jira can answer anonymously with 200 and 0 issues, so a search result is not trusted before this check passes.
3. Searches with `POST /rest/api/3/search/jql`.
4. Writes the found tickets, with links, to the run summary.
5. With tickets, `newman` runs. With none, `newman` and `deploy-pages` are skipped and the run is green. If the gate itself fails, the run is red.

Secrets (Settings → Secrets and variables → Actions):

| Secret | Value |
|---|---|
| `JIRA_EMAIL` | Atlassian account email of the person who created the API token |
| `JIRA_API_TOKEN` | classic API token from https://id.atlassian.com/manage-profile/security/api-tokens (**Create API token**, not "with scopes") |

```sh
gh secret set JIRA_EMAIL -R victoriyabuhmiller/ai-api-testing
gh secret set JIRA_API_TOKEN -R victoriyabuhmiller/ai-api-testing
```

Each command prompts for the value, so the token does not end up in shell history.

To test the gate: run the workflow manually with `jira_gate` on. Move a `KAN` ticket with the `api-testing` label to **Ready for QA** to see the regression start, or leave none there to see it skipped. Change `JIRA_BASE_URL` and `JIRA_JQL` at the top of the workflow to point it at another project.

Each run produces:
- `newman-report` artifact: raw JSON report
- `newman-html-report` artifact: HTML report ([htmlextra](https://github.com/DannyDainton/newman-reporter-htmlextra))
- On `main`, the HTML report is published to GitHub Pages by a separate `deploy-pages` job, **even when assertions fail**, but only if `newman` actually ran (not when the Jira gate skipped it or failed):
  https://victoriyabuhmiller.github.io/ai-api-testing/

Pages must use *Settings → Pages → Source: GitHub Actions*.

## Layout

| Path | Purpose |
|---|---|
| `collections/` | Postman collection |
| `.github/scripts/` | CI helper scripts (`jira-gate.sh`) |
| `results/` | Raw run output (git-ignored) |
| `reports/` | Generated reports (git-ignored) |
