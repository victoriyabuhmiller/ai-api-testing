#!/usr/bin/env bash
# Jira gate: decide whether the Newman regression should run.
#
# Fails (non-zero exit) when:
#   - JIRA_EMAIL / JIRA_API_TOKEN are missing
#   - /rest/api/3/myself does not confirm a real, authenticated login
#     (Jira may answer anonymously: 200 and 0 issues)
#   - the search request fails or returns something that is not a search result
#
# Outputs (GITHUB_OUTPUT): has_tickets=true|false, count=<n>
# Writes the matching tickets, with links, to GITHUB_STEP_SUMMARY.
set -euo pipefail

: "${JIRA_BASE_URL:?JIRA_BASE_URL is required}"
: "${JIRA_JQL:?JIRA_JQL is required}"
GITHUB_OUTPUT="${GITHUB_OUTPUT:-/dev/null}"
GITHUB_STEP_SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
JIRA_BASE_URL="${JIRA_BASE_URL%/}"

fail() {
  echo "::error title=Jira gate::$1"
  {
    echo "### Jira gate: FAILED"
    echo
    echo "$1"
  } >>"$GITHUB_STEP_SUMMARY"
  exit 1
}

# 1. Secrets must be present. A scheduled run without them must fail, not skip.
if [[ -z "${JIRA_EMAIL:-}" || -z "${JIRA_API_TOKEN:-}" ]]; then
  fail "Secrets JIRA_EMAIL and/or JIRA_API_TOKEN are not set. Add them in Settings -> Secrets and variables -> Actions."
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 2. Verify a real login before searching.
code="$(curl -sS -o "$tmp/myself.json" -w '%{http_code}' \
  --max-time 30 \
  --user "$JIRA_EMAIL:$JIRA_API_TOKEN" \
  -H 'Accept: application/json' \
  "$JIRA_BASE_URL/rest/api/3/myself")" || fail "Could not reach $JIRA_BASE_URL/rest/api/3/myself (network error)."

if [[ "$code" != "200" ]]; then
  fail "Authentication check failed: GET /rest/api/3/myself returned HTTP $code. Check JIRA_EMAIL and JIRA_API_TOKEN (use a classic API token, and the email of the account that created it)."
fi

account_id="$(jq -r 'if type == "object" then (.accountId // empty) else empty end' "$tmp/myself.json" 2>/dev/null || true)"
account_type="$(jq -r 'if type == "object" then (.accountType // empty) else empty end' "$tmp/myself.json" 2>/dev/null || true)"
if [[ -z "$account_id" || "$account_type" != "atlassian" ]]; then
  fail "GET /rest/api/3/myself returned HTTP 200 but not an authenticated Atlassian user (anonymous or unexpected response). Refusing to trust a search result."
fi
echo "Authenticated to Jira (accountId ${account_id:0:6}...)."

# 3. Search (paginated via nextPageToken).
: >"$tmp/issues.jsonl"
token=""
for _ in $(seq 1 20); do
  jq -n --arg jql "$JIRA_JQL" --arg token "$token" '
    {jql: $jql, maxResults: 100, fields: ["summary", "status"]}
    + (if $token == "" then {} else {nextPageToken: $token} end)' >"$tmp/req.json"

  code="$(curl -sS -o "$tmp/search.json" -w '%{http_code}' \
    --max-time 30 \
    --user "$JIRA_EMAIL:$JIRA_API_TOKEN" \
    -H 'Accept: application/json' -H 'Content-Type: application/json' \
    --data @"$tmp/req.json" \
    "$JIRA_BASE_URL/rest/api/3/search/jql")" || fail "Could not reach $JIRA_BASE_URL/rest/api/3/search/jql (network error)."

  if [[ "$code" != "200" ]]; then
    msg="$(jq -r '(.errorMessages // []) | join("; ")' "$tmp/search.json" 2>/dev/null || true)"
    fail "Search failed: POST /rest/api/3/search/jql returned HTTP $code. ${msg}"
  fi
  if ! jq -e 'type == "object" and (.issues | type == "array")' "$tmp/search.json" >/dev/null 2>&1; then
    fail "Search response is not a valid search result (missing 'issues' array)."
  fi

  jq -c '.issues[]' "$tmp/search.json" >>"$tmp/issues.jsonl"
  token="$(jq -r '.nextPageToken // empty' "$tmp/search.json")"
  [[ -z "$token" ]] && break
done

count="$(wc -l <"$tmp/issues.jsonl" | tr -d ' ')"

# 4. Report.
{
  echo "### Jira gate"
  echo
  echo "JQL: \`$JIRA_JQL\`"
  echo
  if [[ "$count" -gt 0 ]]; then
    echo "Found **$count** ticket(s). Running the regression."
    echo
    jq -r --arg base "$JIRA_BASE_URL" '
      "- [\(.key)](\($base)/browse/\(.key)) — \(.fields.summary | gsub("[\\r\\n]+"; " ") | gsub("(?<c>[\\[\\]`*_<>|])"; "\\\(.c)")) (\(.fields.status.name))"' \
      "$tmp/issues.jsonl"
  else
    echo "No matching tickets. The regression is **skipped**."
  fi
} >>"$GITHUB_STEP_SUMMARY"

{
  if [[ "$count" -gt 0 ]]; then echo "has_tickets=true"; else echo "has_tickets=false"; fi
  echo "count=$count"
} >>"$GITHUB_OUTPUT"

echo "Jira gate: $count matching ticket(s)."
