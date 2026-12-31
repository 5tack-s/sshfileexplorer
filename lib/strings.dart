import 'package:flutter/widgets.dart';

extension Strings on BuildContext {
  String tr(String en, String pt) =>
      Localizations.localeOf(this).languageCode == 'pt' ? pt : en;
}
