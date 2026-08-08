# hello-server

A minimal Python (Flask) web server, packaged with Docker.

## What's inside

- `app.py` — the server, listens on port `8000`
- `requirements.txt` — dependencies (Flask)
- `Dockerfile` — container build
- routes:
  - `/` — greeting
  - `/health` — status check (JSON)

## Run with Docker

```bash
# 1. Build the image
docker build -t hello-server .

# 2. Run the container
docker run -p 8000:8000 hello-server
```

Open in the browser: **http://localhost:8000**

Health check:

```bash
curl http://localhost:8000/health
```

## Run without Docker

```bash
pip install -r requirements.txt
python app.py
```

## Change the port

```bash
# locally
PORT=8080 python app.py

# in Docker (external port 9000 -> internal 8000)
docker run -p 9000:8000 hello-server
```

## Stop the container

```bash
docker ps            # find the CONTAINER ID
docker stop <id>     # stop it
```
