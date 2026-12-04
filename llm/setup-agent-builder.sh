#!/bin/bash
# ============================================================
# setup-agent-builder.sh
#
# Configura o lab 9.x apos o "docker compose up -d":
#   1. Aguarda Elasticsearch (com auth)
#   2. Define a senha do usuario kibana_system
#   3. Aguarda Kibana
#   4. Baixa o modelo no Ollama (default qwen2.5:7b)
#   5. Cria o inference endpoint chat_completion apontando para o Ollama
#   6. Carrega um indice de dados demo (vendas) para o agente consultar
#   7. Mostra como testar o Agent Builder
#
# Variaveis opcionais:
#   ES_USER/ES_PASS (default elastic/changeme)
#   MODEL           (default qwen2.5:7b  -- use qwen2.5:3b em maquinas pequenas,
#                    mas 3b NAO faz tool-calling de forma confiavel)
# ============================================================
set -e

ES_URL="http://localhost:9200"
KB_URL="http://localhost:5601"
ES_USER="${ES_USER:-elastic}"
ES_PASS="${ES_PASS:-changeme}"
MODEL="${MODEL:-qwen2.5:7b}"
INFER_ID="ollama-llm"
AUTH="-u ${ES_USER}:${ES_PASS}"

echo "============================================================"
echo "  Setup Agent Builder (modelo: $MODEL)"
echo "============================================================"

echo "==> Aguardando Elasticsearch..."
for i in $(seq 1 60); do
  curl -s $AUTH "$ES_URL/_cluster/health" >/dev/null 2>&1 && { echo "    OK"; break; }
  sleep 3
  [ "$i" = 60 ] && { echo "ERRO: ES nao respondeu"; exit 1; }
done

echo "==> Definindo senha do kibana_system..."
# O Kibana reconecta sozinho assim que a senha e definida (NAO precisa restart;
# reiniciar so adicionava um boot lento que estourava a espera).
curl -s $AUTH -X POST "$ES_URL/_security/user/kibana_system/_password" \
  -H "Content-Type: application/json" -d '{"password":"changeme"}' >/dev/null

echo "==> Aguardando Kibana (boot inicial pode levar alguns minutos)..."
KB_OK=0
for i in $(seq 1 90); do
  code=$(curl -s -o /dev/null -w "%{http_code}" $AUTH "$KB_URL/api/status" 2>/dev/null)
  [ "$code" = "200" ] && { echo "    OK"; KB_OK=1; break; }
  sleep 4
done
if [ "$KB_OK" != "1" ]; then
  echo "AVISO: Kibana ainda nao respondeu 200 (segue mesmo assim; verifique 'docker logs kib9')."
fi

echo "==> Baixando modelo no Ollama: $MODEL (pode demorar)..."
for i in $(seq 1 40); do docker exec ollama ollama --version >/dev/null 2>&1 && break; sleep 5; done
docker exec ollama ollama pull "$MODEL" 2>&1 | grep -iE "success|error" | tail -1

echo "==> Criando inference endpoint '$INFER_ID' (openai -> Ollama)..."
curl -s $AUTH -X DELETE "$ES_URL/_inference/chat_completion/$INFER_ID?force=true" >/dev/null 2>&1 || true
curl -s $AUTH -X PUT "$ES_URL/_inference/chat_completion/$INFER_ID" \
  -H "Content-Type: application/json" -d "{
    \"service\":\"openai\",
    \"service_settings\":{\"api_key\":\"ollama\",\"model_id\":\"$MODEL\",\"url\":\"http://ollama:11434/v1/chat/completions\"}
  }" --max-time 300 | python3 -c 'import json,sys
try:
    d=json.load(sys.stdin); print("    inference_id:",d.get("inference_id"),"| erro:",d.get("error"))
except Exception: print("    (resposta inesperada)")' 2>/dev/null || true

echo "==> Aquecendo o modelo (carrega na RAM; 1a chamada e a mais lenta)..."
curl -s "http://localhost:11434/v1/chat/completions" -H "Content-Type: application/json" \
  -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"ok\"}],\"max_tokens\":5,\"keep_alive\":\"30m\"}" \
  --max-time 300 >/dev/null 2>&1 && echo "    modelo quente" || echo "    (warmup falhou; o modelo carrega na 1a chamada)"

echo "==> Carregando indice demo 'vendas'..."
curl -s $AUTH -X DELETE "$ES_URL/vendas" >/dev/null 2>&1 || true
curl -s $AUTH -X POST "$ES_URL/vendas/_bulk" -H "Content-Type: application/x-ndjson" --data-binary '{"index":{}}
{"produto":"notebook","valor":4500,"regiao":"sul"}
{"index":{}}
{"produto":"mouse","valor":80,"regiao":"sudeste"}
{"index":{}}
{"produto":"teclado","valor":200,"regiao":"sul"}
{"index":{}}
{"produto":"monitor","valor":1200,"regiao":"norte"}
{"index":{}}
{"produto":"notebook","valor":5000,"regiao":"sudeste"}
' >/dev/null
curl -s $AUTH -X POST "$ES_URL/vendas/_refresh" >/dev/null
echo "    docs em 'vendas': $(curl -s $AUTH "$ES_URL/vendas/_count" | python3 -c 'import json,sys;print(json.load(sys.stdin)["count"])' 2>/dev/null)"

echo ""
echo "============================================================"
echo "  PRONTO"
echo "============================================================"
echo "Kibana:        $KB_URL   (login: elastic / changeme)"
echo "Agent Builder: Kibana -> busca 'Agent Builder' / Chat"
echo "Inference:     $INFER_ID  (modelo $MODEL)"
echo ""
echo "Teste do agente via API (tool-calling sobre 'vendas'):"
echo "  curl -s -u elastic:changeme -H 'kbn-xsrf: true' -X POST \\"
echo "    '$KB_URL/api/agent_builder/converse' -H 'Content-Type: application/json' \\"
echo "    -d '{\"agent_id\":\"elastic-ai-agent\",\"input\":\"Qual o valor total de vendas no indice vendas?\",\"inference_id\":\"$INFER_ID\"}'"
