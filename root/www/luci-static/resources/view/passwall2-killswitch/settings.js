'use strict';
'require view';
'require form';
'require fs';
'require poll';

function sharedRules() {
	var output = E('div');
	var filter = E('select', { 'class': 'cbi-input-select', 'aria-label': _('Filter by action') });
	var refresh = E('button', { 'type': 'button', 'class': 'btn' }, _('Refresh'));
	var data;

	function draw() {
		var rows = Array.isArray(data.rules) ? data.rules : [];
		var chosen = filter.value || 'All';
		var items = [];
		var counts = { All: rows.length, Direct: 0, Proxy: 0, Block: 0, Unknown: 0 };
		rows.forEach(function(r, i) {
			counts[r.action]++;
			if (chosen !== 'All' && chosen !== r.action) return;
			var domains = Array.isArray(r.domains) ? r.domains : [];
			var ips = Array.isArray(r.ips) ? r.ips : [];
			var title = (i + 1) + '. ' + r.label + ' · ' + r.action;
			if (r.inherited) title += ' (' + _('Default') + ')';
			var body = [E('summary', { 'style': 'cursor:pointer' }, [
				E('strong', {}, [title]),
				' · ' + _('Domains') + ' ' + domains.length + ' · IP ' + ips.length
			])];
			body.push(E('small', {}, [_('Network') + ' ' + r.network]));
			if (r.restricted)
				body.push(E('p', {}, _('Additional match conditions apply. See Rule Manage.')));
			if (r.action === 'Direct' && (!ips.length || r.restricted))
				body.push(E('p', {}, _('This rule adds no direct IP exception to the guard.')));
			if (domains.length) body.push(E('pre', { 'style': 'max-height:14em;overflow:auto' }, [domains.join('\n')]));
			if (ips.length) body.push(E('pre', { 'style': 'max-height:14em;overflow:auto' }, [ips.join('\n')]));
			items.push(E('details', { 'style': 'padding:.4em 0' }, body));
		});
		filter.replaceChildren();
		Object.keys(counts).forEach(function(key) {
			if (key === 'Unknown' && !counts[key]) return;
			filter.appendChild(E('option', { 'value': key }, key + ' (' + counts[key] + ')'));
		});
		filter.value = chosen in counts && (chosen !== 'Unknown' || counts.Unknown) ? chosen : 'All';
		output.replaceChildren(E('p', {}, [data.active ?
			_('Default action') + ' · ' + data.default :
			_('No active PassWall2 shunt. Smart grants no direct address exceptions.')]));
		if (items.length) items.forEach(function(item) { output.appendChild(item); });
		else if (data.active) output.appendChild(E('p', {}, _('No matching rules.')));
	}
	function load() {
		refresh.disabled = filter.disabled = true;
		output.textContent = _('Reading PassWall2 rules…');
		return fs.exec('/usr/libexec/passwall2-killswitch/rules', []).then(function(r) {
			if (r.code !== 0) throw new Error();
			data = JSON.parse(r.stdout);
			draw();
			filter.disabled = false;
		}).catch(function() {
			output.textContent = _('Could not read the active PassWall2 rules.');
		}).finally(function() { refresh.disabled = false; });
	}
	refresh.addEventListener('click', load);
	filter.addEventListener('change', draw);
	load();
	return E('div', {}, [
		E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:.5em;align-items:center' }, [
			filter, refresh, E('a', { 'class': 'btn', 'target': '_blank', 'rel': 'noopener',
				'href': L.url('admin', 'services', 'passwall2', 'rule') }, _('Open Rule Manage'))
		]),
		E('p', {}, _('Active shunt rules in PassWall2 order. The guard imports explicit IP, CIDR and GeoIP matches. Domain-only rules cannot open direct access. Refresh reads settings without applying them.')),
		output
	]);
}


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
		o.value('smart', _('Smart — PassWall2 rules'));
		o.value('strict', _('Strict — proxy only'));
		o.default = 'off';
		o.rmempty = false;
		o.description = _('Smart uses the active PassWall2 shunt’s direct address rules. Strict blocks all direct Internet destinations except the configured proxy transport endpoints.');

		o = s.option(form.DummyValue, '_rules', _('PassWall2 Rule Manage'));
		o.depends('mode', 'smart');
		o.renderWidget = sharedRules;

		o = s.option(form.DynamicList, 'local_device', _('Trusted local interfaces'));
		o.rmempty = false;
		o.default = ['br-lan'];
		o.description = _('Linux interface names, not UCI network names. Never add WAN, PPPoE, or an upstream device: doing so bypasses this guard.');
		o.validate = function(section, value) {
			// DynamicList validates the add-item box separately. rmempty=false
			// still requires at least one interface in the submitted list.
			if (value === '') return true;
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
