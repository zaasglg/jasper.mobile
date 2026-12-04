import 'package:flutter/foundation.dart';

final inboxChanges = ValueNotifier<int>(0);
void notifyInboxChanges() => inboxChanges.value++;
