// Zabbix 7.0 webhook media type for self-hosted ntfy.
// Media type parameters (macros): url, topic, token, subject, message, severity, zabbix_url.
// Duktape-compatible script (Zabbix webhook engine).
var p = JSON.parse(value);
var req = new HttpRequest();
req.addHeader('Content-Type: application/json');
if (p.token) {
    req.addHeader('Authorization: Bearer ' + p.token);
}

var sev = String(p.severity || '').toLowerCase();
var priority = 3;
if (sev.indexOf('disaster') !== -1) { priority = 5; }
else if (sev.indexOf('high') !== -1) { priority = 4; }
else if (sev.indexOf('average') !== -1) { priority = 3; }
else if (sev.indexOf('warning') !== -1) { priority = 3; }
else if (sev.indexOf('information') !== -1) { priority = 2; }

var subject = String(p.subject || 'Zabbix');
var recovery = (subject.indexOf('[OK]') === 0);
if (recovery) { priority = 2; }

var tags = ['zabbix'];
if (recovery) { tags.push('ok'); } else { tags.push('alert'); }

var payload = JSON.stringify({
    topic: p.topic,
    title: subject,
    message: String(p.message || ''),
    priority: priority,
    tags: tags,
    click: p.zabbix_url,
    actions: [{ action: 'view', label: 'Open Zabbix', url: p.zabbix_url, clear: true }]
});

// POST the JSON body to the ntfy root URL; "topic" is a JSON field.
var resp = req.post(p.url, payload);
if (req.getStatus() !== 200) {
    throw 'ntfy returned HTTP ' + req.getStatus() + ': ' + resp;
}
return resp;
