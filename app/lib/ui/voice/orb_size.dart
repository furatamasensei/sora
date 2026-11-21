import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';

/// The orb's size for this screen.
double orbSize(BuildContext context) => MediaQuery.sizeOf(context).width >= wideLayout ? 240 : 200;
