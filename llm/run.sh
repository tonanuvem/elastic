#!/bin/bash
# ============================================================
# run.sh — sobe o lab Elastic 9.x (Agent Builder + APM via OpenTelemetry)
#
# Recomendado: VM com >= 16 GB de RAM (ex.: AWS r5.large).
# ============================================================
# Diretorio deste script (absoluto) — robusto mesmo se o cwd mudar/sumir.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "============================================================"
echo "  ELASTIC 9.x — Agent Builder (Ollama) + APM OpenTelemetry"
echo "============================================================"
echo ""
echo "Subindo containers (build do app + pull das imagens)..."
docker compose up -d --build

echo ""
echo "Configurando (senha, modelo, inference endpoint, dados demo)..."
bash "$SCRIPT_DIR/setup-agent-builder.sh"

echo ""
echo "Gerando trafego no app para popular o APM (OTel/OTLP)..."
for i in 1 2 3 4 5; do
  curl -s -o /dev/null http://localhost:3001/           || true
  curl -s -o /dev/null http://localhost:3001/bar        || true  # gera spans custom
  curl -s -o /dev/null http://localhost:3001/healthcheck || true
  curl -s -o /dev/null http://localhost:3001/erro       || true  # gera erro/exception
  sleep 1
done

IP=$(curl -s --max-time 10 checkip.amazonaws.com || echo "SEU_IP")
echo ""
echo "============================================================"
echo "  ACESSO"
echo "============================================================"
echo "Kibana:   http://${IP}:5601    (elastic / changeme)"
echo "App FIAP: http://${IP}:3001"
echo ""
echo "APM/OTel: Kibana -> Observability -> APM -> servico"
echo "          'aplicacao_fiap_nodejs_v3' (traces, /bar com spans custom, /erro)"
echo "Agent Builder: Kibana -> busca 'Agent Builder'"
echo "============================================================"
