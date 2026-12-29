# site-watch-runner

A small scheduled website watcher. Once a day a GitHub Actions job fetches a
private project that holds the configuration and code, checks the configured
sites (for example `https://example.com`) for changes, and saves the results
back to that private project.

This repository contains only the generic runner: no site list, no page
content, no results. Job logs show totals only:

```
competitors=N pages=N changes=N errors=N
```

## Setup

Repository secrets:

| Secret | Value |
| --- | --- |
| `PRIVATE_REPO` | `owner/name` of the private project |
| `PRIVATE_REPO_SSH_KEY` | private half of a deploy key with write access to it |
| `NOTIFY_WEBHOOK_URL` | optional, receives a JSON `{"text": "..."}` summary |
| `NOTIFY_EMAIL_TO` | optional, email recipient |
| `SMTP_HOST` | optional, SMTP server |
| `SMTP_PORT` | optional, default 587 |
| `SMTP_USER` | optional, SMTP login |
| `SMTP_PASSWORD` | optional, SMTP password |
| `SMTP_FROM` | optional, From address |
| `SMTP_SSL` | optional, `1` for SMTPS |

The private project must provide `requirements.txt` and a
`competitor_monitor` Python module with a `crawl` command.

Runs daily at 05:17 UTC, or on demand from the Actions tab.
