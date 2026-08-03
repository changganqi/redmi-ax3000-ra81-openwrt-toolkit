local fs = require "nixio.fs"

module("luci.controller.nprotect", package.seeall)

function index()
    if not fs.access("/etc/config/nprotect") then
        return
    end

    local page = entry({"admin", "services", "nprotect"}, cbi("nprotect"), _("NProtect防护"), 60)
    page.dependent = true
end