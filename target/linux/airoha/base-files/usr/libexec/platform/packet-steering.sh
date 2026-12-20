#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Packet steering and IRQ affinity tuning for Airoha AN7581 (4x Cortex-A53).
set -e

/usr/libexec/network/packet-steering.uc "$@"

# Determine online CPU count and bitmask; bail gracefully on UP kernels.
ncpus=0
for c in /sys/devices/system/cpu/cpu[0-9]*; do
	[ -d "$c" ] && ncpus=$((ncpus + 1))
done
[ "$ncpus" -lt 2 ] && exit 0

all_mask=$(( (1 << ncpus) - 1 ))
all_hex=$(printf '%x' "$all_mask")

steering_flows="$(uci -q get 'network.@globals[0].steering_flows' 2>/dev/null || true)"
case "$steering_flows" in
	''|*[!0-9]*) steering_flows=32768 ;;
esac

case "$1" in
	0)
		rps_hex="0"
		rfs_global=0
		rfs_queue=0
		;;
	2)
		rps_hex="$all_hex"
		rfs_global="$steering_flows"
		rfs_queue=4096
		;;
	""|1|*)
		rps_hex="$all_hex"
		rfs_global="$steering_flows"
		rfs_queue=4096
		;;
esac

if [ "$rfs_global" -eq 0 ]; then
	rfs_queue=0
elif [ "$rfs_queue" -gt "$rfs_global" ]; then
	rfs_queue="$rfs_global"
fi

# Distribute airoha_eth QDMA0/QDMA1 IRQ banks (airoha_eth.0..7) round-robin
# across online CPUs instead of piling every bank onto CPU0.
eth_irqs="$(awk '$NF ~ /^airoha[-_]eth\.[0-9]+$/ { sub(":", "", $1); print $1 }' /proc/interrupts)"
idx=0
for irq in $eth_irqs; do
	if [ "$1" = "0" ]; then
		irq_hex="$all_hex"
	else
		cpu=$((idx % ncpus))
		irq_hex=$(printf '%x' $((1 << cpu)))
	fi
	[ -w "/proc/irq/$irq/smp_affinity" ] && echo "$irq_hex" > "/proc/irq/$irq/smp_affinity" 2>/dev/null || true
	idx=$((idx + 1))
done

if [ -w /proc/sys/net/core/rps_sock_flow_entries ]; then
	echo "$rfs_global" > /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null || true
fi

# Configure physical LAN/WAN/PON netdevs (skipping stacked virtual devices).
for devpath in /sys/class/net/lan* /sys/class/net/eth* /sys/class/net/pon*; do
	[ -d "$devpath/queues" ] || continue
	is_stacked=0
	for low in "$devpath"/lower_*; do
		[ -e "$low" ] && is_stacked=1 && break
	done
	[ "$is_stacked" -eq 1 ] && continue

	dev="${devpath##*/}"
	q_rfs="$rfs_queue"
	case "$dev" in
		pon-oam*|pon-omci*) q_rfs=0 ;;
	esac

	for q in "$devpath"/queues/rx-*/rps_cpus; do
		[ -w "$q" ] && echo "$rps_hex" > "$q" 2>/dev/null || true
	done
	for q in "$devpath"/queues/rx-*/rps_flow_cnt; do
		[ -w "$q" ] && echo "$q_rfs" > "$q" 2>/dev/null || true
	done
done

# Steer PCIe Wi-Fi netdevs onto CPU1/CPU3 (0xa) by default to keep heavy GRO
# socket work off CPU0.
case "$1" in
	0)
		wifi_rps_hex="0"
		wifi_rfs_queue=0
		;;
	2)
		wifi_rps_hex="$all_hex"
		wifi_rfs_queue=4096
		;;
	""|1|*)
		wifi_rps_mask=$((0xa & all_mask))
		[ "$wifi_rps_mask" -eq 0 ] && wifi_rps_mask="$all_mask"
		wifi_rps_hex=$(printf '%x' "$wifi_rps_mask")
		wifi_rfs_queue=4096
		;;
esac
if [ "$rfs_global" -eq 0 ]; then
	wifi_rfs_queue=0
elif [ "$wifi_rfs_queue" -gt "$rfs_global" ]; then
	wifi_rfs_queue="$rfs_global"
fi

for driver in /sys/class/net/*/device/driver; do
	[ -L "$driver" ] || continue
	case "$(readlink "$driver")" in
		*/mt76*|*/mt79*|*/rtw89_*)
			devpath="${driver%/device/driver}"
			for q in "$devpath"/queues/rx-*/rps_cpus; do
				[ -w "$q" ] && echo "$wifi_rps_hex" > "$q" 2>/dev/null || true
			done
			for q in "$devpath"/queues/rx-*/rps_flow_cnt; do
				[ -w "$q" ] && echo "$wifi_rfs_queue" > "$q" 2>/dev/null || true
			done
			;;
	esac
done
