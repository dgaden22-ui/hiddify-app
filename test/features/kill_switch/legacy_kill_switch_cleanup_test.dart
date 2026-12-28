import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/kill_switch/data/legacy_kill_switch_cleanup.dart';

void main() {
  test('gives back the saved incoming policies and always allows outgoing traffic', () {
    final commands = legacyKillSwitchPolicyCommands(
      '[{"in":"AllowInbound","out":"BlockOutbound"},{"in":"BlockInbound","out":"AllowOutbound"},'
      '{"in":"BlockInboundAlways","out":"AllowOutbound"}]',
    );
    expect(commands.take(3), [
      'netsh advfirewall set domainprofile firewallpolicy AllowInbound,AllowOutbound',
      'netsh advfirewall set privateprofile firewallpolicy BlockInbound,AllowOutbound',
      'netsh advfirewall set publicprofile firewallpolicy BlockInboundAlways,AllowOutbound',
    ]);
    expect(commands.skip(3), hasLength(7));
    expect(commands.last, 'netsh advfirewall firewall delete rule name="DgadenVPN Kill Switch - tailscale"');
  });

  test('a missing, broken or foreign saved policy falls back to the Windows default', () {
    for (final saved in [null, 'x', '[]', '[{"in":"a & del"},{"in":"b"},{"in":"c"}]']) {
      expect(
        legacyKillSwitchPolicyCommands(saved).take(3),
        everyElement(endsWith('firewallpolicy BlockInbound,AllowOutbound')),
      );
    }
  });
}
