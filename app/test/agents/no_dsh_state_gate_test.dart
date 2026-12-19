// State providers that talk exclusively to DSH stay idle on connections with
// hasDsh == false instead of issuing requests against an agent-only client.

import 'package:dsh_app/state/account_notices_state.dart';
import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/auto_resume_state.dart';
import 'package:dsh_app/state/bots_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SshHost extends ActiveHostController {
  @override
  HostRef build() => const HostRef.ssh('agents-only');
}

HostConnection _agentsOnlyConnection() => HostConnection(
  client: DshClient(DshConnection(Uri(scheme: 'http', host: '127.0.0.1', port: 1))),
  label: '电脑',
  isLocal: false,
  kind: HostKind.ssh,
  hostId: 'agents-only',
  hasDsh: false,
);

void main() {
  test('DSH-only state providers stay idle when hasDsh is false', () async {
    final conn = _agentsOnlyConnection();
    final container = ProviderContainer(
      overrides: [
        activeHostProvider.overrideWith(_SshHost.new),
        activeConnectionProvider.overrideWithValue(AsyncData(conn)),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(accountNoticesProvider), isEmpty);
    expect(container.read(dsBotApiFactoryProvider)(conn), isNull);
    expect(container.read(dsBotProvider).availability, DsBotAvailability.offline);

    final autoResumeSub = container.listen(sessionAutoResumeProvider, (_, _) {});
    addTearDown(autoResumeSub.close);
    final autoResume = await container.read(sessionAutoResumeProvider.future);
    expect(autoResume, isNull);

    await expectLater(
      container.read(
        sessionImageProvider(('s1', const ImageAttachment(attachmentId: 'img1', mediaType: 'image/png'))).future,
      ),
      throwsA(isA<StateError>()),
    );
  });
}
