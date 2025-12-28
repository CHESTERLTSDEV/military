#!/bin/bash
# ===================================================================
# Скрипт автоматической установки Military Sales Site на Ubuntu 22.04
# с Nginx, MongoDB, PM2 и SSL сертификатом Let's Encrypt
# ===================================================================

set -e  # Остановка при ошибке

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Функция для вывода
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# ===================================================================
# НАСТРОЙКИ - ИЗМЕНИТЕ ЭТИ ЗНАЧЕНИЯ!
# ===================================================================

# Ваш домен (например: ammu-nation.cc)
DOMAIN="ammu-nation.cc"

# Email для Let's Encrypt (для уведомлений о сертификате)
SSL_EMAIL="dardanellefrinklin@gmail.com"

# MongoDB настройки
MONGODB_VERSION="7.0"
MONGODB_USER="admin"
MONGODB_PASSWORD="81726354"
MONGODB_DATABASE="military_sales"

# Node.js версия
NODEJS_VERSION="18"

# Путь установки сайта
SITE_PATH="/var/www/military-site"

# ===================================================================
# ПРОВЕРКА ROOT ПРАВ
# ===================================================================

if [ "$EUID" -ne 0 ]; then 
    print_error "Запустите скрипт с правами root: sudo bash deploy-server.sh"
    exit 1
fi

print_success "Скрипт запущен с правами root"

# ===================================================================
# ПРОВЕРКА НАСТРОЕК
# ===================================================================

if [ "$DOMAIN" == "your-domain.com" ]; then
    print_error "Измените DOMAIN в скрипте на ваш реальный домен!"
    exit 1
fi

if [ "$SSL_EMAIL" == "your-email@example.com" ]; then
    print_error "Измените SSL_EMAIL в скрипте на ваш реальный email!"
    exit 1
fi

if [ "$MONGODB_PASSWORD" == "YOUR_SECURE_PASSWORD_HERE" ]; then
    print_error "Измените MONGODB_PASSWORD на надёжный пароль!"
    exit 1
fi

print_info "Домен: $DOMAIN"
print_info "Email: $SSL_EMAIL"
print_info "Путь: $SITE_PATH"
echo ""

# ===================================================================
# 1. ОБНОВЛЕНИЕ СИСТЕМЫ
# ===================================================================

print_info "Обновление системы..."
apt update -y
apt upgrade -y
print_success "Система обновлена"

# ===================================================================
# 2. УСТАНОВКА БАЗОВЫХ ПАКЕТОВ
# ===================================================================

print_info "Установка базовых пакетов..."
apt install -y curl wget git ufw build-essential software-properties-common gnupg2
print_success "Базовые пакеты установлены"

# ===================================================================
# 3. УСТАНОВКА NODE.JS
# ===================================================================

print_info "Установка Node.js ${NODEJS_VERSION}..."
curl -fsSL https://deb.nodesource.com/setup_${NODEJS_VERSION}.x | bash -
apt install -y nodejs
node --version
npm --version
print_success "Node.js установлен"

# ===================================================================
# 4. УСТАНОВКА MONGODB
# ===================================================================

print_info "Установка MongoDB ${MONGODB_VERSION}..."

# Импорт ключа MongoDB
curl -fsSL https://www.mongodb.org/static/pgp/server-${MONGODB_VERSION}.asc | \
    gpg --dearmor -o /usr/share/keyrings/mongodb-server-${MONGODB_VERSION}.gpg

# Добавление репозитория
echo "deb [ arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-${MONGODB_VERSION}.gpg ] https://repo.mongodb.org/apt/ubuntu jammy/mongodb-org/${MONGODB_VERSION} multiverse" | \
    tee /etc/apt/sources.list.d/mongodb-org-${MONGODB_VERSION}.list

# Установка
apt update -y
apt install -y mongodb-org

# Запуск и автозапуск
systemctl start mongod
systemctl enable mongod

print_success "MongoDB установлен и запущен"

# Создание пользователя MongoDB
print_info "Создание пользователя MongoDB..."
sleep 3  # Ждём запуска MongoDB

mongosh <<EOF
use admin
db.createUser({
  user: "${MONGODB_USER}",
  pwd: "${MONGODB_PASSWORD}",
  roles: [{ role: "userAdminAnyDatabase", db: "admin" }, "readWriteAnyDatabase"]
})
use ${MONGODB_DATABASE}
db.createUser({
  user: "${MONGODB_USER}",
  pwd: "${MONGODB_PASSWORD}",
  roles: [{ role: "readWrite", db: "${MONGODB_DATABASE}" }]
})
EOF

# Включение аутентификации MongoDB
print_info "Настройка безопасности MongoDB..."
cat > /etc/mongod.conf <<EOF
storage:
  dbPath: /var/lib/mongodb
  journal:
    enabled: true

systemLog:
  destination: file
  logAppend: true
  path: /var/log/mongodb/mongod.log

net:
  port: 27017
  bindIp: 127.0.0.1

processManagement:
  timeZoneInfo: /usr/share/zoneinfo

security:
  authorization: enabled
EOF

systemctl restart mongod
print_success "MongoDB настроен с аутентификацией"

# ===================================================================
# 5. УСТАНОВКА PM2
# ===================================================================

print_info "Установка PM2..."
npm install -g pm2
pm2 startup systemd -u root --hp /root
print_success "PM2 установлен"

# ===================================================================
# 6. УСТАНОВКА NGINX
# ===================================================================

print_info "Установка Nginx..."
apt install -y nginx
systemctl start nginx
systemctl enable nginx
print_success "Nginx установлен"

# ===================================================================
# 7. НАСТРОЙКА FIREWALL (UFW)
# ===================================================================

print_info "Настройка firewall..."
ufw --force enable
ufw default deny incoming
ufw default allow outgoing
ufw allow ssh
ufw allow 'Nginx Full'
ufw allow 80/tcp
ufw allow 443/tcp
print_success "Firewall настроен"

# ===================================================================
# 8. СОЗДАНИЕ ДИРЕКТОРИИ САЙТА
# ===================================================================

print_info "Создание директории сайта..."
mkdir -p $SITE_PATH
print_success "Директория создана: $SITE_PATH"

# ===================================================================
# 9. НАСТРОЙКА NGINX
# ===================================================================

print_info "Настройка Nginx для домена $DOMAIN..."

cat > /etc/nginx/sites-available/$DOMAIN <<'NGINX_CONFIG'
server {
    listen 80;
    listen [::]:80;
    server_name DOMAIN_PLACEHOLDER www.DOMAIN_PLACEHOLDER;

    # Перенаправление на HTTPS (после получения сертификата)
    # return 301 https://$server_name$request_uri;

    # Временная конфигурация для получения SSL
    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }

    location / {
        proxy_pass http://localhost:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
        
        # Таймауты
        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }

    # Кэширование статических файлов
    location ~* \.(jpg|jpeg|png|gif|ico|css|js|svg|woff|woff2|ttf|eot)$ {
        proxy_pass http://localhost:3000;
        proxy_cache_valid 200 30d;
        expires 30d;
        add_header Cache-Control "public, immutable";
    }

    # Gzip сжатие
    gzip on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 6;
    gzip_types text/plain text/css text/xml text/javascript application/json application/javascript application/xml+rss application/rss+xml font/truetype font/opentype application/vnd.ms-fontobject image/svg+xml;

    # Безопасность
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;

    # Логи
    access_log /var/log/nginx/military-site-access.log;
    error_log /var/log/nginx/military-site-error.log;
}
NGINX_CONFIG

# Замена плейсхолдера на реальный домен
sed -i "s/DOMAIN_PLACEHOLDER/$DOMAIN/g" /etc/nginx/sites-available/$DOMAIN

# Активация конфигурации
ln -sf /etc/nginx/sites-available/$DOMAIN /etc/nginx/sites-enabled/
rm -f /etc/nginx/sites-enabled/default

# Проверка конфигурации
nginx -t

# Перезагрузка Nginx
systemctl reload nginx

print_success "Nginx настроен для домена $DOMAIN"

# ===================================================================
# 10. УСТАНОВКА CERTBOT И ПОЛУЧЕНИЕ SSL
# ===================================================================

print_info "Установка Certbot для Let's Encrypt..."
apt install -y certbot python3-certbot-nginx

print_info "Получение SSL сертификата для $DOMAIN..."
print_warning "ВАЖНО: Убедитесь, что DNS записи для $DOMAIN указывают на IP этого сервера!"
echo ""
read -p "Нажмите Enter когда DNS будет настроен, или Ctrl+C для отмены..."

# Получение сертификата
certbot --nginx -d $DOMAIN -d www.$DOMAIN \
    --non-interactive \
    --agree-tos \
    --email $SSL_EMAIL \
    --redirect

# Автообновление сертификата
systemctl enable certbot.timer
systemctl start certbot.timer

print_success "SSL сертификат установлен"

# ===================================================================
# 11. СОЗДАНИЕ .ENV ФАЙЛА
# ===================================================================

print_info "Создание .env файла..."

cat > $SITE_PATH/.env <<ENV_FILE
# MongoDB Connection
MONGODB_URI=mongodb://${MONGODB_USER}:${MONGODB_PASSWORD}@localhost:27017/${MONGODB_DATABASE}?authSource=admin

# Server Settings
PORT=3000
NODE_ENV=production
FRONTEND_URL=https://${DOMAIN}

# JWT Secret (сгенерирован автоматически)
JWT_SECRET=$(openssl rand -base64 32)

# Session Secret (сгенерирован автоматически)
SESSION_SECRET=$(openssl rand -base64 32)

# Telegram Bot (настройте позже)
TELEGRAM_BOT_TOKEN=your_bot_token_here
TELEGRAM_CHANNEL_ID=your_channel_id_here
TELEGRAM_USE_POLLING=false
ENV_FILE

chmod 600 $SITE_PATH/.env
print_success ".env файл создан"

# ===================================================================
# 12. СОЗДАНИЕ ИНСТРУКЦИИ ПО ДЕПЛОЮ
# ===================================================================

cat > $SITE_PATH/DEPLOY_INSTRUCTIONS.txt <<INSTRUCTIONS
===================================================================
ИНСТРУКЦИИ ПО ДЕПЛОЮ САЙТА
===================================================================

Сервер настроен и готов к работе!

СЛЕДУЮЩИЕ ШАГИ:

1. ЗАГРУЗИТЕ ФАЙЛЫ САЙТА на сервер:
   
   На вашем локальном компьютере:
   scp -r /path/to/your/site/* root@${DOMAIN}:${SITE_PATH}/

   ИЛИ используйте Git:
   cd ${SITE_PATH}
   git clone your-repository-url .

2. УСТАНОВИТЕ ЗАВИСИМОСТИ:
   
   cd ${SITE_PATH}
   npm install
   
   cd ${SITE_PATH}/backend
   npm install

3. СОЗДАЙТЕ ИНДЕКСЫ MONGODB:
   
   cd ${SITE_PATH}/backend
   node create-indexes.js

4. ЗАПУСТИТЕ СЕРВЕР ЧЕРЕЗ PM2:
   
   cd ${SITE_PATH}/backend
   pm2 start server.js --name military-backend
   pm2 save
   pm2 startup

5. ПРОВЕРЬТЕ СТАТУС:
   
   pm2 status
   pm2 logs military-backend

6. НАСТРОЙТЕ TELEGRAM BOT (опционально):
   
   Отредактируйте ${SITE_PATH}/.env
   Добавьте TELEGRAM_BOT_TOKEN и TELEGRAM_CHANNEL_ID
   Затем: pm2 restart military-backend

===================================================================
ПОЛЕЗНЫЕ КОМАНДЫ:
===================================================================

# Логи сервера
pm2 logs military-backend

# Перезапуск сервера
pm2 restart military-backend

# Остановка сервера
pm2 stop military-backend

# Логи Nginx
tail -f /var/log/nginx/military-site-error.log

# Проверка MongoDB
mongosh -u ${MONGODB_USER} -p ${MONGODB_PASSWORD} --authenticationDatabase admin

# Проверка SSL
certbot certificates

# Перезагрузка Nginx
nginx -t && systemctl reload nginx

===================================================================
ВАЖНЫЕ ФАЙЛЫ:
===================================================================

Сайт:          ${SITE_PATH}
.env:          ${SITE_PATH}/.env
Nginx config:  /etc/nginx/sites-available/${DOMAIN}
MongoDB config: /etc/mongod.conf
SSL certs:     /etc/letsencrypt/live/${DOMAIN}/

===================================================================
БЕЗОПАСНОСТЬ:
===================================================================

MongoDB пользователь: ${MONGODB_USER}
MongoDB пароль:       ${MONGODB_PASSWORD}
База данных:          ${MONGODB_DATABASE}

ВАЖНО: Сохраните эти данные в безопасном месте!

===================================================================
INSTRUCTIONS

print_success "Инструкции созданы: $SITE_PATH/DEPLOY_INSTRUCTIONS.txt"

# ===================================================================
# ЗАВЕРШЕНИЕ
# ===================================================================

print_success "================================"
print_success "УСТАНОВКА ЗАВЕРШЕНА!"
print_success "================================"
echo ""
print_info "Сервер настроен:"
echo "  ✅ Node.js $(node --version)"
echo "  ✅ MongoDB ${MONGODB_VERSION}"
echo "  ✅ PM2 $(pm2 --version)"
echo "  ✅ Nginx"
echo "  ✅ SSL сертификат для $DOMAIN"
echo ""
print_warning "СЛЕДУЮЩИЕ ШАГИ:"
echo "  1. Загрузите файлы сайта в $SITE_PATH"
echo "  2. Установите зависимости (npm install)"
echo "  3. Создайте индексы MongoDB"
echo "  4. Запустите сервер через PM2"
echo ""
print_info "Подробные инструкции: $SITE_PATH/DEPLOY_INSTRUCTIONS.txt"
echo ""
print_success "Ваш сайт будет доступен по адресу: https://$DOMAIN"


