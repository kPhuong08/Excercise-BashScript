#!/bin/bash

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

human_size() {
    local bytes="$1"
    local kib=$((1024))
    local mib=$((1024*1024))
    local gib=$((1024*1024*1024))
    if [ "$bytes" -ge $gib ]; then
        printf "%.2f GiB" "$(awk -v b="$bytes" 'BEGIN { printf("%0.2f", b/1073741824) }')"
    elif [ "$bytes" -ge $mib ]; then
        printf "%.2f MiB" "$(awk -v b="$bytes" 'BEGIN { printf("%0.2f", b/1048576) }')"
    elif [ "$bytes" -ge $kib ]; then
        printf "%.2f KiB" "$(awk -v b="$bytes" 'BEGIN { printf("%0.2f", b/1024) }')"
    else
        printf "%d B" "$bytes"
    fi
}

TARGET_DIR="${1:-$HOME/opencart}"

if [ ! -d "$TARGET_DIR" ]; then
    print_error "Thư mục không tồn tại: $TARGET_DIR"
    echo "Sử dụng: bash analytic.sh /đường/dẫn/tới/website"
    exit 1
fi

clear
print_header "BÁO CÁO PHÂN TÍCH CẤU TRÚC WEBSITE"
print_info "Thư mục: $TARGET_DIR"
echo ""

# Tổng hợp số lượng file và thư mục (loại trừ thư mục gốc bằng -mindepth 1)
print_info "[1/2] Thống kê tổng quan..."
TOTAL_FILES=$(find "$TARGET_DIR" -mindepth 1 -type f 2>/dev/null | wc -l | awk '{print $1}')
TOTAL_DIRS=$(find "$TARGET_DIR" -mindepth 1 -type d 2>/dev/null | wc -l | awk '{print $1}')

print_success "Tổng số file: $TOTAL_FILES"
print_success "Tổng số thư mục: $TOTAL_DIRS"
echo ""

# Phân bố loại file theo phần mở rộng
print_info "[2/2] Phân bố loại file theo phần mở rộng..."

# Thu thập dữ liệu: tên file và kích thước theo byte
TMP_FILE=$(mktemp)
trap 'rm -f "$TMP_FILE" "$TMP_SORTED" >/dev/null 2>&1' EXIT

if find "$TARGET_DIR" -type f -printf '%f\t%s\n' 1>"$TMP_FILE" 2>/dev/null; then
    :
else
    # Fallback nếu hệ thống find không hỗ trợ -printf
    : > "$TMP_FILE"
    find "$TARGET_DIR" -type f -print0 2>/dev/null | \
    while IFS= read -r -d '' f; do
        b=$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f" 2>/dev/null || echo 0)
        printf "%s\t%s\n" "$(basename "$f")" "$b"
    done >> "$TMP_FILE"
fi

TMP_AGG=$(mktemp)
awk -F '\t' '
    {
        name=$1; size=$2
        ext="(none)"
        # Xác định phần mở rộng:
        # - Dotfile như .env => env
        # - Tên có nhiều dấu chấm => phần sau dấu chấm cuối
        if (name ~ /^\./) {
            name2=name
            sub(/^\./, "", name2)
            if (name2 ~ /\./) {
                n=split(name2, a, /\./)
                ext=a[n]
            } else {
                ext=name2
            }
        } else if (name ~ /\./) {
            n=split(name, a, /\./)
            ext=a[n]
        } else {
            ext="(none)"
        }
        if (ext == "") ext="(none)"
        ext=tolower(ext)
        count[ext] += 1
        bytes[ext] += size
    }
    END {
        for (e in count) {
            printf "%s\t%d\t%d\n", e, count[e], bytes[e]
        }
    }
' "$TMP_FILE" > "$TMP_AGG"

# Sắp xếp theo tổng kích thước giảm dần
TMP_SORTED=$(mktemp)
sort -k3,3nr -k1,1 "$TMP_AGG" > "$TMP_SORTED"

# In bảng
printf "%-20s  %10s  %15s\n" "Phần mở rộng" "Số lượng" "Tổng kích thước"
printf "%-20s  %10s  %15s\n" "--------------------" "----------" "---------------"
while IFS=$'\t' read -r ext cnt bytes; do
    hs=$(human_size "$bytes")
    printf "%-20s  %10s  %15s\n" "$ext" "$cnt" "$hs"
done < "$TMP_SORTED"

echo ""
print_success "Hoàn tất phân tích."


