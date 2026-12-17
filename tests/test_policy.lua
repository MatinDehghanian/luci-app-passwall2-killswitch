local base = arg[1] or "root/usr/libexec/passwall2-killswitch"
local p = dofile(base .. "/policy.lua")
local node = {[".type"]="nodes", protocol="_shunt", default_node="server",
              shunt_group="a", first="_blackhole", second="_default",
              third="_direct", fourth="_direct", password="do-not-export"}
local function rule(name, ips)
    return {[".name"]=name, remarks=name, group="a", ip_list=ips}
end
local rules = {rule("first","203.0.113.8"), rule("second","2001:db8::1"),
               rule("third","# ignore\ngeoip:CN\r\n198.51.100.0/24"), rule("fourth","192.0.2.0/24"),
               rule("unset","192.0.2.3"),rule("third","192.0.2.4")}
rules[3].domain_list = "geosite:cn\n# example\ndomain:example.com"
rules[4].source = "192.0.2.1"
rules[6].group = "b"
local u = {}
function u:get(_, key) return ({["@global[0]"]="current",server="nodes"})[key] end
function u:get_all(_, key) if key == "current" then return node end end
function u:foreach(_, _, fn) for _, r in ipairs(rules) do fn(r) end end
local policy = p.read(u)
assert(#policy.rules == 4 and not policy.password)
assert(policy.rules[1].action == "Block")
assert(policy.rules[2].action == "Proxy" and policy.rules[2].inherited)
assert(policy.rules[3].action == "Direct" and #policy.rules[3].domains == 2)
assert(policy.rules[4].restricted)
local tmp = os.tmpname()
assert(os.remove(tmp))
assert(os.execute("mkdir -m 700 " .. tmp) == 0)
local function extract(code, add)
    assert(code == "cn")
    add("203.0.113.0/24")
    add("2001:db8::/32")
end
local function read(name)
    local f = assert(io.open(tmp .. "/" .. name))
    local value = f:read("*a")
    f:close()
    return value
end
p.compile(policy, tmp, extract)
assert(read("plan") == "1 drop all\n2 drop all\n3 accept all\n")
assert(read("set1_4") == "203.0.113.8/32\n")
assert(read("set2_6") == "2001:db8::1/128\n")
assert(read("set3_4") == "203.0.113.0/24\n198.51.100.0/24\n")
assert(read("set3_6") == "2001:db8::/32\n")
for _, invalid in ipairs({"geoip:cn;bad", "0.0.0.0/0", "::/0", "999.1.1.1", "x.example"}) do
    policy.rules[3].ips = {invalid}
    assert(not pcall(p.compile, policy, tmp, extract))
end
node.default_node = "_direct"
assert(p.read(u).rules[2].action == "Direct")
node.protocol = "vless"
p.compile(p.read(u), tmp, extract)
assert(read("plan") == "")
assert(os.execute("rm -rf " .. tmp) == 0)
print("Shared rule checks passed")
