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

The workflow `.github/workflows/newman.yml` ("API regression (Newman)") runs on every push to `main` that changes `collections/**` or the workflow, and manually via **Actions → API regression (Newman) → Run workflow**.

Each run produces:
- `newman-report` artifact: raw JSON report
- `newman-html-report` artifact: HTML report ([htmlextra](https://github.com/DannyDainton/newman-reporter-htmlextra))
- On `main`, the HTML report is published to GitHub Pages by a separate `deploy-pages` job, **even when assertions fail**:
  https://victoriyabuhmiller.github.io/ai-api-testing/

Pages must use *Settings → Pages → Source: GitHub Actions*.

## Layout

| Path | Purpose |
|---|---|
| `collections/` | Postman collection |
| `results/` | Raw run output (git-ignored) |
| `reports/` | Generated reports (git-ignored) |
