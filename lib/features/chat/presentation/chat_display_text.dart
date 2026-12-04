import 'package:jospar/core/utils/html_text.dart';

final _htmlStart = RegExp(
  r'^\s*(?:↪\s+)?<(?:p|div|section|article|blockquote|pre|h[1-6]|ul|ol|strong|b|em|i|u|s|a|span|code|br)(?=[\s/>])',
  caseSensitive: false,
);

String chatDisplayText(String text) =>
    _htmlStart.hasMatch(text) ? htmlToPlainText(text) : text;
