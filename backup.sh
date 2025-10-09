#!/usr/bin/env bash
set -e

# ====== CONFIGURATION ======
export BACKUP_DIR="/opt/backups"
export WEB_DIR="/var/www/html"
export TIMESTAMP=$(date +%F_%H-%M-%S)
export S3_BUCKET="s3://my-backup-bucket"
# ====== FUNCTIONS ======
check_dependencies() {
    echo "=== [0/5] Checking system dependencies ==="

    REQUIRED_PACKAGES=(curl unzip tar docker mariadb-client)

    for pkg in "${REQUIRED_PACKAGES[@]}"; do
        if ! dpkg -s "$pkg" >/dev/null 2>&1; then
            echo "Installing missing package: $pkg"
            sudo apt-get update -qq
            sudo apt-get install -y "$pkg"
        else
            echo "$pkg already installed"
        fi
    done

    # Check AWS CLI (special case because it's not via apt)
    if ! command -v aws &>/dev/null; then
        echo "AWS CLI not found. It will be installed in next step."
    else
        echo "AWS CLI available: $(aws --version)"
    fi

    echo "All dependencies are satisfied."
}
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
        read -p "Default region name [us-east-1]: " REGION
        REGION=${REGION:-us-east-1}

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
            echo "Bucket does not exist. Creating: ${BUCKET_NAME}"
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
    echo "=== [4/5] Backing up ==="
    mkdir -p ${BACKUP_DIR}
    sudo chmod 777 /opt/backups
    if sudo docker ps | grep -q "opencart"; then
        echo "Detected OpenCart running in Docker. Performing container backup..."
        
        # Backup database trong container MySQL
        #sudo docker exec opencart-mysql mysqldump -uopencart -popencart opencart > ${BACKUP_DIR}/db_${TIMESTAMP}.sql
        sudo docker exec opencart-mysql mysqldump -uopencart -popencart opencart | sudo tee ${BACKUP_DIR}/db_${TIMESTAMP}.sql > /dev/null

	# Detect MySQL container automatically
	#MYSQL_CONTAINER=$(sudo docker ps --format "{{.Names}}" | grep -E 'mysql|db' | head -n1)

	#if [ -z "$MYSQL_CONTAINER" ]; then
    	 # echo "No MySQL container found. Skipping DB dump."
	#else
    	 # echo "Dumping MySQL database from container: $MYSQL_CONTAINER"
    	  #sudo docker exec $MYSQL_CONTAINER mysqldump -uopencart -popencart opencart > ${BACKUP_DIR}/db_${TIMESTAMP}.sql
	#fi

     # Detect OpenCart web directory automatically
        WEB_SRC_DIR="/home/ubuntu/opencart/upload"
        if [ ! -d "$WEB_SRC_DIR" ]; then
            WEB_SRC_DIR="$(pwd)/opencart/upload"
        fi

        echo "Archiving OpenCart source from: $WEB_SRC_DIR"
        tar -czf ${BACKUP_DIR}/web_${TIMESTAMP}.tar.gz "$WEB_SRC_DIR"

        echo "Docker backup complete:"
        echo " - DB: ${BACKUP_DIR}/db_${TIMESTAMP}.sql"
        echo " - Web: ${BACKUP_DIR}/web_${TIMESTAMP}.tar.gz"

    else
        echo "No Docker OpenCart detected. Choose backup type:"
        echo "1) Full system backup"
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
    fi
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
check_dependencies
install_aws_cli
configure_aws_cli
check_and_create_s3_bucket
backup_system
upload_to_s3

