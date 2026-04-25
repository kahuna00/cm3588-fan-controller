# CM3588 PWM Fan Control

Control automático de velocidad PWM para el ventilador **Foxconn PVA080F12H** (DC 12V, 0.36A, 4 pines) conectado al **FriendlyElec CM3588 NAS Kit**.

El script detecta la temperatura del sistema en tiempo real y ajusta automáticamente la velocidad del ventilador según umbrales configurables.

---

## 🚀 Características

- ✅ **Detección automática** de chip PWM
- ✅ **Sensor de temperatura** configurable
- ✅ **5 niveles de velocidad** según temperatura
- ✅ **Rotación de logs** automática
- ✅ **Servicio systemd** (autostart al boot)
- ✅ **Manejo de PWM inverso** (calibrado para el CM3588)
- ✅ **Protocolo PWM estándar Intel** (25 kHz)

---

## 📋 Requisitos previos

### Hardware
- **CM3588 NAS Kit** (FriendlyElec)
- **Ventilador Foxconn PVA080F12H** o compatible de 4 pines PWM
- **Conexión 12V** dedicada para el ventilador
- **Cable de PWM** (azul) al header 40-pin del CM3588

### Software
- **Linux armbian** o similar en CM3588
- **Acceso root** (sudo)
- **bash 4.0+**

### Configuración del boot

Edita `/boot/orangepiEnv.txt` (o `/boot/armbianEnv.txt`):

```bash
overlays=rk3588-pwm14-m0
```

Si ya tienes otros overlays, agrégalo al final separado por espacio. Reinicia después del cambio.

---

## 🔌 Conexión física del ventilador

```
Ventilador (4 pines):
┌─────────────────────────┐
│ 1: Rojo   (VCC 12V)     │ → Conectar a +12V
│ 2: Negro  (GND)         │ → TIERRA COMÚN con CM3588
│ 3: Amarillo (TACH)      │ → Opcional (RPM sensor)
│ 4: Azul   (PWM)         │ → Pin 11 del header 40-pin
└─────────────────────────┘

CM3588 Header 40-pin:
  Pin 11 (PWM14_M0) ←── Cable azul del ventilador
  Pin 6 o GND ←────────── Tierra del ventilador
```

**⚠️ IMPORTANTE**: La tierra del ventilador DEBE estar conectada al GND del CM3588 para que el PWM funcione correctamente.

---

## 📦 Instalación

### 1. Descargar e instalar

```bash
# Transferir al CM3588
scp -r cm3588-fan-controller/ usuario@IP_CM3588:~

# En el CM3588
cd cm3588-fan-controller
sudo bash install.sh
```

El script se instalará en `/opt/fan-control` y se configurará como servicio systemd.

### 2. Verificar instalación

```bash
sudo systemctl status fan-control
```

Debería mostrar:
```
● fan-control.service - PWM Fan Control - CM3588 / Foxconn PVA080F12H
     Loaded: loaded (/etc/systemd/system/fan-control.service; enabled; preset: enabled)
     Active: active (running)
```

---

## ⚙️ Configuración

### Umbrales de temperatura

Edita `/opt/fan-control/fan_control.sh` (líneas 15-19):

```bash
TEMP_IDLE=40000      # < 40°C   → 10% velocidad (mínimo, silencioso)
TEMP_LOW=50000       # 40-50°C  → 30% velocidad
TEMP_MED=60000       # 50-60°C  → 40% velocidad
TEMP_HIGH=70000      # 60-70°C  → 50% velocidad
TEMP_MAX=75000       # ≥ 75°C   → 50% velocidad (máximo)
```

**Nota**: Los valores están en millidegrees Celsius (mK).

### Velocidades PWM

Edita el bucle principal del script (líneas ~160):

```bash
if   [ "$TEMP" -lt "$TEMP_IDLE" ]; then
    DUTY=10    # ← Cambia este valor (5-100)
    LABEL="idle"
```

- **10%** = Muy lento (silencioso)
- **30%** = Normal
- **50%** = Máximo (ruidoso)

Después de editar, reinicia el servicio:

```bash
sudo systemctl restart fan-control
```

### Intervalo de actualización

```bash
UPDATE_INTERVAL=5    # Segundos entre lecturas de temperatura
```

Valores recomendados: 3-10 segundos.

---

## 📊 Monitoreo

### Ver logs en tiempo real

```bash
sudo journalctl -u fan-control -f
```

### Ver archivo de logs

```bash
tail -f /var/log/fan_control.log
```

### Salida típica

```
2026-03-21 16:42:57 Inicializando PWM: chip=/sys/class/pwm/pwmchip4 canal=0 período=40000ns (25kHz)
2026-03-21 16:42:57 PWM inicializado OK. Abanico al 100% hasta primera lectura de temperatura.
2026-03-21 16:42:57 Temperatura: 24°C → PWM: 10% [idle]
2026-03-21 16:47:30 Temperatura: 52°C → PWM: 20% [bajo]
```

---

## 🔧 Comandos útiles

```bash
# Ver estado del servicio
sudo systemctl status fan-control

# Reiniciar el servicio
sudo systemctl restart fan-control

# Detener el servicio (ventilador a 100% por seguridad)
sudo systemctl stop fan-control

# Habilitar autostart al boot
sudo systemctl enable fan-control

# Deshabilitar autostart
sudo systemctl disable fan-control

# Ver logs derrordes
sudo journalctl -u fan-control -n 50 --no-pager

# Monitorear temperatura
watch -n 1 'cat /sys/class/thermal/thermal_zone0/temp | awk "{print \$1/1000 \"°C\"}"'
```

---

## 🐛 Troubleshooting

### El ventilador no responde al PWM

**1. Verificar que el overlay está habilitado:**
```bash
cat /boot/orangepiEnv.txt | grep overlays
```

Debe mostrar: `overlays=rk3588-pwm14-m0` (u otro overlay PWM)

**2. Verificar chip PWM disponible:**
```bash
ls /sys/class/pwm/
```

Debería haber al menos `pwmchip4` disponible.

**3. Verificar conexión física:**
- ¿El cable azul está en Pin 11?
- ¿La tierra está conectada?
- ¿El voltaje del ventilador es 12V?

**4. Ver logs de sistema:**
```bash
sudo journalctl -u fan-control -n 30
```

### El ventilador corre muy lento o muy rápido

El script incluye calibración para PWM inverso. Si el comportamiento es incorrecto:

1. Edita los valores `DUTY` en el bucle principal
2. Reinicia: `sudo systemctl restart fan-control`
3. Monitorea los cambios: `tail -f /var/log/fan_control.log`

### Sensor de temperatura no se detecta

El script busca automáticamente sensores compatibles. Si no encuentra ninguno:

```bash
ls /sys/class/thermal/thermal_zone*/
```

Edita `/opt/fan-control/fan_control.sh` línea ~60 con la ruta correcta:
```bash
TEMP_SENSOR="/sys/class/thermal/thermal_zone0/temp"
```

---

## 📈 Estructura del proyecto

```
cm3588-fan-controller/
├── fan_control.sh          # Script principal del control de ventilador
├── install.sh              # Instalador automático
├── README.md               # Este archivo
└── systemd/
    └── fan-control.service # Servicio systemd para autostart
```

---

## 📝 Logs

Los logs se guardan en `/var/log/fan_control.log` con rotación automática cuando alcanzan 500 líneas.

### Formato de log

```
[YYYY-MM-DD HH:MM:SS] Mensaje
2026-03-21 16:42:57 Temperatura: 24°C → PWM: 10% [idle]
```

---

## ⚠️ Notas de seguridad

1. **Apagado seguro**: Si se detiene el servicio, el ventilador se pone a 100% automáticamente.
2. **Protección térmica**: A ≥75°C, el ventilador se mantiene al máximo.
3. **Mínimo PWM**: El script asegura mínimo 5% para evitar stall del motor.

---

## 🤝 Support / Issues

Si encuentras problemas:

1. Verifica todos los requisitos
2. Revisa los logs: `journalctl -u fan-control -n 50`
3. Prueba manualmente el PWM:
   ```bash
   echo 32000 > /sys/class/pwm/pwmchip4/pwm0/duty_cycle
   ```

---

## 📄 Licencia

Este proyecto es de código abierto. Úsalo libremente en tu infraestructura.

---

## 🔗 Referencias

- [FriendlyElec CM3588 Documentation](https://wiki.friendlyelec.com/wiki/index.php/CM3588)
- [RK3588 PWM Controller](https://github.com/rockchip-linux/kernel)
- [Linux PWM Subsystem](https://www.kernel.org/doc/html/latest/driver-api/pwm.html)

---

**Última actualización**: Marzo 2026
**Versión**: 1.0
