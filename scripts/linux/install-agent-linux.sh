#!/bin/bash
# Instalación de Datadog Agent en Linux (referencia)
# Para monitorear servidores Linux en el mismo dominio AD
#
# Uso: ./install-agent-linux.sh -k TU_API_KEY [-s datadoghq.com]

set -euo pipefail

API_KEY=""
SITE="datadoghq.com"
HOSTNAME=""

usage() {
    echo "Uso: $0 -k API_KEY [-s SITE] [-h HOSTNAME]"
    echo "  -k  API Key de Datadog (requerida)"
    echo "  -s  Sitio Datadog (default: datadoghq.com)"
    echo "  -h  Hostname personalizado"
    exit 1
}

while getopts "k:s:h:" opt; do
    case $opt in
        k) API_KEY="$OPTARG"   ;;
        s) SITE="$OPTARG"      ;;
        h) HOSTNAME="$OPTARG"  ;;
        *) usage               ;;
    esac
done

if [ -z "$API_KEY" ]; then
    echo "ERROR: API Key requerida"
    usage
fi

echo "=== Instalando Datadog Agent en Linux ==="
echo "Site: $SITE"
echo "Hostname: ${HOSTNAME:-$(hostname -f)}"
echo ""

# Detectar distribución
if [ -f /etc/debian_version ]; then
    DISTRO="debian"
elif [ -f /etc/redhat-release ]; then
    DISTRO="redhat"
else
    echo "ERROR: Distribución no soportada"
    exit 1
fi

# Instalar usando el script oficial de Datadog
echo "--- Descargando e instalando agente ---"
DD_API_KEY="$API_KEY" \
DD_SITE="$SITE" \
bash -c "$(curl -L https://s3.amazonaws.com/dd-agent/scripts/install_script_agent7.sh)"

# Configurar hostname si se especificó
if [ -n "$HOSTNAME" ]; then
    echo "--- Configurando hostname ---"
    sed -i "s/# hostname: .*/hostname: $HOSTNAME/" /etc/datadog-agent/datadog.yaml
fi

# Habilitar logs
sed -i "s/# logs_enabled: false/logs_enabled: true/" /etc/datadog-agent/datadog.yaml

# Reiniciar agente
echo "--- Reiniciando agente ---"
systemctl restart datadog-agent
systemctl enable datadog-agent

echo ""
echo "=== Instalación completada ==="
echo "Estado: systemctl status datadog-agent"
echo "Logs  : journalctl -u datadog-agent -f"
echo "Config: /etc/datadog-agent/datadog.yaml"
echo "Integrations: /etc/datadog-agent/conf.d/"

# Verificar que el agente arrancó
sleep 3
if systemctl is-active --quiet datadog-agent; then
    echo ""
    echo "[OK] Datadog Agent corriendo correctamente"
else
    echo ""
    echo "[ERROR] El agente no está corriendo"
    echo "Revisar logs: journalctl -u datadog-agent -n 50"
    exit 1
fi
