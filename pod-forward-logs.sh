#!/bin/bash

# Script para seleccionar un pod, hacer port-forward y mostrar logs en vivo
# Uso: ./pod-forward-logs.sh [-n namespace] [-p pod_filter]

set -e

# Colores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Variables por defecto
NAMESPACE="default"
POD_FILTER=""
DEFAULT_PORT="4040"
PORT_FORWARD_PID=""
RAW_LOGS=false
LOGS_ONLY=false

# Mostrar ayuda
show_help() {
    echo "Uso: $0 [-n namespace] [-p pod_filter] [-r] [-l] [-h]"
    echo ""
    echo "Opciones:"
    echo "  -n    Namespace de Kubernetes (default: default)"
    echo "  -p    Filtro de busqueda para el nombre del pod"
    echo "  -r    Mostrar log completo (default: resumido con jq)"
    echo "  -l    Solo logs, sin port-forward"
    echo "  -h    Mostrar esta ayuda"
    echo ""
    echo "Ejemplos:"
    echo "  $0                           # Namespace default, todos los pods"
    echo "  $0 -n production             # Namespace production"
    echo "  $0 -n colegios -p autonomous # Namespace colegios, pods que contengan 'autonomous'"
    echo "  $0 -n colegios -p autonomous -r # Logs completos con pino-pretty"
    echo "  $0 -n colegios -p autonomous -l # Solo logs, sin port-forward"
    exit 0
}

# Parsear argumentos
while getopts "n:p:rlh" opt; do
    case $opt in
        n) NAMESPACE="$OPTARG" ;;
        p) POD_FILTER="$OPTARG" ;;
        r) RAW_LOGS=true ;;
        l) LOGS_ONLY=true ;;
        h) show_help ;;
        \?) echo -e "${RED}Opcion invalida: -$OPTARG${NC}" >&2; exit 1 ;;
    esac
done

# Función de limpieza al salir
cleanup() {
    echo -e "\n${YELLOW}Limpiando...${NC}"
    if [[ -n "$PORT_FORWARD_PID" ]] && kill -0 "$PORT_FORWARD_PID" 2>/dev/null; then
        kill "$PORT_FORWARD_PID" 2>/dev/null
        echo -e "${GREEN}Port-forward terminado${NC}"
    fi
    exit 0
}

trap cleanup SIGINT SIGTERM EXIT

# Verificar que kubectl esté instalado
if ! command -v kubectl &> /dev/null; then
    echo -e "${RED}Error: kubectl no está instalado${NC}"
    exit 1
fi

# Obtener lista de pods
if [[ -n "$POD_FILTER" ]]; then
    echo -e "${BLUE}Buscando pods con '${POD_FILTER}' en namespace '${NAMESPACE}'...${NC}"
    PODS=$(kubectl get pods -n "$NAMESPACE" --no-headers -o custom-columns=":metadata.name,:status.phase" 2>/dev/null | grep -i "$POD_FILTER" || true)
else
    echo -e "${BLUE}Obteniendo pods del namespace '${NAMESPACE}'...${NC}"
    PODS=$(kubectl get pods -n "$NAMESPACE" --no-headers -o custom-columns=":metadata.name,:status.phase" 2>/dev/null)
fi

if [[ -z "$PODS" ]]; then
    if [[ -n "$POD_FILTER" ]]; then
        echo -e "${RED}No se encontraron pods con '${POD_FILTER}' en el namespace '${NAMESPACE}'${NC}"
    else
        echo -e "${RED}No se encontraron pods en el namespace '${NAMESPACE}'${NC}"
    fi
    exit 1
fi

# Mostrar pods disponibles
echo -e "\n${GREEN}Pods disponibles:${NC}"
echo "----------------------------------------"
i=1
declare -a POD_ARRAY
while IFS= read -r line; do
    POD_NAME=$(echo "$line" | awk '{print $1}')
    POD_STATUS=$(echo "$line" | awk '{print $2}')
    POD_ARRAY+=("$POD_NAME")
    printf "${YELLOW}%3d)${NC} %-50s [%s]\n" "$i" "$POD_NAME" "$POD_STATUS"
    ((i++))
done <<< "$PODS"
echo "----------------------------------------"

# Seleccionar pod
while true; do
    read -p "Selecciona el número del pod (1-$((i-1))): " POD_INDEX
    if [[ "$POD_INDEX" =~ ^[0-9]+$ ]] && [[ "$POD_INDEX" -ge 1 ]] && [[ "$POD_INDEX" -lt "$i" ]]; then
        break
    fi
    echo -e "${RED}Selección inválida. Intenta de nuevo.${NC}"
done

SELECTED_POD="${POD_ARRAY[$((POD_INDEX-1))]}"
echo -e "\n${GREEN}Pod seleccionado:${NC} $SELECTED_POD"

# Port-forward (si no es solo logs)
if [ "$LOGS_ONLY" = false ]; then
    read -p "Puerto local para acceder [${DEFAULT_PORT}]: " PORT
    PORT="${PORT:-$DEFAULT_PORT}"

    if ! [[ "$PORT" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}Error: El puerto debe ser un número${NC}"
        exit 1
    fi

    echo -e "\n${BLUE}Iniciando port-forward localhost:${PORT} -> pod:${DEFAULT_PORT}...${NC}"

    kubectl port-forward -n "$NAMESPACE" "pod/$SELECTED_POD" "${PORT}:${DEFAULT_PORT}" &
    PORT_FORWARD_PID=$!

    sleep 2

    if ! kill -0 "$PORT_FORWARD_PID" 2>/dev/null; then
        echo -e "${RED}Error: No se pudo iniciar el port-forward${NC}"
        exit 1
    fi

    echo -e "${GREEN}Port-forward activo en localhost:${PORT}${NC}"
fi

echo -e "\n${BLUE}Mostrando logs en vivo (Ctrl+C para salir)...${NC}"
echo "========================================"

# Verificar dependencias
if ! command -v pino-pretty &> /dev/null; then
    echo -e "${RED}pino-pretty no encontrado, instalalo con: npm install -g pino-pretty${NC}"
    exit 1
fi

# Mostrar logs en vivo
if [ "$RAW_LOGS" = true ]; then
    # Log completo con pino-pretty
    kubectl logs -f -n "$NAMESPACE" "$SELECTED_POD" --all-containers=true | pino-pretty
else
    # Log resumido: jq extrae campos clave y formatea con colores
    if command -v jq &> /dev/null; then
        SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        kubectl logs -f -n "$NAMESPACE" "$SELECTED_POD" --all-containers=true | jq --unbuffered -Rr \
          --arg RED $'\e[31m' \
          --arg YELLOW $'\e[33m' \
          --arg GREEN $'\e[32m' \
          --arg CYAN $'\e[36m' \
          --arg WHITE $'\e[37m' \
          --arg RESET $'\e[0m' '
  # intenta extraer "<ts> <json>" o solo "<json>"
  (capture("^(?<kts>\\S+)\\s+(?<json>\\{.*\\})$")?.json // .) as $raw
  | ($raw | fromjson?) as $o
  | select($o != null)
  | $o
  | (if .level == 50 or .level == 60 or .level == "error" or .level == "fatal" then $RED
     elif .level == 40 or .level == "warn"  then $YELLOW
     elif .level == 30 or .level == "info"  then $GREEN
     elif .level == 20 or .level == 10 or .level == "debug" or .level == "trace" then $CYAN
     else $WHITE end) as $color
  | (if .req.method then " \(.req.method) \(.req.url // "")" else "" end) as $req
  | (if (.context? | type) == "object" and .context.operation
     then " \(.context.operation) \(.context.path // "")"
     else "" end) as $ctx
  | (if (.err? | type) == "object" and (.err.config.method? or .err.code?)
     then " | ERR: \(.err.config.method // "") \(.err.config.url // "") [\(.err.code // ""):\(.err.status // "")]"
     else "" end) as $err
  | "\($color)[\(.time // "-")] \(.level // "-"): \(.msg // "")\($req)\($ctx)\($err)\($RESET)"
'
    else
        echo -e "${YELLOW}jq no encontrado, mostrando log completo${NC}"
        kubectl logs -f -n "$NAMESPACE" "$SELECTED_POD" --all-containers=true | pino-pretty
    fi
fi
