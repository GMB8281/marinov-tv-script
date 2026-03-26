#!/bin/bash
# =============================================================================
# --- CONFIGURAÇÃO ---
# =============================================================================

TV_IP="192.168.0.15"
TV_PORT="20060"
TV_MAC="XX:XX:XX:XX:XX:XX"

MONITOR_PC="DP-3"
MONITOR_TV="HDMI-1"

MONITOR_PC_MODE="1920x1080@179.961"
MONITOR_TV_MODE="1920x1080@60.000"

CMD_LIGA_HDMI4=$'*SCINPT0000000100000004\n'
CMD_VOLTA_HDMI1=$'*SCINPT0000000100000001\n'
CMD_DESLIGA_TV=$'*SCPOWR0000000000000000\n'

PID_FILE="/tmp/waydroid_tv_monitor.pid"
LOG_FILE="/tmp/waydroid_tv_monitor.log"
ADB_HOST="192.168.240.112:5555"

JUST_PERFECTION_SCHEMA="org.gnome.shell.extensions.just-perfection"
JUST_PERFECTION_SCHEMADIR="$HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/schemas"

# =============================================================================
# --- LÓGICA DO SCRIPT ---
# =============================================================================

log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $1"
}

kill_existing_monitor() {
    if [ -f "$PID_FILE" ]; then
        local old_pid
        old_pid=$(cat "$PID_FILE")
        if ps -p "$old_pid" > /dev/null 2>&1; then
            log "Monitor de instância anterior encontrado (PID: $old_pid). Encerrando..."
            kill "$old_pid" 2>/dev/null
        fi
        rm -f "$PID_FILE"
    fi
}

check_dependencies() {
    for cmd in gnome-monitor-config wol nc waydroid gsettings dconf adb; do
        if ! command -v "$cmd" &> /dev/null; then
            log "ERRO: Dependência não encontrada: '$cmd'. Por favor, instale-a."
            exit 1
        fi
    done
}

send_tv_command() {
    local cmd="$1"
    printf "%b" "$cmd" | timeout 2 nc -w 1 "$TV_IP" "$TV_PORT" >/dev/null 2>&1
    log "Comando para a TV enviado."
}

switch_to_monitor() {
    local primary_monitor="$1"
    local primary_mode="$2"
    log "Configurando monitor único: ATIVO=$primary_monitor (Modo: $primary_mode)"
    gnome-monitor-config set -Lp -M "$primary_monitor" -m "$primary_mode"
    if [ $? -ne 0 ]; then
        log "ERRO: Falha ao configurar monitores. Tentando método alternativo..."
        gdbus call --session \
          --dest org.gnome.Mutter.DisplayConfig \
          --object-path /org/gnome/Mutter/DisplayConfig \
          --method org.gnome.Mutter.DisplayConfig.ApplyMonitorsConfig \
          1 2 "[[(0, 0, 1.0, 0, true, [('$primary_monitor', {})])]]" {} > /dev/null 2>&1
    fi
}

hide_shell() {
    log "Ocultando top bar e dock..."
    gsettings --schemadir "$JUST_PERFECTION_SCHEMADIR" \
        set "$JUST_PERFECTION_SCHEMA" panel false
    dconf write /org/gnome/shell/extensions/dash-to-dock/autohide true
    dconf write /org/gnome/shell/extensions/dash-to-dock/dock-fixed false
    gsettings set org.gnome.desktop.notifications show-banners false
    log "Notificações silenciadas."
}

restore_shell() {
    log "Restaurando top bar e dock..."
    gsettings --schemadir "$JUST_PERFECTION_SCHEMADIR" \
        set "$JUST_PERFECTION_SCHEMA" panel true
    dconf write /org/gnome/shell/extensions/dash-to-dock/autohide false
    dconf write /org/gnome/shell/extensions/dash-to-dock/dock-fixed true
    gsettings set org.gnome.desktop.notifications show-banners true
    log "Notificações restauradas."
}

connect_adb() {
    log "Aguardando ADB do Waydroid ficar disponível..."
    adb disconnect "$ADB_HOST" >/dev/null 2>&1
    local attempts=0
    while [ $attempts -lt 20 ]; do
        if adb connect "$ADB_HOST" 2>&1 | grep -q "connected to"; then
            log "ADB conectado com sucesso."
            return 0
        fi
        sleep 2
        attempts=$((attempts + 1))
    done
    log "AVISO: Não foi possível conectar ao ADB após $attempts tentativas."
}

is_waydroid_active() {
    pgrep -f "android.hardware.graphics.composer" > /dev/null 2>&1
}

monitor_and_cleanup() {
    log "Monitor: Aguardando Waydroid iniciar..."

    local wait_count=0
    while [ $wait_count -lt 60 ] && ! is_waydroid_active; do
        sleep 0.5
        wait_count=$((wait_count + 1))
    done

    if is_waydroid_active; then
        log "Monitor: Waydroid detectado com sucesso."
    else
        log "Monitor: Waydroid não detectado, mas continuando monitoramento."
    fi

    while is_waydroid_active; do
        sleep 1
    done

    log "Monitor: Waydroid foi fechado! Revertendo configurações..."

    restore_shell

    switch_to_monitor "$MONITOR_PC" "$MONITOR_PC_MODE"
    log "Monitor: Exibição retornada para o monitor do PC."

    log "Monitor: Enviando comandos para TV -> Mudar para HDMI 1 e Desligar..."
    send_tv_command "$CMD_VOLTA_HDMI1"
    send_tv_command "$CMD_DESLIGA_TV"

    rm -f "$PID_FILE"
    log "Monitor: Processo de limpeza finalizado."
    exit 0
}

# --- EXECUÇÃO PRINCIPAL ---

if pgrep -f "android.hardware.graphics.composer" > /dev/null 2>&1; then
    echo "Waydroid já está aberto, ignorando."
    exit 0
fi

sleep 5

log "Iniciando script Waydroid TV..."

kill_existing_monitor
>"$LOG_FILE"
check_dependencies

log "Parando sessão Waydroid anterior (se houver)..."
waydroid session stop 2>/dev/null
sleep 2

log "Enviando pacote Wake-on-LAN para $TV_MAC..."
wol "$TV_MAC" >/dev/null 2>&1
sleep 2

log "Selecionando entrada HDMI 4 na TV..."
send_tv_command "$CMD_LIGA_HDMI4"

switch_to_monitor "$MONITOR_TV" "$MONITOR_TV_MODE"
log "Exibição do desktop alterada para a TV."

hide_shell
log "Interface do GNOME ocultada."
sleep 2

log "Abrindo Waydroid..."
waydroid show-full-ui >/dev/null 2>&1 &

connect_adb &

log "Iniciando monitor em segundo plano. Detalhes em: $LOG_FILE"
monitor_and_cleanup >> "$LOG_FILE" 2>&1 &

MONITOR_PID=$!
echo $MONITOR_PID > "$PID_FILE"

log "Script principal finalizado. Monitoramento ativo em segundo plano (PID: $MONITOR_PID)."
log "Para parar manualmente: kill $MONITOR_PID"

exit 0