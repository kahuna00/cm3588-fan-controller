#!/bin/bash
# =============================================================================
# install.sh - Instalador del servicio PWM Fan Control para CM3588
# Ejecutar como root: sudo bash install.sh
# =============================================================================

set -e

INSTALL_DIR="/opt/fan-control"
SERVICE_NAME="fan-control"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

ok()   { echo -e "${GREEN}  [OK]${NC} $*"; }
warn() { echo -e "${YELLOW}  [!!]${NC} $*"; }
err()  { echo -e "${RED}  [ERROR]${NC} $*"; exit 1; }

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  CM3588 PWM Fan Control — Instalador"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

[ "$EUID" -ne 0 ] && err "Ejecuta este script como root: sudo bash install.sh"

echo "-> Verificando configuracion de PWM en el boot..."
ENV_FILE=""
for f in /boot/orangepiEnv.txt /boot/armbianEnv.txt; do
    [ -f "$f" ] && ENV_FILE="$f" && break
done

if [ -n "$ENV_FILE" ]; then
    if grep -q "pwm14\|rk3588-pwm14" "$ENV_FILE" 2>/dev/null; then
        ok "Overlay PWM14_M0 ya habilitado en $ENV_FILE"
    else
        warn "No se detecto overlay PWM14_M0 en $ENV_FILE"
        echo "  Agrega esta linea a $ENV_FILE si el abanico no responde:"
        echo "  overlays=rk3588-pwm14-m0"
        echo ""
    fi
else
    warn "No se encontro orangepiEnv.txt ni armbianEnv.txt"
fi

echo "-> Verificando dispositivos PWM disponibles..."
if ls /sys/class/pwm/pwmchip* > /dev/null 2>&1; then
    ok "Dispositivos PWM encontrados:"
    for chip in /sys/class/pwm/pwmchip*; do
        target=$(ls -la "$chip" 2>/dev/null | awk '/->/{print $NF}' | grep -o 'f[a-f0-9]*\.pwm' || echo "?")
        echo "     $(basename $chip) -> $target"
    done
else
    warn "No se encontraron dispositivos PWM activos. Activa el overlay PWM14_M0 y reinicia."
fi

echo "-> Creando directorio: $INSTALL_DIR ..."
mkdir -p "${INSTALL_DIR}/docs"
ok "Directorio creado"

echo "-> Copiando archivos..."
cp fan_control.sh "${INSTALL_DIR}/fan_control.sh"
chmod +x "${INSTALL_DIR}/fan_control.sh"
ok "fan_control.sh copiado"

[ -f README.md ] && cp README.md "${INSTALL_DIR}/docs/README.md" && ok "README.md copiado"
[ -f docs/README.md ] && cp docs/README.md "${INSTALL_DIR}/docs/README.md" && ok "README.md copiado" 
echo "-> Instalando servicio systemd..."
cp systemd/fan-control.service "$SERVICE_FILE"
ok "Servicio instalado en $SERVICE_FILE"

systemctl daemon-reload
ok "systemd recargado"

systemctl enable "$SERVICE_NAME"
ok "Servicio habilitado (autostart al boot)"

systemctl start "$SERVICE_NAME"
sleep 2

if systemctl is-active --quiet "$SERVICE_NAME"; then
    ok "Servicio corriendo"
else
    warn "El servicio no arranco. Ver logs:"
    echo "     journalctl -u fan-control -n 30"
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "${GREEN}  Instalacion completa${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "  Archivos instalados en: $INSTALL_DIR"
echo "  Comandos utiles:"
echo "    sudo systemctl status fan-control"
echo "    sudo journalctl -u fan-control -f"
echo "    sudo systemctl restart fan-control"
echo "    sudo systemctl stop fan-control"
echo "    tail -f /var/log/fan_control.log"
echo ""
