local sys = require "luci.sys"

local m, s, o

m = Map("nprotect",
    translate("NProtect"),
    translate('NProtect 防检测与加速功能设置。by_N0B0d7<br><a href="http://www.nd7.top/index.php/2026/03/01/%e6%a0%a1%e5%9b%ad%e7%bd%91%e8%b7%af%e7%94%b1%e5%99%a8%e4%bd%bf%e7%94%a8%e6%95%99%e7%a8%8b/" target="_blank" style="color:#00a2ff;text-decoration:underline;">[点击进入路由器教程网址]</a>')
)

function m.on_after_commit(self)
    sys.call("/etc/init.d/nprotect restart >/dev/null 2>&1")
end

s = m:section(TypedSection, "main", translate("常规设置"))
s.anonymous = true
s.addremove = false

o = s:option(Flag, "enable", translate("TTL防检测开关"))
o.rmempty = false
o.description = translate("锁定 IPv4 TTL 为 128，伪装成单一设备上网，减少多设备共享识别")

o = s:option(Flag, "enable2", translate("User-Agent防检测开关"))
o.rmempty = false
o.description = translate("开启后启动 ua2f，统一浏览器相关指纹；开启流量加速时会自动关闭此功能")

o = s:option(Flag, "enable3", translate("NTP时间戳防检测开关"))
o.rmempty = false
o.description = translate("此版本暂未实现时间戳开关控制，研发中")

o = s:option(Flag, "enable4", translate("软硬件加速开关"))
o.rmempty = false
o.description = translate("开启可启用加速从而提高网速，但大概率会导致 User-Agent 防检测失效,默认关闭。")

return m