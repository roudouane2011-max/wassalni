import 'package:flutter/material.dart';

/// App-wide route observer (registered in main.dart). Screens that
/// must react when they become visible again after a pushed page,
/// dialog or sheet pops subscribe as RouteAware — the passenger
/// home uses it to guarantee its ☰ menu is closed on EVERY return
/// (owner report 2026-11-29: the menu could still be up when the
/// passenger came back from a page, the interface «staying as it
/// was»; the driver side had been disciplined earlier).
final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();
