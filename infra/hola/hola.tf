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

# La imagen de Ubuntu 24.04 más reciente (AWS publica su id en este parámetro)
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

# Cortafuegos: entra HTTP (80), sale todo
resource "aws_security_group" "web" {
  name        = "p7-hola-web"
  description = "HTTP para el ejemplo de la P7"

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# La máquina: al arrancar instala Docker y lanza un nginx con una página propia
resource "aws_instance" "hola" {
  ami                    = data.aws_ssm_parameter.ubuntu.value
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = "LabInstanceProfile"

  user_data = <<-EOF
    #!/bin/bash
    apt-get update
    apt-get install -y docker.io
    mkdir -p /srv/hola
    echo "<h1>Hola desde Terraform</h1><p>Creada el $(date)</p>" > /srv/hola/index.html
    docker run -d --restart unless-stopped -p 80:80 -v /srv/hola:/usr/share/nginx/html:ro nginx:alpine
  EOF

  tags = {
    Name = "p7-hola"
  }
}

output "url" {
  value = "http://${aws_instance.hola.public_ip}"
}
