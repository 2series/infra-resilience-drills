terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.region
}

variable "region" {
  description = "AWS region for the ephemeral cluster"
  type        = string
  default     = "eu-west-2"
}

variable "ami_id" {
  description = "Ubuntu 22.04/24.04 LTS AMI ID for the target region"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance size for control plane and workers"
  type        = string
  default     = "t3.medium"
}

variable "key_name" {
  description = "Existing SSH key pair name in AWS"
  type        = string
}

variable "node_count" {
  description = "Total cluster nodes (1 control plane + remaining workers)"
  type        = number
  default     = 3

  validation {
    condition     = var.node_count >= 2
    error_message = "node_count must be at least 2 (1 control plane + 1 worker)."
  }
}

resource "aws_instance" "k8s_nodes" {
  count         = var.node_count
  ami           = var.ami_id
  instance_type = var.instance_type
  key_name      = var.key_name

  tags = {
    Name        = count.index == 0 ? "k8s-cp-0" : "k8s-worker-${count.index}"
    Role        = count.index == 0 ? "control-plane" : "worker"
    Environment = "ephemeral-lab"
    ManagedBy   = "terraform"
  }
}

# Generate Ansible inventory directly from Terraform state so IPs are never duplicated
resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/inventory.ini"
  file_permission = "0644"
  content         = <<-EOT
    [control_plane]
    k8s-cp-0 ansible_host=${aws_instance.k8s_nodes[0].public_ip} private_ip=${aws_instance.k8s_nodes[0].private_ip}

    [workers]
    %{for i in range(1, var.node_count)~}
    k8s-worker-${i} ansible_host=${aws_instance.k8s_nodes[i].public_ip} private_ip=${aws_instance.k8s_nodes[i].private_ip}
    %{endfor~}

    [k8s:children]
    control_plane
    workers

    [k8s:vars]
    ansible_user=ubuntu
  EOT
}

output "node_public_ips" {
  description = "Public IPs of provisioned cluster nodes"
  value       = aws_instance.k8s_nodes[*].public_ip
}

output "inventory_path" {
  description = "Generated Ansible inventory path"
  value       = local_file.ansible_inventory.filename
}
