#!/bin/sh

pause() {
    echo ""
    printf "Press Enter to continue..."
    read dummy
}

status_menu() {
    while true; do
        clear
        echo "=========================================================="
        echo "               Status & Diagnostics Menu                  "
        echo "=========================================================="
        echo "1- System Information (Uptime, Memory, Storage)"
        echo "2- WAN Status (Internet IP)"
        echo "3- Connected Devices (DHCP Leases)"
        echo "4- Live Wi-Fi Client Stats"
        echo "5- Network Interface Stats (Tx/Rx)"
        echo "6- Ping / Traceroute Test"
        echo "7- View System Logs"
        echo "0- Back to Main Menu"
        echo "=========================================================="
        printf "Enter your choice [1-7]: "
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
                else
                    echo "Checking DHCP WAN..."
                    ifconfig eth0.2 2>/dev/null | grep 'inet addr' || echo "WAN is down or connecting..."
                fi
                pause
                ;;
            3)
                echo ""
                echo "--- Connected Devices ---"
                if [ -s /tmp/dhcp.leases ]; then
                    cat /tmp/dhcp.leases | awk '{print "IP: " $3 " | MAC: " $2 " | Hostname: " $4}'
                else
                    echo "No DHCP leases found."
                fi
                pause
                ;;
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
            7)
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
                printf "Enter new Wi-Fi Name (SSID): "
                read new_ssid
                if [ -n "$new_ssid" ]; then
                    uci set wireless.default_radio0.ssid="$new_ssid"
                    uci commit wireless
                    echo "Wi-Fi Name updated! Please apply changes from System Menu."
                fi
                pause
                ;;
            3)
                echo ""
                printf "Enter new Wi-Fi Password (min 8 chars): "
                read new_pwd
                if [ ${#new_pwd} -ge 8 ]; then
                    uci set wireless.default_radio0.key="$new_pwd"
                    uci commit wireless
                    echo "Wi-Fi Password updated! Please apply changes from System Menu."
                else
                    echo "Password too short! Must be at least 8 characters."
                fi
                pause
                ;;
            4)
                echo ""
                printf "Enter new Channel (1-11, or 'auto'): "
                read new_chan
                if [ -n "$new_chan" ]; then
                    uci set wireless.radio0.channel="$new_chan"
                    uci commit wireless
                    echo "Channel updated! Please apply changes from System Menu."
                fi
                pause
                ;;
            5)
                echo ""
                iwinfo radio0 txpowerlist
                printf "Enter new TX Power in dBm (e.g. 20, or leave blank to reset): "
                read new_tx
                if [ -n "$new_tx" ]; then
                    uci set wireless.radio0.txpower="$new_tx"
                else
                    uci delete wireless.radio0.txpower 2>/dev/null
                fi
                uci commit wireless
                echo "TX Power updated! Please apply changes from System Menu."
                pause
                ;;
            6)
                echo ""
                echo "1) 20 MHz"
                echo "2) 20/40 MHz (Auto)"
                echo "3) Force 40 MHz"
                printf "Choice: "
                read bw_choice
                if [ "$bw_choice" = "1" ]; then 
                    uci set wireless.radio0.htmode='HT20'
                    uci delete wireless.radio0.noscan 2>/dev/null
                fi
                if [ "$bw_choice" = "2" ]; then 
                    uci set wireless.radio0.htmode='HT40'
                    uci delete wireless.radio0.noscan 2>/dev/null
                fi
                if [ "$bw_choice" = "3" ]; then 
                    uci set wireless.radio0.htmode='HT40'
                    uci set wireless.radio0.noscan='1'
                fi
                uci commit wireless
                echo "Bandwidth updated! Please apply changes from System Menu."
                pause
                ;;
            7)
                echo ""
                echo "--- Scanning for nearby Wi-Fi Networks ---"
                if command -v iwinfo >/dev/null; then
                    iwinfo radio0 scan 2>/dev/null || iwinfo wlan0 scan 2>/dev/null | grep -E 'Cell|ESSID|Channel|Signal'
                else
                    echo "iwinfo not installed."
                fi
                pause
                ;;
            8)
                echo ""
                echo "--- MAC Address Filtering ---"
                echo "1) Disable MAC Filtering"
                echo "2) Whitelist Mode (Only allow specific MACs)"
                echo "3) Blacklist Mode (Deny specific MACs)"
                printf "Choice: "
                read mac_choice
                if [ "$mac_choice" = "1" ]; then
                    uci set wireless.default_radio0.macfilter='disable'
                    uci commit wireless
                    echo "MAC Filtering disabled."
                elif [ "$mac_choice" = "2" ] || [ "$mac_choice" = "3" ]; then
                    if [ "$mac_choice" = "2" ]; then filter="allow"; else filter="deny"; fi
                    uci set wireless.default_radio0.macfilter="$filter"
                    printf "Enter MAC Address to add (e.g. 00:11:22:33:44:55): "
                    read add_mac
                    if [ -n "$add_mac" ]; then
                        uci add_list wireless.default_radio0.maclist="$add_mac"
                    fi
                    uci commit wireless
                    echo "Filtering set to $filter. Remember to apply changes!"
                fi
                pause
                ;;
            9)
                echo ""
                echo "1) Enable Wi-Fi"
                echo "2) Disable Wi-Fi"
                printf "Choice: "
                read w_choice
                if [ "$w_choice" = "1" ]; then uci set wireless.radio0.disabled='0'; fi
                if [ "$w_choice" = "2" ]; then uci set wireless.radio0.disabled='1'; fi
                uci commit wireless
                echo "Config saved! Please apply changes from System Menu."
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
        echo "4- Add Port Forward (Virtual Server)"
        echo "5- Add Static IP Reservation"
        echo "6- Website Blocker (via Hosts)"
        echo "0- Back to Main Menu"
        echo "=========================================================="
        printf "Enter your choice [1-6]: "
        read choice
        
        case $choice in
            1)
                echo ""
                echo "Select WAN Protocol:"
                echo "1) PPPoE"
                echo "2) DHCP Client"
                printf "Choice: "
                read pchoice
                if [ "$pchoice" = "1" ]; then
                    uci set network.wan.proto='pppoe'
                    uci commit network
                    echo "Set to PPPoE. Make sure to set credentials!"
                elif [ "$pchoice" = "2" ]; then
                    uci set network.wan.proto='dhcp'
                    uci commit network
                    echo "Set to DHCP."
                fi
                pause
                ;;
            2)
                echo ""
                printf "Enter PPPoE Username: "
                read user
                printf "Enter PPPoE Password: "
                read pass
                if [ -n "$user" ] && [ -n "$pass" ]; then
                    uci set network.wan.username="$user"
                    uci set network.wan.password="$pass"
                    uci commit network
                    echo "PPPoE credentials saved! Apply changes to reconnect."
                fi
                pause
                ;;
            3)
                echo ""
                printf "Enter Primary DNS Server (e.g., 1.1.1.1): "
                read dns1
                printf "Enter Secondary DNS Server (optional, e.g., 1.0.0.1): "
                read dns2
                if [ -n "$dns1" ]; then
                    uci set network.wan.peerdns='0'
                    uci del network.wan.dns 2>/dev/null
                    uci add_list network.wan.dns="$dns1"
                    if [ -n "$dns2" ]; then
                        uci add_list network.wan.dns="$dns2"
                    fi
                    uci commit network
                    echo "Custom DNS servers saved! Apply changes to activate."
                else
                    echo "No DNS server provided."
                fi
                pause
                ;;
            4)
                echo ""
                printf "Rule Name: "
                read r_name
                printf "External Port: "
                read r_ext
                printf "Internal IP: "
                read r_ip
                printf "Internal Port: "
                read r_int
                if [ -n "$r_name" ] && [ -n "$r_ext" ] && [ -n "$r_ip" ] && [ -n "$r_int" ]; then
                    uci add firewall redirect >/dev/null
                    uci set firewall.@redirect[-1].name="$r_name"
                    uci set firewall.@redirect[-1].src='wan'
                    uci set firewall.@redirect[-1].src_dport="$r_ext"
                    uci set firewall.@redirect[-1].dest='lan'
                    uci set firewall.@redirect[-1].dest_ip="$r_ip"
                    uci set firewall.@redirect[-1].dest_port="$r_int"
                    uci set firewall.@redirect[-1].proto='tcp udp'
                    uci commit firewall
                    echo "Port forward rule added! Apply changes to activate."
                fi
                pause
                ;;
            5)
                echo ""
                printf "Device Name: "
                read d_name
                printf "MAC Address: "
                read d_mac
                printf "Static IP: "
                read d_ip
                if [ -n "$d_name" ] && [ -n "$d_mac" ] && [ -n "$d_ip" ]; then
                    uci add dhcp host >/dev/null
                    uci set dhcp.@host[-1].name="$d_name"
                    uci set dhcp.@host[-1].mac="$d_mac"
                    uci set dhcp.@host[-1].ip="$d_ip"
                    uci commit dhcp
                    echo "Static IP reserved! Apply changes to activate."
                fi
                pause
                ;;
            6)
                echo ""
                printf "Enter domain to block: "
                read block_domain
                if [ -n "$block_domain" ]; then
                    echo "127.0.0.1 $block_domain" >> /etc/hosts
                    /etc/init.d/dnsmasq restart
                    echo "Domain $block_domain blocked successfully!"
                fi
                pause
                ;;
            0) break ;;
            *) echo "Invalid option." ; pause ;;
        esac
    done
}

system_menu() {
    while true; do
        clear
        echo "=========================================================="
        echo "                  System Management                       "
        echo "=========================================================="
        echo "1- Apply Network/Wi-Fi/Firewall Changes (Restart services)"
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
                echo ""
                echo "Applying changes... This may drop your connection temporarily."
                /etc/init.d/firewall restart
                wifi reload
                /etc/init.d/network restart
                echo "Done!"
                pause
                ;;
            2)
                echo ""
                echo "1) Update Package Lists"
                echo "2) Install a Package"
                echo "3) Remove a Package"
                printf "Choice: "
                read pkg_choice
                if [ "$pkg_choice" = "1" ]; then opkg update; fi
                if [ "$pkg_choice" = "2" ]; then
                    printf "Package name: "
                    read pkg_name
                    opkg install "$pkg_name"
                fi
                if [ "$pkg_choice" = "3" ]; then
                    printf "Package name: "
                    read pkg_name
                    opkg remove "$pkg_name"
                fi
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
