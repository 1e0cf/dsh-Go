// Display preferences only. Never reorder the catalog or the saved profile:
// their first entries can be used for automatic model selection.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_display_order.dart';

/// Null orders the custom channels; a route id orders models within that channel.
final providerOrderProvider = NotifierProvider.family<ProviderOrder, List<String>, String?>(ProviderOrder.new);

class ProviderOrder extends HostDisplayOrder {
  ProviderOrder(String? route) : super('provider_order', route: route);
}

List<T> inProviderOrder<T>(List<T> items, List<String> order, String Function(T) id) =>
    inDisplayOrder(items, order, id);
