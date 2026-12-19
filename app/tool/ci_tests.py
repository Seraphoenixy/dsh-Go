"""Flutter suites for the standalone host and the shared app, run from app/."""

from pathlib import Path

# These upstream suites target screens or native projects absent from the fork.
REMOVED = (
    'bots/', 'chat/dsh_ui/', 'companion/social/', 'cordis/', 'engine/',
    'engine_settings/', 'integration/', 'ios_tour/', 'landscape/', 'media/',
    'plugin_config/', 'plugins/', 'remote_web/', 'safe_mode/', 'star/', 'web/',
    'whale_island/',
)

# These files exercise DSH-only controls, their fixtures or their old screenshots.
LEGACY = {
    'access': 'access_geometry access_golden',
    'agents': 'team_page',
    'chat': """
        artifact_card background_notice_source composer_insert_flow final_answers_fold
        image_cache_retry issue23_markdown_links issue35_preview_contract markdown_render
        markdown_syntax message_actions message_flow perf_invariants phone_skill_composer
        plus_panel plus_panel_semantics_action rows_plugin_card session_sync_screen
        stream_rebuild_guard tool_image_preview turn_image_snapshot workspace_gallery_refresh
        workspace_image_connection
    """,
    'common': 'discard_guard row_marks_geometry',
    'companion': """
        companion_homecoming companion_room_guard companion_stage_guard
        companion_stage_visibility social_card_codec
    """,
    'diagnostics': 'diagnostics_export_ui direct_launch_diagnostics recovery_export_geometry',
    'drawer': 'drawer_golden',
    'features': 'feature_logic features_pages job_output reach_catalog',
    'l10n': 'app_locale',
    'links': 'page_links plugin_links social_startup_host',
    'notify': 'chat_alerts',
    'onboarding': 'local_optional local_optional_golden parallel_setup parallel_setup_golden runtime_setup_diagnostics',
    'performance': 'performance_ui',
    'pets': 'pet_plugin_bars',
    'providers': 'providers_pages',
    'remote': 'remote_golden remote_panels ssh_host_read_recovery',
    'runtime': 'ios_reset_recovery_entry ios_uninstall_failure_preference runtime_recovery',
    'session': 'conversation_panel',
    'settings': """
        about_page index/index_sync index/open_target index/spots media_settings reply_prefs_entry
        search/settings_search search/settings_search_geometry search/settings_search_golden
        settings_geometry settings_ia_golden settings_overview_remote settings_pages_golden third_party_licenses
    """,
    'share': 'share_card_golden share_content share_panel',
    'share_code': 'conversation_share share_code_golden',
    'shell': 'adaptive/adaptive_home quick_panel shell_golden shell_logic',
    'state': 'android_features easter_egg_state read_list_pages ui_mode_state undo_cross_flow wave7_real_http_cache',
    'system_entry': 'share_link_punctuation siri_web_entry system_entry_flow',
    'tavern': 'tavern_st_theme',
    'ui': 'workshop/workshop_browse workshop/workshop_companion_auto_cover',
    'ui_config': 'check_mjs_parity parser schema_sync state',
    'wallpaper': 'wallpaper_screens wallpaper_surfaces',
    'workspace': 'workspace_golden',
}


def targets():
    root = Path('test')
    excluded = {f'{area}/{name}' for area, names in LEGACY.items() for name in names.split()}
    for path in root.rglob('*_test.dart'):
        name = path.relative_to(root).as_posix().removesuffix('_test.dart')
        if not name.startswith(REMOVED) and name not in excluded:
            yield path


if __name__ == '__main__':
    for target in sorted(targets()):
        print(target.as_posix())
