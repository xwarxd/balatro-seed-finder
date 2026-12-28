import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../theme.dart';

class SectionHeader extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionHeader(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Row(children: [
        Expanded(
          child: Text(text.toUpperCase(),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: AppColors.muted)),
        ),
        ?trailing,
      ]),
    );
  }
}

class Dot extends StatelessWidget {
  final Color color;
  final double size;
  const Dot(this.color, {super.key, this.size = 9});

  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

class KindBadge extends StatelessWidget {
  final String text;
  final Color color;
  const KindBadge(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

class Note extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  const Note(this.text, {super.key, this.icon = Icons.info_outline, this.color = AppColors.muted});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 16, color: color)),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, color: color, height: 1.35))),
      ]),
    );
  }
}

/// A compact labelled dropdown that fills its parent's width.
class LabeledDropdown<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  const LabeledDropdown({super.key, required this.label, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final has = options.any((o) => o.$1 == value);
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: has ? value : options.first.$1,
          isDense: true,
          isExpanded: true,
          borderRadius: BorderRadius.circular(10),
          dropdownColor: AppColors.panel2,
          items: [
            for (final o in options)
              DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis, maxLines: 1)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

/// Label on the left, control on the right.
class SettingRow extends StatelessWidget {
  final String label;
  final String? hint;
  final Widget child;
  final double controlWidth;
  const SettingRow({super.key, required this.label, this.hint, required this.child, this.controlWidth = 170});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(builder: (context, c) {
        // Narrow phones: give the label at least about half the row.
        final w = c.maxWidth.isFinite ? controlWidth.clamp(110.0, c.maxWidth * 0.5) : controlWidth;
        return Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontSize: 14.5)),
              if (hint != null) Text(hint!, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 12),
          SizedBox(width: w, child: child),
        ]);
      }),
    );
  }
}

class PlainDropdown<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  const PlainDropdown({super.key, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final has = options.any((o) => o.$1 == value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(8)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: has ? value : options.first.$1,
          isExpanded: true,
          borderRadius: BorderRadius.circular(10),
          dropdownColor: AppColors.panel2,
          items: [
            for (final o in options) DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis, maxLines: 1)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

void showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
}

Future<void> copyText(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSnack(context, 'Copied $what');
}

Future<void> openSeedOnWeb(BuildContext context, String seed) async {
  final ok = await launchUrl(Uri.parse(seedUrl(seed)), mode: LaunchMode.externalApplication).catchError((Object _) => false);
  if (!ok && context.mounted) showSnack(context, 'Could not open a browser');
}
