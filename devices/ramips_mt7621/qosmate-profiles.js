'use strict';
'require view';
'require form';
'require ui';
'require uci';
'require fs';

function validIPv4(value) {
    if (!value)
        return true;
    var parts = value.split('/');
    if (parts.length > 2)
        return false;
    var octets = parts[0].split('.');
    if (octets.length !== 4)
        return false;
    for (var i = 0; i < octets.length; i++) {
        if (!/^\d{1,3}$/.test(octets[i]) || Number(octets[i]) > 255)
            return false;
    }
    return parts.length === 1 || (/^\d{1,2}$/.test(parts[1]) && Number(parts[1]) <= 32);
}

return view.extend({
    handleSaveApply: function(ev) {
        return this.handleSave(ev)
            .then(function() { return ui.changes.apply(); })
            .then(function() { return uci.load('qosmate'); })
            .then(function() {
                var profile = uci.get('qosmate', 'settings', 'profile') || 'gaming';
                var gameIP = (uci.get('qosmate', 'settings', 'gaming_device_ip') || '').trim();
                var torrentIP = (uci.get('qosmate', 'settings', 'torrent_device_ip') || '').trim();
                var videoIP = (uci.get('qosmate', 'settings', 'video_device_ip') || '').trim();
                var ips = [gameIP, torrentIP, videoIP].filter(Boolean);

                for (var i = 0; i < ips.length; i++) {
                    if (!validIPv4(ips[i]))
                        throw new Error('Проверьте IP-адрес или маску сети: ' + ips[i]);
                    if (ips.indexOf(ips[i]) !== i)
                        throw new Error('Один IP-адрес нельзя назначить сразу нескольким категориям.');
                }

                var presets = {
                    gaming:    { down: '270000', up: '90000', gameDown: '40900', gameUp: '13900' },
                    torrents:  { down: '270000', up: '90000', gameDown: '40900', gameUp: '13900' },
                    video:     { down: '285000', up: '95000', gameDown: '43150', gameUp: '14650' },
                    max_speed: { down: '294000', up: '98000', gameDown: '44500', gameUp: '15100' },
                    balanced:  { down: '285000', up: '95000', gameDown: '43150', gameUp: '14650' }
                };
                var p = presets[profile] || presets.gaming;

                uci.set('qosmate', 'global', 'enabled', '1');
                uci.set('qosmate', 'settings', 'ROOT_QDISC', 'hfsc');
                uci.set('qosmate', 'settings', 'DOWNRATE', p.down);
                uci.set('qosmate', 'settings', 'UPRATE', p.up);
                uci.set('qosmate', 'hfsc', 'GAMEUP', p.gameUp);
                uci.set('qosmate', 'hfsc', 'GAMEDOWN', p.gameDown);
                uci.set('qosmate', 'hfsc', 'gameqdisc', 'pfifo');
                uci.set('qosmate', 'hfsc', 'nongameqdisc', 'fq_codel');

                // Remove only rules created by this profile page; preserve manual rules.
                (uci.sections('qosmate', 'rule') || []).forEach(function(rule) {
                    if (rule.profile_managed === '1')
                        uci.remove('qosmate', rule['.name']);
                });

                function addProfileRule(ip, name, dscp) {
                    if (!ip)
                        return;
                    var section = uci.add('qosmate', 'rule');
                    uci.set('qosmate', section, 'name', name);
                    uci.set('qosmate', section, 'src_ip', ip);
                    uci.set('qosmate', section, 'class', dscp);
                    uci.set('qosmate', section, 'counter', '1');
                    uci.set('qosmate', section, 'enabled', '1');
                    uci.set('qosmate', section, 'profile_managed', '1');
                }

                addProfileRule(gameIP, 'Profile Gaming Device', 'cs5');
                addProfileRule(torrentIP, 'Profile Torrent Device', 'cs1');
                addProfileRule(videoIP, 'Profile Video Device', 'af41');

                return uci.save();
            })
            .then(function() { return ui.changes.apply(); })
            .then(function() { return uci.load('qosmate'); })
            .then(function() {
                return fs.exec_direct('/etc/init.d/qosmate', ['restart']);
            })
            .then(function() {
                ui.hideModal();
                window.location.reload();
            })
            .catch(function(err) {
                ui.hideModal();
                ui.addNotification(null, E('p', 'Не удалось применить профиль QoSmate: ' + err.message), 'error');
            });
    },

    render: function() {
        return uci.load('qosmate').then(function() {
            var m = new form.Map('qosmate', 'Профили QoSmate',
                'Выбери сценарий и при необходимости укажи IP устройств. Закрепи адреса устройств в DHCP. Скорости рассчитаны от линии 300/100 Мбит/с; при другой фактической скорости их нужно изменить.');

            var s = m.section(form.NamedSection, 'settings', 'settings', 'Профиль и устройства');
            s.anonymous = true;

            var o = s.option(form.ListValue, 'profile', 'Активный профиль',
                'Профиль задаёт скорость шейпинга и параметры HFSC. Изменения применяются после сохранения.');
            o.value('gaming', 'Игры — минимальная задержка');
            o.value('torrents', 'Торренты — фоновая загрузка');
            o.value('video', 'Видео — стабильный просмотр');
            o.value('max_speed', 'Максимальная скорость');
            o.value('balanced', 'Сбалансированный');
            o.default = 'gaming';

            o = s.option(form.Value, 'gaming_device_ip', 'IP игрового устройства',
                'Весь трафик с этого IP получает высокий приоритет CS5. Оставь пустым, если приоритет по устройству не нужен.');
            o.datatype = 'string';
            o.placeholder = 'Например, 192.168.1.100';
            o.rmempty = true;
            o.validate = function(section, value) {
                return validIPv4(value) || 'Укажи корректный IPv4-адрес или CIDR-маску.';
            };

            o = s.option(form.Value, 'torrent_device_ip', 'IP устройства с торрентами',
                'Весь трафик с этого IP помечается низким приоритетом CS1. Это надёжнее, чем пытаться угадать случайные порты BitTorrent.');
            o.datatype = 'string';
            o.placeholder = 'Например, 192.168.1.110';
            o.rmempty = true;
            o.validate = function(section, value) {
                return validIPv4(value) || 'Укажи корректный IPv4-адрес или CIDR-маску.';
            };

            o = s.option(form.Value, 'video_device_ip', 'IP устройства для видео',
                'Весь трафик с этого IP получает приоритет AF41. HTTPS-трафик YouTube нельзя надёжно отличить от обычного веб-трафика только по порту.');
            o.datatype = 'string';
            o.placeholder = 'Например, 192.168.1.120';
            o.rmempty = true;
            o.validate = function(section, value) {
                return validIPv4(value) || 'Укажи корректный IPv4-адрес или CIDR-маску.';
            };

            return m.render();
        });
    }
});
