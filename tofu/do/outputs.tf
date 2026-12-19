output "instance_ip" {
  value = digitalocean_droplet.vpn-factory-server.ipv4_address
}

output "outline_port" {
  value = local.outline_port
}

output "ovpn_port" {
  value = local.ovpn_port
}

output "randomized_ports" {
  value = length(local.enabled_ports) > 0 ? local.enabled_ports : null
}

output "randomized_uuid" {
  value = random_id.suffix.hex
}

output "outline" {
  value = var.outline
}

output "ovpn" {
  value = var.ovpn
}

output "xray" {
  value = var.xray
}

output "xray_port" {
  value = var.xray_port
}
