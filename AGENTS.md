# Working on Kanto Rush

Start with the [development guide](docs/development.md#set-up-a-development-profile) and the two local inputs in [ROMs/](ROMs/README.md). Run the OS-specific Setup script with `--identity kanto-rush-dev` to keep development runs in their own LÖVE profile. Setup prepares dependencies and verifies the staged game before installation.

- Use the [player guide](docs/guide/README.md) to identify the shipped rule and the player-facing names for it. When a gameplay change alters a documented rule, update its guide entry. The [change examples](docs/guide/requesting-changes.md) connect player scenarios to source and tests.
- Edit field gameplay in `runtime/mod/`, simulation in `runtime/kernel/`, and move definitions in `combat/rules/`. Rerun setup to install source changes. Edits to an installed profile are temporary.
- Keep ROMs, extracted images, audio, caches and saves local. Runtime build inputs are the two ROMs, the pinned engine revision, and the files in this checkout. Derive new assets during setup.
- The historical field engine and Ability Capsule patches have expected Git tree hashes in [the engine checkout](installer/engine.py). Keep direct-start changes in `runtime/engine/story-start.patch`. The story entry point uses the two native extractors and bypasses the upstream launcher.
- For combat-data changes, [build a separate library](docs/development.md#build-the-combat-library) and compare generated records and pixels with `combat/compare.py`. To repeat the [runtime checks](docs/development.md#verify-a-change) against installed files, use the checkout’s virtual environment to run `play.py verify` (put `--identity` before the action). The verification command creates and removes its own save profile.

When adding a generated asset, register its source dependencies and output owner in [the generator definitions](installer/generators.py) and its downstream consumers in [the incremental build](installer/assets.py). The legacy asset fingerprints describe already-published installations and stay fixed when a generator changes.

## Preview the player guide

Edit the Markdown in [docs/guide/](docs/guide/README.md). For a new page, add its topic to the navigation in [the site builder](docs/site/build.py). The [Pages workflow](.github/workflows/player-guide.yml) builds on guide changes and deploys from main. It publishes the contents of `build/guide-site/`.

To preview, use a separate Python virtual environment and run the following from the repository root. The first build downloads the pinned Mermaid renderer into `build/guide-tools/`. Set `GUIDE_CHROMIUM` to the executable path of an installed Chromium browser to use it in place of the Playwright browser download.

```sh
python -m pip install -r docs/site/requirements.txt
python -m playwright install --only-shell chromium
python docs/site/build.py
python -m http.server 8000 --bind 127.0.0.1 --directory build/guide-site
```

Open [the local preview](http://127.0.0.1:8000/). The builder checks guide links and anchors and renders the Mermaid diagrams to static SVGs. Repository source links in a deployed guide point at the commit that built it.
