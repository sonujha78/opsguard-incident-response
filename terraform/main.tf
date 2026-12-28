terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.6"
    }
  }
}

provider "docker" {}

resource "docker_network" "monitoring" {
  name = "opsguard-monitoring"
}

resource "docker_volume" "data" {
  for_each = toset(["prometheus", "grafana", "loki", "tempo"])
  name     = "opsguard-${each.key}-data"
}
