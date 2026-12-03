FROM node:22-alpine

WORKDIR /usr/src/app
COPY package.json ./
RUN npm install --silent
COPY . .
COPY ./shift/* ./shift/

EXPOSE 3000
# A instrumentacao OpenTelemetry (EDOT) e injetada via --require no npm start
# (veja package.json). Configuracao por variaveis OTEL_* no docker-compose.
CMD [ "npm", "start" ]
