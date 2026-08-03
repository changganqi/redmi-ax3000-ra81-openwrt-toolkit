import paramiko

HOST = "192.168.1.1"
USER = "root"
PASSWORD = "password"


LBCTL = r"""#!/bin/sh
set -e

STATE=/etc/ra81-lb-selected
RUNDIR=/var/run/ra81-lite-lb
CHAIN_PRE=RA81_LB_PRE
CHAIN_OUT=RA81_LB_OUT
MASK=0x7000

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

msg() { echo "$*"; }

has_word() {
    echo " $SELECTED_LOGICAL " | grep -q " $1 "
}

selected_words() {
    local s
    s="$(cat "$STATE" 2>/dev/null || echo wan)"
    [ -n "$s" ] || s=wan
    echo "$s"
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

ipt() {
    iptables -w 10 "$@"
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

clear_macvlan() {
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
    uci set network.wan2.metric='20'
    uci set network.wan2.macaddr='02:00:00:00:00:31'
}

set_wan3_none() {
    uci set network.wan3='interface'
    uci set network.wan3.device='eth1.4'
    uci set network.wan3.proto='none'
    uci set network.wan3.auto='0'
    uci set network.wan3.metric='30'
    uci set network.wan3.macaddr='02:00:00:00:00:32'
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
    uci set network.wan2.metric='20'
    uci set network.wan2.macaddr='02:00:00:00:00:31'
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
    uci set network.wan3.metric='30'
    uci set network.wan3.macaddr='02:00:00:00:00:32'
}

set_macwan2() {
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
    uci set network.wan2.metric='20'
    uci set network.wan2.macaddr='02:00:00:00:00:41'
}

set_macwan3() {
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
    uci set network.wan3.metric='30'
    uci set network.wan3.macaddr='02:00:00:00:00:42'
}

set_selected_policy() {
    uci -q delete mwan3.selected.use_member >/dev/null 2>&1 || true
    has_word wan && uci add_list mwan3.selected.use_member='wan_m1_w1'
    has_word wan2 && uci add_list mwan3.selected.use_member='wan2_m1_w1'
    has_word wan3 && uci add_list mwan3.selected.use_member='wan3_m1_w1'
    uci set mwan3.default_rule_v4.use_policy='selected'
}

apply_selection() {
    local use_wan=0 use_lan1=0 use_lan2=0 use_vwan2=0 use_vwan3=0
    local item lan_ports

    for item in "$@"; do
        case "$item" in
            wan) use_wan=1 ;;
            lan1) use_lan1=1 ;;
            lan2) use_lan2=1 ;;
            vwan2) use_vwan2=1; use_wan=1 ;;
            vwan3) use_vwan3=1; use_wan=1 ;;
            *) msg "选择无效: $item"; exit 2 ;;
        esac
    done

    if [ "$use_wan$use_lan1$use_lan2$use_vwan2$use_vwan3" = "00000" ]; then
        msg "没有选择出口"
        exit 2
    fi

    if { [ "$use_lan1" = "1" ] || [ "$use_lan2" = "1" ]; } && { [ "$use_vwan2" = "1" ] || [ "$use_vwan3" = "1" ]; }; then
        msg "实体 LAN 出口和虚拟出口不能混用"
        exit 2
    fi

    stop_lite_lb
    stop_mwan_runtime
    ensure_mwan_base
    set_wan_common
    uci set network.@device[0].stp='1'

    SELECTED_LOGICAL=""
    [ "$use_wan" = "1" ] && SELECTED_LOGICAL="$SELECTED_LOGICAL wan"

    if [ "$use_vwan2" = "1" ] || [ "$use_vwan3" = "1" ]; then
        modprobe macvlan >/dev/null 2>&1 || true
        uci set network.@switch_vlan[0].ports='1 2 3 6'
        uci -q delete network.vlan_wan2 >/dev/null 2>&1 || true
        uci -q delete network.vlan_wan3 >/dev/null 2>&1 || true
        if [ "$use_vwan2" = "1" ]; then set_macwan2; SELECTED_LOGICAL="$SELECTED_LOGICAL wan2"; else uci -q delete network.macwan2_dev >/dev/null 2>&1 || true; set_wan2_none; fi
        if [ "$use_vwan3" = "1" ]; then set_macwan3; SELECTED_LOGICAL="$SELECTED_LOGICAL wan3"; else uci -q delete network.macwan3_dev >/dev/null 2>&1 || true; set_wan3_none; fi
    else
        clear_macvlan
        lan_ports="3 6"
        lan_ports="$(echo "$lan_ports" | sed 's/^ *//')"
        uci set network.@switch_vlan[0].ports="$lan_ports"

        if [ "$use_lan1" = "1" ]; then set_wan2_physical; SELECTED_LOGICAL="$SELECTED_LOGICAL wan2"; else uci -q delete network.vlan_wan2 >/dev/null 2>&1 || true; set_wan2_none; fi
        if [ "$use_lan2" = "1" ]; then set_wan3_physical; SELECTED_LOGICAL="$SELECTED_LOGICAL wan3"; else uci -q delete network.vlan_wan3 >/dev/null 2>&1 || true; set_wan3_none; fi
    fi

    SELECTED_LOGICAL="$(echo "$SELECTED_LOGICAL" | sed 's/^ *//')"
    [ -n "$SELECTED_LOGICAL" ] || { msg "没有可用逻辑出口"; exit 2; }

    echo "$SELECTED_LOGICAL" > "$STATE"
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
    sleep 6
    stop_mwan_runtime
    recover_services
    msg "出口已保存: $SELECTED_LOGICAL；轻量均衡未启动"
}

iface_up() {
    ifstatus "$1" 2>/dev/null | jsonfilter -e '@.up' 2>/dev/null | grep -q '^true$'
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

setup_iface_route() {
    local iface="$1" table mark pref dev gw cidr addr
    table="$(table_of "$iface")"
    mark="$(mark_of "$iface")"
    pref="$(pref_of "$iface")"

    ip route flush table "$table" >/dev/null 2>&1 || true
    while ip rule del pref "$pref" >/dev/null 2>&1; do :; done

    iface_up "$iface" || return 1
    dev="$(iface_dev "$iface")"
    [ -n "$dev" ] || return 1
    cidr="$(iface_cidr "$dev")"
    addr="$(iface_addr "$dev")"
    gw="$(iface_gw "$iface" "$dev")"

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
    local policy="$1" desired active iface count
    case "$policy" in
        selected) desired="$(selected_words)" ;;
        only_wan) desired="wan" ;;
        only_wan2) desired="wan2" ;;
        only_wan3) desired="wan3" ;;
        *) msg "策略无效: $policy"; exit 2 ;;
    esac

    stop_mwan_runtime
    stop_lite_lb

    active=""
    for iface in $desired; do
        if setup_iface_route "$iface"; then
            active="$active $iface"
        fi
    done
    active="$(echo "$active" | sed 's/^ *//')"
    [ -n "$active" ] || { msg "没有已联网的选中出口，未启动轻量均衡"; exit 1; }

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
    ipt -t mangle -I PREROUTING 1 -i br-lan -j "$CHAIN_PRE"
    ipt -t mangle -A OUTPUT -j "$CHAIN_OUT"
    ensure_radio1_up
    msg "轻量均衡已启动: $active；未启动 mwan3"
}

normal_mode() {
    stop_lite_lb
    apply_selection wan
    stop_mwan_runtime
    msg "已恢复普通模式: 仅 WAN，mwan3 关闭"
}

status_mode() {
    echo "selected=$(selected_words)"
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
        shift
        apply_selection "$@"
        ;;
    normal|off)
        normal_mode
        ;;
    stop|stoplb)
        stop_lite_lb
        stop_mwan_runtime
        recover_services
        msg "轻量均衡已停止；出口选择保留"
        ;;
    start)
        shift
        start_lite_lb "${1:-selected}"
        ;;
    status)
        status_mode
        ;;
    *)
        echo "usage: $0 apply wan [lan1] [lan2] | apply wan [vwan2] [vwan3] | start selected|only_wan|only_wan2|only_wan3 | stoplb | normal | status" >&2
        exit 2
        ;;
esac
"""


CONTROLLER = r"""module("luci.controller.ra81contest", package.seeall)

local sys = require "luci.sys"
local http = require "luci.http"

function index()
    entry({"admin", "services", "loadbalance"}, call("action_index"), _("负载均衡"), 2).leaf = true
end

local function exec(cmd)
    return sys.exec(cmd .. " 2>&1") or ""
end

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function first(s)
    return (s or ""):match("%S+") or ""
end

local function selected_words()
    local s = trim(exec("cat /etc/ra81-lb-selected 2>/dev/null || echo wan"))
    if s == "" then s = "wan" end
    return s
end

local function contains_word(s, w)
    return (" " .. s .. " "):find(" " .. w .. " ", 1, true) ~= nil
end

local function logical_count(s)
    local n = 0
    for _ in s:gmatch("%S+") do n = n + 1 end
    return n
end

local function apply_selection_from_form()
    local parts = {}
    if http.formvalue("egress_wan") == "1" then parts[#parts + 1] = "wan" end
    if http.formvalue("egress_lan1") == "1" then parts[#parts + 1] = "lan1" end
    if http.formvalue("egress_lan2") == "1" then parts[#parts + 1] = "lan2" end
    if http.formvalue("egress_vwan2") == "1" then parts[#parts + 1] = "vwan2" end
    if http.formvalue("egress_vwan3") == "1" then parts[#parts + 1] = "vwan3" end
    if #parts == 0 then
        return "没有选择任何出口，未修改。"
    end
    return trim(exec("/usr/libexec/ra81-lbctl apply " .. table.concat(parts, " ")))
end

local function collect_status(message)
    exec("/etc/init.d/mwan3 enabled >/dev/null 2>&1 || rm -rf /var/run/mwan3 /var/run/mwan3track")

    local selected = selected_words()
    local wan2_device = first(exec("uci -q get network.wan2.device"))
    local wan3_device = first(exec("uci -q get network.wan3.device"))
    local selected_lan1 = contains_word(selected, "wan2") and wan2_device == "eth1.3"
    local selected_lan2 = contains_word(selected, "wan3") and wan3_device == "eth1.4"
    local selected_vwan2 = contains_word(selected, "wan2") and wan2_device == "macwan2"
    local selected_vwan3 = contains_word(selected, "wan3") and wan3_device == "macwan3"

    local lite_mode = first(exec("cat /var/run/ra81-lite-lb/mode 2>/dev/null || echo stopped"))
    local lite_active = trim(exec("cat /var/run/ra81-lite-lb/active 2>/dev/null || echo none"))
    local lite_started_at = trim(exec("cat /var/run/ra81-lite-lb/started_at 2>/dev/null || echo none"))
    local mwan_enabled = first(exec("/etc/init.d/mwan3 enabled >/dev/null 2>&1 && echo enabled || echo disabled"))
    local mwan_running = first(exec("/etc/init.d/mwan3 status 2>/dev/null | head -n 1"))
    if mwan_running == "" then mwan_running = "inactive" end

    local state_text = "已配置，未开始均衡"
    local state_detail = "可先逐个认证出口；开始均衡不会启动完整 mwan3。"
    local state_class = "ra81-warn"
    if lite_mode ~= "stopped" then
        state_text = "轻量均衡运行中"
        state_detail = "活动出口: " .. lite_active .. "；mwan3 跟踪进程保持关闭。"
        state_class = "ra81-good"
    end
    if mwan_enabled == "enabled" or mwan_running == "running" then
        state_text = "警告：完整 mwan3 仍在运行"
        state_detail = "请点“停止轻量均衡”或“恢复普通模式”，避免无线再次掉线。"
        state_class = "ra81-danger"
    end

    return {
        message = message,
        selected = selected,
        selected_count = tostring(logical_count(selected)),
        selected_wan = contains_word(selected, "wan"),
        selected_lan1 = selected_lan1,
        selected_lan2 = selected_lan2,
        selected_vwan2 = selected_vwan2,
        selected_vwan3 = selected_vwan3,
        lite_mode = lite_mode,
        lite_active = lite_active,
        lite_started_at = lite_started_at,
        state_text = state_text,
        state_detail = state_detail,
        state_class = state_class,
        mwan_enabled = mwan_enabled,
        mwan_running = mwan_running,
        ua3f_running = first(exec("/etc/init.d/ua3f running && echo running || echo stopped")),
        lan_ports = trim(exec("uci -q get network.@switch_vlan[0].ports")),
        wan2_proto = first(exec("uci -q get network.wan2.proto")),
        wan3_proto = first(exec("uci -q get network.wan3.proto")),
        wan2_device = wan2_device,
        wan3_device = wan3_device,
        ifstatus = exec("for i in wan wan2 wan3 lan; do echo '---' $i; ifstatus $i 2>/dev/null | jsonfilter -e '@.up' -e '@.pending' -e '@.device' -e '@[\"ipv4-address\"][0].address' 2>/dev/null; done"),
        protect = exec("iptables -t mangle -S | grep -E 'RA81_LB|UA3F|TPROXY|NFQUEUE|TTL' | head -n 120; ip6tables -t mangle -S | grep HL"),
        routes = exec("ip -4 route show | sed -n '1,60p'; echo '--- rules'; ip rule list | sed -n '1,60p'; for t in 101 102 103; do echo '--- table' $t; ip route show table $t 2>/dev/null; done"),
        processes = exec("ps w | grep -E '[m]wan3|[m]wan3track|[m]wan3rtmon|[u]a3f|[h]ostapd' || true")
    }
end

function action_index()
    local message = nil
    local action = http.formvalue("action")

    if http.getenv("REQUEST_METHOD") == "POST" then
        local form_token = http.formvalue("token")
        if form_token ~= luci.dispatcher.context.authsession then
            message = "Token invalid; action denied."
        elseif action == "apply_selection" then
            message = apply_selection_from_form()
        elseif action == "start_selected" then
            message = trim(exec("/usr/libexec/ra81-lbctl start selected"))
        elseif action == "auth_wan" then
            message = trim(exec("/usr/libexec/ra81-lbctl start only_wan"))
        elseif action == "auth_wan2" then
            message = trim(exec("/usr/libexec/ra81-lbctl start only_wan2"))
        elseif action == "auth_wan3" then
            message = trim(exec("/usr/libexec/ra81-lbctl start only_wan3"))
        elseif action == "stop_lb" then
            message = trim(exec("/usr/libexec/ra81-lbctl stoplb"))
        elseif action == "normal" then
            message = trim(exec("/usr/libexec/ra81-lbctl normal"))
        elseif action == "ua3f_recover" then
            message = trim(exec("/usr/libexec/ra81-ua3f-recover && echo UA3F 防护已恢复"))
        else
            message = "状态已刷新。"
        end
    end

    luci.template.render("ra81contest/control", collect_status(message))
end
"""


VIEW = r"""<%+header%>

<style>
.ra81-wrap { max-width: 1180px; }
.ra81-panel { background: #fff; border: 1px solid #d8d8d8; border-radius: 6px; padding: 18px 22px; margin: 16px 0; }
.ra81-title { font-size: 22px; font-weight: 700; margin: 0 0 12px; }
.ra81-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); gap: 12px; }
.ra81-option { display: block; border: 1px solid #cfcfcf; border-radius: 6px; padding: 12px 14px; background: #f8f8f8; font-size: 18px; }
.ra81-option input { transform: scale(1.25); margin-right: 8px; }
.ra81-option small { display: block; margin-left: 28px; color: #666; font-size: 14px; line-height: 1.45; }
.ra81-actions { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
.ra81-actions button { min-height: 40px; }
.ra81-status { width: 100%; border-collapse: collapse; }
.ra81-status td { border-bottom: 1px solid #e5e5e5; padding: 8px 10px; font-size: 16px; vertical-align: top; }
.ra81-status td:first-child { width: 180px; color: #555; }
.ra81-good { color: #168a3a; font-weight: 700; }
.ra81-warn { color: #b36b00; font-weight: 700; }
.ra81-danger { color: #b00020; font-weight: 700; }
.ra81-pre { white-space: pre-wrap; font-size: 13px; line-height: 1.4; background: #f7f7f7; border: 1px solid #ddd; border-radius: 6px; padding: 10px; }
.ra81-note { color: #555; font-size: 14px; line-height: 1.6; margin: 8px 0 0; }
</style>

<div class="ra81-wrap">
<h2 name="content">负载均衡</h2>

<% if message then %>
<div class="alert-message success"><%=pcdata(message)%></div>
<% end %>

<div class="ra81-panel">
    <div class="ra81-title">1. 选择出口</div>
    <form method="post" action="<%=REQUEST_URI%>">
        <input type="hidden" name="token" value="<%=luci.dispatcher.context.authsession%>" />
        <div class="ra81-grid">
            <label class="ra81-option">
                <input type="checkbox" name="egress_wan" value="1" <% if selected_wan then %>checked="checked"<% end %> />
                WAN 口
                <small>路由器独立 WAN 口。只选它就是单账号普通模式。</small>
            </label>
            <label class="ra81-option">
                <input type="checkbox" name="egress_lan1" value="1" <% if selected_lan1 then %>checked="checked"<% end %> />
                LAN1 作为 WAN2
                <small>实体多网口第二账号。保存后 LAN1 不再是后台管理口。</small>
            </label>
            <label class="ra81-option">
                <input type="checkbox" name="egress_lan2" value="1" <% if selected_lan2 then %>checked="checked"<% end %> />
                LAN2 作为 WAN3
                <small>实体多网口第三账号。保存后 LAN2 不再是后台管理口。</small>
            </label>
            <label class="ra81-option">
                <input type="checkbox" name="egress_vwan2" value="1" <% if selected_vwan2 then %>checked="checked"<% end %> />
                虚拟 WAN2
                <small>单网线多 MAC 实验。不要和 LAN1/LAN2 实体出口同时勾选。</small>
            </label>
            <label class="ra81-option">
                <input type="checkbox" name="egress_vwan3" value="1" <% if selected_vwan3 then %>checked="checked"<% end %> />
                虚拟 WAN3
                <small>单网线第三账号实验。上游不一定接受多个 MAC。</small>
            </label>
        </div>
        <div class="cbi-page-actions ra81-actions" style="margin-top:14px">
            <button class="cbi-button cbi-button-apply" name="action" value="apply_selection" type="submit">保存出口选择</button>
            <button class="cbi-button cbi-button-reset" name="action" value="normal" type="submit">恢复普通模式</button>
            <button class="cbi-button cbi-button-save" name="action" value="ua3f_recover" type="submit">恢复 UA3F 防护</button>
            <button class="cbi-button" name="action" value="refresh" type="submit">刷新</button>
        </div>
    </form>
</div>

<div class="ra81-panel">
    <div class="ra81-title">2. 认证与测速</div>
    <form method="post" action="<%=REQUEST_URI%>">
        <input type="hidden" name="token" value="<%=luci.dispatcher.context.authsession%>" />
        <div class="cbi-page-actions ra81-actions">
            <button class="cbi-button" name="action" value="auth_wan" type="submit">只走 WAN 去认证</button>
            <button class="cbi-button" name="action" value="auth_wan2" type="submit">只走 WAN2 去认证</button>
            <button class="cbi-button" name="action" value="auth_wan3" type="submit">只走 WAN3 去认证</button>
            <button class="cbi-button cbi-button-apply" name="action" value="start_selected" type="submit">开始选中出口轻量均衡</button>
            <button class="cbi-button cbi-button-reset" name="action" value="stop_lb" type="submit">停止轻量均衡</button>
        </div>
        <p class="ra81-note">这些按钮不会启动完整 mwan3，所以不会拉起 mwan3track/rtmon。所有出口仍经过 UA3F、TTL、HL 和 TCP 时间戳处理。</p>
    </form>
</div>

<div class="ra81-panel">
    <div class="ra81-title">当前状态</div>
    <table class="ra81-status">
        <tr><td>选中出口</td><td><strong><%=pcdata(selected)%></strong>，共 <%=pcdata(selected_count)%> 个</td></tr>
        <tr><td>负载状态</td><td><span class="<%=pcdata(state_class)%>"><%=pcdata(state_text)%></span>，<%=pcdata(state_detail)%></td></tr>
        <tr><td>轻量模式</td><td><%=pcdata(lite_mode)%>；活动出口 <strong><%=pcdata(lite_active)%></strong>；启动时间 <%=pcdata(lite_started_at)%></td></tr>
        <tr><td>UA3F</td><td><span class="<%=ua3f_running == 'running' and 'ra81-good' or 'ra81-danger'%>"><%=pcdata(ua3f_running)%></span></td></tr>
        <tr><td>完整 mwan3</td><td><%=pcdata(mwan_enabled)%> / <%=pcdata(mwan_running)%></td></tr>
        <tr><td>LAN 端口</td><td><%=pcdata(lan_ports)%></td></tr>
        <tr><td>WAN2</td><td><%=pcdata(wan2_device)%> / <%=pcdata(wan2_proto)%></td></tr>
        <tr><td>WAN3</td><td><%=pcdata(wan3_device)%> / <%=pcdata(wan3_proto)%></td></tr>
    </table>
    <p class="ra81-note">高级手动页面仍在“网络 -> Load Balancing”。比赛现场优先用本页，除非明确要手动增删改查 mwan3 配置。</p>
</div>

<div class="ra81-panel">
    <div class="ra81-title">接口</div>
    <pre class="ra81-pre"><%=pcdata(ifstatus ~= "" and ifstatus or "NO_IFSTATUS")%></pre>
</div>

<div class="ra81-panel">
    <div class="ra81-title">防护与分流规则</div>
    <pre class="ra81-pre"><%=pcdata(protect ~= "" and protect or "NO_PROTECT_RULES")%></pre>
</div>

<div class="ra81-panel">
    <div class="ra81-title">路由</div>
    <pre class="ra81-pre"><%=pcdata(routes ~= "" and routes or "NO_ROUTES")%></pre>
</div>

<div class="ra81-panel">
    <div class="ra81-title">关键进程</div>
    <pre class="ra81-pre"><%=pcdata(processes ~= "" and processes or "NO_PROCESS")%></pre>
</div>
</div>

<%+footer%>
"""


def run(client, command, data=None, timeout=60):
    stdin, stdout, stderr = client.exec_command(command, timeout=timeout)
    if data is not None:
        stdin.write(data)
        stdin.channel.shutdown_write()
    out = stdout.read().decode("utf-8", errors="replace")
    err = stderr.read().decode("utf-8", errors="replace")
    code = stdout.channel.recv_exit_status()
    return code, out, err


def write_remote(client, path, content, mode="0644"):
    data = content.encode("utf-8")
    command = f"umask 022; cat > {path}; chmod {mode} {path}"
    code, out, err = run(client, command, data=data.decode("utf-8"), timeout=60)
    if code != 0:
        raise RuntimeError(f"write {path} failed: {code}\n{out}\n{err}")


def main():
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(
        HOST,
        username=USER,
        password=PASSWORD,
        look_for_keys=False,
        allow_agent=False,
        timeout=8,
        banner_timeout=8,
        auth_timeout=8,
    )

    prep = r"""
set -e
ts="$(date +%Y%m%d-%H%M%S)"
mkdir -p /usr/lib/lua/luci/view/ra81contest
cp /usr/libexec/ra81-lbctl "/usr/libexec/ra81-lbctl.bak-lite-$ts" 2>/dev/null || true
cp /usr/lib/lua/luci/controller/ra81contest.lua "/usr/lib/lua/luci/controller/ra81contest.lua.bak-lite-$ts" 2>/dev/null || true
cp /usr/lib/lua/luci/view/ra81contest/control.htm "/usr/lib/lua/luci/view/ra81contest/control.htm.bak-lite-$ts" 2>/dev/null || true
/usr/libexec/ra81-lbctl stoplb >/dev/null 2>&1 || true
/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
/etc/init.d/mwan3 disable >/dev/null 2>&1 || true
"""
    code, out, err = run(client, prep, timeout=60)
    print(out)
    if err.strip():
        print("=== prep stderr ===")
        print(err)

    write_remote(client, "/usr/libexec/ra81-lbctl", LBCTL, "0755")
    write_remote(client, "/usr/lib/lua/luci/controller/ra81contest.lua", CONTROLLER, "0644")
    write_remote(client, "/usr/lib/lua/luci/view/ra81contest/control.htm", VIEW, "0644")

    verify = r"""
echo '=== syntax ==='
sh -n /usr/libexec/ra81-lbctl && echo LBCTL_SYNTAX_OK
lua -e 'assert(loadfile("/usr/lib/lua/luci/controller/ra81contest.lua"))' && echo LUA_CONTROLLER_SYNTAX_OK
echo '=== status ==='
/usr/libexec/ra81-lbctl status
echo '=== clear luci cache ==='
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache 2>/dev/null || true
/etc/init.d/uhttpd restart >/dev/null 2>&1 || true
echo UHTTPD_RESTARTED
"""
    code, out, err = run(client, verify, timeout=60)
    print(out)
    if err.strip():
        print("=== verify stderr ===")
        print(err)
    if code != 0:
        raise SystemExit(code)
    client.close()


if __name__ == "__main__":
    main()
