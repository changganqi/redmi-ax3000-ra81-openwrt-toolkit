#!/bin/sh
set -e

MODE="$1"

restart_network_stack() {
    local mwan_enabled=0
    /etc/init.d/mwan3 enabled >/dev/null 2>&1 && mwan_enabled=1

    uci commit network
    uci commit mwan3
    /etc/init.d/network reload
    sleep 4

    if [ "$mwan_enabled" = "1" ]; then
        /etc/init.d/mwan3 restart || true
    else
        /etc/init.d/mwan3 stop >/dev/null 2>&1 || true
        /etc/init.d/mwan3 disable >/dev/null 2>&1 || true
        rm -rf /var/run/mwan3 /var/run/mwan3track
    fi

    /usr/libexec/ra81-ua3f-recover >/dev/null 2>&1 || true
}

ensure_single_policies() {
    uci -q get mwan3.only_wan >/dev/null || uci set mwan3.only_wan='policy'
    uci -q delete mwan3.only_wan.use_member
    uci add_list mwan3.only_wan.use_member='wan_m1_w1'

    uci -q get mwan3.only_wan2 >/dev/null || uci set mwan3.only_wan2='policy'
    uci -q delete mwan3.only_wan2.use_member
    uci add_list mwan3.only_wan2.use_member='wan2_m1_w1'

    uci -q get mwan3.only_wan3 >/dev/null || uci set mwan3.only_wan3='policy'
    uci -q delete mwan3.only_wan3.use_member
    uci add_list mwan3.only_wan3.use_member='wan3_m1_w1'
}

case "$MODE" in
    single)
        modprobe macvlan >/dev/null 2>&1 || true

        uci set network.macwan2_dev='device'
        uci set network.macwan2_dev.name='macwan2'
        uci set network.macwan2_dev.type='macvlan'
        uci set network.macwan2_dev.ifname='eth0'
        uci set network.macwan2_dev.mode='bridge'
        uci set network.macwan2_dev.macaddr='02:00:00:00:00:41'

        uci set network.macwan3_dev='device'
        uci set network.macwan3_dev.name='macwan3'
        uci set network.macwan3_dev.type='macvlan'
        uci set network.macwan3_dev.ifname='eth0'
        uci set network.macwan3_dev.mode='bridge'
        uci set network.macwan3_dev.macaddr='02:00:00:00:00:42'

        uci set network.wan.device='eth0'
        uci set network.wan.proto='dhcp'
        uci set network.wan.metric='10'

        uci set network.wan2.device='macwan2'
        uci set network.wan2.proto='dhcp'
        uci set network.wan2.metric='20'
        uci set network.wan2.macaddr='02:00:00:00:00:41'

        uci set network.wan3.device='macwan3'
        uci set network.wan3.proto='dhcp'
        uci set network.wan3.metric='30'
        uci set network.wan3.macaddr='02:00:00:00:00:42'

        ensure_single_policies
        uci set mwan3.default_rule_v4.use_policy='balanced'
        restart_network_stack
        echo "single"
        ;;

    physical)
        uci -q delete network.macwan2_dev
        uci -q delete network.macwan3_dev

        uci set network.wan.device='eth0'
        uci set network.wan.proto='dhcp'
        uci set network.wan.metric='10'

        uci set network.wan2.device='eth1.3'
        uci set network.wan2.proto='dhcp'
        uci set network.wan2.metric='20'
        uci set network.wan2.macaddr='02:00:00:00:00:31'

        uci set network.wan3.device='eth1.4'
        uci set network.wan3.proto='dhcp'
        uci set network.wan3.metric='30'
        uci set network.wan3.macaddr='02:00:00:00:00:32'

        ip link delete macwan2 >/dev/null 2>&1 || true
        ip link delete macwan3 >/dev/null 2>&1 || true

        ensure_single_policies
        uci set mwan3.default_rule_v4.use_policy='balanced'
        restart_network_stack
        echo "physical"
        ;;

    status)
        wan2_dev="$(uci -q get network.wan2.device)"
        wan3_dev="$(uci -q get network.wan3.device)"
        if [ "$wan2_dev" = "macwan2" ] && [ "$wan3_dev" = "macwan3" ]; then
            echo "single"
        else
            echo "physical"
        fi
        ;;

    *)
        echo "usage: $0 single|physical|status" >&2
        exit 2
        ;;
esac
