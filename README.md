# L2TP Tunnel Restore (без IPSec) — PROJECT11

**PROJECT11** — ветка с **интерактивным установщиком**: параметры сети и учётная запись L2TP задаются в диалоге при установке. Остальная логика как в PROJECT7.

Автоматическое восстановление L2TP туннеля после перезагрузки сервера Ubuntu. **Режим L2TP-only** — без IPSec, совместим с блокировкой IPSec со стороны РКН. Подключение к MikroTik только по L2TP.

## Описание

Этот проект предоставляет комплексное решение для автоматического восстановления L2TP туннеля на сервере Ubuntu 24.04. Скрипт проверяет службу xl2tpd, поднимает L2TP-туннель через control-файл, настраивает маршрутизацию и правила iptables. **Strongswan/IPSec не используется.**

## Возможности

- ✅ Режим **L2TP-only** (без IPSec), работа при блокировке РКН
- ✅ Автоматическая проверка и перезапуск службы `xl2tpd`
- ✅ Запуск L2TP туннеля через control файл
- ✅ Проверка интерфейса `ppp0` и его IP адреса
- ✅ Тестирование связности пингом до шлюза
- ✅ Автоматическая настройка маршрутов до целевой сети
- ✅ Проверка и настройка правил iptables (MASQUERADE)
- ✅ Логирование всех операций
- ✅ Systemd сервисы для автозапуска
- ✅ Мониторинг состояния туннеля
- ✅ Интерактивная проверка состояния
- ✅ Быстрая диагностика с отчетами
- ✅ Проверка доступности L2TP сервера перед запуском
- ✅ Автоматические повторные попытки запуска
- ✅ Задержка запуска после перезагрузки системы
- ✅ Инструменты диагностики проблем автозапуска
- ✅ Настраиваемая конфигурация

## Структура проекта

```
PROJECT11/
├── l2tp-tunnel-restore.sh      # Основной скрипт восстановления
├── l2tp-tunnel-monitor.sh      # Скрипт мониторинга
├── l2tp-tunnel-status.sh       # Интерактивная проверка состояния
├── l2tp-tunnel-diagnostic.sh   # Быстрая диагностика
├── l2tp-tunnel-debug.sh        # Диагностика проблем автозапуска
├── quick-check.sh              # Быстрая проверка основных проблем
├── tunnel-config.conf          # Конфигурационный файл
├── l2tp-tunnel-restore.service # Systemd сервис восстановления
├── l2tp-tunnel-monitor.service # Systemd сервис мониторинга
├── install.sh                  # Интерактивный скрипт установки (вопросы при установке)
├── uninstall.sh                # Скрипт удаления
├── README.md                   # Документация
├── QUICK_START.md              # Быстрый старт
├── DEBUG_GUIDE.md              # Руководство по диагностике
└── OPTIMIZATION_GUIDE.md       # Руководство по оптимизации
```

## Требования

- Ubuntu 24.04 (или совместимая система)
- Права root
- Установленные пакеты:
  - `xl2tpd`
  - `iptables-persistent`
  - `netfilter-persistent`
- На стороне L2TP-сервера (MikroTik): отключена проверка/использование IPSec для данного L2TP-сервера

## Быстрая установка

1. **Скачайте проект** (или скопируйте папку PROJECT11):
   ```bash
   # если клонируете репо — перейдите в папку PROJECT11 после клонирования
   cd PROJECT11
   ```

2. **Запустите установку** — скрипт задаст параметры в диалоге:
   ```bash
   sudo bash install.sh
   ```
   Вводятся:
   - **Адрес сервера L2TP** (IP или домен)
   - **Имя и пароль пользователя L2TP** (учётная запись на сервере)
   - **IP шлюза в туннеле** (сторона сервера VPN, например 172.20.179.1)
   - **Целевая сеть за туннелем** (например 192.168.179.0/24)

   Установщик создаёт `/opt/l2tp-tunnel/tunnel-config.conf`, `/etc/xl2tpd/xl2tpd.conf` и `/etc/ppp/options.xl2tpd`.    Пароль хранится только в `options.xl2tpd` (chmod 600).

   **Неинтерактивная установка** (скрипты/CI):  
   `L2TP_INSTALL_NONINTERACTIVE=1 L2TP_SERVER=78.107.255.229 L2TP_USER=myuser L2TP_PASSWORD=... TUNNEL_GATEWAY=172.20.179.1 TARGET_NETWORK=192.168.179.0/24 sudo bash install.sh --non-interactive`

3. **При необходимости измените конфигурацию:**
   ```bash
   sudo nano /opt/l2tp-tunnel/tunnel-config.conf
   # учётные данные L2TP — в /etc/ppp/options.xl2tpd и /etc/xl2tpd/xl2tpd.conf
   ```

4. **Запустите сервисы:**
   ```bash
   sudo systemctl start l2tp-tunnel-restore.service
   sudo systemctl start l2tp-tunnel-monitor.service
   ```

## Ручная установка

### 1. Установка зависимостей

```bash
sudo apt update
sudo apt install -y xl2tpd iptables-persistent netfilter-persistent
```

### 2. Копирование файлов

```bash
sudo mkdir -p /opt/l2tp-tunnel
sudo cp l2tp-tunnel-restore.sh /opt/l2tp-tunnel/
sudo cp l2tp-tunnel-monitor.sh /opt/l2tp-tunnel/
sudo cp tunnel-config.conf /opt/l2tp-tunnel/
sudo chmod +x /opt/l2tp-tunnel/*.sh
```

### 3. Установка systemd сервисов

```bash
sudo cp l2tp-tunnel-restore.service /etc/systemd/system/
sudo cp l2tp-tunnel-monitor.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable l2tp-tunnel-restore.service
sudo systemctl enable l2tp-tunnel-monitor.service
```

## Конфигурация

Основные параметры настраиваются в файле `/opt/l2tp-tunnel/tunnel-config.conf`:

```bash
# Основные настройки
TUNNEL_INTERFACE="ppp0"
TUNNEL_GATEWAY="172.20.179.1"
TARGET_NETWORK="192.168.179.0/24"
L2TP_CONNECTION="razbudimir"

# Настройки логирования
LOG_FILE="/var/log/l2tp-tunnel-restore.log"
LOG_LEVEL="INFO"

# Настройки повторных попыток
MAX_RETRIES=1
PING_COUNT=10
PING_TIMEOUT=5
```

### 🚀 Улучшенный автозапуск

Скрипт теперь включает продвинутые возможности автозапуска:

**Автоматические повторные попытки:**
- Задержка запуска: 15 секунд после загрузки системы
- Максимум 3 попытки запуска при сбое
- Интервал между попытками: 30 секунд
- Автоматическая проверка доступности L2TP сервера

**Проверка доступности сервера:**
- Пинг до `main.razbudimir.com` (10 пакетов)
- Пинг до `78.107.255.229` (10 пакетов)
- Детальное логирование результатов проверки
- Отмена запуска при недоступности сервера

**Настройки в конфигурации:**
```bash
# Настройки автозапуска
STARTUP_DELAY=15          # Задержка запуска (секунды)
MAX_STARTUP_RETRIES=3     # Максимум попыток
STARTUP_RETRY_INTERVAL=30 # Интервал между попытками

# Настройки L2TP сервера
L2TP_SERVER_HOST="main.razbudimir.com"
L2TP_SERVER_IP="78.107.255.229"
```

### 🔧 Диагностика проблем автозапуска

Если туннель не поднимается после перезагрузки, используйте инструменты диагностики:

**Быстрая проверка:**
```bash
sudo /opt/l2tp-tunnel/quick-check.sh
```

**Детальная диагностика:**
```bash
sudo /opt/l2tp-tunnel/l2tp-tunnel-debug.sh
```

**Возможности диагностики:**
- Проверка статуса всех сервисов
- Анализ логов systemd и приложения
- Проверка конфигурации и файлов
- Тестирование автозапуска
- Генерация подробных отчетов
- Проверка доступности L2TP сервера

## Новые возможности

### 🔍 Интерактивная проверка состояния

Скрипт `l2tp-tunnel-status.sh` предоставляет удобный интерактивный интерфейс для проверки состояния туннеля:

```bash
# Интерактивный режим
sudo /opt/l2tp-tunnel/l2tp-tunnel-status.sh

# Быстрая диагностика
sudo /opt/l2tp-tunnel/l2tp-tunnel-status.sh --quick

# Проверка конкретного компонента
sudo /opt/l2tp-tunnel/l2tp-tunnel-status.sh --services
sudo /opt/l2tp-tunnel/l2tp-tunnel-status.sh --interface
sudo /opt/l2tp-tunnel/l2tp-tunnel-status.sh --connectivity
```

**Возможности:**
- Полная проверка всех компонентов
- Быстрая диагностика
- Проверка отдельных компонентов
- Просмотр логов
- Перезапуск туннеля
- Цветной вывод с индикаторами состояния

### 📊 Быстрая диагностика

Скрипт `l2tp-tunnel-diagnostic.sh` выполняет автоматическую диагностику и создает подробный отчет:

```bash
# Полная диагностика с выводом
sudo /opt/l2tp-tunnel/l2tp-tunnel-diagnostic.sh

# Тихий режим (только отчет)
sudo /opt/l2tp-tunnel/l2tp-tunnel-diagnostic.sh --report
```

**Возможности:**
- Автоматическая проверка всех компонентов
- Сбор системной информации
- Сбор сетевой информации
- Сбор логов
- Генерация подробного отчета
- Сохранение результатов в файлы

## Использование

### Ручной запуск

```bash
# Запуск восстановления туннеля
sudo /opt/l2tp-tunnel/l2tp-tunnel-restore.sh

# Интерактивная проверка состояния
sudo /opt/l2tp-tunnel/l2tp-tunnel-status.sh

# Быстрая диагностика
sudo /opt/l2tp-tunnel/l2tp-tunnel-diagnostic.sh

# Запуск мониторинга
sudo /opt/l2tp-tunnel/l2tp-tunnel-monitor.sh
```

### Управление сервисами

```bash
# Запуск сервисов
sudo systemctl start l2tp-tunnel-restore.service
sudo systemctl start l2tp-tunnel-monitor.service

# Остановка сервисов
sudo systemctl stop l2tp-tunnel-restore.service
sudo systemctl stop l2tp-tunnel-monitor.service

# Проверка статуса
sudo systemctl status l2tp-tunnel-restore.service
sudo systemctl status l2tp-tunnel-monitor.service

# Просмотр логов
sudo journalctl -u l2tp-tunnel-restore.service -f
sudo journalctl -u l2tp-tunnel-monitor.service -f
```

### Автозапуск при перезагрузке

Сервисы автоматически запускаются при загрузке системы благодаря systemd. Для проверки:

```bash
sudo systemctl is-enabled l2tp-tunnel-restore.service
sudo systemctl is-enabled l2tp-tunnel-monitor.service
```

## Логирование

Логи сохраняются в следующих файлах:

- `/var/log/l2tp-tunnel-restore.log` - основной лог восстановления
- `/var/log/l2tp-tunnel-monitor.log` - лог мониторинга
- `/var/log/l2tp-health-check.log` - лог проверок здоровья
- `journalctl -u l2tp-tunnel-*` - systemd логи

## Мониторинг

Скрипт мониторинга (`l2tp-tunnel-monitor.sh`) работает как отдельный сервис и:

- Проверяет состояние туннеля каждые 5 минут (настраивается)
- Автоматически восстанавливает туннель при сбоях
- Отправляет уведомления при критических сбоях
- Ведет детальные логи всех операций

## Устранение неполадок

### Проверка состояния туннеля

```bash
# Проверка интерфейса
ip link show ppp0

# Проверка IP адреса
ip addr show ppp0

# Проверка маршрутов
ip route show | grep 192.168.179

# Проверка iptables
iptables -t nat -L POSTROUTING | grep ppp0

# Тест связности
ping -c 5 172.20.179.1
```

### Просмотр логов

```bash
# Основные логи
tail -f /var/log/l2tp-tunnel-restore.log

# Логи systemd
journalctl -u l2tp-tunnel-restore.service --since "1 hour ago"

# Логи мониторинга
tail -f /var/log/l2tp-tunnel-monitor.log
```

### Перезапуск сервисов

```bash
# Перезапуск восстановления
sudo systemctl restart l2tp-tunnel-restore.service

# Перезапуск мониторинга
sudo systemctl restart l2tp-tunnel-monitor.service
```

## Безопасность

- Скрипты запускаются с правами root (необходимо для работы с сетевыми интерфейсами)
- Логи содержат чувствительную информацию - ограничьте доступ к ним
- Регулярно проверяйте логи на предмет подозрительной активности
- Используйте файрвол для ограничения доступа к серверу

## Производительность

- Минимальное потребление ресурсов
- Проверки выполняются каждые 5 минут
- Логи ротируются ежедневно
- Автоматическая очистка старых логов

## Поддержка

При возникновении проблем:

1. Проверьте логи: `tail -f /var/log/l2tp-tunnel-restore.log`
2. Проверьте статус сервисов: `systemctl status l2tp-tunnel-*`
3. Проверьте конфигурацию: `cat /opt/l2tp-tunnel/tunnel-config.conf`
4. Запустите скрипт вручную для диагностики

## Лицензия

MIT License

## Автор

PROJECT7 - Автоматизация L2TP туннелей (без IPSec)


