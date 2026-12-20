import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart';

import '../services/i18n.dart';

/// Remplace le widget Text de Flutter : traduit automatiquement le texte
/// (même dans les widgets « const ») et se met à jour quand la langue change.
class Text extends StatelessWidget {
  const Text(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    LocaleScope.watch(context);
    return m.Text(
      tr(data),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
    );
  }
}

/// Propage les changements de langue à tous les textes.
class LocaleScope extends InheritedNotifier<LocaleService> {
  LocaleScope({super.key, required super.child})
      : super(notifier: LocaleService.instance);

  static void watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<LocaleScope>();
  }
}
