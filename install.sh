#!/bin/bash

# OpenCart One-Click Setup Script for Ubuntu 22.04
# Tự động cài đặt TẤT CẢ - Chỉ cần chạy 1 lần!

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_success() { echo -e "${GREEN}✓ $1${NC}"; }
print_error() { echo -e "${RED}✗ $1${NC}"; }
print_info() { echo -e "${YELLOW}➜ $1${NC}"; }
print_header() { echo -e "${BLUE}========================================${NC}"; echo -e "${BLUE}$1${NC}"; echo -e "${BLUE}========================================${NC}"; }

clear
print_header "OPENCART AUTO SETUP - UBUNTU 22.04"
echo ""

# Check if running as root
if [ "$EUID" -eq 0 ]; then 
    print_error "KHÔNG chạy script với sudo!"
    print_info "Chạy: bash setup.sh"
    exit 1
fi

OPENCART_DIR="$HOME/opencart"

# Step 1: Update system
print_info "[1/10] Cập nhật hệ thống..."
sudo apt update -qq
sudo DEBIAN_FRONTEND=noninteractive apt upgrade -y -qq
print_success "Đã cập nhật hệ thống"

# Step 2: Install prerequisites
print_info "[2/10] Cài đặt các gói cần thiết..."
sudo DEBIAN_FRONTEND=noninteractive apt install -y -qq \
    apt-transport-https \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    git \
    make \
    software-properties-common \
    wget
print_success "Đã cài đặt các gói cần thiết"

# Step 3: Install Docker
print_info "[3/10] Cài đặt Docker..."
if command -v docker &> /dev/null; then
    print_success "Docker đã có sẵn"
else
    sudo mkdir -p /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg 2>/dev/null
    
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
      $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
    
    sudo apt update -qq
    sudo DEBIAN_FRONTEND=noninteractive apt install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    
    print_success "Đã cài đặt Docker"
fi

# Step 4: Configure Docker
print_info "[4/10] Cấu hình Docker..."
sudo usermod -aG docker $USER
sudo systemctl enable docker --now
print_success "Đã cấu hình Docker"

# Step 5: Start Docker service
print_info "[5/10] Khởi động Docker service..."
sudo systemctl start docker
print_success "Docker đang chạy"

# Step 6: Clone OpenCart
print_info "[6/10] Tải OpenCart..."
if [ -d "$OPENCART_DIR" ]; then
    print_info "Thư mục opencart đã tồn tại, đang xóa..."
    rm -rf "$OPENCART_DIR"
fi
git clone --quiet https://github.com/opencart/opencart.git "$OPENCART_DIR"
print_success "Đã tải OpenCart"

# Step 7: Initialize project
print_info "[7/10] Khởi tạo project..."
cd "$OPENCART_DIR"
sudo -E make init > /dev/null 2>&1
print_success "Đã khởi tạo project"

# Step 8: Build images
print_info "[8/10] Build Docker images (2-5 phút)..."
sudo -E make build > /dev/null 2>&1
print_success "Đã build images"

# Step 9: Start services with Adminer
print_info "[9/10] Khởi động OpenCart + Adminer..."
sudo -E make up profiles="adminer" > /dev/null 2>&1
print_success "Đã khởi động services"

# Step 10: Wait for services
print_info "[10/10] Đợi services sẵn sàng..."
sleep 15

# Check if services are running
if sudo docker ps | grep -q "opencart"; then
    print_success "OpenCart đang chạy!"
else
    print_error "Có lỗi xảy ra. Kiểm tra logs: cd $OPENCART_DIR && sudo make logs"
    exit 1
fi

# Create quick access script
print_info "Tạo script quản lý nhanh..."
cat > "$HOME/opencart-manage.sh" << 'EOF'
#!/bin/bash
OPENCART_DIR="$HOME/opencart"
cd "$OPENCART_DIR"

case "$1" in
    start)
        echo "Khởi động OpenCart..."
        sudo make up profiles="adminer"
        echo "Xong! Truy cập http://localhost"
        ;;
    stop)
        echo "Dừng OpenCart..."
        sudo make down
        echo "Đã dừng!"
        ;;
    restart)
        echo "Khởi động lại OpenCart..."
        sudo make down
        sudo make up profiles="adminer"
        echo "Xong! Truy cập http://localhost"
        ;;
    logs)
        sudo make logs
        ;;
    status)
        sudo docker ps | grep opencart
        ;;
    *)
        echo "Sử dụng: opencart-manage {start|stop|restart|logs|status}"
        ;;
esac
EOF
chmod +x "$HOME/opencart-manage.sh"
print_success "Đã tạo script quản lý: ~/opencart-manage.sh"

# Create alias
if ! grep -q "alias opencart=" "$HOME/.bashrc"; then
    echo "alias opencart='$HOME/opencart-manage.sh'" >> "$HOME/.bashrc"
    print_success "Đã tạo alias 'opencart'"
fi

clear
print_header "🎉 CÀI ĐẶT HOÀN TẤT!"
echo ""
print_success "OpenCart:  http://localhost"
print_success "Adminer:   http://localhost:8080"
echo ""
print_info "Thông tin Database (dùng trong Adminer):"
echo "  Server:   mysql"
echo "  User:     opencart"
echo "  Pass:     opencart"
echo "  Database: opencart"
echo ""
print_info "Lệnh quản lý nhanh:"
echo "  ~/opencart-manage.sh start    - Khởi động"
echo "  ~/opencart-manage.sh stop     - Dừng"
echo "  ~/opencart-manage.sh restart  - Khởi động lại"
echo "  ~/opencart-manage.sh logs     - Xem logs"
echo "  ~/opencart-manage.sh status   - Kiểm tra trạng thái"
echo ""
print_info "Hoặc sau khi mở terminal mới, dùng:"
echo "  opencart start"
echo "  opencart stop"
echo "  opencart restart"
echo ""
print_header "Hãy mở trình duyệt và truy cập http://localhost"
echo ""