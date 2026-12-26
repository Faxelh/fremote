// Vibration des touches, que l'on peut couper dans les Réglages.
import 'package:flutter/services.dart';

abstract final class Vibre {
  static bool actif = true;

  static void lightImpact() {
    if (actif) HapticFeedback.lightImpact();
  }

  static void mediumImpact() {
    if (actif) HapticFeedback.mediumImpact();
  }

  static void heavyImpact() {
    if (actif) HapticFeedback.heavyImpact();
  }

  static void selectionClick() {
    if (actif) HapticFeedback.selectionClick();
  }
}
