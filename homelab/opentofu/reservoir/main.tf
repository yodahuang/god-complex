terraform {
  required_version = ">= 1.9.0"

  required_providers {
    dsm = {
      source  = "registry.terraform.io/batonogov/synology-dsm"
      version = "~> 0.8"
    }
  }
}

variable "dsm_username" {
  type = string
}

variable "dsm_password" {
  type      = string
  sensitive = true
}

locals {
  # reservoir.tail6af63.ts.net. Use the tailnet IP to work without MagicDNS.
  dsm_url = "https://100.93.41.121:5001"
}

provider "dsm" {
  host     = local.dsm_url
  username = var.dsm_username
  password = var.dsm_password
  insecure = true
  timeout  = "10m"
}

# The DSM provider has no system proxy resource. Use the same API as DSM's
# Control Panel and read the settings back after applying them.
resource "terraform_data" "system_proxy" {
  depends_on = [dsm_container_project.mihomo]
  triggers_replace = {
    host   = "127.0.0.1"
    port   = "7890"
    script = filesha256("${path.module}/system_proxy.py")
  }

  provisioner "local-exec" {
    interpreter = ["python3"]
    command     = "${path.module}/system_proxy.py"
    environment = {
      DSM_BASE_URL   = local.dsm_url
      DSM_USERNAME   = var.dsm_username
      DSM_PASSWORD   = var.dsm_password
      DSM_PROXY_HOST = self.triggers_replace.host
      DSM_PROXY_PORT = self.triggers_replace.port
    }
  }
}

resource "dsm_container_project" "mihomo" {
  name              = "mihomo"
  share_path        = "/docker/mihomo"
  running           = true
  delete_on_destroy = false
  compose_yaml      = file("${path.module}/compose/mihomo.yaml")
}
