# Global Solution - Lunar Mission Control

## Contexto

Você recebeu de um time de desenvolvimento uma aplicação Node.js pronta para o projeto **Lunar Mission Control**.

A aplicação simula um painel de monitoramento de uma base lunar, exibindo:

- Energia disponível;
- Oxigênio;
- Temperatura externa;
- Comunicação com a Terra;
- Estoque de água;
- Status dos robôs.

A stack atual está funcionando para ambiente local/desenvolvimento, mas **não está preparada para produção**.

Sua missão é melhorar a parte da infra/arquitetura Docker, para que a aplicação possa ser executada de forma mais adequada em uma instância EC2.

## Arquitetura entregue pelo desenvolvedor

A aplicação possui os seguintes serviços:

- **Node.js**: aplicação web/API;
- **MySQL**: banco de dados da telemetria;
- **Redis**: cache da API;
- **Nginx**: webserver/reverse proxy;
- **Volume de mídia**: imagens persistentes usadas no frontend.

---

## Melhorias implementadas para produção

### 1. Dockerfile — Multi-stage build + non-root + healthcheck

- **Multi-stage build**: estágio `deps` instala dependências, estágio `runner` copia apenas o necessário. Imagem final ~180 MB (vs ~1 GB com `node:latest`).
- **Versão fixada**: `node:22-alpine` — LTS com imagem Alpine enxuta.
- **Usuário não-root**: `USER node` — container não roda como root.
- **HEALTHCHECK nativo**: sonda `/ready` a cada 15s para que o Docker saiba o estado real do container.
- **`.dockerignore`**: exclui `node_modules`, `.git`, `.env` e `*.md` do contexto de build.

### 2. docker-compose.yml — Produção

- **Imagens com versão fixada**: `mysql:8.4`, `redis:7.2-alpine`, `nginx:1.27-alpine`, `busybox:1.36`.
- **Segredos via `.env`**: nenhuma senha hardcoded no compose.
- **Portas internas**: MySQL (3306) e Redis (6379) **não ficam expostas ao host** — apenas o Nginx (80) é acessível externamente.
- **`restart: unless-stopped`** em todos os serviços de longa duração.
- **Healthchecks** declarados em todos os serviços (MySQL, Redis, App, Nginx).
- **`depends_on` com `condition: service_healthy`**: a app só sobe após MySQL e Redis estarem saudáveis; Nginx só sobe após a app estar pronta.
- **Volumes persistentes** para MySQL (`lunar_mysql_data`) e Redis (`lunar_redis_data`), além do volume de mídia.
- **Redes isoladas**:
  - `frontend` (bridge): Nginx ↔ App
  - `backend` (bridge + internal): App ↔ MySQL ↔ Redis — sem acesso externo.

### 3. Item Plus — Image Registry (Amazon ECR)

A imagem da aplicação é publicada no **Docker Hub** antes do deploy na EC2. O compose consome a imagem diretamente do registry, sem fazer build na EC2.

Repositório: [hub.docker.com/r/guy187/lunar-mission-control](https://hub.docker.com/r/guy187/lunar-mission-control)

---

## Como rodar (EC2)

### Pré-requisitos

- Docker e Docker Compose instalados
- AWS CLI configurada (`aws configure`)
- Permissões na IAM: `AmazonEC2ContainerRegistryFullAccess`

### 1. Clonar o repositório

```bash
git clone https://github.com/<seu-usuario>/education.git
cd education/gs/lab-gs1-docker-lunar-mission-control
```

### 2. Configurar variáveis de ambiente

```bash
cp .env.example .env
# Editar .env com suas senhas e dados da conta AWS
nano .env
```

### 3. Build e push da imagem para o ECR (rodar na sua máquina)

```bash
./ecr-push.sh
```

O script:
1. Autentica no ECR com `aws ecr get-login-password`
2. Cria o repositório no ECR (se não existir)
3. Faz `docker build --platform linux/amd64`
4. Faz tag e push para `<account>.dkr.ecr.<region>.amazonaws.com/lunar-mission-control:latest`

### 4. Subir a stack na EC2

```bash
# Autenticar a EC2 no ECR para poder puxar a imagem
aws ecr get-login-password --region $AWS_REGION \
  | docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

docker compose up -d
```

### 5. Verificar status

```bash
docker compose ps
docker stats --no-stream
```

### 6. Testar a aplicação

```bash
# Healthcheck geral
curl -s http://localhost/health | jq

# API de status
curl -s http://localhost/api/status | jq

# Interface web — acesse no navegador
# http://IP_PUBLICO_DA_EC2/
```

---

## Fluxo de rede

```
Internet
    │
    ▼
  Nginx :80  ──── rede: frontend ────▶  App :3000
                                             │
                                     rede: backend (internal)
                                             │
                              ┌──────────────┴──────────────┐
                              ▼                             ▼
                          MySQL :3306               Redis :6379
```

MySQL e Redis **não são acessíveis** fora do Docker — apenas a App pode alcançá-los.

---

## Endpoints úteis

```
GET  /              Interface web
GET  /api/status    Dados da missão
POST /api/simulate  Simula nova telemetria
GET  /health        Healthcheck geral
GET  /ready         Readiness da aplicação
GET  /nginx-health  Healthcheck do Nginx
```

---

## Entregáveis

> Evidências coletadas após `docker compose up -d` na EC2.

### `docker compose ps`

```
NAME          IMAGE                                 COMMAND                  SERVICE   CREATED          STATUS                    PORTS
lunar-app     guy187/lunar-mission-control:latest   "docker-entrypoint.s…"   app       35 seconds ago   Up 29 seconds (healthy)   3000/tcp
lunar-mysql   mysql:8.4                             "docker-entrypoint.s…"   mysql     37 seconds ago   Up 34 seconds (healthy)   3306/tcp, 33060/tcp
lunar-nginx   nginx:1.27-alpine                     "/docker-entrypoint.…"   nginx     35 seconds ago   Up 23 seconds (healthy)   0.0.0.0:80->80/tcp, [::]:80->80/tcp
lunar-redis   redis:7.2-alpine                      "docker-entrypoint.s…"   redis     39 minutes ago   Up 39 minutes (healthy)   6379/tcp
```

> Todos os containers com status **healthy** — MySQL, Redis, App e Nginx com healthchecks ativos.

### `docker stats --no-stream`

```
NAME          CPU %     MEM USAGE / LIMIT     MEM %     NET I/O           BLOCK I/O
lunar-nginx   0.00%     8.43MiB / 7.653GiB    0.11%     2.39kB / 1.71kB   0B / 4.1kB
lunar-app     0.00%     94.38MiB / 7.653GiB   1.20%     6.76kB / 8.31kB   0B / 0B
lunar-mysql   0.74%     438.4MiB / 7.653GiB   5.59%     7.02kB / 2.79kB   50.1MB / 16.7MB
lunar-redis   0.21%     8.914MiB / 7.653GiB   0.11%     284kB / 194kB     0B / 4.1kB
```

### `curl /health`

```json
{
    "status": "healthy",
    "mission": "Artemis FIAP Lunar Base",
    "environment": "production",
    "checks": {
        "app": "ok",
        "mysql": "ok",
        "redis": "ok"
    },
    "timestamp": "2026-05-28T23:21:33.935Z"
}
```

### Acesso pelo navegador

![Artemis FIAP Lunar Base - Interface web](app-browser.png)

### Docker Hub — imagem publicada

![Docker Hub - guy187/lunar-mission-control](dockerhub-registry.png)

---

## Docker System Prune (limpar ambiente)

```bash
docker system prune -a --volumes -f
```

## Observação importante

- A aplicação Node.js já está pronta. O foco da avaliação é a melhoria da solução Docker;
- Redis e MySQL rodam em container — sem uso de ElastiCache ou RDS;
- O único serviço AWS utilizado além da EC2 é o **ECR** (Elastic Container Registry).

## Uso de IA

Conforme mencionado, o uso de IA está liberado para execução desta GS.

## Boa Prova!!

![alt text](image.png)
