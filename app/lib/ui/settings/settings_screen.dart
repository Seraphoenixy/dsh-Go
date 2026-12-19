import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/platform.dart';
import '../../desktop/ui/desktop_bits.dart';
import '../../desktop/ui/desktop_layout_state.dart' show desktopFirstRunDoneProvider;
import '../../desktop/window.dart';
import '../../l10n/l10n.dart';
import '../../runtime/runtime_state.dart';
import '../../state/agent_backend_state.dart';
import '../../state/android_features.dart';
import '../../state/ask_ai.dart' show askAiAvailableProvider;
import '../../state/easter_egg_state.dart';
import '../../state/hosts_state.dart';
import '../../state/phone_state.dart';
import '../../state/settings_state.dart';
import '../../state/slim_mode_state.dart';
import '../../state/system_actions_state.dart';
import '../../state/ui_mode_state.dart';
import '../../state/update_state.dart';
import '../common/ask_ai.dart';
import '../common/search_capsule.dart';
import '../features/feature_catalog.dart' show communityPage;
import '../pets/pet_settings_page.dart';
import '../phone/phone_control_screen.dart';
import '../phone/system_actions_page.dart';
import '../remote/agents_page.dart';
import '../remote/remote_screen.dart';
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../update/update_tiles.dart' show UpdateBadge;
import 'about_page.dart';
import 'appearance/appearance_page.dart';
import 'background_guide_page.dart';
import 'chat_text_size_tile.dart';
import 'diagnostics_page.dart';
import 'interface_page.dart';
import 'language_tile.dart';
import 'linux_environment_page.dart';
import 'notification_settings.dart';
import 'performance_page.dart';
import 'privacy_page.dart';
import 'search/settings_search_page.dart';
import 'settings_widgets.dart';
import 'system_access_page.dart';
import 'voice_settings_page.dart';

/// One hue per group on the hub: rows of a group share it.
abstract final class SettingsHues {
  static const ai = 0;
  static const abilities = 4;
  static const appearance = 1;
  static const general = 5;
  static const hosts = 6;
  static const help = 7;
}

/// Settings hub: search, the overview card (account, balance, engine), then
/// six groups by what people come to do — AI, 能力, 外观, 通用, 主机, 帮助与
/// 关于. Every row that opens a page says
/// where it stands; nothing here loosens a safeguard or deletes anything:
/// those live on their own pages.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final desktop = isDesktop;
    final colors = DshColors.of(context);
    final notifier = ref.read(settingsProvider.notifier);
    final android = !desktop && ref.watch(androidSystemFeaturesProvider);
    final ios = !desktop && ref.watch(operatingSystemProvider) == 'ios';
    final uiMode = ref.watch(uiModeProvider.select((s) => s.mode));
    final slim = ref.watch(slimModeProvider);
    Widget? text(String? value, {Color? color}) =>
        value == null ? null : Text(value, style: color == null ? null : TextStyle(color: color));

    // 能力.
    final phone = android || ios ? ref.watch(phoneProvider) : null;
    final phoneValue = phone == null || !phone.loaded || !phone.status.ready
        ? null
        : !phone.status.enabled
        ? l10n.hubValueOff
        : (ios ? phone.status.bridgeListening : phone.status.a11y.ok)
        ? l10n.pluginsTurnedOn
        : l10n.hubValueOneStep;
    // 通用. HarmonyOS has no battery exemption to report.
    final exempt = android ? ref.watch(batteryExemptProvider).value : null;
    // 主机.
    final ssh = ref.watch(hostsProvider.select((s) => s.ssh.length));
    // 帮助与关于.
    final update = ref.watch(appUpdateProvider);
    final newVersion = update.hasUpdate && !update.isSkipped;

    // 能力: app/OS own features only; DSH-only entries are not part of the hub.
    final capabilities = <Widget>[
      if (!desktop)
        if (android || ios)
          SettingsTile(
            icon: AppIcons.phoneControl,
            tint: SettingsHues.abilities,
            spot: SettingsIndex.entry(SettingsPageId.phone),
            value: text(phoneValue, color: phoneValue == l10n.hubValueOneStep ? colors.warning : null),
            onTap: () => _push(context, const PhoneControlScreen()),
          )
        else
          SettingsTile(
            icon: AppIcons.phoneControl,
            tint: SettingsHues.abilities,
            spot: SettingsIndex.entry(SettingsPageId.systemActions),
            value: text(
              ref.watch(systemActionsProvider.select((s) => s.enabled)) ? l10n.pluginsTurnedOn : l10n.hubValueOff,
            ),
            onTap: () => _push(context, const SystemActionsPage()),
          ),
      if (ref.watch(operatingSystemProvider) == 'ohos') const LinuxEnvironmentTile(tint: SettingsHues.abilities),
    ];

    final page = AppPage.list(
      title: l10n.commonSettings,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, desktop ? 4 : 0, 16, desktop ? 20 : 16),
          child: desktop
              ? _DesktopSettingsSearch(
                  key: const ValueKey('settings-search'),
                  hint: l10n.searchSettingsHint,
                  onTap: () => Navigator.of(context).push(SettingsSearchPage.route()),
                )
              : SearchCapsuleButton(
                  key: const ValueKey('settings-search'),
                  hint: l10n.searchSettingsHint,
                  onTap: () => Navigator.of(context).push(SettingsSearchPage.route()),
                ),
        ),
        SettingsSection(
          title: l10n.hubGroupAi,
          children: [
            SettingsTile(
              icon: AppIcons.engine,
              tint: SettingsHues.ai,
              spot: Spots.agents,
              value: text(switch (ref.watch(activeAgentBackendProvider)) {
                null => null,
                final id =>
                  ref.watch(agentBackendsProvider).value?.backends.where((b) => b.id == id).firstOrNull?.label,
              }),
              onTap: () => _push(context, const AgentsPage()),
            ),
          ],
        ),
        if (capabilities.isNotEmpty)
          SettingsSection(
            title: l10n.hubGroupCapabilities,
            children: capabilities,
          ),
        SettingsSection(
          title: l10n.hubSettingsAppearance,
          children: [
            const AppearanceEntryTile(tint: SettingsHues.appearance),
            const ChatTextSizeTile(tint: SettingsHues.appearance),
            SettingsSwitchTile(
              icon: AppIcons.foldTurns,
              tint: SettingsHues.appearance,
              spot: Spots.foldTurns,
              value: settings.foldCompletedTurns,
              onChanged: (v) => unawaited(notifier.setFoldCompletedTurns(v)),
            ),
            if (slim.shows(SlimFeature.pets)) const PetEntryTile(tint: SettingsHues.appearance),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupGeneral,
          children: [
            SettingsTile(
              icon: AppIcons.swap,
              tint: SettingsHues.general,
              spot: SettingsIndex.entry(SettingsPageId.interface),
              value: Text(slim.on ? l10n.slimInterfaceValue(uiMode.label) : uiMode.label),
              onTap: () => _push(context, const InterfacePage()),
            ),
            const LanguageSettingsTile(tint: SettingsHues.general),
            if (!desktop) const NotificationSettingsTile(tint: SettingsHues.general),
            if (!desktop) const VoiceSettingsTile(tint: SettingsHues.general),
            const PerformanceSettingsTile(tint: SettingsHues.general),
            if (desktop) ...[
              ValueListenableBuilder<bool>(
                valueListenable: DesktopWindow.instance.autoStart,
                builder: (context, autoStart, _) => SettingsSwitchTile(
                  key: const ValueKey('settings-auto-start'),
                  icon: AppIcons.autostart,
                  tint: SettingsHues.general,
                  title: l10n.desktopAutoStart,
                  subtitle: l10n.desktopAutoStartHint,
                  value: autoStart,
                  onChanged: (v) => unawaited(DesktopWindow.instance.setAutoStart(v)),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: DesktopWindow.instance.closeToTray,
                builder: (context, closeToTray, _) => SettingsSwitchTile(
                  key: const ValueKey('settings-close-to-tray'),
                  icon: AppIcons.computer,
                  tint: SettingsHues.general,
                  title: l10n.desktopCloseToTray,
                  subtitle: l10n.desktopCloseToTrayHint,
                  value: closeToTray,
                  onChanged: (v) => unawaited(DesktopWindow.instance.setCloseToTray(v)),
                ),
              ),
              SettingsTile(
                key: const ValueKey('settings-reopen-wizard'),
                icon: AppIcons.featured,
                tint: SettingsHues.general,
                title: l10n.desktopReopenWizard,
                subtitle: l10n.desktopReopenWizardHint,
                onTap: () {
                  unawaited(ref.read(desktopFirstRunDoneProvider.notifier).reopen());
                  Navigator.of(context).maybePop();
                },
              ),
            ],
            if (!desktop) ...[
              SettingsTile(
                icon: AppIcons.keepAlive,
                tint: SettingsHues.general,
                spot: SettingsIndex.entry(SettingsPageId.background),
                value: text(
                  exempt == null ? null : (exempt ? l10n.hubValueAllowed : l10n.hubValueNeedsSetup),
                  color: exempt == false ? colors.warning : null,
                ),
                onTap: () => _push(context, const BackgroundGuidePage()),
              ),
              SettingsTile(
                icon: AppIcons.systemAccess,
                tint: SettingsHues.general,
                spot: SettingsIndex.entry(SettingsPageId.systemAccess),
                onTap: () => _push(context, const SystemAccessPage()),
              ),
            ],
            SettingsTile(
              icon: AppIcons.privacy,
              tint: SettingsHues.general,
              spot: SettingsIndex.entry(SettingsPageId.privacy),
              onTap: () => _push(context, const PrivacyPage()),
            ),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupHosts,
          children: [
            SettingsTile(
              icon: AppIcons.remoteHosts,
              tint: SettingsHues.hosts,
              spot: SettingsIndex.entry(SettingsPageId.remote),
              value: ssh == 0 ? null : Text(l10n.hubValueHosts(ssh)),
              onTap: () => _push(context, const RemoteScreen()),
            ),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupHelp,
          children: [
            if (ref.watch(askAiAvailableProvider))
              SettingsTile(
                key: const ValueKey('settings-ask-ai'),
                icon: AppIcons.askAi,
                tint: SettingsHues.help,
                spot: Spots.askAi,
                value: Text(l10n.askAiTooltip),
                onTap: () => unawaited(askAi(context, AskAiTopic.overview)),
              ),
            if (slim.shows(SlimFeature.community))
              SettingsTile(
                icon: AppIcons.community,
                tint: SettingsHues.help,
                spot: Spots.community,
                onTap: () => _push(context, communityPage()),
              ),
            SettingsTile(
              icon: AppIcons.diagnostics,
              tint: SettingsHues.help,
              spot: SettingsIndex.entry(SettingsPageId.diagnostics),
              onTap: () => _push(context, const DiagnosticsPage()),
            ),
            SettingsTile(
              icon: AppIcons.info,
              tint: SettingsHues.help,
              spot: SettingsIndex.entry(SettingsPageId.about),
              value: newVersion
                  ? UpdateBadge(l10n.hubAboutNewVersion)
                  : ref.watch(easterEggProvider.select((s) => s.isStargazer))
                  ? Text(update.current.name)
                  : Text(update.current.name, style: AppType.tabular(Theme.of(context).textTheme.bodyMedium!)),
              onTap: () => _push(context, const AboutPage()),
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.only(top: desktop ? 12 : 8, bottom: desktop ? 8 : 0),
          child: Center(child: BrandMark(size: 18, color: colors.textDisabled)),
        ),
      ],
    );
    final themedPage = desktop
        ? Theme(
            data: Theme.of(context).copyWith(
              hoverColor: desktopHoverFill(context),
              highlightColor: desktopHoverFill(context, pressed: true),
            ),
            child: page,
          )
        : page;
    return themedPage;
  }
}

/// Desktop settings search capsule: frosted [GlassTier.card] surface with 0.5px
/// hairline, pointer cursor, and subtle hover fill cohesive with [DevicesPage]
/// and [DesktopFirstRun].
class _DesktopSettingsSearch extends StatelessWidget {
  const _DesktopSettingsSearch({super.key, required this.hint, required this.onTap});

  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    final style = theme.textTheme.bodyMedium!;
    final height = SearchCapsule.heightOf(context);
    return GlassSurface(
      tier: GlassTier.card,
      stadium: true,
      child: DesktopHover(
        onTap: onTap,
        semanticLabel: hint,
        borderRadius: BorderRadius.circular(999),
        cursor: SystemMouseCursors.click,
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              SizedBox(
                width: SearchCapsule.slot,
                height: height,
                child: Icon(AppIcons.search, size: 19, color: dsh.textTertiary),
              ),
              const SizedBox(width: SearchCapsule.textGap),
              Expanded(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(color: dsh.textTertiary),
                ),
              ),
              const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }
}
