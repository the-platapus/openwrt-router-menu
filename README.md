# openwrt-router-menu
 A cli based router management menu. For openwrt devices with low-storage/LuCI-less setups
# install
 scp -o StrictHostKeyChecking=no -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedKeyTypes=+ssh-rsa -O router-menu.sh root@[IP_ADDRESS]:/root/router-menu.sh
 ssh -o StrictHostKeyChecking=no -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedKeyTypes=+ssh-rsa root@[IP_ADDRESS]
 chmod +x /root/router-menu.sh
# how to use
 ssh -o StrictHostKeyChecking=no -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedKeyTypes=+ssh-rsa root@[IP_ADDRESS]
 ./router-menu.sh