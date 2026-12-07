# BookDNA frontend image, built in two stages.

# ── Stage 1: build the static site with Node ──────────────────────────────
FROM node:20-alpine AS build
WORKDIR /app

# Install exact dependency versions from package-lock.json (cached layer).
COPY package.json package-lock.json ./
RUN npm ci

COPY . .

# Vite bakes VITE_* variables into the JavaScript at build time, so they are
# build arguments, not runtime settings. /api makes the browser call its own
# origin; nginx (stage 2) forwards it to the backend.
ARG VITE_API_BASE_URL=/api
# PostHog's public, write-only project token. Empty = analytics off.
ARG VITE_POSTHOG_PROJECT_TOKEN=
ENV VITE_API_BASE_URL=$VITE_API_BASE_URL \
    VITE_POSTHOG_PROJECT_TOKEN=$VITE_POSTHOG_PROJECT_TOKEN
RUN npm run build

# ── Stage 2: serve the built files with nginx ─────────────────────────────
# Only dist/ is copied over: no Node, no node_modules, no source in the final image.
FROM nginx:1.27-alpine
# The image's entrypoint fills in templates from env vars at startup.
COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html
# BACKEND_URL: where /api goes. "bookdna-backend" is the Kubernetes Service name;
# the Helm chart can override it. NGINX_ENTRYPOINT_LOCAL_RESOLVERS tells the
# entrypoint to put the container's DNS server in $NGINX_LOCAL_RESOLVERS.
ENV BACKEND_URL=http://bookdna-backend:8000 \
    NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1
EXPOSE 80
