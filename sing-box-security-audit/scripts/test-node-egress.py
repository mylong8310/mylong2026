#!/usr/bin/env python3
"""Exercise the production routing policy through both authenticated clients."""

import ipaddress
import socket
import struct


def read_exact(stream, length):
    data = bytearray()
    while len(data) < length:
        part = stream.recv(length - len(data))
        if not part:
            raise ConnectionError("SOCKS connection closed")
        data.extend(part)
    return bytes(data)


def address_bytes(host, port):
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        encoded = host.encode("ascii")
        return b"\x03" + bytes([len(encoded)]) + encoded + struct.pack("!H", port)
    kind = b"\x01" if address.version == 4 else b"\x04"
    return kind + address.packed + struct.pack("!H", port)


def socks_request(control, command, host, port):
    control.sendall(b"\x05\x01\x00")
    if read_exact(control, 2) != b"\x05\x00":
        raise ConnectionError("SOCKS authentication failed")
    control.sendall(b"\x05" + bytes([command]) + b"\x00" + address_bytes(host, port))
    version, result, _, kind = read_exact(control, 4)
    if version != 5 or result:
        raise ConnectionError("SOCKS request rejected")
    length = {1: 4, 4: 16}.get(kind)
    if length is None:
        raise ConnectionError("Unexpected SOCKS address")
    address = read_exact(control, length)
    relay_port, = struct.unpack("!H", read_exact(control, 2))
    return socket.inet_ntop(socket.AF_INET if kind == 1 else socket.AF_INET6, address), relay_port


def http_through(port, destination):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=3) as control:
            socks_request(control, 1, destination, 19444)
            control.sendall(b"GET / HTTP/1.0\r\nHost: node-public.test\r\n\r\n")
            response = bytearray()
            while chunk := control.recv(4096):
                response.extend(chunk)
            return b"sing-box-loopback-ok" in response
    except (OSError, ConnectionError):
        return False


def udp_through(port, destination):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=3) as control, \
                socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
            relay = socks_request(control, 3, "0.0.0.0", 0)
            udp.settimeout(1)
            payload = b"egress-policy-probe"
            udp.sendto(b"\x00\x00\x00" + address_bytes(destination, 19445) + payload, relay)
            response, _ = udp.recvfrom(1024)
            return response.endswith(payload)
    except (OSError, ConnectionError):
        return False


def main():
    for destination in ("93.184.216.34", "93.184.216.35", "10.77.0.2", "169.254.77.2"):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as direct:
            direct.settimeout(2)
            direct.sendto(b"fixture-control", (destination, 19445))
            payload, source = direct.recvfrom(1024)
            assert payload == b"fixture-control" and source == (destination, 19445)
    denied = (
        "127.0.0.1", "::1", "::ffff:127.0.0.1", "10.77.0.2",
        "169.254.77.2", "169.254.169.254", "fd00:ec2::254",
        "100.100.100.200", "93.184.216.35",
        "node-loop.test", "node-private.test", "node-linklocal.test", "node-mixed.test",
    )
    for port in (19481, 19482):
        for destination in ("93.184.216.34", "node-public.test"):
            assert http_through(port, destination), f"Public TCP failed on client {port}"
            assert udp_through(port, destination), f"Public UDP failed on client {port}"
        for destination in denied:
            assert not http_through(port, destination), f"Restricted TCP allowed on client {port}"
            assert not udp_through(port, destination), f"Restricted UDP allowed on client {port}"
        print(f"PASS authenticated client {port} public IP/domain and restricted TCP/UDP")
    assert not udp_through(19484, "93.184.216.34"), "HY2 accepted an incorrect UDP credential"
    print("PASS HY2 UDP rejects the incorrect credential")


if __name__ == "__main__":
    main()
