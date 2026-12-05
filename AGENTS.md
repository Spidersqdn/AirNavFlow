# Instructions for AI coding agents

Read `CONTEXT.md` first: project goal, repo layout, data rules, automations and the owner's standing rules.
Reply to the owner in Thai, keep answers short, open small PRs, and bump `APP_CACHE` in `sw.js` whenever `index.html` changes.

## Google Apps Script

- Make NOTAM script changes in `gas/Code.js` and manifest changes in `gas/appsscript.json` through GitHub.
- Changes under `gas/` on `main` trigger `.github/workflows/apps-script-deploy.yml`. It runs `clasp push --force`, which replaces the source files in the Google Apps Script project with the files from `gas/`.
