import 'dart:math';
import 'package:web/web.dart';

void reloadWebPage() {
  final cacheBuster = Random().nextInt(999999).toString();
  var currentUrl = window.location.href;
  
  if (currentUrl.contains('?refresh=')) {
    currentUrl = currentUrl.replaceAll(RegExp(r'\?refresh=\d+'), '?refresh=$cacheBuster');
  } else if (currentUrl.contains('?')) {
    currentUrl = '$currentUrl&refresh=$cacheBuster';
  } else {
    currentUrl = '$currentUrl?refresh=$cacheBuster';
  }
  
  window.location.href = currentUrl;
}
