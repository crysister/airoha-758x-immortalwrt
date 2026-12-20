# Airoha AN758x Multi-Board Enablement Matrix

Status overview for the AN7581 / AN7583 targets in `target/linux/airoha`.

> **NPU Firmware Package Check**: Every AN7581 device target in `image/an7581.mk` that pulls NPU firmware uses `airoha-npu-firmware`. Zero `target/linux/airoha/` references remain to the legacy vendor package name `airoha-en7581-npu-firmware`.

| Board / Target | SoC | Wireless / WFO | DTS / Image Target | Status | Notes & Next Steps |
| --- | --- | --- | --- | --- | --- |
| **Gemtek XG2010G** (`gemtek_xg2010g`) | AN7581 | Headless PON prototype (no Wi-Fi radio) | `an7581-gemtek-xg2010g.dts` | Live-verified prototype | Lean OpenNPU + xPON + EN8811H/RTL826x + LuCI stack. Includes `omcproxy` (patched with dual-VLAN `igmp_uplink` and `WRONGVIF`/`WRONGMIF` handling) for IPTV v2 out of the box. Out-of-the-box IPv6 defaults provided by `98-airoha-ipv6-defaults` (using `odhcpd` 2026.12.05 `ra_flags` M+O). |
| **Gemtek XR1710G** (`gemtek_xr1710g-ubi`) | AN7581 | MT7996 (Eagle, tri-band Wi-Fi 7) via `an7581-npu-mt7996.dtsi` | `an7581-gemtek_xr1710g-ubi.dts` | Mainline target ready | Shares `an7581-gemtek-common.dtsi` (`&npu` enabled, `airoha-npu-firmware`, `kmod-mt7996-firmware`, `wpad-basic-mbedtls`, `rtl826x-firmware`, `gemtek_prepare_factory` in `platform.sh`). Next: integrate `kmod-airoha-wfo` + verified Eagle WFO backend once register sequences are hardware-validated. |
| **H3C HM2004-DU** | AN7581 | FTTR carrier gateway | Pending (`an7581-h3c-hm2004-du.dts`) | Scaffolded | Compact 1 MiB `factory` UBI target and `pon_sn` identity offset (`0x60`) already defined in `base-files/etc/board.d/03_pon_data`. Next: add board DTS, `an7581/base-files/etc/board.d/{01_leds,02_network}`, `platform.sh` entry, `image/an7581.mk` device block, and optional `fttr` feed wiring. |
| **AN7583 EVB / Nokia XG-040G-MF** (`airoha_an7583-evb-multievb`, `nokia_xg-040g-mf*`) | AN7583 | MT7992 (Kite) WFO target | `an7583-evb-multievb.dts`, `an7583-nokia_xg-040g-mf*.dts` | Base target present | `an7583.dtsi` defines `&npu` (`airoha,an7583-npu`) and `npu_binary` reserved memory; `998` updates `airoha_xpon_owns_gdm2()` to match `airoha,an7583-xpon-mac`. Next: add `an7583` MT7992 NPU firmware selection, `kmod-airoha-wfo` package wiring, and hardware-verified Kite WED/PCIe backend ops. |

## Deferred Kernel Patches

- **L2TPv2/PPTP (`654`) & DS-Lite/6RD (`656`) flowtable offload**: Intentionally deferred rather than left uncompilable or causing regressions.
  1. **Missing prerequisite**: Linux 6.18.67 in this tree does not carry the `FLOW_DISSECTOR_KEY_PPPOE` hunk in `net/netfilter/nf_flow_table_offload.c` that `654` patches, and `656` depends on `654`'s `DEV_PATH_PPP_TUNNEL` / `ppp_encap_tun` additions.
  2. **Context drift**: `971-airoha-ppe-directional-dscp.patch` adds `u8 dscp` to `struct flow_offload_tuple`, and `965-netfilter-flowtable-neighbour-recovery.patch` modifies `flow_offload_work_add()`.
  3. **No PPE consumer yet**: `airoha_ppe_flow_offload_replace()` (`drivers/net/ethernet/airoha/airoha_ppe.c`) returns `-EOPNOTSUPP` for `FLOW_ACTION_TUNNEL_ENCAP` / `FLOW_ACTION_TUNNEL_DECAP`. Applying `654`/`656` before PPE tunnel support lands would bypass software flowtable forwarding (`return NF_ACCEPT`) and immediately tear down every tunnel flow on `-EOPNOTSUPP`.
  4. **Existing safety**: `998-net-airoha-xpon-dram-foe-evict-and-epon-etype.patch` already skips `airoha_ppe_foe_get_entry_hash()` for `PPE_PKT_TYPE_IPV4_DSLITE` and `PPE_PKT_TYPE_IPV6_6RD`.
  5. **Unblock path**: Implement PPE tunnel match/encap/decap actions in `airoha_ppe.c`, then rebase `654` and `656` onto Linux 6.18.67 + `960..967` + `971` + `998`.
