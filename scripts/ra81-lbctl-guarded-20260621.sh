#!/bin/sh
set -e

STATE=/etc/ra81-lb-selected
FORM_STATE=/etc/ra81-lb-form
RUNDIR=/var/run/ra81-lite-lb
LOCKDIR=/tmp/ra81-lbctl.lock
CHAIN_PRE=RA81_LB_PRE
CHAIN_OUT=RA81_LB_OUT
MASK=0x7000

log() { logger -t ra81-lbctl "$*"; }
msg() { echo "$*"; log "$*"; }

acquire_lock() {
    local n=0
    while ! mkdir "$LOCKDIR" 2>/dev/null; do
        n=$((n + 1))
        [ "$n" -gt 45 ] && { echo "ra81-lbctl busy, try again later"; exit 1; }
        sleep 1
    done
    trap 'rmdir "$LOCKDIR" 2>/dev/null || true' EXIT INT TERM
}

mark_of() {
    case "$1" in
        wan) echo 0x1000 ;;
        wan2) echo 0x2000 ;;
        wan3) echo 0x3000 ;;
    esac
}

table_of() {
    case "$1" in
        wan) echo 101 ;;
        wan2) echo 102 ;;
        wan3) echo 103 ;;
    esac
}

pref_of() {
    case "$1" in
        wan) echo 10101 ;;
        wan2) echo 10102 ;;
        wan3) echo 10103 ;;
    esac
}

has_word() {
    echo " $SELECTED_LOGICAL " | grep -q " $1 "
}

selected_words() {
    local s
    s="$(cat "$STATE" 2>/dev/null || echo wan)"
    [ -n "$s" ] || s=wan
    echo "$s"
}

ipt() {
    iptables -w 10 "$@"
}

stop_mwan_runtime() {
    /etc/init.d/mwan3 stop >/dev/null 2>&1 || true
    /etc/init.d/mwan3 disable >/dev/null 2>&1 || true
    rm -rf /var/run/mwan3 /var/run/mwan3track
}

radio1_is_up() {
    wifi status radio1 2>/dev/null | jsonfilter -e '@.radio1.up' 2>/dev/null | grep -q '^true$'
}

ensure_radio1_up() {
    radio1_is_up && return 0
    wifi up radio1 >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
}

recover_services() {
    ensure_radio1_up
    /usr/libexec/ra81-ua3f-recover >/dev/null 2>&1 || true
    ensure_radio1_up
}

stop_lite_lb() {
    ipt -t mangle -D PREROUTING -i br-lan -j "$CHAIN_PRE" 2>/dev/null || true
    ipt -t mangle -D OUTPUT -j "$CHAIN_OUT" 2>/dev/null || true
    for c in "$CHAIN_PRE" "$CHAIN_OUT"; do
        ipt -t mangle -F "$c" 2>/dev/null || true
        ipt -t mangle -X "$c" 2>/dev/null || true
    done
    for iface in wan wan2 wan3; do
        pref="$(pref_of "$iface")"
        table="$(table_of "$iface")"
        while ip rule del pref "$pref" >/dev/null 2>&1; do :; done
        ip route flush table "$table" >/dev/null 2>&1 || true
    done
    ip route flush cache >/dev/null 2>&1 || true
    rm -rf "$RUNDIR"
}

ensure_mwan_base() {
    uci set mwan3.globals.mmx_mask='0xFC00'

    uci -q get mwan3.wan_m1_w1 >/dev/null || uci set mwan3.wan_m1_w1='member'
    uci set mwan3.wan_m1_w1.interface='wan'
    uci set mwan3.wan_m1_w1.metric='1'
    uci set mwan3.wan_m1_w1.weight='1'

    uci -q get mwan3.wan2_m1_w1 >/dev/null || uci set mwan3.wan2_m1_w1='member'
    uci set mwan3.wan2_m1_w1.interface='wan2'
    uci set mwan3.wan2_m1_w1.metric='1'
    uci set mwan3.wan2_m1_w1.weight='1'

    uci -q get mwan3.wan3_m1_w1 >/dev/null || uci set mwan3.wan3_m1_w1='member'
    uci set mwan3.wan3_m1_w1.interface='wan3'
    uci set mwan3.wan3_m1_w1.metric='1'
    uci set mwan3.wan3_m1_w1.weight='1'

    uci -q get mwan3.only_wan >/dev/null || uci set mwan3.only_wan='policy'
    uci -q delete mwan3.only_wan.use_member >/dev/null 2>&1 || true
    uci add_list mwan3.only_wan.use_member='wan_m1_w1'

    uci -q get mwan3.only_wan2 >/dev/null || uci set mwan3.only_wan2='policy'
    uci -q delete mwan3.only_wan2.use_member >/dev/null 2>&1 || true
    uci add_list mwan3.only_wan2.use_member='wan2_m1_w1'

    uci -q get mwan3.only_wan3 >/dev/null || uci set mwan3.only_wan3='policy'
    uci -q delete mwan3.only_wan3.use_member >/dev/null 2>&1 || true
    uci add_list mwan3.only_wan3.use_member='wan3_m1_w1'

    uci -q get mwan3.selected >/dev/null || uci set mwan3.selected='policy'
    uci -q delete mwan3.selected.use_member >/dev/null 2>&1 || true

    uci -q get mwan3.default_rule_v4 >/dev/null || uci set mwan3.default_rule_v4='rule'
    uci set mwan3.default_rule_v4.dest_ip='0.0.0.0/0'
    uci set mwan3.default_rule_v4.family='ipv4'
}

reset_outlets() {
    uci -q delete network.vlan_wan2 >/dev/null 2>&1 || true
    uci -q delete network.vlan_wan3 >/dev/null 2>&1 || true
    uci -q delete network.macwan2_dev >/dev/null 2>&1 || true
    uci -q delete network.macwan3_dev >/dev/null 2>&1 || true
    ip link delete macwan2 >/dev/null 2>&1 || true
    ip link delete macwan3 >/dev/null 2>&1 || true
}

set_wan_common() {
    uci set network.wan='interface'
    uci set network.wan.device='eth0'
    uci set network.wan.proto='dhcp'
    uci set network.wan.auto='1'
    uci set network.wan.metric='10'
}

set_wan2_none() {
    uci set network.wan2='interface'
    uci set network.wan2.device='eth1.3'
    uci set network.wan2.proto='none'
    uci set network.wan2.auto='0'
    uci set network.wan2.metric='220'
    uci set network.wan2.macaddr='02:00:00:00:00:31'
    uci set network.wan2.peerdns='0'
    uci set network.wan2.delegate='0'
}

set_wan3_none() {
    uci set network.wan3='interface'
    uci set network.wan3.device='eth1.4'
    uci set network.wan3.proto='none'
    uci set network.wan3.auto='0'
    uci set network.wan3.metric='230'
    uci set network.wan3.macaddr='02:00:00:00:00:32'
    uci set network.wan3.peerdns='0'
    uci set network.wan3.delegate='0'
}

set_wan2_physical() {
    uci set network.vlan_wan2='switch_vlan'
    uci set network.vlan_wan2.device='switch1'
    uci set network.vlan_wan2.vlan='3'
    uci set network.vlan_wan2.ports='1 6t'
    uci set network.wan2='interface'
    uci set network.wan2.device='eth1.3'
    uci set network.wan2.proto='dhcp'
    uci set network.wan2.auto='1'
    uci set network.wan2.metric='220'
    uci set network.wan2.macaddr='02:00:00:00:00:31'
    uci set network.wan2.peerdns='0'
    uci set network.wan2.delegate='0'
}

set_wan3_physical() {
    uci set network.vlan_wan3='switch_vlan'
    uci set network.vlan_wan3.device='switch1'
    uci set network.vlan_wan3.vlan='4'
    uci set network.vlan_wan3.ports='2 6t'
    uci set network.wan3='interface'
    uci set network.wan3.device='eth1.4'
    uci set network.wan3.proto='dhcp'
    uci set network.wan3.auto='1'
    uci set network.wan3.metric='230'
    uci set network.wan3.macaddr='02:00:00:00:00:32'
    uci set network.wan3.peerdns='0'
    uci set network.wan3.delegate='0'
}

set_macwan2() {
    modprobe macvlan >/dev/null 2>&1 || true
    uci set network.macwan2_dev='device'
    uci set network.macwan2_dev.name='macwan2'
    uci set network.macwan2_dev.type='macvlan'
    uci set network.macwan2_dev.ifname='eth0'
    uci set network.macwan2_dev.mode='bridge'
    uci set network.macwan2_dev.macaddr='02:00:00:00:00:41'
    uci set network.wan2='interface'
    uci set network.wan2.device='macwan2'
    uci set network.wan2.proto='dhcp'
    uci set network.wan2.auto='1'
    uci set network.wan2.metric='220'
    uci set network.wan2.macaddr='02:00:00:00:00:41'
    uci set network.wan2.peerdns='0'
    uci set network.wan2.delegate='0'
}

set_macwan3() {
    modprobe macvlan >/dev/null 2>&1 || true
    uci set network.macwan3_dev='device'
    uci set network.macwan3_dev.name='macwan3'
    uci set network.macwan3_dev.type='macvlan'
    uci set network.macwan3_dev.ifname='eth0'
    uci set network.macwan3_dev.mode='bridge'
    uci set network.macwan3_dev.macaddr='02:00:00:00:00:42'
    uci set network.wan3='interface'
    uci set network.wan3.device='macwan3'
    uci set network.wan3.proto='dhcp'
    uci set network.wan3.auto='1'
    uci set network.wan3.metric='230'
    uci set network.wan3.macaddr='02:00:00:00:00:42'
    uci set network.wan3.peerdns='0'
    uci set network.wan3.delegate='0'
}

set_selected_policy() {
    uci -q delete mwan3.selected.use_member >/dev/null 2>&1 || true
    has_word wan && uci add_list mwan3.selected.use_member='wan_m1_w1'
    has_word wan2 && uci add_list mwan3.selected.use_member='wan2_m1_w1'
    has_word wan3 && uci add_list mwan3.selected.use_member='wan3_m1_w1'
    uci set mwan3.default_rule_v4.use_policy='selected'
}

normalize_form() {
    REQUESTED_FORM=""
    [ "$use_wan" = "1" ] && REQUESTED_FORM="$REQUESTED_FORM wan"
    [ "$use_lan1" = "1" ] && REQUESTED_FORM="$REQUESTED_FORM lan1"
    [ "$use_lan2" = "1" ] && REQUESTED_FORM="$REQUESTED_FORM lan2"
    [ "$use_vwan2" = "1" ] && REQUESTED_FORM="$REQUESTED_FORM vwan2"
    [ "$use_vwan3" = "1" ] && REQUESTED_FORM="$REQUESTED_FORM vwan3"
    REQUESTED_FORM="$(echo "$REQUESTED_FORM" | sed 's/^ *//')"
}

apply_selection() {
    local use_wan=0 use_lan1=0 use_lan2=0 use_vwan2=0 use_vwan3=0
    local item current_form

    for item in "$@"; do
        case "$item" in
            wan) use_wan=1 ;;
            lan1) use_lan1=1 ;;
            lan2) use_lan2=1 ;;
            vwan2) use_vwan2=1; use_wan=1 ;;
            vwan3) use_vwan3=1; use_wan=1 ;;
            *) msg "invalid selection: $item"; exit 2 ;;
        esac
    done

    if [ "$use_wan$use_lan1$use_lan2$use_vwan2$use_vwan3" = "00000" ]; then
        msg "no outlet selected"
        exit 2
    fi

    if { [ "$use_lan1" = "1" ] || [ "$use_lan2" = "1" ]; } && { [ "$use_vwan2" = "1" ] || [ "$use_vwan3" = "1" ]; }; then
        msg "cannot mix physical LAN outlets and virtual outlets"
        exit 2
    fi

    normalize_form
    current_form="$(cat "$FORM_STATE" 2>/dev/null || true)"
    if [ "$current_form" = "$REQUESTED_FORM" ]; then
        msg "selection unchanged: $REQUESTED_FORM"
        return 0
    fi

    log "apply begin form=$REQUESTED_FORM"
    stop_lite_lb
    stop_mwan_runtime
    ensure_mwan_base
    reset_outlets
    set_wan_common
    set_wan2_none
    set_wan3_none
    uci set network.@device[0].stp='1'

    SELECTED_LOGICAL=""
    [ "$use_wan" = "1" ] && SELECTED_LOGICAL="$SELECTED_LOGICAL wan"

    # Safety default: LAN3 is the only LAN management port. LAN1/LAN2 are never left in br-lan.
    uci set network.@switch_vlan[0].ports='3 6'

    if [ "$use_vwan2" = "1" ] || [ "$use_vwan3" = "1" ]; then
        [ "$use_vwan2" = "1" ] && { set_macwan2; SELECTED_LOGICAL="$SELECTED_LOGICAL wan2"; }
        [ "$use_vwan3" = "1" ] && { set_macwan3; SELECTED_LOGICAL="$SELECTED_LOGICAL wan3"; }
    else
        [ "$use_lan1" = "1" ] && { set_wan2_physical; SELECTED_LOGICAL="$SELECTED_LOGICAL wan2"; }
        [ "$use_lan2" = "1" ] && { set_wan3_physical; SELECTED_LOGICAL="$SELECTED_LOGICAL wan3"; }
    fi

    SELECTED_LOGICAL="$(echo "$SELECTED_LOGICAL" | sed 's/^ *//')"
    [ -n "$SELECTED_LOGICAL" ] || { msg "no logical WAN selected"; exit 2; }

    echo "$SELECTED_LOGICAL" > "$STATE"
    echo "$REQUESTED_FORM" > "$FORM_STATE"

    uci set mwan3.wan.enabled='0'
    uci set mwan3.wan2.enabled='0'
    uci set mwan3.wan3.enabled='0'
    has_word wan && uci set mwan3.wan.enabled='1'
    has_word wan2 && uci set mwan3.wan2.enabled='1'
    has_word wan3 && uci set mwan3.wan3.enabled='1'
    set_selected_policy

    uci commit network
    uci commit mwan3

    /etc/init.d/network reload >/dev/null 2>&1 || /etc/init.d/network restart >/dev/null 2>&1 || true
    sleep 8
    stop_mwan_runtime
    recover_services
    msg "selection applied: $SELECTED_LOGICAL form=$REQUESTED_FORM"
}

iface_up() {
    ifstatus "$1" 2>/dev/null | jsonfilter -e '@.up' 2>/dev/null | grep -q '^true$'
}

iface_pending() {
    ifstatus "$1" 2>/dev/null | jsonfilter -e '@.pending' 2>/dev/null | grep -q '^true$'
}

iface_dev() {
    local d
    d="$(ifstatus "$1" 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null | head -n 1)"
    [ -n "$d" ] || d="$(ifstatus "$1" 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null | head -n 1)"
    echo "$d"
}

iface_gw() {
    local i="$1" d="$2" g
    g="$(ifstatus "$i" 2>/dev/null | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
    [ -n "$g" ] || g="$(ip -4 route show dev "$d" 2>/dev/null | awk '/^default / {print $3; exit}')"
    echo "$g"
}

iface_cidr() {
    ip -4 addr show dev "$1" 2>/dev/null | awk '/inet / {print $2; exit}'
}

iface_addr() {
    ip -4 addr show dev "$1" 2>/dev/null | awk '/inet / {sub(/\/.*/,"",$2); print $2; exit}'
}

mem_available_kb() {
    awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null
}

require_memory_headroom() {
    local kb
    kb="$(mem_available_kb)"
    [ -n "$kb" ] || return 0
    if [ "$kb" -lt 30000 ]; then
        msg "memory too low (${kb}KB available); lite balance not started"
        exit 1
    fi
}

cleanup_main_default_for_aux() {
    local iface dev
    for iface in wan2 wan3; do
        dev="$(iface_dev "$iface")"
        [ -n "$dev" ] || continue
        while ip route del default dev "$dev" >/dev/null 2>&1; do :; done
    done
}

setup_iface_route() {
    local iface="$1" table mark pref dev gw cidr addr
    table="$(table_of "$iface")"
    mark="$(mark_of "$iface")"
    pref="$(pref_of "$iface")"

    ip route flush table "$table" >/dev/null 2>&1 || true
    while ip rule del pref "$pref" >/dev/null 2>&1; do :; done

    iface_up "$iface" || { log "iface not up: $iface"; return 1; }
    iface_pending "$iface" && { log "iface pending: $iface"; return 1; }
    dev="$(iface_dev "$iface")"
    [ -n "$dev" ] || { log "iface has no device: $iface"; return 1; }
    cidr="$(iface_cidr "$dev")"
    addr="$(iface_addr "$dev")"
    gw="$(iface_gw "$iface" "$dev")"
    [ -n "$cidr" ] || { log "iface has no IPv4 address: $iface dev=$dev"; return 1; }

    [ -n "$cidr" ] && ip route add "$cidr" dev "$dev" scope link ${addr:+src "$addr"} table "$table" >/dev/null 2>&1 || true
    if [ -n "$gw" ]; then
        ip route add default via "$gw" dev "$dev" ${addr:+src "$addr"} table "$table" >/dev/null 2>&1 || return 1
    else
        ip route add default dev "$dev" ${addr:+src "$addr"} table "$table" >/dev/null 2>&1 || return 1
    fi
    ip rule add pref "$pref" fwmark "$mark/$MASK" table "$table" >/dev/null 2>&1 || true
    return 0
}

add_excludes() {
    local c="$1"
    ipt -t mangle -A "$c" -d 0.0.0.0/8 -j RETURN
    ipt -t mangle -A "$c" -d 127.0.0.0/8 -j RETURN
    ipt -t mangle -A "$c" -d 224.0.0.0/4 -j RETURN
    ipt -t mangle -A "$c" -d 255.255.255.255/32 -j RETURN
    ipt -t mangle -A "$c" -d 192.168.1.0/24 -j RETURN
}

build_mark_rules() {
    local chain="$1" active="$2" count=0 a="" b="" c="" m
    for i in $active; do
        count=$((count + 1))
        [ "$count" = "1" ] && a="$i"
        [ "$count" = "2" ] && b="$i"
        [ "$count" = "3" ] && c="$i"
    done

    ipt -t mangle -A "$chain" -j CONNMARK --restore-mark --mask "$MASK"
    ipt -t mangle -A "$chain" -m mark ! --mark "0x0/$MASK" -j RETURN

    case "$count" in
        1)
            m="$(mark_of "$a")"
            ipt -t mangle -A "$chain" -m conntrack --ctstate NEW -j MARK --set-xmark "$m/$MASK"
            ;;
        2)
            m="$(mark_of "$a")"
            ipt -t mangle -A "$chain" -m conntrack --ctstate NEW -m statistic --mode nth --every 2 --packet 0 -j MARK --set-xmark "$m/$MASK"
            m="$(mark_of "$b")"
            ipt -t mangle -A "$chain" -m conntrack --ctstate NEW -m mark --mark "0x0/$MASK" -j MARK --set-xmark "$m/$MASK"
            ;;
        *)
            m="$(mark_of "$a")"
            ipt -t mangle -A "$chain" -m conntrack --ctstate NEW -m statistic --mode nth --every 3 --packet 0 -j MARK --set-xmark "$m/$MASK"
            m="$(mark_of "$b")"
            ipt -t mangle -A "$chain" -m conntrack --ctstate NEW -m mark --mark "0x0/$MASK" -m statistic --mode nth --every 2 --packet 0 -j MARK --set-xmark "$m/$MASK"
            m="$(mark_of "$c")"
            ipt -t mangle -A "$chain" -m conntrack --ctstate NEW -m mark --mark "0x0/$MASK" -j MARK --set-xmark "$m/$MASK"
            ;;
    esac

    ipt -t mangle -A "$chain" -m mark ! --mark "0x0/$MASK" -j CONNMARK --save-mark --mask "$MASK"
}

start_lite_lb() {
    local policy="$1" desired active missing iface
    case "$policy" in
        selected) desired="$(selected_words)" ;;
        only_wan) desired="wan" ;;
        only_wan2) desired="wan2" ;;
        only_wan3) desired="wan3" ;;
        *) msg "invalid policy: $policy"; exit 2 ;;
    esac

    log "start begin policy=$policy desired=$desired"
    require_memory_headroom
    stop_mwan_runtime
    stop_lite_lb

    active=""
    missing=""
    for iface in $desired; do
        if setup_iface_route "$iface"; then
            active="$active $iface"
        else
            missing="$missing $iface"
        fi
    done
    active="$(echo "$active" | sed 's/^ *//')"
    missing="$(echo "$missing" | sed 's/^ *//')"
    if [ -n "$missing" ]; then
        stop_lite_lb
        msg "selected outlet not ready: $missing; wait until every selected WAN shows up=true and has IPv4"
        exit 1
    fi
    [ -n "$active" ] || { msg "no selected outlet is online; lite balance not started"; exit 1; }

    ipt -t mangle -N "$CHAIN_PRE"
    ipt -t mangle -N "$CHAIN_OUT"

    add_excludes "$CHAIN_PRE"
    build_mark_rules "$CHAIN_PRE" "$active"
    add_excludes "$CHAIN_OUT"
    build_mark_rules "$CHAIN_OUT" "$active"

    mkdir -p "$RUNDIR"
    echo "$policy" > "$RUNDIR/mode"
    echo "$desired" > "$RUNDIR/desired"
    echo "$active" > "$RUNDIR/active"
    date '+%F %T' > "$RUNDIR/started_at"

    recover_services
    cleanup_main_default_for_aux
    ipt -t mangle -I PREROUTING 1 -i br-lan -j "$CHAIN_PRE"
    ipt -t mangle -A OUTPUT -j "$CHAIN_OUT"
    ip route flush cache >/dev/null 2>&1 || true
    ensure_radio1_up
    msg "lite balance started: $active; mwan3 not started"
}

apply_start() {
    local policy="$1"
    shift
    apply_selection "$@"
    start_lite_lb "$policy"
}

normal_mode() {
    apply_selection wan
    stop_lite_lb
    stop_mwan_runtime
    msg "normal mode: WAN only, mwan3 off"
}

status_mode() {
    echo "selected=$(selected_words)"
    echo "form=$(cat "$FORM_STATE" 2>/dev/null || echo unknown)"
    echo "lite_mode=$(cat "$RUNDIR/mode" 2>/dev/null || echo stopped)"
    echo "lite_active=$(cat "$RUNDIR/active" 2>/dev/null || echo none)"
    echo "lite_started_at=$(cat "$RUNDIR/started_at" 2>/dev/null || echo none)"
    echo "mode_script=$(/usr/libexec/ra81-mwan-mode status 2>/dev/null || echo unknown)"
    /etc/init.d/mwan3 enabled >/dev/null 2>&1 && echo "mwan3=enabled" || echo "mwan3=disabled"
    /etc/init.d/mwan3 status 2>&1 | sed 's/^/mwan3_status=/'
    echo "--- rules ---"
    iptables -t mangle -S | grep -E 'RA81_LB|UA3F|TPROXY|NFQUEUE|TTL' || true
    echo "--- ip rules ---"
    ip rule list | grep -E '1010[123]|0x1c9' || true
    echo "--- tables ---"
    for t in 101 102 103; do echo "table $t:"; ip route show table "$t" 2>/dev/null || true; done
}

case "$1" in
    apply)
        acquire_lock
        shift
        apply_selection "$@"
        ;;
    apply_start)
        acquire_lock
        shift
        policy="$1"
        shift
        apply_start "$policy" "$@"
        ;;
    normal|off)
        acquire_lock
        normal_mode
        ;;
    stop|stoplb)
        acquire_lock
        stop_lite_lb
        stop_mwan_runtime
        recover_services
        msg "lite balance stopped; outlet selection kept"
        ;;
    start)
        acquire_lock
        shift
        start_lite_lb "${1:-selected}"
        ;;
    status)
        status_mode
        ;;
    *)
        echo "usage: $0 apply wan [lan1] [lan2] | apply wan [vwan2] [vwan3] | apply_start selected|only_wan|only_wan2|only_wan3 <selection> | start selected|only_wan|only_wan2|only_wan3 | stoplb | normal | status" >&2
        exit 2
        ;;
esac
