#!/bin/bash
# =============================================================================
# PWM Fan Control - CM3588 / Foxconn PVA080F12H
# Cable azul (PWM) → Pin 11 del header 40-pin (PWM14_M0 / GPIO3_C2)
# Cable amarillo (TACH) → opcional, no requerido por este script
# =============================================================================

# --- Configuración ---
PWM_CHIP=""                  # Se detecta automáticamente (o editar manualmente)
PWM_CHANNEL=0
PERIOD_NS=40000              # 25 kHz - estándar Intel para abanicos de 4 pines
UPDATE_INTERVAL=5            # Segundos entre lecturas de temperatura
LOG_FILE="/var/log/fan_control.log"
MAX_LOG_LINES=500            # Rotar log al llegar a este número de líneas

# Umbrales de temperatura (en milligrados Celsius, como los reporta el kernel)
TEMP_IDLE=40000              # < 40°C → mínimo (10%)
TEMP_LOW=50000               # 40–50°C → bajo (20%)
TEMP_MED=60000               # 50–60°C → medio (30%)
TEMP_HIGH=70000              # 60–70°C → alto (40%)
TEMP_MAX=75000               # ≥ 75°C → máximo (50%)

# =============================================================================
# FUNCIONES INTERNAS
# =============================================================================

log() {
    local msg="$(date '+%Y-%m-%d %H:%M:%S') $*"
    echo "$msg"
    echo "$msg" >> "$LOG_FILE" 2>/dev/null

    # Rotar log si excede MAX_LOG_LINES
    local lines
    lines=$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)
    if [ "$lines" -gt "$MAX_LOG_LINES" ]; then
        tail -n $(( MAX_LOG_LINES / 2 )) "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE"
    fi
}

find_pwm_chip() {
    # Buscar el chip PWM que controla Pin 11 (PWM14_M0)
    # En el CM3588 esto es típicamente febf0020.pwm (pwmchip4)
    for chip in /sys/class/pwm/pwmchip*; do
        if ls -la "$chip" 2>/dev/null | grep -qE "(febf0020|fe420000)"; then
            echo "$chip"
            return 0
        fi
    done
    # Fallback: intentar pwmchip4 si existe
    if [ -d "/sys/class/pwm/pwmchip4" ]; then
        log "WARN: Usando pwmchip4 como fallback"
        echo "/sys/class/pwm/pwmchip4"
        return 0
    fi
    # Última opción: primer chip disponible
    local first
    first=$(ls -d /sys/class/pwm/pwmchip* 2>/dev/null | head -1)
    if [ -n "$first" ]; then
        log "WARN: No se encontró PWM14 exacto, usando fallback: $first"
        echo "$first"
        return 0
    fi
    return 1
}

find_temp_sensor() {
    # Prefiere sensores del SoC/CPU en el RK3588
    for zone in /sys/class/thermal/thermal_zone*; do
        local type
        type=$(cat "${zone}/type" 2>/dev/null)
        if echo "$type" | grep -qiE "^(cpu|soc|bigcore|littlecore|center|gpu-thermal)"; then
            echo "${zone}/temp"
            return 0
        fi
    done
    # Fallback: thermal_zone0
    echo "/sys/class/thermal/thermal_zone0/temp"
}

init_pwm() {
    log "Inicializando PWM: chip=$PWM_CHIP canal=$PWM_CHANNEL período=${PERIOD_NS}ns (25kHz)"

    # Exportar canal si aún no existe
    if [ ! -d "${PWM_CHIP}/pwm${PWM_CHANNEL}" ]; then
        echo "$PWM_CHANNEL" > "${PWM_CHIP}/export" || {
            log "ERROR: No se pudo exportar el canal PWM. ¿Falta overlay en /boot/orangepiEnv.txt?"
            exit 1
        }
        sleep 0.2
    fi

    local pwm_dir="${PWM_CHIP}/pwm${PWM_CHANNEL}"

    echo 0           > "${pwm_dir}/enable"
    sleep 0.05
    echo "$PERIOD_NS" > "${pwm_dir}/period"
    echo "$PERIOD_NS" > "${pwm_dir}/duty_cycle"   # 100% por defecto (seguro)
    echo 1           > "${pwm_dir}/enable"

    log "PWM inicializado OK. Abanico al 100% hasta primera lectura de temperatura."
}

set_pwm_duty() {
    local duty_percent=$1
    # Invertir PWM para este chip (a menor duty, mayor velocidad)
    duty_percent=$(( 100 - duty_percent ))
    
    # Asegura mínimo 5% para no mandar duty_cycle=0 (algunos chips no lo admiten)
    [ "$duty_percent" -lt 1 ] && duty_percent=1
    [ "$duty_percent" -gt 100 ] && duty_percent=100

    local duty_ns=$(( PERIOD_NS * duty_percent / 100 ))
    echo "$duty_ns" > "${PWM_CHIP}/pwm${PWM_CHANNEL}/duty_cycle"
}

cleanup() {
    log "Señal de parada recibida. Poniendo abanico al 0%..."
    set_pwm_duty 0 2>/dev/null
    exit 0
}

# =============================================================================
# INICIO
# =============================================================================

trap cleanup SIGTERM SIGINT

log "=============================="
log " CM3588 Fan Control iniciando "
log "=============================="

# Detectar PWM chip
if [ -z "$PWM_CHIP" ]; then
    PWM_CHIP=$(find_pwm_chip)
fi

if [ -z "$PWM_CHIP" ]; then
    log "ERROR: No se encontró ningún dispositivo PWM en /sys/class/pwm/"
    log "Verifica que el overlay pwm14 esté habilitado en /boot/armbianEnv.txt"
    exit 1
fi

# Detectar sensor de temperatura
TEMP_SENSOR=$(find_temp_sensor)
log "Sensor de temperatura: $TEMP_SENSOR"

# Leer temperatura inicial para confirmar que funciona
if ! cat "$TEMP_SENSOR" > /dev/null 2>&1; then
    log "ERROR: No se puede leer $TEMP_SENSOR"
    exit 1
fi

init_pwm

LAST_DUTY=-1

while true; do
    TEMP=$(cat "$TEMP_SENSOR" 2>/dev/null || echo "60000")

    if   [ "$TEMP" -lt "$TEMP_IDLE" ]; then
        DUTY=10
        LABEL="idle"
    elif [ "$TEMP" -lt "$TEMP_LOW" ]; then
        DUTY=20
        LABEL="bajo"
    elif [ "$TEMP" -lt "$TEMP_MED" ]; then
        DUTY=30
        LABEL="medio"
    elif [ "$TEMP" -lt "$TEMP_HIGH" ]; then
        DUTY=40
        LABEL="alto"
    else
        DUTY=50
        LABEL="MAX"
    fi

    set_pwm_duty "$DUTY"

    # Solo loguear si cambió el nivel para no llenar el log
    if [ "$DUTY" != "$LAST_DUTY" ]; then
        TEMP_C=$(( TEMP / 1000 ))
        log "Temperatura: ${TEMP_C}°C → PWM: ${DUTY}% [${LABEL}]"
        LAST_DUTY=$DUTY
    fi

    sleep "$UPDATE_INTERVAL"
done
