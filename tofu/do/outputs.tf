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
  value = local.enabled_ports
}

output "randomized_uuid" {
  value = random_id.suffix.hex
}
