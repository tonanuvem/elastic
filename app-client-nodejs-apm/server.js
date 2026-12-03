'use strict'

// ============================================================
// Aplicacao FIAP Node.js instrumentada com OpenTelemetry (EDOT)
//
// A instrumentacao e carregada ANTES deste arquivo, via:
//   node --require @elastic/opentelemetry-node server.js
// (veja package.json -> scripts.start e o Dockerfile)
//
// Configuracao por variaveis de ambiente OTEL_* (definidas no
// docker-compose), por exemplo:
//   OTEL_SERVICE_NAME=aplicacao-fiap-nodejs-v2
//   OTEL_EXPORTER_OTLP_ENDPOINT=http://apm-server:8200
//   OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
//
// Antes este app usava o agente classico 'elastic-apm-node'.
// Agora usa o padrao OpenTelemetry (EDOT) exportando via OTLP.
// ============================================================

// API do OpenTelemetry para criar spans customizados
const { trace } = require('@opentelemetry/api')
const tracer = trace.getTracer('app-fiap', '2.0.0')

var express = require('express');
var app = express();
var fs = require('fs');
var path = require('path');

app.use("/fiap/shift", express.static(path.resolve(__dirname, 'shift')));

app.get("/", function(req, res) {
  fs.readFile('index.html', function(err, data) {
    res.writeHead(200, {'Content-Type': 'text/html'});
    res.write(data);
    res.end();
  });
});

app.get("/healthcheck", function(req, res) {
    res.send("OK: " + path.resolve(__dirname, 'shift'));
    app.use("/shift", express.static(path.resolve(__dirname, 'shift')));
});

app.get("/fiap", function(req, res) {
  fs.readFile('fiap.htm', function(err, data) {
    res.writeHead(200, {'Content-Type': 'text/html'});
    res.write(data);
    res.end();
  });
});

app.get("/bar", function(req, res) {
  bar_route()
  fs.readFile('bar.html', function(err, data) {
    res.writeHead(200, {'Content-Type': 'text/html'});
    res.write(data);
    res.end();
  });
});

// Spans customizados via OpenTelemetry (equivalente ao antigo apm.startSpan).
// startActiveSpan deixa o span "extra" aninhado dentro do span "bar".
function bar_route () {
  tracer.startActiveSpan('app.bar.Cerveja_acabou', function (span) {
    extra_route()
    span.end()
  })
}

function extra_route () {
  tracer.startActiveSpan('app.extra.pegar_no_Vizinho', function (span) {
    span.end()
  })
}

app.get("/erro", function(req, res, next) {
    next(new Error("Um Erro aconteceu"));
});

app.use(function (err, req, res, next) {
  console.error(err.stack)
  res.status(500).send('EITAAAA.... DEU RUIM!')
});

var server = app.listen('3000', '0.0.0.0', function () {
    console.log("Listening on %s...", server.address().port);
});
