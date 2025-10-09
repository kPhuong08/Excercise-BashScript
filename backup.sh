#!/usr/bin/env bash
set -e

# ====== CONFIGURATION ======
export BACKUP_DIR="/opt/backups"
export WEB_DIR="/var/www/html"
export TIMESTAMP=$(date +%F_%H-%M-%S)
export S3_BUCKET="s3://my-backup-bucket"
# ====== FUNCTIONS ======

install_aws_cli() {
    echo "=== [1/5] Checking AWS CLI installation ==="
    if ! command -v aws &> /dev/null; then
        echo "AWS CLI not found. Installing..."
        curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
        unzip -q awscliv2.zip
        sudo ./aws/install
        echo "AWS CLI installed successfully."
    else
        echo "AWS CLI already installed: $(aws --version)"
    fi
}

configure_aws_cli() {
    echo "=== [2/5] Checking AWS CLI configuration ==="
    if [ ! -f ~/.aws/credentials ]; then
        echo "No AWS credentials found. Please enter your credentials:"

        read -p "AWS Access Key ID: " ACCESS_KEY
        read -s -p "AWS Secret Access Key: " SECRET_KEY
        echo ""
        read -p "Default region name [ap-southeast-1]: " REGION
        REGION=${REGION:-ap-southeast-1}

        mkdir -p ~/.aws
        cat <<EOF > ~/.aws/credentials
[default]
aws_access_key_id=${ACCESS_KEY}
aws_secret_access_key=${SECRET_KEY}
EOF

        cat <<EOF > ~/.aws/config
[default]
region=${REGION}
output=json
EOF
        echo "AWS CLI configured successfully."
    else
        echo "AWS CLI already configured."
    fi
}

check_and_create_s3_bucket() {
    echo "=== [3/5] Checking S3 connection and bucket ==="
    BUCKET_NAME=$(echo "${S3_BUCKET}" | sed 's#s3://##')

    if [ -n "${AWS_ENDPOINT_URL}" ]; then
    echo "Checking connection to AWS S3..."
        if aws s3 ls ${S3_BUCKET} >/dev/null 2>&1; then
            echo "Bucket exists: ${S3_BUCKET}"
        else
            echo "⚠️ Bucket does not exist. Creating: ${BUCKET_NAME}"
            if aws s3 mb ${S3_BUCKET} --region $(aws configure get region) >/dev/null 2>&1; then
                echo "Bucket created successfully on AWS S3."
            else
                echo "Failed to create bucket on AWS S3. Check permissions or region."
                exit 1
            fi
        fi
    fi
}

backup_system() {
    echo "=== [4/5] Backing up system ==="
    mkdir -p ${BACKUP_DIR}

    echo "Choose backup type:"
    echo "1) Full backup"
    echo "2) Incremental backup"
    read -p "Select [1-2]: " choice

    case "$choice" in
        1)
            echo "Performing full backup..."
            tar -czf ${BACKUP_DIR}/full_backup_${TIMESTAMP}.tar.gz ${WEB_DIR} /etc/apache2 /etc/mysql /var/lib/mysql
            echo "Full backup created: ${BACKUP_DIR}/full_backup_${TIMESTAMP}.tar.gz"
            ;;
        2)
            echo "Performing incremental backup..."
            tar --listed-incremental=${BACKUP_DIR}/snapshot.file -czf ${BACKUP_DIR}/inc_backup_${TIMESTAMP}.tar.gz ${WEB_DIR}
            echo "Incremental backup created: ${BACKUP_DIR}/inc_backup_${TIMESTAMP}.tar.gz"
            ;;
        *)
            echo "Invalid choice."
            exit 1
            ;;
    esac
}

upload_to_s3() {
    echo "=== [5/5] Syncing backup to S3 ==="
    if [ -n "${AWS_ENDPOINT_URL}" ]; then
        aws s3 sync ${BACKUP_DIR} ${S3_BUCKET} --endpoint-url ${AWS_ENDPOINT_URL} --storage-class STANDARD
    else
        aws s3 sync ${BACKUP_DIR} ${S3_BUCKET} --storage-class STANDARD
    fi
    echo "Backup synced to ${S3_BUCKET}"
}

# ====== MAIN ======
install_aws_cli
configure_aws_cli
check_and_create_s3_bucket
backup_system
upload_to_s3

