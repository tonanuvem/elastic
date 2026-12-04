# Lab Elastic 9.x — Agent Builder + APM via OpenTelemetry (EDOT)

Lab baseado na **última versão do Elastic (9.5.6)** com:

- **Agent Builder** (agentes de IA + tools) usando um **LLM local** via **Ollama**
  (sem custo de API, formato OpenAI limpo — evita o problema de `reasoning` que
  quebra o parser do ES com modelos free de terceiros).
- **APM** recebendo telemetria do app Node.js da FIAP, agora instrumentado com
  **OpenTelemetry (EDOT — Elastic Distribution of OpenTelemetry)** via **OTLP**,
  no lugar do antigo agente `elastic-apm-node`.

## Requisitos

- **VM com ≥ 16 GB de RAM** (ex.: AWS **r5.large**). Em 8 GB o modelo `qwen2.5:7b`
  (necessário para tool-calling) não cabe junto do ES+Kibana e o Elasticsearch
  começa a dar timeout.
- Docker + Docker Compose.

## Como rodar

```bash
cd llm
bash run.sh
```

O `run.sh`:
1. sobe ES, Kibana, Ollama, APM Server e o app (`docker compose up -d --build`);
2. roda `setup-agent-builder.sh` (senha do `kibana_system`, pull do modelo,
   criação do inference endpoint `ollama-llm`, índice demo `vendas`);
3. gera tráfego no app para popular o APM.

Acessos (login `elastic` / `changeme`):
- Kibana: `http://<IP>:5601`
- App FIAP: `http://<IP>:3001`

## Testar o Agent Builder

Via UI: Kibana → busca "Agent Builder" → Chat.

Via API (tool-calling sobre o índice `vendas`):

```bash
curl -s -u elastic:changeme -H 'kbn-xsrf: true' -X POST \
  'http://localhost:5601/api/agent_builder/converse' -H 'Content-Type: application/json' \
  -d '{"agent_id":"elastic-ai-agent","input":"Qual o valor total de vendas no indice vendas?","inference_id":"ollama-llm"}'
```

> Em CPU o 7b é lento (pode levar minutos por resposta). O modelo é configurável:
> `MODEL=qwen2.5:3b bash setup-agent-builder.sh` — mas o **3b não faz tool-calling**
> de forma confiável (bom só para chat simples).

## Testar o APM (OpenTelemetry)

O app `app-client-nodejs-apm` foi **migrado de `elastic-apm-node` para OpenTelemetry**:

- `package.json`: usa `@elastic/opentelemetry-node` (EDOT) + `@opentelemetry/api`.
- `start`: `node --require @elastic/opentelemetry-node server.js` (instrumentação
  carregada antes do app).
- `server.js`: spans customizados via `@opentelemetry/api`
  (`app.bar.Cerveja_acabou`, `app.extra.pegar_no_Vizinho`).
- Exporta OTLP para o APM Server via `OTEL_EXPORTER_OTLP_ENDPOINT=http://apm9:8200`.

Gere tráfego e veja no Kibana → **Observability → APM** o serviço
`aplicacao-fiap-nodejs-v2`:

```bash
curl http://localhost:3001/        # request raiz
curl http://localhost:3001/bar     # spans customizados aninhados
curl http://localhost:3001/erro    # captura de erro/exception
```

## Achados da validação (contexto)

- ES/Kibana 9.5.6 + Agent Builder rodam bem; o Agent Builder **exige segurança
  ligada** (usa `/_security/_authenticate`) e a **chave de Encrypted Saved Objects**
  (`XPACK_ENCRYPTEDSAVEDOBJECTS_ENCRYPTIONKEY`, formato maiúsculo).
- LLM: modelos `:free` do OpenRouter ou **ficam 429 (Gemma)** ou **emitem `reasoning`**
  que o parser do ES 9.5.6 rejeita; Bedrock é bloqueado no AWS Academy; modelos pagos
  exigem crédito. Por isso o lab usa **Ollama local**.
- Tool-calling precisa de modelo forte: **`qwen2.5:3b` não chama tools**; **`qwen2.5:7b`/`14b`
  cabem em 16 GB**.
- **Veredito do 2 vCPU (AWS Academy):** o teto do Learner Lab é `.large` (2 vCPU). Medido na
  r5.large: prefill de **~600 tokens leva ~87s** no 7B (~7 tok/s). Com isso, o **Agent Builder
  (tool-calling)** estoura o timeout do `agentBuilder.task-handler` em praticamente toda chamada,
  independente do modelo (3b/7b/14b) ou de agente enxuto. **Chat simples funciona** (ex.: "2+2=4"),
  mas o **fluxo agêntico (tools) não é viável localmente em 2 vCPU**.
  - Por quê: a velocidade de prefill ∝ parâmetros ativos e número de vCPU; o Academy limita a
    2 vCPU por VM. Distribuir em vários nós (llama.cpp RPC / distributed-llama, como no
    `k8s-exemplos/llm`) **não reduz a latência de uma única chamada** (o próprio repo mediu:
    distribuir modelo que cabe é neutro/−29%).
  - Alavancas locais (marginais): modelo **MoE de poucos parâmetros ativos** (`gpt-oss-20b`,
    ~3,6B ativos → prefill ~2× mais rápido) + **agente com poucas tools** + aumentar o timeout.
  - Caminho confiável para tool-calling: **LLM hospedado rápido** (ex.: OpenRouter pago
    `openai/gpt-4o-mini`, ou Gemini Flash) — basta apontar o `url`/`api_key` do inference endpoint.

### APM / OpenTelemetry — estado
- Migração para EDOT concluída; **métricas do app confirmadas no Elastic APM** (pipeline
  app→APM Server→ES via OTLP validado). Traces: em ajuste fino de ingestão.
