#!/bin/bash

# Скрипт установки L2TP Tunnel Restore (без IPSec)
# Интерактивная настройка: адрес L2TP-сервера, пользователь/пароль, адресация в туннеле
# Проект: PROJECT11 (ветка с интерактивным установщиком)
# Версия: 2.0

set -euo pipefail

# Конфигурация
INSTALL_DIR="/opt/l2tp-tunnel"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_USER="root"
SERVICE_GROUP="root"

# Параметры, введённые при установке (заполняются в interactively_ask_config)
INSTALL_L2TP_SERVER_HOST=""
INSTALL_L2TP_SERVER_IP=""
INSTALL_L2TP_USER=""
INSTALL_L2TP_PASSWORD=""
INSTALL_L2TP_CONNECTION=""
INSTALL_TUNNEL_GATEWAY=""
INSTALL_TARGET_NETWORK=""
INSTALL_SKIP_QUESTIONS=false

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Функция логирования
log() {
    local level="$1"
    shift
    local message="$*"
    
    case "$level" in
        "INFO")
            echo -e "${GREEN}[INFO]${NC} $message"
            ;;
        "WARN")
            echo -e "${YELLOW}[WARN]${NC} $message"
            ;;
        "ERROR")
            echo -e "${RED}[ERROR]${NC} $message"
            ;;
        "DEBUG")
            echo -e "${BLUE}[DEBUG]${NC} $message"
            ;;
    esac
}

# Запрос с подсказкой по умолчанию (Enter = значение в скобках)
read_with_default() {
    local prompt="$1"
    local default="${2:-}"
    local val
    if [[ -n "$default" ]]; then
        read -r -p "$prompt [$default]: " val
        echo "${val:-$default}"
    else
        read -r -p "$prompt: " val
        echo "$val"
    fi
}

# Запрос пароля без эха
read_secret() {
    local prompt="$1"
    local val
    read -r -s -p "$prompt: " val
    echo
    echo "$val"
}

# Разрешить домен в IP (если ввод не похож на IP)
resolve_to_ip() {
    local host="$1"
    if [[ "$host" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "$host"
        return
    fi
    local ip
    ip=$(getent ahostsv4 "$host" 2>/dev/null | awk '/STREAM/ { print $1; exit }')
    if [[ -n "$ip" ]]; then
        echo "$ip"
        return
    fi
    ip=$(host -t A "$host" 2>/dev/null | grep "has address" | head -1 | awk '{print $NF}')
    if [[ -n "$ip" ]]; then
        echo "$ip"
        return
    fi
    echo "$host"
}

# Интерактивный опрос параметров сети и учётной записи L2TP
interactively_ask_config() {
    local use_existing=""
    if [[ -f "$INSTALL_DIR/tunnel-config.conf" ]]; then
        echo
        log "INFO" "Обнаружен существующий конфиг: $INSTALL_DIR/tunnel-config.conf"
        use_existing=$(read_with_default "Использовать эти параметры и не спрашивать заново?" "n")
        if [[ "${use_existing,,}" == "y" || "${use_existing,,}" == "yes" || "${use_existing,,}" == "д" ]]; then
            INSTALL_SKIP_QUESTIONS=true
            return
        fi
    fi

    echo
    log "INFO" "=== Ввод параметров подключения (формат: ответ на вопрос) ==="
    echo

    # 1) Адрес сервера L2TP
    INSTALL_L2TP_SERVER_HOST=$(read_with_default "1) Адрес сервера L2TP (IP или домен)" "main.razbudimir.com")
    [[ -z "$INSTALL_L2TP_SERVER_HOST" ]] && { log "ERROR" "Адрес сервера не задан"; exit 1; }
    INSTALL_L2TP_SERVER_IP=$(resolve_to_ip "$INSTALL_L2TP_SERVER_HOST")
    log "INFO" "    Используем IP: $INSTALL_L2TP_SERVER_IP"

    # 2) Пользователь и пароль L2TP (учётная запись, созданная на сервере)
    INSTALL_L2TP_USER=$(read_with_default "2) Имя пользователя L2TP (учётная запись на сервере)" "razbudimir")
    [[ -z "$INSTALL_L2TP_USER" ]] && { log "ERROR" "Имя пользователя не задано"; exit 1; }
    INSTALL_L2TP_CONNECTION="$INSTALL_L2TP_USER"
    log "INFO" "    Имя соединения (lac): $INSTALL_L2TP_CONNECTION"
    local pass1 pass2
    while true; do
        pass1=$(read_secret "    Пароль пользователя L2TP")
        pass2=$(read_secret "    Повторите пароль")
        if [[ "$pass1" == "$pass2" ]]; then
            INSTALL_L2TP_PASSWORD="$pass1"
            break
        fi
        log "WARN" "Пароли не совпали, повторите ввод."
    done
    [[ -z "$INSTALL_L2TP_PASSWORD" ]] && { log "ERROR" "Пароль не задан"; exit 1; }

    # 3) IP-адресация в туннеле: сервер VPN — клиент (Ubuntu)
    echo
    log "INFO" "3) IP-адресация в туннеле (сервер VPN — клиент Ubuntu)"
    INSTALL_TUNNEL_GATEWAY=$(read_with_default "   IP шлюза в туннеле (сторона сервера VPN)" "172.20.179.1")
    [[ -z "$INSTALL_TUNNEL_GATEWAY" ]] && { log "ERROR" "IP шлюза не задан"; exit 1; }
    INSTALL_TARGET_NETWORK=$(read_with_default "   Целевая сеть за туннелем (подсеть за VPN, например 192.168.179.0/24)" "192.168.179.0/24")
    [[ -z "$INSTALL_TARGET_NETWORK" ]] && { log "ERROR" "Целевая сеть не задана"; exit 1; }

    echo
    log "INFO" "Параметры сохранены (пароль хранится только в /etc/ppp/, не в конфиге туннеля)."
}

# Записать tunnel-config.conf по введённым при установке параметрам
write_tunnel_config() {
    if [[ "$INSTALL_SKIP_QUESTIONS" == "true" ]]; then
        return
    fi
    log "INFO" "Записываем $INSTALL_DIR/tunnel-config.conf..."
    cat > "$INSTALL_DIR/tunnel-config.conf" << EOF
# Сгенерировано при установке L2TP Tunnel Restore (без IPSec), PROJECT11
# Редактируйте при необходимости

# Основные настройки
TUNNEL_INTERFACE="ppp0"
TUNNEL_GATEWAY="$INSTALL_TUNNEL_GATEWAY"
TARGET_NETWORK="$INSTALL_TARGET_NETWORK"
L2TP_CONNECTION="$INSTALL_L2TP_CONNECTION"

# Настройки L2TP сервера
L2TP_SERVER_HOST="$INSTALL_L2TP_SERVER_HOST"
L2TP_SERVER_IP="$INSTALL_L2TP_SERVER_IP"

# Настройки логирования
LOG_FILE="/var/log/l2tp-tunnel-restore.log"
LOG_LEVEL="INFO"

# Настройки повторных попыток
MAX_RETRIES=1
PING_COUNT=10
PING_TIMEOUT=5

# Пути к файлам
L2TP_CONTROL="/var/run/xl2tpd/l2tp-control"
IPTABLES_RULES="/etc/iptables/rules.v4"

# Настройки задержек (секунды)
L2TP_WAIT_TIME=30
ROUTE_CHECK_INTERVAL=1

# Дополнительные настройки
ENABLE_IPTABLES_SAVE=true
ENABLE_ROUTE_PERSISTENCE=true
ENABLE_DEBUG_OUTPUT=false
L2TP_INTERFACE_WAIT_TIME=60

# Дополнительные маршруты и iptables (при необходимости)
ADDITIONAL_ROUTES=""
ADDITIONAL_IPTABLES_RULES=""
EOF
    chmod 644 "$INSTALL_DIR/tunnel-config.conf"
    chown "$SERVICE_USER:$SERVICE_GROUP" "$INSTALL_DIR/tunnel-config.conf"
}

# Настроить xl2tpd и PPP по введённым пользователю/паролю и адресу сервера
setup_xl2tpd_ppp() {
    if [[ "$INSTALL_SKIP_QUESTIONS" == "true" ]]; then
        log "INFO" "Параметры не менялись — конфиги xl2tpd/ppp не трогаем."
        return
    fi
    log "INFO" "Настраиваем xl2tpd и PPP..."

    mkdir -p /etc/xl2tpd
    local xl2tpd_conf="/etc/xl2tpd/xl2tpd.conf"
    if [[ -f "$xl2tpd_conf" ]]; then
        cp -a "$xl2tpd_conf" "${xl2tpd_conf}.bak.$(date +%Y%m%d%H%M%S)"
    fi
    cat > "$xl2tpd_conf" << EOF
; xl2tpd.conf — клиент L2TP (без IPSec), сгенерирован установщиком PROJECT11
[global]
port = 1701
access control = no

[lac $INSTALL_L2TP_CONNECTION]
lns = $INSTALL_L2TP_SERVER_IP
pppoptfile = /etc/ppp/options.xl2tpd
length bit = yes
redial = yes
redial timeout = 15
EOF
    chmod 644 "$xl2tpd_conf"

    local ppp_opts="/etc/ppp/options.xl2tpd"
    if [[ -f "$ppp_opts" ]]; then
        cp -a "$ppp_opts" "${ppp_opts}.bak.$(date +%Y%m%d%H%M%S)"
    fi
    cat > "$ppp_opts" << EOF
# PPP options для L2TP-клиента, сгенерирован установщиком PROJECT11
ipcp-accept-local
ipcp-accept-remote
refuse-eap
require-mschap-v2
noccp
noauth
idle 1800
mtu 1400
mru 1400
defaultroute
usepeerdns
name $INSTALL_L2TP_USER
password $INSTALL_L2TP_PASSWORD
EOF
    chmod 600 "$ppp_opts"
    chown root:root "$ppp_opts"
    log "INFO" "Созданы $xl2tpd_conf и $ppp_opts (пароль только в $ppp_opts, chmod 600)."
}

# Разбор режима неинтерактивной установки (переменные окружения или --non-interactive)
apply_noninteractive_config() {
    local nonint=false
    [[ "${L2TP_INSTALL_NONINTERACTIVE:-0}" == "1" ]] && nonint=true
    for a in "$@"; do [[ "$a" == "--non-interactive" ]] && nonint=true; done
    if [[ "$nonint" == "true" ]]; then
        INSTALL_L2TP_SERVER_HOST="${L2TP_SERVER:-${L2TP_SERVER_HOST:-}}"
        INSTALL_L2TP_SERVER_IP="${L2TP_SERVER_IP:-}"
        INSTALL_L2TP_USER="${L2TP_USER:-}"
        INSTALL_L2TP_PASSWORD="${L2TP_PASSWORD:-}"
        INSTALL_L2TP_CONNECTION="${L2TP_CONNECTION:-${INSTALL_L2TP_USER}}"
        INSTALL_TUNNEL_GATEWAY="${TUNNEL_GATEWAY:-}"
        INSTALL_TARGET_NETWORK="${TARGET_NETWORK:-}"
        if [[ -n "$INSTALL_L2TP_SERVER_HOST" && -n "$INSTALL_L2TP_USER" && -n "$INSTALL_L2TP_PASSWORD" && -n "$INSTALL_TUNNEL_GATEWAY" && -n "$INSTALL_TARGET_NETWORK" ]]; then
            INSTALL_L2TP_SERVER_IP="${INSTALL_L2TP_SERVER_IP:-$(resolve_to_ip "$INSTALL_L2TP_SERVER_HOST")}"
            INSTALL_SKIP_QUESTIONS=false
            return 0
        fi
        log "ERROR" "Режим --non-interactive требует переменные: L2TP_SERVER, L2TP_USER, L2TP_PASSWORD, TUNNEL_GATEWAY, TARGET_NETWORK"
        exit 1
    fi
    return 1
}

# Функция проверки прав root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        log "ERROR" "Этот скрипт должен быть запущен с правами root"
        exit 1
    fi
}

# Функция проверки зависимостей
check_dependencies() {
    log "INFO" "Проверяем зависимости..."
    
    local missing_deps=()
    
    # Проверяем необходимые команды (L2TP-only: ipsec/strongswan не требуются)
    local required_commands=("systemctl" "ip" "ping" "iptables")
    
    for cmd in "${required_commands[@]}"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing_deps+=("$cmd")
        fi
    done
    
    # xl2tpd — отдельно, т.к. это демон, а не команда в PATH
    if ! systemctl list-unit-files | grep -q 'xl2tpd.service'; then
        log "WARN" "Служба xl2tpd не установлена. Установите: apt install -y xl2tpd"
    fi
    
    if [[ ${#missing_deps[@]} -gt 0 ]]; then
        log "ERROR" "Отсутствуют необходимые зависимости: ${missing_deps[*]}"
        log "INFO" "Установите их с помощью:"
        log "INFO" "  apt update && apt install -y xl2tpd iptables-persistent netfilter-persistent"
        exit 1
    fi
    
    log "INFO" "Все зависимости найдены"
}

# Функция создания директорий
create_directories() {
    log "INFO" "Создаем директории..."
    
    mkdir -p "$INSTALL_DIR"
    mkdir -p "/var/log"
    mkdir -p "/etc/iptables"
    
    log "INFO" "Директории созданы"
}

# Функция копирования файлов (tunnel-config.conf не копируем — создаётся в write_tunnel_config)
copy_files() {
    log "INFO" "Копируем файлы..."
    
    cp "$SCRIPT_DIR/l2tp-tunnel-restore.sh" "$INSTALL_DIR/"
    cp "$SCRIPT_DIR/l2tp-tunnel-monitor.sh" "$INSTALL_DIR/"
    cp "$SCRIPT_DIR/l2tp-tunnel-status.sh" "$INSTALL_DIR/"
    cp "$SCRIPT_DIR/l2tp-tunnel-diagnostic.sh" "$INSTALL_DIR/"
    cp "$SCRIPT_DIR/l2tp-tunnel-debug.sh" "$INSTALL_DIR/"
    cp "$SCRIPT_DIR/quick-check.sh" "$INSTALL_DIR/"
    cp "$SCRIPT_DIR/test-fixes.sh" "$INSTALL_DIR/"
    if [[ -f "$SCRIPT_DIR/tunnel-config.conf" ]] && [[ "$INSTALL_SKIP_QUESTIONS" == "true" ]] && [[ ! -f "$INSTALL_DIR/tunnel-config.conf" ]]; then
        cp "$SCRIPT_DIR/tunnel-config.conf" "$INSTALL_DIR/"
    fi
    
    chmod +x "$INSTALL_DIR/l2tp-tunnel-restore.sh"
    chmod +x "$INSTALL_DIR/l2tp-tunnel-monitor.sh"
    chmod +x "$INSTALL_DIR/l2tp-tunnel-status.sh"
    chmod +x "$INSTALL_DIR/l2tp-tunnel-diagnostic.sh"
    chmod +x "$INSTALL_DIR/l2tp-tunnel-debug.sh"
    chmod +x "$INSTALL_DIR/quick-check.sh"
    chmod +x "$INSTALL_DIR/test-fixes.sh"
    [[ -f "$INSTALL_DIR/tunnel-config.conf" ]] && chmod 644 "$INSTALL_DIR/tunnel-config.conf"
    
    chown -R "$SERVICE_USER:$SERVICE_GROUP" "$INSTALL_DIR"
    log "INFO" "Файлы скопированы"
}

# Функция установки systemd сервисов
install_services() {
    log "INFO" "Устанавливаем systemd сервисы..."
    
    # Копируем файлы сервисов
    cp "$SCRIPT_DIR/l2tp-tunnel-restore.service" "/etc/systemd/system/"
    cp "$SCRIPT_DIR/l2tp-tunnel-monitor.service" "/etc/systemd/system/"
    
    # Перезагружаем systemd
    systemctl daemon-reload
    
    # Включаем сервисы
    systemctl enable l2tp-tunnel-restore.service
    systemctl enable l2tp-tunnel-monitor.service
    
    log "INFO" "Сервисы установлены и включены"
}

# Функция настройки iptables
setup_iptables() {
    log "INFO" "Настраиваем iptables..."
    
    # Создаем базовые правила если их нет
    if [[ ! -f "/etc/iptables/rules.v4" ]]; then
        log "INFO" "Создаем базовые правила iptables"
        cat > "/etc/iptables/rules.v4" << 'EOF'
# Generated by L2TP Tunnel Restore
*filter
:INPUT ACCEPT [0:0]
:FORWARD ACCEPT [0:0]
:OUTPUT ACCEPT [0:0]
COMMIT

*nat
:PREROUTING ACCEPT [0:0]
:INPUT ACCEPT [0:0]
:OUTPUT ACCEPT [0:0]
:POSTROUTING ACCEPT [0:0]
COMMIT
EOF
    fi
    
    # Включаем загрузку правил при старте
    if ! systemctl is-enabled netfilter-persistent >/dev/null 2>&1; then
        systemctl enable netfilter-persistent
    fi
    
    log "INFO" "iptables настроен"
}

# Функция создания cron задачи для мониторинга
setup_cron() {
    log "INFO" "Настраиваем cron для периодических проверок..."
    
    # Создаем cron задачу для ежедневной проверки в 3:00
    cat > "/etc/cron.d/l2tp-tunnel-check" << EOF
# L2TP Tunnel Health Check
0 3 * * * root $INSTALL_DIR/l2tp-tunnel-restore.sh >> /var/log/l2tp-tunnel-cron.log 2>&1
EOF
    
    chmod 644 "/etc/cron.d/l2tp-tunnel-check"
    
    log "INFO" "Cron настроен"
}

# Функция настройки логирования
setup_logging() {
    log "INFO" "Настраиваем логирование..."
    
    # Создаем logrotate конфигурацию
    cat > "/etc/logrotate.d/l2tp-tunnel" << EOF
/var/log/l2tp-tunnel*.log {
    daily
    missingok
    rotate 30
    compress
    delaycompress
    notifempty
    create 644 root root
    postrotate
        systemctl reload l2tp-tunnel-monitor.service > /dev/null 2>&1 || true
    endscript
}
EOF
    
    log "INFO" "Логирование настроено"
}

# Функция тестирования установки
test_installation() {
    log "INFO" "Тестируем установку..."
    
    if [[ ! -f "$INSTALL_DIR/tunnel-config.conf" ]]; then
        log "ERROR" "Конфиг $INSTALL_DIR/tunnel-config.conf не найден (должен быть создан при установке)"
        return 1
    fi
    
    if [[ ! -f "$INSTALL_DIR/l2tp-tunnel-restore.sh" ]]; then
        log "ERROR" "Основной скрипт не найден"
        return 1
    fi
    
    if [[ ! -f "$INSTALL_DIR/l2tp-tunnel-status.sh" ]]; then
        log "ERROR" "Скрипт проверки статуса не найден"
        return 1
    fi
    
    if [[ ! -f "$INSTALL_DIR/l2tp-tunnel-diagnostic.sh" ]]; then
        log "ERROR" "Скрипт диагностики не найден"
        return 1
    fi
    
    # Проверяем сервисы
    if ! systemctl is-enabled l2tp-tunnel-restore.service >/dev/null 2>&1; then
        log "ERROR" "Сервис восстановления не включен"
        return 1
    fi
    
    # Тестируем синтаксис скриптов
    if ! bash -n "$INSTALL_DIR/l2tp-tunnel-restore.sh"; then
        log "ERROR" "Синтаксическая ошибка в основном скрипте"
        return 1
    fi
    
    if ! bash -n "$INSTALL_DIR/l2tp-tunnel-monitor.sh"; then
        log "ERROR" "Синтаксическая ошибка в скрипте мониторинга"
        return 1
    fi
    
    if ! bash -n "$INSTALL_DIR/l2tp-tunnel-status.sh"; then
        log "ERROR" "Синтаксическая ошибка в скрипте проверки статуса"
        return 1
    fi
    
    if ! bash -n "$INSTALL_DIR/l2tp-tunnel-diagnostic.sh"; then
        log "ERROR" "Синтаксическая ошибка в скрипте диагностики"
        return 1
    fi
    
    log "INFO" "Установка прошла успешно"
}

# Функция показа информации
show_info() {
    log "INFO" "=== Информация об установке ==="
    log "INFO" "Установочная директория: $INSTALL_DIR"
    log "INFO" "Конфигурационный файл: $INSTALL_DIR/tunnel-config.conf"
    log "INFO" "Лог файлы: /var/log/l2tp-tunnel*.log"
    log "INFO" ""
    log "INFO" "Управление сервисами:"
    log "INFO" "  systemctl start l2tp-tunnel-restore.service"
    log "INFO" "  systemctl start l2tp-tunnel-monitor.service"
    log "INFO" "  systemctl status l2tp-tunnel-restore.service"
    log "INFO" "  systemctl status l2tp-tunnel-monitor.service"
    log "INFO" ""
    log "INFO" "Ручной запуск:"
    log "INFO" "  $INSTALL_DIR/l2tp-tunnel-restore.sh"
    log "INFO" "  $INSTALL_DIR/l2tp-tunnel-status.sh"
    log "INFO" "  $INSTALL_DIR/l2tp-tunnel-diagnostic.sh"
    log "INFO" "  $INSTALL_DIR/l2tp-tunnel-debug.sh"
    log "INFO" "  $INSTALL_DIR/quick-check.sh"
    log "INFO" "  $INSTALL_DIR/test-fixes.sh"
    log "INFO" ""
    if [[ "$INSTALL_SKIP_QUESTIONS" != "true" ]]; then
        log "INFO" "Параметры заданы при установке. Для смены: $INSTALL_DIR/tunnel-config.conf, /etc/xl2tpd/xl2tpd.conf, /etc/ppp/options.xl2tpd"
    else
        log "INFO" "Использованы существующие параметры. Редактирование: $INSTALL_DIR/tunnel-config.conf"
    fi
}

# Основная функция
main() {
    log "INFO" "=== Установка L2TP Tunnel Restore (без IPSec), PROJECT11 — интерактивная настройка ==="
    
    check_root
    check_dependencies
    create_directories
    
    if ! apply_noninteractive_config "$@"; then
        interactively_ask_config
    fi
    copy_files
    write_tunnel_config
    setup_xl2tpd_ppp
    install_services
    setup_iptables
    setup_cron
    setup_logging
    
    if test_installation; then
        show_info
        log "INFO" "=== Установка завершена успешно ==="
    else
        log "ERROR" "=== Установка завершена с ошибками ==="
        exit 1
    fi
}

# Запуск основной функции
main "$@"

