# Vega hbbs

基于 rustdesk-server 1.1.16（AGPL-3.0，© RustDesk 及贡献者）的修改版 hbbs。
修改：转发客户端自报的 IPv6 打洞地址（`socket_addr_v6`），使两端都有公网 IPv6 时可 P2P 直连。
构建见 `.github/workflows/vega-server.yml`。不代表 RustDesk 官方。
