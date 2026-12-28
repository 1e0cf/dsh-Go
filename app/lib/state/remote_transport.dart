import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../remote/relay/network_route.dart';

export '../remote/relay/network_route.dart' show RemoteTransportPreference;

final remoteTransportProvider = AsyncNotifierProvider<RemoteTransportController, RemoteTransportPreference>(
  RemoteTransportController.new,
);

class RemoteTransportController extends AsyncNotifier<RemoteTransportPreference> {
  static const prefsKey = 'remote_transport';

  @override
  Future<RemoteTransportPreference> build() async {
    final saved = (await SharedPreferences.getInstance()).getString(prefsKey);
    return RemoteTransportPreference.values.asNameMap()[saved] ?? RemoteTransportPreference.automatic;
  }

  Future<void> set(RemoteTransportPreference value) async {
    final prefs = await SharedPreferences.getInstance();
    if (await prefs.setString(prefsKey, value.name) && ref.mounted) state = AsyncData(value);
  }
}
