import 'package:flutter/services.dart';

abstract final class FilteringText {
  static final RegExp _decimalPattern = RegExp(r'^\d*\.?\d*$');
  static final _allowChars = FilteringTextInputFormatter.allow(RegExp(r'[\d.]'));

  static final decimal = <TextInputFormatter>[
    TextInputFormatter.withFunction((oldValue, newValue) {
      final filtered = _allowChars.formatEditUpdate(oldValue, newValue);
      if (filtered.text.isEmpty || _decimalPattern.hasMatch(filtered.text)) {
        return filtered;
      }
      return oldValue;
    }),
  ];
}
