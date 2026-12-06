import 'package:flutter/material.dart';
import 'package:irblaster_controller/l10n/icon_picker_names.dart';
import 'package:irblaster_controller/l10n/l10n.dart';
import 'package:irblaster_controller/state/pocket_cards.dart';
import 'package:irblaster_controller/utils/button_label.dart';
import 'package:irblaster_controller/utils/remote.dart';

/// Bottom sheet where the user marks a remote for PocketLauncher's panel and
/// picks up to four of its buttons for the card. It edits [remote] in place and
/// calls [onChanged] after every change so the caller can save the remotes.
Future<void> showPocketCardSheet(
  BuildContext context, {
  required Remote remote,
  required Future<void> Function() onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _PocketCardSheet(remote: remote, onChanged: onChanged),
  );
}

class _PocketCardSheet extends StatefulWidget {
  final Remote remote;
  final Future<void> Function() onChanged;

  const _PocketCardSheet({required this.remote, required this.onChanged});

  @override
  State<_PocketCardSheet> createState() => _PocketCardSheetState();
}

class _PocketCardSheetState extends State<_PocketCardSheet> {
  Remote get _remote => widget.remote;

  Future<void> _setShown(bool value) async {
    setState(() {
      _remote.showInPocketLauncher = value;
      if (value && _remote.pocketCardButtonIds.isEmpty) {
        // Write the defaults down, so the card does not change under the user
        // when buttons are added to the remote later.
        _remote.pocketCardButtonIds =
            pocketCardButtonsFor(_remote).map((b) => b.id).toList();
      }
    });
    await widget.onChanged();
  }

  Future<void> _toggleButton(IRButton button, bool selected) async {
    final ids = List<String>.of(pocketCardButtonsFor(_remote).map((b) => b.id));
    if (selected) {
      if (ids.length >= kPocketCardMaxButtons || ids.contains(button.id)) {
        return;
      }
      ids.add(button.id);
    } else {
      if (ids.length <= 1) return;
      ids.remove(button.id);
    }
    setState(() => _remote.pocketCardButtonIds = ids);
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final chosen = pocketCardButtonsFor(_remote).map((b) => b.id).toSet();
    final full = chosen.length >= kPocketCardMaxButtons;
    final shown = _remote.showInPocketLauncher;

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.dashboard_customize_outlined),
            title: Text(l10n.pocketCardRemoteTitle),
            subtitle: Text(l10n.pocketCardRemoteSubtitle),
            value: shown,
            onChanged: _setShown,
          ),
          if (shown) ...[
            const Divider(height: 0),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                l10n.pocketCardButtonsTitle,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Text(
                l10n.pocketCardButtonsHint(kPocketCardMaxButtons),
                style: theme.textTheme.bodySmall,
              ),
            ),
            for (final button in _remote.buttons)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  displayButtonLabel(
                    button,
                    fallback: l10n.unnamedButton,
                    iconFallback: l10n.iconFallback,
                    iconNameLocalizer: (name) =>
                        localizedIconPickerName(l10n, name),
                  ),
                ),
                value: chosen.contains(button.id),
                onChanged: (!chosen.contains(button.id) && full)
                    ? null
                    : (v) => _toggleButton(button, v ?? false),
              ),
          ],
        ],
      ),
    );
  }
}
