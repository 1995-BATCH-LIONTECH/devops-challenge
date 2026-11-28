locals {
  name_prefix = "intern-task"
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${local.name_prefix}-vpc"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${local.name_prefix}-igw"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.subnet_cidr
  map_public_ip_on_launch = true

  tags = {
    Name = "${local.name_prefix}-public-subnet"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${local.name_prefix}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "app" {
  name        = "${local.name_prefix}-sg"
  description = "Allow SSH from a specific CIDR and app port from anywhere"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH access from restricted CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_cidr]
  }

  ingress {
    description = "Application HTTP port"
    from_port   = var.app_port
    to_port     = var.app_port
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow outbound traffic for package/image setup"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${local.name_prefix}-sg"
  }
}

resource "aws_instance" "app" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  associate_public_ip_address = true
  user_data_replace_on_change = false

  user_data = <<-EOF
    #!/usr/bin/env bash
    set -euo pipefail

    export DEBIAN_FRONTEND=noninteractive

    # 1. Create non-root user with passwordless sudo
    if ! id -u "${var.app_user}" >/dev/null 2>&1; then
      useradd -m -s /bin/bash -G sudo "${var.app_user}"
    fi
    cat >/etc/sudoers.d/90-${var.app_user} <<'SUDOERS'
    ${var.app_user} ALL=(ALL) NOPASSWD:ALL
    SUDOERS
    chmod 0440 /etc/sudoers.d/90-${var.app_user}

    # 2. Install Docker and UFW host firewall
    apt-get update -y
    apt-get install -y --no-install-recommends ca-certificates curl docker.io ufw

    systemctl enable --now docker
    usermod -aG docker "${var.app_user}" || true

    # 3. Configure host firewall: allow SSH and app port only, block other incoming
    ufw default deny incoming
    ufw default allow outgoing
    ufw allow 22/tcp
    ufw allow ${var.app_port}/tcp
    ufw --force enable

    # 4. Write intern-task-app source and Dockerfile
    mkdir -p /opt/intern-task-app/app

    cat >/opt/intern-task-app/app/app.py <<'APPEOF'
    import http.server
    import os

    PORT = int(os.environ.get("PORT", "5000"))


    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/healthz":
                body = b"ok\n"
            else:
                body = b"hello from intern-task\n"
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, fmt, *args):
            pass


    if _name_ == "_main_":
        print(f"listening on 0.0.0.0:{PORT}", flush=True)
        http.server.HTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
    APPEOF

    cat >/opt/intern-task-app/Dockerfile <<'DOCKEREOF'
    FROM python:3.12-slim

    WORKDIR /app

    COPY app/app.py .

    ENV PORT=5000
    EXPOSE 5000

    CMD ["python", "app.py"]
    DOCKEREOF

    chown -R "${var.app_user}:${var.app_user}" /opt/intern-task-app

    # 5. Build Docker image
    docker build -t intern-task-app:local /opt/intern-task-app

    # 6. Create and enable systemd unit so container runs and survives reboots
    cat >/etc/systemd/system/intern-task-app.service <<SYSTEMDEOF
    [Unit]
    Description=Intern Task App Docker Container
    After=docker.service network-online.target
    Wants=docker.service network-online.target

    [Service]
    Type=simple
    Restart=always
    RestartSec=5
    ExecStartPre=-/usr/bin/docker rm -f intern-task-app
    ExecStart=/usr/bin/docker run --name intern-task-app -e PORT=${var.app_port} -p ${var.app_port}:${var.app_port} intern-task-app:local
    ExecStop=/usr/bin/docker stop intern-task-app

    [Install]
    WantedBy=multi-user.target
    SYSTEMDEOF

    systemctl daemon-reload
    systemctl enable --now intern-task-app.service
  EOF

  tags = {
    Name = "${local.name_prefix}-ec2"
  }
}