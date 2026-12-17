-- SPDX-License-Identifier: GPL-2.0-or-later
-- Never return a node, endpoint, credential, or the full UCI section to RPC.
local M = {}
local function lines(text)
    local result = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        line = line:gsub("#.*", ""):match("^%s*(.-)%s*$")
        if line ~= "" then result[#result+1] = line end
    end
    return result
end

function M.read(u)
    local config = "passwall2"
    local id = u:get(config, "@global[0]", "node")
    local node = id and u:get_all(config, id)
    local result = { rules = {}, active = false }
    if not node or node[".type"] ~= "nodes" or node.protocol ~= "_shunt" then return result end
    result.active = true
    local function target(value)
        if value == "_direct" then return "Direct" end
        if value == "_blackhole" then return "Block" end
        if value and u:get(config, value) == "nodes" then return "Proxy" end
        return "Unknown"
    end
    result.default = target(node.default_node or "_direct")
    u:foreach(config, "shunt_rules", function(r)
        local key = r[".name"]
        if r.group ~= node.shunt_group or not r.remarks or not node[key] or node[key] == "" then return end
        local inherited = node[key] == "_default"
        local restricted = r.invert == "1"
        for _, name in ipairs({"protocol", "inbound", "source", "sourcePort", "port"}) do
            if r[name] and r[name] ~= "" then restricted = true end
        end
        local network = r.network or "tcp,udp"
        if network ~= "tcp" and network ~= "udp" and network ~= "tcp,udp" then restricted = true end
        result.rules[#result.rules+1] = {
            label = r.remarks, action = inherited and result.default or target(node[key]),
            inherited = inherited, domains = lines(r.domain_list), ips = lines(r.ip_list),
            restricted = restricted, network = network, inverted = r.invert == "1"
        }
    end)
    return result
end

local function address(s)
    local ip, prefix = s:match("^([^/]+)/(%d+)$")
    if not ip then ip = s end
    local family
    if ip:match("^%d+%.%d+%.%d+%.%d+$") then
        for part in ip:gmatch("%d+") do assert(tonumber(part) <= 255) end
        family = 4
    else
        assert(ip:find(":", 1, true) and ip:match("^[%x:.]+$"))
        family = 6
    end
    local bits = family == 4 and 32 or 128
    prefix = tonumber(prefix) or bits
    assert(prefix >= (family == 4 and 8 or 16) and prefix <= bits)
    return family, ip .. "/" .. prefix
end

-- Preserve the relative order of all address matches, including earlier
-- Proxy and Block exceptions inside a later Direct country prefix.
function M.compile(policy, dir, extract)
    local plan = assert(io.open(dir .. "/plan", "w"))
    local total = 0
    for i, rule in ipairs(policy.rules) do
        assert(i <= 256)
        local direct = rule.action == "Direct"
        if rule.inverted and not direct then error("inverted exclusion") end
        if #rule.ips > 0 and not (direct and rule.restricted) then
            local files = {}
            for _, f in ipairs({4,6}) do
                files[f] = assert(io.open(dir .. "/set" .. i .. "_" .. f, "w"))
            end
            local function add(s)
                local family, cidr = address(s)
                total = total + 1
                assert(total <= 100000)
                assert(files[family]:write(cidr, "\n"))
            end
            for _, value in ipairs(rule.ips) do
                local code = value:lower():match("^geoip:([a-z0-9_%-]+)$")
                if code then
                    local before = total
                    extract(code, add)
                    assert(total > before)
                else
                    add(value)
                end
            end
            for _, file in pairs(files) do assert(file:close()) end
            local net = rule.network == "tcp,udp" and "all" or rule.network
            if rule.restricted then net = "all" end
            assert(plan:write(i, " ", direct and "accept" or "drop", " ", net, "\n"))
        end
    end
    assert(plan:close())
end

function M.generate(u, dir)
    local base = u:get("passwall2", "@global_rules[0]", "v2ray_location_asset") or "/usr/share/v2ray/"
    assert(base:match("^/[%w%._/%-]+$") and dir:match("^/tmp/[%w%._/%-]+$"))
    local geo = base:gsub("/+$", "") .. "/geoip.dat"
    M.compile(M.read(u), dir, function(code, add)
        for _, flag in ipairs({"-ipv6=false", "-ipv4=false"}) do
            local file = dir .. "/geo"
            assert(io.open(file, "w")):close()
            local rc = os.execute("geoview -type geoip -action extract -input " .. geo ..
                " -list " .. code .. " " .. flag .. " -lowmem=true -output " .. file .. " >/dev/null 2>&1")
            assert(rc == 0 or rc == true)
            for line in io.lines(file) do if line ~= "" then add(line) end end
        end
    end)
end
return M
