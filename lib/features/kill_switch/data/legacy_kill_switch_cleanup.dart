import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// DgadenVPN up to 5.0.12 had a kill switch of its own on Windows: it set Windows Firewall to block
/// outgoing traffic and kept the previous policy in the preferences. If the app was replaced while
/// that block was in place (a crash, a dropped VPN), nothing else would ever lift it and the
/// computer would stay offline, so the first start of a newer version does.
const _engagedKey = 'dgaden-kill-switch-engaged';
const _policyKey = 'dgaden-kill-switch-saved-policy';
const _profiles = ['domainprofile', 'privateprofile', 'publicprofile'];
const _rules = ['app', 'core', 'tunnel', 'home network', 'dhcp', 'private networks', 'tailscale'];

Future<void> releaseLegacyKillSwitch(SharedPreferences preferences) async {
  if (!Platform.isWindows || !(preferences.getBool(_engagedKey) ?? false)) return;
  final log = Logger('app.LegacyKillSwitch');
  try {
    if (!await _run(legacyKillSwitchPolicyCommands(preferences.getString(_policyKey)))) {
      log.warning('the old firewall block is still in place; trying again on the next start');
      return;
    }
    await preferences.setBool(_engagedKey, false);
    log.info('the old firewall block was removed');
  } catch (e) {
    log.warning('could not remove the old firewall block', e);
  }
}

/// The netsh commands that give back the policy saved in [saved], then remove the old rules.
/// The outgoing policy never goes back to blocking: that would be the old kill switch's own.
@visibleForTesting
List<String> legacyKillSwitchPolicyCommands(String? saved) {
  var policies = List.filled(_profiles.length, 'BlockInbound');
  try {
    final list = (jsonDecode(saved ?? '[]') as List).map((e) => (e as Map<String, dynamic>)['in'] as String).toList();
    const known = {'blockinboundalways', 'blockinbound', 'allowinbound'};
    if (list.length == _profiles.length && list.every((e) => known.contains(e.toLowerCase()))) policies = list;
  } catch (_) {}
  return [
    for (final (i, profile) in _profiles.indexed)
      'netsh advfirewall set $profile firewallpolicy ${policies[i]},AllowOutbound',
    for (final rule in _rules) 'netsh advfirewall firewall delete rule name="DgadenVPN Kill Switch - $rule"',
  ];
}

/// Runs [commands] from a script, elevated: changing the firewall needs an administrator, and the
/// app itself no longer runs as one. True once the policies were set (a missing rule is no failure).
Future<bool> _run(List<String> commands) async {
  final dir = await Directory.systemTemp.createTemp('dgadenvpn');
  try {
    final script = File('${dir.path}\\release.cmd');
    await script.writeAsString(
      ['@echo off', for (final c in commands.take(_profiles.length)) '$c || exit /b 1', ...commands.skip(_profiles.length), 'exit /b 0'].join('\r\n'),
    );
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "\$p = Start-Process -FilePath '${script.path.replaceAll("'", "''")}' -Verb RunAs -WindowStyle Hidden -Wait -PassThru; exit \$p.ExitCode",
    ]);
    return result.exitCode == 0;
  } finally {
    await dir.delete(recursive: true);
  }
}
