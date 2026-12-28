import 'package:shared_preferences/shared_preferences.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

/// One shared serialized saver for the vendor app: the auth gate and the
/// standalone shell fallback write the same key through the same queue, so
/// concurrent picks can never race-revert each other. Last pick wins.
const supplierLanguageKey = 'splyzo_supplier_language';

final supplierLanguageSaver = SerializedLanguageSaver((language) async {
  final prefs = await SharedPreferences.getInstance();
  if (!await prefs.setString(supplierLanguageKey, language.code)) {
    throw StateError('language save returned false');
  }
});
