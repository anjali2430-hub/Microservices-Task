# Generic image for all four services (the repo ships no Dockerfiles).
# Build from inside a service folder, e.g.  docker build -f ../../docker/Dockerfile -t user-service:1.0.0 .
FROM node:18-alpine
ENV NODE_ENV=production
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev --no-audit --no-fund && npm cache clean --force
COPY app.js ./
USER node
CMD ["node", "app.js"]
