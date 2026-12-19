output "instance_ip" {
  value = aws_lightsail_static_ip.vpn-factory-ip.ip_address
}

output "randomized_ports" {
  value = [
    random_shuffle.vpn_ports.result[0],
    random_shuffle.vpn_ports.result[1]
  ]
}

output "randomized_uuid" {
  value = random_id.suffix.hex
}

output "xray" {
  value = var.xray
}

output "xray_port" {
  value = var.xray_port
}
