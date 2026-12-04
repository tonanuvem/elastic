#!/bin/bash
# ============================================================
# criar-infra.sh — cria SOMENTE a VM necessaria para o lab e sobe a solucao.
#
# Rode na AWS CloudShell do AWS Academy (onde ha credenciais e o labsuser.pem).
#
# Cria 1 VM r5.large (16 GB) via Terraform do repo config/genai (quantidade=1),
# aplica os ajustes (Ansible: instala Docker etc.), e entao clona o repo elastic
# na branch llm e roda o lab (run.sh) dentro da VM.
# ============================================================
set -e

PEM="${PEM:-$HOME/environment/labsuser.pem}"

# 1) Garante o repo config (onde vive o Terraform do genai)
if [ -d "$HOME/environment/config/genai" ]; then
  CFG="$HOME/environment/config"
elif [ -d "./config/genai" ]; then
  CFG="$(cd ./config && pwd)"
else
  echo "==> Clonando repo config..."
  git clone https://github.com/tonanuvem/config "$HOME/environment/config"
  CFG="$HOME/environment/config"
fi

# 2) Cria 1 VM r5.large (so a que o teste precisa)
cd "$CFG/genai"
echo "==> Terraform: criando 1 VM r5.large..."
terraform init
terraform apply -var="quantidade=1" -var="tamanho_disco_modelos=40" -auto-approve
sh ajustar.sh   # Ansible: instala Docker e base na VM

# 3) Descobre o IP (output pode vir como lista aninhada)
IP=$(terraform output -json ip_externo | python3 -c '
import json,sys
def flat(x):
    if isinstance(x,str): yield x
    elif isinstance(x,list):
        for i in x:
            yield from flat(i)
print(next(flat(json.load(sys.stdin))))')
echo "==> VM criada. IP = $IP"

# 4) Sobe a solucao dentro da VM (branch llm)
echo "==> Clonando elastic (branch llm) e rodando o lab na VM..."
ssh -o StrictHostKeyChecking=no -i "$PEM" ec2-user@"$IP" '
  command -v docker >/dev/null 2>&1 || { sudo dnf install -y docker && sudo systemctl enable --now docker && sudo usermod -aG docker ec2-user; }
  rm -rf ~/elastic && git clone https://github.com/tonanuvem/elastic.git ~/elastic
  cd ~/elastic && git checkout llm && cd llm && bash run.sh
'

echo ""
echo "============================================================"
echo "  Lab no ar em: http://$IP:5601 (Kibana)  |  http://$IP:3001 (app)"
echo "============================================================"
