# syntax=docker/dockerfile:1.10
# sewa-mobil-01 (Next 15 standalone, pnpm 10) — satu image per tenant.
# NEXT_PUBLIC_SITE_URL & NEXT_PUBLIC_ASSET_BASE_URL diinline saat build, jadi
# folkadrive dan folkarent masing-masing di-build dengan build args sendiri
# (di VPS lama folkadrive keliru menjalankan build folkarent).
# Prerender saat build (mis. /_not-found) menjalankan query tenant, jadi build
# butuh DB sungguhan: DATABASE_URL diberikan sebagai build secret Dokploy
# (tidak tertanam di image) dan menunjuk proxy DB khusus build di docker0
# (172.17.0.1:15436, container folkadrive-db-build-proxy).
FROM node:22-bookworm-slim AS build
RUN corepack enable && corepack prepare pnpm@10.14.0 --activate
WORKDIR /app
COPY package.json pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY . .
ARG NEXT_PUBLIC_SITE_URL
ARG NEXT_PUBLIC_ASSET_BASE_URL=""
# TENANT_SLUG ikut dibaca saat prerender (query tenant), bukan hanya runtime.
ARG TENANT_SLUG
ENV NEXT_TELEMETRY_DISABLED=1 TZ=Asia/Jakarta \
    NEXT_PUBLIC_SITE_URL=${NEXT_PUBLIC_SITE_URL} NEXT_PUBLIC_ASSET_BASE_URL=${NEXT_PUBLIC_ASSET_BASE_URL} TENANT_SLUG=${TENANT_SLUG}
RUN --mount=type=secret,id=DATABASE_URL,env=DATABASE_URL \
    test -n "$NEXT_PUBLIC_SITE_URL" && test -n "$TENANT_SLUG" && test -n "$DATABASE_URL" \
 && pnpm build \
 && mkdir -p .next/standalone/.next \
 && cp -r .next/static .next/standalone/.next/static \
 && cp -r public .next/standalone/public

FROM node:22-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends tini && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build --chown=node:node /app/.next/standalone /app
# HOSTNAME wajib: Docker mengisinya dengan ID container.
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0 TZ=Asia/Jakarta \
    NODE_OPTIONS=--max-old-space-size=256
USER node
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:3000/').then(r=>process.exit(r.status<500?0:1)).catch(()=>process.exit(1))"
ENTRYPOINT ["tini", "--"]
CMD ["node", "server.js"]
