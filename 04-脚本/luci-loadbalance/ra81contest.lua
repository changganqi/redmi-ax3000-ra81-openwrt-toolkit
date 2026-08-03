module("luci.controller.ra81contest", package.seeall)

local sys = require "luci.sys"
local http = require "luci.http"

function index()
    entry({"admin", "services", "loadbalance"}, call("action_index"), _("负载均衡"), 2).leaf = true
end

local function exec(cmd)
    return sys.exec(cmd .. " 2>&1") or ""
end

local function mwan3_process()
    return exec("ps w | grep -E '[m]wan3|[m]wan3track|[m]wan3rtmon'")
end

local function collect_status(message)
    local mwan_enabled = exec("/etc/init.d/mwan3 enabled && echo enabled || echo disabled"):match("%S+") or "unknown"
    local mwan_running = exec("/etc/init.d/mwan3 running && echo running || echo stopped"):match("%S+") or "unknown"
    local mwan_proc = mwan3_process()
    local active_policy = exec("uci -q get mwan3.default_rule_v4.use_policy"):match("%S+") or "unknown"
    local wan2_device = exec("uci -q get network.wan2.device"):match("%S+") or "unknown"
    local wan3_device = exec("uci -q get network.wan3.device"):match("%S+") or "unknown"
    local link_mode = exec("/usr/libexec/ra81-mwan-mode status"):match("%S+") or "unknown"
    local ua3f_running = exec("/etc/init.d/ua3f running && echo running || echo stopped"):match("%S+") or "unknown"
    local ttl = exec("iptables -t mangle -S | grep -E 'TTL|NFQUEUE|TPROXY|UA3F|1080|10301' | head -n 20")
    local hl = exec("ip6tables -t mangle -S | grep HL")
    local ntp = exec("iptables -t nat -S | grep -E 'AI-campus-force-NTP-local|DNAT.*192.168.1.1:123'")
    local routes = exec("ip route show | sed -n '1,20p'")
    local mstatus = exec("mwan3 status | sed -n '1,120p'")

    return {
        message = message,
        mwan_enabled = mwan_enabled,
        mwan_running = mwan_running,
        mwan_proc = mwan_proc,
        active_policy = active_policy,
        wan2_device = wan2_device,
        wan3_device = wan3_device,
        link_mode = link_mode,
        ua3f_running = ua3f_running,
        ttl = ttl,
        hl = hl,
        ntp = ntp,
        routes = routes,
        mstatus = mstatus
    }
end

function action_index()
    local message = nil
    local action = http.formvalue("action")

    if http.getenv("REQUEST_METHOD") == "POST" then
        local form_token = http.formvalue("token")
        if form_token ~= luci.dispatcher.context.authsession then
            message = "请求令牌无效，已拒绝执行。"
        elseif action == "mwan_start" then
            exec("/etc/init.d/mwan3 enable")
            exec("/etc/init.d/mwan3 restart")
            message = "已执行：开启 mwan3 负载均衡。"
        elseif action == "mwan_stop" then
            exec("/etc/init.d/mwan3 stop")
            exec("/etc/init.d/mwan3 disable")
            exec("rm -rf /var/run/mwan3 /var/run/mwan3track")
            exec("/usr/libexec/ra81-ua3f-recover")
            message = "已执行：关闭 mwan3，并恢复 UA3F。"
        elseif action == "policy_balanced" then
            exec("uci set mwan3.default_rule_v4.use_policy='balanced'; uci commit mwan3")
            exec("/etc/init.d/mwan3 restart")
            message = "已切换：恢复三线均衡模式。"
        elseif action == "policy_wan" then
            exec("uci set mwan3.default_rule_v4.use_policy='only_wan'; uci commit mwan3")
            exec("/etc/init.d/mwan3 restart")
            message = "已切换：认证流量临时只走 wan。"
        elseif action == "policy_wan2" then
            exec("uci set mwan3.default_rule_v4.use_policy='only_wan2'; uci commit mwan3")
            exec("/etc/init.d/mwan3 restart")
            message = "已切换：认证流量临时只走 wan2。"
        elseif action == "policy_wan3" then
            exec("uci set mwan3.default_rule_v4.use_policy='only_wan3'; uci commit mwan3")
            exec("/etc/init.d/mwan3 restart")
            message = "已切换：认证流量临时只走 wan3。"
        elseif action == "mode_single" then
            exec("/usr/libexec/ra81-mwan-mode single")
            message = "已切换：单线多账号模式。wan2/wan3 使用 WAN 口上的虚拟 MAC。"
        elseif action == "mode_physical" then
            exec("/usr/libexec/ra81-mwan-mode physical")
            message = "已切换：多网口模式。wan2/wan3 恢复到独立物理口。"
        elseif action == "ua3f_recover" then
            exec("/usr/libexec/ra81-ua3f-recover")
            message = "已执行：恢复 UA3F 防火墙规则。"
        else
            message = "已刷新状态。"
        end
    end

    luci.template.render("ra81contest/control", collect_status(message))
end
