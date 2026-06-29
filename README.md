# NMTSat FSW

## Docker Dev Container

Interactive shell with all build tools:

```bash
docker compose run --rm dev
```

## GDS Container

Launches the F Prime Ground Data System UI at `http://localhost:5001`:

```bash
docker compose up gds
```

> Build the flight software first so the dictionary exists at `fprime-tutorial-hello-world/build-artifacts/`.
