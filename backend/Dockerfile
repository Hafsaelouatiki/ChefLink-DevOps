FROM node:22-alpine AS dependencies

WORKDIR /app

COPY package*.json ./

RUN npm ci --omit=dev

FROM node:22-alpine

WORKDIR /app

RUN apk upgrade --no-cache && \
    rm -rf /usr/local/lib/node_modules/npm /opt/yarn* && \
    rm -f /usr/local/bin/npm /usr/local/bin/npx \
          /usr/local/bin/yarn /usr/local/bin/yarnpkg

COPY --from=dependencies --chown=node:node /app/node_modules ./node_modules

COPY --chown=node:node package.json ./
COPY --chown=node:node server.js ./
COPY --chown=node:node routes ./routes
COPY --chown=node:node utils ./utils

RUN mkdir -p /app/data && chown node:node /app/data

ENV NODE_ENV=production
ENV DATA_DIR=/app/data

USER node

EXPOSE 5000

CMD ["node", "server.js"]
