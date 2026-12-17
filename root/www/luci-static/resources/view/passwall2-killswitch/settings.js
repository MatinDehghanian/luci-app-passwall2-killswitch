'use strict';
'require view';
'require form';
'require fs';
'require poll';

return view.extend({
	render: function() {
		var m = new form.Map('passwall2_killswitch', _('PassWall2 Kill Switch'),
			_('Independent firewall guard. Active modes disable flow offloading. Configure from a trusted local connection; incorrect settings can block Internet access.'));
		var s = m.section(form.NamedSection, 'main', 'settings', _('Protection'));
		var status = E('span', {}, _('Checking firewall…'));
		var o = s.option(form.DummyValue, '_status', _('Runtime status'));
		o.renderWidget = function() { return status; };
		poll.add(function() {
			return fs.exec('/usr/libexec/passwall2-killswitch/status', []).then(function(r) {
				status.textContent = r.stdout.trim() || _('Unknown');
			}).catch(function() { status.textContent = _('Unable to read status'); });
		}, 5);

		o = s.option(form.ListValue, 'mode', _('Mode'));
		o.value('off', _('Disabled'));
		o.value('smart', _('Smart — Iran bypass'));
		o.value('strict', _('Strict — proxy only'));
		o.default = 'off';
		o.rmempty = false;
		o.description = _('Smart allows direct destinations in the installed Iran GeoIP list. Strict blocks all direct Internet destinations except the configured proxy transport endpoints.');

		o = s.option(form.DynamicList, 'local_device', _('Trusted local interfaces'));
		o.rmempty = false;
		o.default = ['br-lan'];
		o.description = _('Linux interface names, not UCI network names. Never add WAN, PPPoE, or an upstream device: doing so bypasses this guard.');
		o.validate = function(section, value) {
			return /^[A-Za-z0-9_.:-]{1,15}$/.test(value) && value !== 'lo' ? true : _('Invalid interface name');
		};

		o = s.option(form.DynamicList, 'endpoint', _('Proxy transport endpoints'));
		o.placeholder = 'tcp,203.0.113.10,443';
		o.description = _('One protocol,numeric-IP,port per entry. Add every node you may switch to, including UDP when required. For hostnames, configure a numeric server address and preserve TLS SNI; direct DNS bootstrap is blocked.');
		o.validate = function(section, value) {
			if (!value) return true;
			var match = /^(tcp|udp),([0-9a-fA-F:.]+),([0-9]{1,5})$/.exec(value);
			return match && Number(match[3]) >= 1 && Number(match[3]) <= 65535 ? true : _('Expected tcp or udp, numeric IP, and port');
		};

		return m.render();
	}
});
