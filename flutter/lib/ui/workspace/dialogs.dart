// The workspace's dialogs: the card they share. Export and the keyboard shortcuts have their own
// files (export_dialog.dart, shortcuts_dialog.dart).
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

/// A dialog's card: its title, its body and its buttons on the right.
class DialogCard extends StatelessWidget {
  const DialogCard({
    super.key,
    required this.title,
    required this.children,
    required this.actions,
    this.width = 440,
  });

  final String title;
  final List<Widget> children, actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    // A phone draws the editor at 1/1.25 of its size and scales it up, so a card sized to the
    // desktop's 440 or 520 is wider than the window: the buttons on its right, and everything
    // under a card taller than the window, went off the screen where nothing could reach them.
    final room = MediaQuery.sizeOf(context);
    return Container(
      width: width.clamp(0, room.width - 32).toDouble(),
      constraints: BoxConstraints(maxHeight: room.height - 48),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: palette.dark ? const Color(0xFF222222) : const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 40, offset: Offset(0, 10))],
      ),
      child: DefaultTextStyle(
        style: editorText(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: editorText(context, size: TextSizes.dialog, weight: FontWeight.w700)),
            const SizedBox(height: 14),
            // The body scrolls and the buttons stay on the card's bottom edge, so a body taller
            // than the window never takes its buttons with it.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 18),
              // A wrap, not a row: five buttons do not fit a phone's width and a row would draw
              // the last of them past the card.
              Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}
