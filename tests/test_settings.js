'use strict';
const assert = require('node:assert/strict');
const path = 'root/www/luci-static/resources/view/passwall2-killswitch/settings.js';
const source = require('node:fs').readFileSync(path, 'utf8');
const payload = { active: true, default: 'Proxy', rules: [
	{ label: '<b>test</b>', action: 'Direct', domains: ['<domain>'], ips: ['geoip:cn'], network: 'tcp,udp' },
	{ label: 'Second', action: 'Proxy', inherited: true },
	{ label: 'Third', action: 'Block' }
] };
const fs = { exec: async () => ({ code: 0, stdout: JSON.stringify(payload) }) };
// Exercise the validator attached to the real form option. LuCI calls it
// on the optional add-item input even after br-lan is already in the list.
const options = {};
const form = {
	Map: class {
		section() {
			return { option(type, name) {
				return options[name] = { value() {}, depends() {} };
			} };
		}
		render() {}
	}
};
new Function('view', 'form', 'poll', 'E', '_', source)(
	{ extend: v => v }, form, { add() {} }, E, s => s
).render();
const devices = options.local_device;
assert.equal(devices.rmempty, false);
assert.deepEqual(devices.default, ['br-lan']);
for (const value of ['br-lan', '', 'eth0.10', 'br_guest', 'a'.repeat(15)])
	assert.equal(devices.validate('main', value), true, JSON.stringify(value));
for (const value of ['lo', ' ', 'br lan', 'br-lan,eth0', 'wan*', 'a'.repeat(16)])
	assert.equal(devices.validate('main', value), 'Invalid interface name', value);
function E(tag, attrs, children) {
	// LuCI interprets a bare string as HTML. Arrays create text nodes.
	if (typeof children === 'string') assert(!children.includes('<'));
	return {
		tag, attrs, children: children || [],
		replaceChildren(...args) { this.children = args; },
		appendChild(el) { this.children.push(el); },
		addEventListener(event, callback) { this[event] = callback; }
	};
}
const render = new Function('fs', 'E', '_', 'L',
	source.split('return view.extend')[0] + '\nreturn sharedRules;'
)(fs, E, s => s, { url: (...parts) => parts.join('/') });
const panel = render();
const [toolbar, , output] = panel.children;
const [filter, refresh, link] = toolbar.children;
setImmediate(async () => {
	assert.equal(filter.disabled, false);
	assert.equal(link.attrs.href, 'admin/services/passwall2/rule');
	assert.equal(output.children.length, 4);
	assert.match(JSON.stringify(output.children), /geoip:cn/);
	assert.match(JSON.stringify(output.children), /<domain>/);
	filter.value = 'Block';
	filter.change();
	assert.equal(output.children.length, 2);
	assert.match(JSON.stringify(output.children), /Third/);
	assert.doesNotMatch(JSON.stringify(output.children), /geoip:cn/);
	payload.rules = [];
	await refresh.click();
	assert.match(JSON.stringify(output.children), /No matching rules/);
});
