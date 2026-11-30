import 'package:flutter/widgets.dart';
import 'package:get/get_navigation/src/routes/default_route.dart'
    show GetPageRoute;

final routeObserver = RouteObserver<GetPageRoute>();

mixin RouteAwareMixin<T extends StatefulWidget> on State<T>, RouteAware {
  GetPageRoute<dynamic>? _subscribedRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribedRoute == null) {
      final route = ModalRoute.of(context);
      if (route is GetPageRoute) {
        _subscribedRoute = route;
        routeObserver.subscribe(this, route);
      }
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      routeObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    super.dispose();
  }
}
