# Stack: Docker (dev runtime)

Docker Desktop runs every service a project needs. Nothing but Node and Git is installed on the host.

- One `compose.yaml` at the repo root. `docker compose up -d` must bring up the whole dev stack.
- One service per container. Each service has a `healthcheck`.
- Pin image tags (`php:8.3-fpm`, not `php:latest`). Never use `latest`.
- App code is bind-mounted in dev and copied in the image build. Databases use named volumes.
- Containers run as a non-root user. No `privileged: true`, no mounting the Docker socket.
- Publish ports on `127.0.0.1` only (`"127.0.0.1:8080:80"`), never on all interfaces.
- Config comes from `.env`, which is git-ignored. Commit `.env.example` with fake values.
- A container reaches LM Studio at `http://host.docker.internal:1234/v1`, not `localhost`.
- Run tests inside the container: `docker compose exec <service> <test command>`.
- Do not add a service, a published port or a volume unless the task lists it.
- Do not run `docker system prune`, `docker volume rm` or `docker compose down -v`. Ask in HANDOFF.md instead.
