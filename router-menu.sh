#!/bin/sh
# Router menu for the TL-WR840N v5 (OpenWrt 19.07, BusyBox ash).
# Started at login from /etc/profile. Choose e (or press Ctrl-C) for a shell.

PENDING=/tmp/router-menu.pending        # configs saved here but not applied yet
RESET_FILE=/sys/kernel/debug/ieee80211/phy0/mt76/reset
RESET_SNAP=/tmp/router-menu.reset-snapshot
LEASES=/tmp/dhcp.leases
NOISE='did not acknowledge authentication response'
WIFI_IF=$(iw dev 2>/dev/null | awk '$1=="Interface"{print $2; exit}')
[ -n "$WIFI_IF" ] || WIFI_IF=wlan0

pause() {
	echo ""
	printf "Press Enter to continue..."
	read dummy
}

# confirm "question": true only for y/Y
confirm() {
	printf "%s (y/n): " "$1"
	read ans
	[ "$ans" = "y" ] || [ "$ans" = "Y" ]
}

# mark <config>: remember a config was saved but not applied yet
mark() {
	grep -qx "$1" "$PENDING" 2>/dev/null || echo "$1" >> "$PENDING"
}

# ---------- input checks ----------
is_num() { case "$1" in ''|*[!0-9]*|0?*) return 1 ;; esac; }
in_range() { is_num "$1" && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; }
is_mac() { echo "$1" | grep -qE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; }
norm_mac() { echo "$1" | tr 'A-F-' 'a-f:'; }
is_port() {
	case "$1" in
		*-*) in_range "${1%%-*}" 1 65535 && in_range "${1#*-}" 1 65535 ;;
		*) in_range "$1" 1 65535 ;;
	esac
}
is_ip() {
	case "$1" in ''|*[!0-9.]*|.*|*.|*..*) return 1 ;; esac
	ip_ifs=$IFS; IFS=.
	set -- $1
	IFS=$ip_ifs
	[ $# -eq 4 ] || return 1
	for ip_o in "$@"; do in_range "$ip_o" 0 255 || return 1; done
}
is_domain() {
	case "$1" in
		''|*[!a-z0-9.-]*|.*|-*|*.|*..*) return 1 ;;
		*.*) return 0 ;;
	esac
	return 1
}

# fmt_time <seconds> -> "3d 4h 5m"
fmt_time() {
	ft_s=${1%%.*}
	is_num "$ft_s" || { echo "?"; return; }
	ft_d=$((ft_s / 86400)); ft_h=$((ft_s % 86400 / 3600)); ft_m=$((ft_s % 3600 / 60))
	if [ $ft_d -gt 0 ]; then echo "${ft_d}d ${ft_h}h ${ft_m}m"
	elif [ $ft_h -gt 0 ]; then echo "${ft_h}h ${ft_m}m"
	else echo "${ft_m}m $((ft_s % 60))s"
	fi
}

# ---------- status header (main menu) ----------
status_header() {
	w_up=; w_upt=; w_ip=; w_proto=
	eval "$(ifstatus wan 2>/dev/null | jsonfilter -e 'w_up=@.up' -e 'w_upt=@.uptime' \
		-e 'w_ip=@["ipv4-address"][0].address' -e 'w_proto=@.proto' 2>/dev/null)"
	if [ "$w_up" = "1" ]; then
		echo " Internet : UP ($w_proto) $w_ip, up $(fmt_time "$w_upt")"
	else
		echo " Internet : DOWN (or connecting)"
	fi
	ch=$(iw dev "$WIFI_IF" info 2>/dev/null | awk '$1=="channel"{print "channel " $2 " (" $6 " MHz)"}')
	sta=$(iw dev "$WIFI_IF" station dump 2>/dev/null | grep -c '^Station')
	nl=$(grep -c . "$LEASES" 2>/dev/null)
	echo " Wi-Fi    : ${ch:-OFF}, ${sta:-0} on Wi-Fi, ${nl:-0} DHCP leases"
	up=$(cut -d' ' -f1 /proc/uptime)
	load=$(cut -d' ' -f1 /proc/loadavg)
	mem=$(awk '/^MemAvailable/{printf "%d", $2/1024}' /proc/meminfo)
	fl=$(df -k /overlay 2>/dev/null | awk 'END{print $(NF-2)}')
	echo " Router   : up $(fmt_time "$up"), load $load, RAM free ${mem} MB, flash free ${fl} KB"
	if [ -s "$PENDING" ]; then
		echo " NOT APPLIED YET: $(tr '\n' ' ' < "$PENDING")-> System Management > 1"
	fi
}

# ---------- shared pickers ----------
# list_leases: numbered DHCP leases (name, IP, MAC)
list_leases() {
	if [ -s "$LEASES" ]; then
		awk '{printf " %2d) %-18.18s %-15s %s\n", NR, ($4=="*" ? "-" : $4), $3, $2}' "$LEASES"
	else
		echo " (no DHCP leases)"
	fi
}

# pick_lease: shows leases, sets P_MAC P_IP P_NAME from a chosen number.
# Returns 1 if the user pressed Enter (type it yourself) or gave a bad number.
pick_lease() {
	P_MAC=; P_IP=; P_NAME=
	echo "Current DHCP leases:"
	list_leases
	printf "Lease number to use, or Enter to type it yourself: "
	read pick
	[ -n "$pick" ] || return 1
	if ! in_range "$pick" 1 "$(grep -c . "$LEASES" 2>/dev/null)"; then
		echo "Invalid number, type it yourself."
		return 1
	fi
	line=$(sed -n "${pick}p" "$LEASES")
	set -f; set -- $line; set +f
	P_MAC=$2; P_IP=$3
	[ "$4" = "*" ] || P_NAME=$4
}

# ---------- status screens ----------
show_devices() {
	echo ""
	echo "--- Connected Devices ---"
	iw dev "$WIFI_IF" station dump 2>/dev/null | awk -v L="$LEASES" '
		function t(s) {
			s = int(s)
			if (s >= 86400) return sprintf("%dd %dh", s / 86400, s % 86400 / 3600)
			if (s >= 3600) return sprintf("%dh %02dm", s / 3600, s % 3600 / 60)
			return sprintf("%dm %02ds", s / 60, s % 60)
		}
		function name(m) { return (m in nm && nm[m] != "*") ? nm[m] : "-" }
		BEGIN {
			while ((getline line < L) > 0)
				if (split(line, f, " ") >= 4) { ip[f[2]] = f[3]; nm[f[2]] = f[4]; ord[++cnt] = f[2] }
		}
		$1 == "Station" { mac = $2; macs[++w] = mac; next }
		$1 == "signal:" { sig[mac] = $2 " dBm" }
		$1 == "connected" && $2 == "time:" { con[mac] = $3 }
		END {
			printf "%-3s %-18s %-15s %-17s %-8s %s\n", "#", "Name", "IP", "MAC", "Signal", "Connected"
			for (i = 1; i <= w; i++) {
				m = macs[i]; seen[m] = 1
				printf "%-3d %-18.18s %-15s %-17s %-8s %s\n", i, name(m), (m in ip) ? ip[m] : "-", m, sig[m], t(con[m])
			}
			if (!w) print "    (nobody on Wi-Fi)"
			for (i = 1; i <= cnt; i++) {
				m = ord[i]
				if (m in seen) continue
				if (!o++) { print ""; print "DHCP lease but not on Wi-Fi now (wired, or left recently):" }
				printf "    %-18.18s %-15s %s\n", name(m), ip[m], m
			}
			printf "\n%d on Wi-Fi, %d DHCP leases\n", w, cnt
		}'
}

show_resets() {
	while true; do
		clear
		echo "--- Wi-Fi Driver Reset Counters (mt76, since boot) ---"
		if [ ! -r "$RESET_FILE" ]; then
			echo "Not available: $RESET_FILE not found."
			pause
			return
		fi
		echo "Router up $(fmt_time "$(cut -d' ' -f1 /proc/uptime)")"
		echo ""
		if [ -s "$RESET_SNAP" ]; then
			awk -F: -v S="$RESET_SNAP" '
				BEGIN {
					while ((getline l < S) > 0) {
						if (l ~ /^#/) { hdr = substr(l, 3); continue }
						split(l, a, ":"); k = a[1]; gsub(/^ +/, "", k); old[k] = a[2] + 0
					}
					printf "%24s  %6s  %s\n", "", "Now", "Change"
				}
				{
					k = $1; gsub(/^ +/, "", k); d = $2 - old[k]
					printf "%24s: %6d  %s\n", k, $2, (k in old) ? (d > 0 ? "+" d : (d < 0 ? d : "-")) : "?"
				}
				END { print ""; print "Change = since snapshot taken " hdr }' "$RESET_FILE"
		else
			cat "$RESET_FILE"
			echo ""
			echo "(No snapshot yet. Save one to see changes later; it lasts until reboot.)"
		fi
		echo ""
		echo "1- Save Snapshot Now (to compare against later)"
		echo "0- Back"
		printf "Enter your choice [1]: "
		read choice
		case $choice in
			1)
				if [ -s "$RESET_SNAP" ] && ! confirm "Replace the existing snapshot?"; then
					continue
				fi
				{
					echo "# $(date '+%Y-%m-%d %H:%M %Z'), router up $(fmt_time "$(cut -d' ' -f1 /proc/uptime)")"
					cat "$RESET_FILE"
				} > "$RESET_SNAP"
				echo "Snapshot saved."
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

log_menu() {
	while true; do
		clear
		echo "=========================================================="
		echo "                      System Logs                         "
		echo "=========================================================="
		echo "1- Recent Logs (auth noise hidden)"
		echo "2- Wi-Fi / Driver Messages Only"
		echo "3- Follow Live (auth noise hidden, Ctrl-C to stop)"
		echo "4- Search Logs"
		echo "5- Recent Logs, Unfiltered"
		echo "0- Back"
		echo "=========================================================="
		printf "Enter your choice [1-5]: "
		read choice
		case $choice in
			1)
				echo ""
				echo "--- Last 30 Log Entries (auth noise hidden) ---"
				logread | grep -vF "$NOISE" | tail -n 30
				echo "($(logread | grep -cF "$NOISE") '$NOISE' lines hidden)"
				pause
				;;
			2)
				echo ""
				echo "--- Last 30 Wi-Fi / Driver Messages ---"
				logread | grep -iE 'hostapd|mt76|mt7603|wlan0|phy0|ieee80211' | grep -vF "$NOISE" | tail -n 30
				pause
				;;
			3)
				echo ""
				echo "--- Live Log (Ctrl-C to return to the menu) ---"
				trap 'echo' INT
				logread -f | grep -vF "$NOISE"
				trap - INT
				pause
				;;
			4)
				echo ""
				printf "Search for (any case): "
				read -r pat
				if [ -n "$pat" ]; then
					echo "--- Last 30 Matches ---"
					logread | grep -iF -- "$pat" | tail -n 30
				fi
				pause
				;;
			5)
				echo ""
				echo "--- Last 30 System Log Entries ---"
				logread | tail -n 30
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

status_menu() {
	while true; do
		clear
		echo "=========================================================="
		echo "               Status & Diagnostics Menu                  "
		echo "=========================================================="
		echo "1- System Information (Uptime, Memory, Storage)"
		echo "2- WAN Status (Internet IP)"
		echo "3- Connected Devices (Names, Signal, Time)"
		echo "4- Live Wi-Fi Client Stats"
		echo "5- Network Interface Stats (Tx/Rx)"
		echo "6- Ping / Traceroute Test"
		echo "7- View System Logs"
		echo "8- Wi-Fi Driver Reset Counters"
		echo "0- Back to Main Menu"
		echo "=========================================================="
		printf "Enter your choice [1-8]: "
		read choice

		case $choice in
			1)
				echo ""
				echo "--- System Uptime ---"
				uptime
				echo ""
				echo "--- Memory Usage ---"
				free
				echo ""
				echo "--- Storage Usage ---"
				df -h
				pause
				;;
			2)
				echo ""
				echo "--- WAN Status ---"
				wan_ip=$(ifconfig pppoe-wan 2>/dev/null | grep 'inet addr')
				if [ -n "$wan_ip" ]; then
					echo "PPPoE Connected!"
					echo "$wan_ip"
					w_upt=$(ifstatus wan 2>/dev/null | jsonfilter -e '@.uptime' 2>/dev/null)
					[ -n "$w_upt" ] && echo "Connected for $(fmt_time "$w_upt")"
				else
					echo "Checking DHCP WAN..."
					ifconfig eth0.2 2>/dev/null | grep 'inet addr' || echo "WAN is down or connecting..."
				fi
				pause
				;;
			3) show_devices; pause ;;
			4)
				echo ""
				echo "--- Live Wi-Fi Clients ---"
				if command -v iwinfo >/dev/null; then
					for iface in $(iwinfo | grep ESSID | awk '{print $1}'); do
						echo "Clients on $iface:"
						iwinfo $iface assoclist
					done
				else
					echo "iwinfo not installed."
				fi
				pause
				;;
			5)
				echo ""
				echo "--- Interface Statistics ---"
				ifconfig | grep -E 'Link encap|RX bytes'
				pause
				;;
			6)
				echo ""
				printf "Enter IP or Domain to Ping (e.g., 8.8.8.8): "
				read target
				if [ -n "$target" ]; then
					echo "--- Pinging $target ---"
					ping -c 4 "$target"
					echo ""
					printf "Run Traceroute to $target? (y/n): "
					read do_trace
					if [ "$do_trace" = "y" ]; then
						traceroute "$target"
					fi
				fi
				pause
				;;
			7) log_menu ;;
			8) show_resets ;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

# ---------- Wi-Fi ----------
mac_menu() {
	while true; do
		clear
		mf=$(uci -q get wireless.default_radio0.macfilter)
		ml=$(uci -q get wireless.default_radio0.maclist)
		echo "--- MAC Address Filtering ---"
		case $mf in
			allow) echo "Mode: WHITELIST (only listed devices can connect)" ;;
			deny)  echo "Mode: BLACKLIST (listed devices are blocked)" ;;
			*)     echo "Mode: OFF" ;;
		esac
		echo "Listed MACs:"
		mn=0
		for m in $ml; do
			mn=$((mn + 1))
			nm=$(awk -v m="$m" 'tolower($2)==tolower(m){print $4; exit}' "$LEASES" 2>/dev/null)
			printf " %2d) %s  %s\n" $mn "$m" "${nm:-}"
		done
		[ $mn -eq 0 ] && echo " (none)"
		echo ""
		echo "1- Disable MAC Filtering"
		echo "2- Whitelist Mode (Only allow listed MACs)"
		echo "3- Blacklist Mode (Deny listed MACs)"
		echo "4- Add MAC to List"
		echo "5- Remove MAC from List"
		echo "0- Back"
		printf "Enter your choice [1-5]: "
		read choice
		case $choice in
			1)
				uci set wireless.default_radio0.macfilter='disable'
				uci commit wireless; mark wireless
				echo "MAC Filtering disabled. Remember to apply changes!"
				pause
				;;
			2)
				if [ $mn -eq 0 ]; then
					echo "The list is empty: whitelist mode would block every device. Add MACs first."
				else
					echo "WARNING: only the $mn listed device(s) will be able to use Wi-Fi."
					echo "Every other device is disconnected when you apply. Is your own device listed?"
					if confirm "Switch to whitelist mode?"; then
						uci set wireless.default_radio0.macfilter='allow'
						uci commit wireless; mark wireless
						echo "Filtering set to allow. Remember to apply changes!"
					fi
				fi
				pause
				;;
			3)
				uci set wireless.default_radio0.macfilter='deny'
				uci commit wireless; mark wireless
				echo "Filtering set to deny. Remember to apply changes!"
				pause
				;;
			4)
				echo ""
				if pick_lease; then
					add_mac=$P_MAC
					echo "Selected: ${P_NAME:-?} $P_MAC"
				else
					printf "Enter MAC Address to add (e.g. 00:11:22:33:44:55): "
					read add_mac
					add_mac=$(norm_mac "$add_mac")
				fi
				if ! is_mac "$add_mac"; then
					echo "Invalid MAC address."
				elif echo " $ml " | grep -qiF " $add_mac "; then
					echo "$add_mac is already listed."
				else
					uci add_list wireless.default_radio0.maclist="$add_mac"
					uci commit wireless; mark wireless
					echo "Added $add_mac. Remember to apply changes!"
				fi
				pause
				;;
			5)
				[ $mn -eq 0 ] && { echo "Nothing to remove."; pause; continue; }
				printf "Number to remove [1-%d]: " $mn
				read n
				if in_range "$n" 1 $mn; then
					rm_mac=$(echo $ml | tr ' ' '\n' | sed -n "${n}p")
					uci del_list wireless.default_radio0.maclist="$rm_mac"
					uci commit wireless; mark wireless
					echo "Removed $rm_mac. Remember to apply changes!"
					[ "$mf" = "allow" ] && [ $mn -eq 1 ] && echo "WARNING: whitelist is now empty - nobody can connect after apply!"
				else
					echo "Invalid number."
				fi
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

wifi_menu() {
	while true; do
		clear
		echo "=========================================================="
		echo "                   Wi-Fi Settings                         "
		echo "=========================================================="
		echo "1- Show Current Wi-Fi Settings"
		echo "2- Change Wi-Fi Name (SSID)"
		echo "3- Change Wi-Fi Password"
		echo "4- Change Wi-Fi Channel"
		echo "5- Change Transmit (TX) Power"
		echo "6- Change Wi-Fi Bandwidth (20MHz/40MHz)"
		echo "7- Wi-Fi Network Scanner"
		echo "8- MAC Address Filtering (Whitelist/Blacklist)"
		echo "9- Enable/Disable Wi-Fi"
		echo "0- Back to Main Menu"
		echo "=========================================================="
		printf "Enter your choice [1-9]: "
		read choice

		case $choice in
			1)
				echo ""
				echo "--- Current Wi-Fi Settings ---"
				ssid=$(uci get wireless.default_radio0.ssid 2>/dev/null)
				pwd=$(uci get wireless.default_radio0.key 2>/dev/null)
				chan=$(uci get wireless.radio0.channel 2>/dev/null)
				bw=$(uci get wireless.radio0.htmode 2>/dev/null)
				tx=$(uci get wireless.radio0.txpower 2>/dev/null)
				state=$(uci get wireless.radio0.disabled 2>/dev/null)
				echo "SSID: $ssid"
				echo "Password: $pwd"
				echo "Channel: $chan ($bw)"
				echo "TX Power: ${tx:-Auto} dBm"
				if [ "$state" = "1" ]; then echo "Status: DISABLED"; else echo "Status: ENABLED"; fi
				pause
				;;
			2)
				echo ""
				printf "Enter new Wi-Fi Name (SSID, 1-32 chars): "
				read -r new_ssid
				if [ -z "$new_ssid" ]; then
					echo "Nothing changed."
				elif [ ${#new_ssid} -gt 32 ]; then
					echo "Too long! SSID can be at most 32 characters."
				else
					uci set wireless.default_radio0.ssid="$new_ssid"
					uci commit wireless; mark wireless
					echo "Wi-Fi Name updated! Please apply changes from System Menu."
				fi
				pause
				;;
			3)
				echo ""
				printf "Enter new Wi-Fi Password (8-63 chars): "
				read -r new_pwd
				if [ ${#new_pwd} -ge 8 ] && [ ${#new_pwd} -le 63 ]; then
					uci set wireless.default_radio0.key="$new_pwd"
					uci commit wireless; mark wireless
					echo "Wi-Fi Password updated! Please apply changes from System Menu."
				else
					echo "Password must be 8 to 63 characters. Nothing changed."
				fi
				pause
				;;
			4)
				echo ""
				echo "Current channel: $(uci -q get wireless.radio0.channel)"
				printf "Enter new Channel (1-13, or 'auto'): "
				read new_chan
				if [ "$new_chan" = "auto" ] || in_range "$new_chan" 1 13; then
					uci set wireless.radio0.channel="$new_chan"
					uci commit wireless; mark wireless
					echo "Channel updated! Please apply changes from System Menu."
				elif [ -n "$new_chan" ]; then
					echo "Invalid channel. Nothing changed."
				fi
				pause
				;;
			5)
				echo ""
				tx_list=$(iwinfo radio0 txpowerlist 2>/dev/null)
				tx_max=$(echo "$tx_list" | awk '{v = ($1 == "*") ? $2 : $1} END {print v + 0}')
				tx_now=$(echo "$tx_list" | awk '$1 == "*" {print $2}')
				[ "$tx_max" -gt 0 ] 2>/dev/null || tx_max=30
				echo "Now: ${tx_now:-?} dBm (setting: $(uci -q get wireless.radio0.txpower || echo Auto)), allowed 0-$tx_max dBm"
				printf "Enter new TX Power in dBm (0-%s, or leave blank for Auto): " "$tx_max"
				read new_tx
				if [ -z "$new_tx" ]; then
					uci delete wireless.radio0.txpower 2>/dev/null
					uci commit wireless; mark wireless
					echo "TX Power set to Auto! Please apply changes from System Menu."
				elif in_range "$new_tx" 0 "$tx_max"; then
					uci set wireless.radio0.txpower="$new_tx"
					uci commit wireless; mark wireless
					echo "TX Power updated! Please apply changes from System Menu."
				else
					echo "Invalid TX power. Nothing changed."
				fi
				pause
				;;
			6)
				echo ""
				echo "1) 20 MHz"
				echo "2) 20/40 MHz (Auto)"
				echo "3) Force 40 MHz"
				printf "Choice: "
				read bw_choice
				case $bw_choice in
					1) uci set wireless.radio0.htmode='HT20'; uci delete wireless.radio0.noscan 2>/dev/null ;;
					2) uci set wireless.radio0.htmode='HT40'; uci delete wireless.radio0.noscan 2>/dev/null ;;
					3) uci set wireless.radio0.htmode='HT40'; uci set wireless.radio0.noscan='1' ;;
				esac
				case $bw_choice in
					1|2|3)
						uci commit wireless; mark wireless
						echo "Bandwidth updated! Please apply changes from System Menu." ;;
					*) echo "Invalid choice. Nothing changed." ;;
				esac
				pause
				;;
			7)
				echo ""
				echo "Scanning makes the radio leave its channel for a few seconds;"
				echo "connected devices may stutter."
				if confirm "Scan now?"; then
					echo "--- Scanning for nearby Wi-Fi Networks ---"
					if command -v iwinfo >/dev/null; then
						iwinfo radio0 scan 2>/dev/null || iwinfo wlan0 scan 2>/dev/null | grep -E 'Cell|ESSID|Channel|Signal'
					else
						echo "iwinfo not installed."
					fi
				fi
				pause
				;;
			8) mac_menu ;;
			9)
				echo ""
				echo "1) Enable Wi-Fi"
				echo "2) Disable Wi-Fi"
				printf "Choice: "
				read w_choice
				if [ "$w_choice" = "1" ]; then
					uci set wireless.radio0.disabled='0'
					uci commit wireless; mark wireless
					echo "Config saved! Please apply changes from System Menu."
				elif [ "$w_choice" = "2" ]; then
					echo "Disabling Wi-Fi disconnects every wireless device when applied."
					echo "If you are on Wi-Fi yourself, you will lose this session too."
					if confirm "Disable Wi-Fi?"; then
						uci set wireless.radio0.disabled='1'
						uci commit wireless; mark wireless
						echo "Config saved! Please apply changes from System Menu."
					fi
				else
					echo "Invalid choice. Nothing changed."
				fi
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

# ---------- Network ----------
pf_menu() {
	while true; do
		clear
		echo "--- Port Forwards ---"
		pn=0
		while uci -q get "firewall.@redirect[$pn]" >/dev/null; do
			s="firewall.@redirect[$pn]"
			pn=$((pn + 1))
			printf " %2d) %-16s %-8s ext %-11s -> %s:%s\n" $pn "$(uci -q get "$s.name")" \
				"$(uci -q get "$s.proto")" "$(uci -q get "$s.src_dport")" \
				"$(uci -q get "$s.dest_ip")" "$(uci -q get "$s.dest_port")"
		done
		[ $pn -eq 0 ] && echo " (none)"
		echo ""
		echo "1- Add Port Forward"
		echo "2- Remove Port Forward"
		echo "0- Back"
		printf "Enter your choice [1-2]: "
		read choice
		case $choice in
			1)
				echo ""
				printf "Rule Name: "
				read -r r_name
				printf "External Port (e.g. 8080 or 8000-8010): "
				read r_ext
				printf "Internal IP: "
				read r_ip
				printf "Internal Port [%s]: " "$r_ext"
				read r_int
				[ -n "$r_int" ] || r_int=$r_ext
				if [ -z "$r_name" ]; then echo "Rule name is required."
				elif ! is_port "$r_ext"; then echo "Invalid external port."
				elif ! is_ip "$r_ip"; then echo "Invalid internal IP."
				elif ! is_port "$r_int"; then echo "Invalid internal port."
				else
					uci add firewall redirect >/dev/null
					uci set firewall.@redirect[-1].name="$r_name"
					uci set firewall.@redirect[-1].src='wan'
					uci set firewall.@redirect[-1].src_dport="$r_ext"
					uci set firewall.@redirect[-1].dest='lan'
					uci set firewall.@redirect[-1].dest_ip="$r_ip"
					uci set firewall.@redirect[-1].dest_port="$r_int"
					uci set firewall.@redirect[-1].proto='tcp udp'
					uci commit firewall; mark firewall
					echo "Port forward rule added! Apply changes to activate."
				fi
				pause
				;;
			2)
				[ $pn -eq 0 ] && { echo "Nothing to remove."; pause; continue; }
				printf "Number to remove [1-%d]: " $pn
				read n
				if in_range "$n" 1 $pn; then
					s="firewall.@redirect[$((n - 1))]"
					if confirm "Remove '$(uci -q get "$s.name")'?"; then
						uci delete "$s"
						uci commit firewall; mark firewall
						echo "Removed. Apply changes to activate."
					fi
				else
					echo "Invalid number."
				fi
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

host_menu() {
	while true; do
		clear
		echo "--- Static IP Reservations ---"
		hn=0
		while uci -q get "dhcp.@host[$hn]" >/dev/null; do
			s="dhcp.@host[$hn]"
			hn=$((hn + 1))
			printf " %2d) %-18s %-17s %s\n" $hn "$(uci -q get "$s.name")" \
				"$(uci -q get "$s.mac")" "$(uci -q get "$s.ip")"
		done
		[ $hn -eq 0 ] && echo " (none)"
		echo ""
		echo "1- Add Static IP Reservation"
		echo "2- Remove Static IP Reservation"
		echo "0- Back"
		printf "Enter your choice [1-2]: "
		read choice
		case $choice in
			1)
				echo ""
				pick_lease
				d_name=$P_NAME; d_mac=$P_MAC; d_ip=$P_IP
				printf "Device Name [%s]: " "$d_name"; read -r x; [ -n "$x" ] && d_name=$x
				printf "MAC Address [%s]: " "$d_mac"; read x; [ -n "$x" ] && d_mac=$x
				printf "Static IP [%s]: " "$d_ip"; read x; [ -n "$x" ] && d_ip=$x
				d_mac=$(norm_mac "$d_mac")
				lan_ip=$(uci -q get network.lan.ipaddr)
				case $d_name in
					''|*[!A-Za-z0-9-]*) echo "Invalid name: use letters, digits and - only." ;;
					*)
						if ! is_mac "$d_mac"; then echo "Invalid MAC address."
						elif ! is_ip "$d_ip"; then echo "Invalid IP address."
						elif [ "$d_ip" = "$lan_ip" ]; then echo "That is the router's own IP."
						elif [ "$(uci -q get network.lan.netmask)" = "255.255.255.0" ] && [ "${d_ip%.*}" != "${lan_ip%.*}" ]; then
							echo "IP must be in ${lan_ip%.*}.x (the LAN)."
						elif uci show dhcp | grep -qi "mac='$d_mac'" && ! confirm "$d_mac already has a reservation. Add another?"; then
							echo "Nothing changed."
						else
							uci add dhcp host >/dev/null
							uci set dhcp.@host[-1].name="$d_name"
							uci set dhcp.@host[-1].mac="$d_mac"
							uci set dhcp.@host[-1].ip="$d_ip"
							uci commit dhcp; mark dhcp
							echo "Static IP reserved! Apply changes to activate."
							echo "(The device gets it when it next renews or reconnects.)"
						fi
						;;
				esac
				pause
				;;
			2)
				[ $hn -eq 0 ] && { echo "Nothing to remove."; pause; continue; }
				printf "Number to remove [1-%d]: " $hn
				read n
				if in_range "$n" 1 $hn; then
					s="dhcp.@host[$((n - 1))]"
					if confirm "Remove reservation '$(uci -q get "$s.name")'?"; then
						uci delete "$s"
						uci commit dhcp; mark dhcp
						echo "Removed. Apply changes to activate."
					fi
				else
					echo "Invalid number."
				fi
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

block_menu() {
	while true; do
		clear
		echo "--- Website Blocker (via /etc/hosts) ---"
		blocked=$(awk '$1=="127.0.0.1" && $2!="localhost" && NF==2 {print $2}' /etc/hosts)
		bn=0
		for b in $blocked; do
			bn=$((bn + 1))
			printf " %2d) %s\n" $bn "$b"
		done
		[ $bn -eq 0 ] && echo " (nothing blocked)"
		echo ""
		echo "1- Block a Website"
		echo "2- Unblock a Website"
		echo "0- Back"
		printf "Enter your choice [1-2]: "
		read choice
		case $choice in
			1)
				echo ""
				printf "Enter domain to block (e.g. example.com): "
				read -r d
				d=$(echo "$d" | tr 'A-Z' 'a-z')
				if ! is_domain "$d"; then
					echo "Invalid domain."
				elif echo "$blocked" | grep -qxF "$d"; then
					echo "$d is already blocked."
				else
					echo "127.0.0.1 $d" >> /etc/hosts
					case $d in
						www.*) ;;
						*) if ! echo "$blocked" | grep -qxF "www.$d" && confirm "Also block www.$d?"; then
							echo "127.0.0.1 www.$d" >> /etc/hosts
						fi ;;
					esac
					killall -HUP dnsmasq 2>/dev/null
					echo "Domain $d blocked successfully!"
					echo "(Devices may use their cached answer for a few minutes.)"
				fi
				pause
				;;
			2)
				[ $bn -eq 0 ] && { echo "Nothing to unblock."; pause; continue; }
				printf "Number to unblock [1-%d]: " $bn
				read n
				if in_range "$n" 1 $bn; then
					d=$(echo "$blocked" | sed -n "${n}p")
					awk -v d="$d" '!($1=="127.0.0.1" && $2==d && NF==2)' /etc/hosts > /tmp/hosts.$$ &&
						cat /tmp/hosts.$$ > /etc/hosts
					rm -f /tmp/hosts.$$
					killall -HUP dnsmasq 2>/dev/null
					echo "Domain $d unblocked."
				else
					echo "Invalid number."
				fi
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

network_menu() {
	while true; do
		clear
		echo "=========================================================="
		echo "                  Network Settings                        "
		echo "=========================================================="
		echo "1- Change WAN Protocol (PPPoE / DHCP)"
		echo "2- Set PPPoE Credentials"
		echo "3- Custom DNS Servers (Bypass ISP Blocks)"
		echo "4- Port Forwards (List / Add / Remove)"
		echo "5- Static IP Reservations (List / Add / Remove)"
		echo "6- Website Blocker (List / Block / Unblock)"
		echo "0- Back to Main Menu"
		echo "=========================================================="
		printf "Enter your choice [1-6]: "
		read choice

		case $choice in
			1)
				echo ""
				cur_proto=$(uci -q get network.wan.proto)
				echo "Current WAN protocol: $cur_proto"
				echo "Select WAN Protocol:"
				echo "1) PPPoE"
				echo "2) DHCP Client"
				printf "Choice: "
				read pchoice
				case $pchoice in
					1) new_proto=pppoe ;;
					2) new_proto=dhcp ;;
					*) new_proto= ;;
				esac
				if [ -z "$new_proto" ]; then
					echo "Invalid choice. Nothing changed."
				elif [ "$new_proto" = "$cur_proto" ]; then
					echo "Already $cur_proto. Nothing changed."
				elif confirm "The wrong protocol cuts the internet for everyone once applied. Switch to $new_proto?"; then
					uci set network.wan.proto="$new_proto"
					uci commit network; mark network
					if [ "$new_proto" = "pppoe" ]; then
						echo "Set to PPPoE. Make sure to set credentials!"
					else
						echo "Set to DHCP."
					fi
				fi
				pause
				;;
			2)
				echo ""
				printf "Enter PPPoE Username: "
				read -r user
				printf "Enter PPPoE Password: "
				read -r pass
				if [ -n "$user" ] && [ -n "$pass" ]; then
					uci set network.wan.username="$user"
					uci set network.wan.password="$pass"
					uci commit network; mark network
					echo "PPPoE credentials saved! Apply changes to reconnect."
				else
					echo "Both are needed. Nothing changed."
				fi
				pause
				;;
			3)
				echo ""
				if [ "$(uci -q get network.wan.peerdns)" = "0" ]; then
					echo "Current DNS: $(uci -q get network.wan.dns) (custom)"
				else
					echo "Current DNS: from ISP"
				fi
				printf "Enter Primary DNS Server (e.g., 1.1.1.1, blank = keep/ISP): "
				read dns1
				if [ -z "$dns1" ]; then
					if [ "$(uci -q get network.wan.peerdns)" = "0" ] && confirm "Go back to the ISP's DNS?"; then
						uci delete network.wan.peerdns 2>/dev/null
						uci delete network.wan.dns 2>/dev/null
						uci commit network; mark network
						echo "Back to ISP DNS! Apply changes to activate."
					else
						echo "Nothing changed."
					fi
				elif ! is_ip "$dns1"; then
					echo "Invalid IP address. Nothing changed."
				else
					printf "Enter Secondary DNS Server (optional, e.g., 1.0.0.1): "
					read dns2
					if [ -n "$dns2" ] && ! is_ip "$dns2"; then
						echo "Invalid secondary IP address. Nothing changed."
					else
						uci set network.wan.peerdns='0'
						uci del network.wan.dns 2>/dev/null
						uci add_list network.wan.dns="$dns1"
						if [ -n "$dns2" ]; then
							uci add_list network.wan.dns="$dns2"
						fi
						uci commit network; mark network
						echo "Custom DNS servers saved! Apply changes to activate."
					fi
				fi
				pause
				;;
			4) pf_menu ;;
			5) host_menu ;;
			6) block_menu ;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

# ---------- System ----------
apply_changes() {
	echo ""
	if [ ! -s "$PENDING" ]; then
		echo "No changes saved from this menu are waiting to be applied."
		echo "A full restart (firewall restart + wifi reload + network restart)"
		echo "drops the internet and Wi-Fi for everyone for up to a minute."
		if confirm "Do a full restart anyway?"; then
			/etc/init.d/firewall restart
			wifi reload
			/etc/init.d/network restart
			echo "Done!"
		fi
		return
	fi
	echo "Saved but not applied: $(tr '\n' ' ' < "$PENDING")"
	echo "This will run only what is needed:"
	net=; grep -qxE 'network|wireless' "$PENDING" && net=1
	[ -n "$net" ] && echo "  /etc/init.d/network reload   (changed parts restart: Wi-Fi and/or internet drop briefly)"
	grep -qx firewall "$PENDING" && echo "  /etc/init.d/firewall reload"
	grep -qx dhcp "$PENDING" && echo "  /etc/init.d/dnsmasq reload   (DNS/DHCP pause of a second or two)"
	if confirm "Apply now?"; then
		[ -n "$net" ] && /etc/init.d/network reload
		grep -qx firewall "$PENDING" && /etc/init.d/firewall reload
		grep -qx dhcp "$PENDING" && /etc/init.d/dnsmasq reload
		rm -f "$PENDING"
		echo "Done!"
	fi
}

system_menu() {
	while true; do
		clear
		echo "=========================================================="
		echo "                  System Management                       "
		echo "=========================================================="
		echo "1- Apply Network/Wi-Fi/Firewall Changes"
		echo "2- Package Management (opkg)"
		echo "3- Change SSH/Router Password"
		echo "4- Reboot Router"
		echo "5- Factory Reset (Erase all settings)"
		echo "0- Back to Main Menu"
		echo "=========================================================="
		printf "Enter your choice [1-5]: "
		read choice

		case $choice in
			1)
				apply_changes
				pause
				;;
			2)
				echo ""
				echo "1) Update Package Lists"
				echo "2) Install a Package"
				echo "3) Remove a Package"
				printf "Choice: "
				read pkg_choice
				case $pkg_choice in
					1) opkg update ;;
					2|3)
						printf "Package name: "
						read pkg_name
						if [ -z "$pkg_name" ]; then
							echo "No package name given."
						elif [ "$pkg_choice" = "2" ]; then
							opkg install "$pkg_name"
						else
							opkg remove "$pkg_name"
						fi
						;;
					*) echo "Invalid choice." ;;
				esac
				pause
				;;
			3)
				echo ""
				echo "Changing router password..."
				passwd
				pause
				;;
			4)
				echo ""
				printf "Are you sure you want to reboot? (y/n): "
				read confirm
				if [ "$confirm" = "y" ]; then
					echo "Rebooting..."
					reboot
					exit 0
				fi
				;;
			5)
				echo ""
				echo "WARNING: This will wipe all configurations and reset to firmware defaults!"
				printf "Type 'ERASE' to confirm: "
				read confirm
				if [ "$confirm" = "ERASE" ]; then
					echo "Resetting router..."
					echo "Just kidding this wont do anything. However if you want to reset it"
					echo "you'll have to install 'ppp' 'ppp-mod-pppoe' 'iwinfo' and copy this script again to"
					echo "get it configured for this setup. Good luck doing that lol."
					reboot
					exit 0
				fi
				pause
				;;
			0) break ;;
			*) echo "Invalid option." ; pause ;;
		esac
	done
}

while true; do
	clear
	echo "=========================================================="
	echo "                   TL-WR840No Project                     "
	echo "=========================================================="
	status_header
	echo "=========================================================="
	echo "1- Status & Diagnostics"
	echo "2- Wi-Fi Settings"
	echo "3- Network & Security Settings"
	echo "4- System Management"
	echo "e- Exit to Shell"
	echo "=========================================================="
	printf "Enter your choice [1-4]: "
	read main_choice


	case $main_choice in
		1) status_menu ;;
		2) wifi_menu ;;
		3) network_menu ;;
		4) system_menu ;;
		e) clear; echo "Exiting to shell."; exit 0 ;;
		*) echo "Invalid option." ; pause ;;
	esac
done
