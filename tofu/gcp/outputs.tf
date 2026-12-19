output "instance_ip" {
  value = google_compute_instance.vpn-factory-server.network_interface[0].access_config[0].nat_ip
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
