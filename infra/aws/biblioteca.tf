terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# ---------- Lo que cambia de un alumno a otro (valores en terraform.tfvars)
variable "repositorio" {
  description = "Tu repositorio de GitHub, usuario/nombre"
  type        = string
}

variable "sg_produccion" {
  description = "Nombre del security group de tu EC2 de producción (el que la RDS deja entrar)"
  type        = string
  default     = "aula-ec2-sg"                # convención de nombres del curso
}

variable "nombre_runner" {
  description = "Nombre con el que aparecerá el runner en GitHub"
  type        = string
  default     = "aula-ec2-terraform"
}

variable "runner_token" {
  description = "Token de registro del runner (Settings → Actions → Runners). Caduca en 1 hora"
  type        = string
  sensitive   = true
}

# ---------- Lo que ya existe y se reutiliza (data: se lee, no se crea)
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

data "aws_security_group" "produccion" {
  name = var.sg_produccion
}

# ---------- Lo que se crea
resource "aws_instance" "produccion" {
  ami                    = data.aws_ssm_parameter.ubuntu.value
  instance_type          = "t3.small"
  key_name               = "vockey"
  iam_instance_profile   = "LabInstanceProfile"
  vpc_security_group_ids = [data.aws_security_group.produccion.id]

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  # Al arrancar por primera vez: Docker, aws-cli y el runner registrado y en marcha
  user_data = <<-EOF
    #!/bin/bash
    set -euxo pipefail
    exec > /var/log/preparar-produccion.log 2>&1

    # 1. Docker (con docker compose) y aws-cli
    curl -fsSL https://get.docker.com | sh
    usermod -aG docker ubuntu
    snap install aws-cli --classic

    # 2. El runner de GitHub Actions, como usuario ubuntu
    ULTIMA=https://api.github.com/repos/actions/runner/releases/latest
    RUNNER=$(curl -fsSL $ULTIMA | grep -oP '"tag_name": "v\K[^"]+')
    mkdir -p /home/ubuntu/actions-runner
    cd /home/ubuntu/actions-runner
    DESCARGA=https://github.com/actions/runner/releases/download
    curl -fsSLo runner.tar.gz "$DESCARGA/v$RUNNER/actions-runner-linux-x64-$RUNNER.tar.gz"
    tar xzf runner.tar.gz
    rm runner.tar.gz
    ./bin/installdependencies.sh
    chown -R ubuntu:ubuntu /home/ubuntu/actions-runner
    sudo -u ubuntu ./config.sh --unattended --replace \
      --url "https://github.com/${var.repositorio}" \
      --token "${var.runner_token}" \
      --name "${var.nombre_runner}" \
      --labels produccion
    ./svc.sh install ubuntu
    ./svc.sh start
    echo "PRODUCCION PREPARADA"
  EOF

  # El token solo sirve para el primer arranque: si cambia, no hay que recrear la máquina
  lifecycle {
    ignore_changes = [user_data]
  }

  tags = {
    Name = "aula-ec2-terraform"
  }
}

output "ip" {
  value = aws_instance.produccion.public_ip
}

# El comando para conectarte con túnel desde tu PC: terraform output -raw tunel_lliurex (o tunel_windows)
locals {
  ip = aws_instance.produccion.public_ip
}

output "tunel_lliurex" {
  value = "ssh -i ~/Descargas/labsuser.pem -L 5000:localhost:5000 ubuntu@${local.ip}"
}

output "tunel_windows" {
  value = "ssh -i \"$HOME\\Downloads\\labsuser.pem\" -L 5000:localhost:5000 ubuntu@${local.ip}"
}
