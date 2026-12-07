import 'package:flutter/material.dart';

import '../../../../core/localization/app_translations.dart';
import '../../../../core/widgets/app_dialog.dart';

Future<bool> confirmContactBlock(BuildContext context) => showAppConfirmation(
  context,
  tr(context, 'Заблокировать контакт?'),
  tr(
    context,
    'Личные сообщения и звонки станут недоступны для вас обоих. В общих каналах вы сможете общаться как раньше.',
  ),
  confirmLabel: 'Заблокировать контакт',
  destructive: true,
);
