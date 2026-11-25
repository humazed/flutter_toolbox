import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_toolbox/generated/l10n.dart';
import 'package:http/http.dart' as http;

class ConnectionStatusBar extends StatefulWidget {
  final Widget? title;
  final Color? color;
  final bool periodicCheck;
  final Duration periodicCheckInterval;

  const ConnectionStatusBar({
    this.title,
    this.color,
    required this.periodicCheck,
    required this.periodicCheckInterval,
    super.key,
  });

  @override
  State<ConnectionStatusBar> createState() => _ConnectionStatusBarState();

  static void init(
    BuildContext context, {
    bool periodicCheck = true,
    Duration periodicCheckInterval = const Duration(seconds: 10),
  }) async {
    final overlayEntry = OverlayEntry(
      builder: (BuildContext context) => IgnorePointer(
        child: Stack(
          children: <Widget>[
            Positioned(
              top: 0,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  alignment: Alignment.center,
                  width: MediaQuery.of(context).size.width,
                  child: ConnectionStatusBar(
                    periodicCheck: periodicCheck,
                    periodicCheckInterval: periodicCheckInterval,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    SchedulerBinding.instance.addPostFrameCallback((_) {
      Overlay.of(context).insert(overlayEntry);
    });
  }
}

class _ConnectionStatusBarState extends State<ConnectionStatusBar>
    with SingleTickerProviderStateMixin {
  late StreamSubscription _connectionChangeStream;
  bool _hasConnection = true;
  late AnimationController controller;
  late Animation<Offset> offset;

  @override
  void initState() {
    final connectionStatus = ConnectionStatus.instance;
    connectionStatus.start(
      periodicCheck: widget.periodicCheck,
      periodicCheckInterval: widget.periodicCheckInterval,
    );
    _connectionChangeStream =
        connectionStatus.connectionChange.listen(_connectionChanged);
    controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 200));

    offset = Tween<Offset>(
            begin: const Offset(0.0, -1.0), end: const Offset(0.0, 0.0))
        .animate(controller);
    super.initState();
  }

  void _connectionChanged(bool hasConnection) {
    if (_hasConnection == hasConnection) return;
    hasConnection == false ? controller.forward() : controller.reverse();
    _hasConnection = hasConnection;
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: offset,
      child: SafeArea(
        bottom: false,
        child: Container(
          color: widget.color ?? Colors.redAccent,
          width: double.maxFinite,
          height: 25,
          child: Center(
            child: widget.title ??
                Text(
                  S.of(context)?.please_check_your_internet_connection ??
                      'Please check your internet connection',
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _connectionChangeStream.cancel();

    super.dispose();
  }
}

/// Whether the device can reach the internet, one answer for the whole app:
/// [ConnectionStatusBar] shows it, and any code can ask for a fresh answer
/// with [checkConnection] or follow [connectionChange].
class ConnectionStatus with WidgetsBindingObserver {
  ConnectionStatus._();

  static final instance = ConnectionStatus._();

  final _changes = StreamController<bool>.broadcast();
  bool _hasConnection = true;
  bool _isAppInForeground = true;
  bool _started = false;

  /// The answer of the last check.
  bool get hasConnection => _hasConnection;

  /// Every change of [hasConnection].
  Stream<bool> get connectionChange => _changes.stream;

  /// Keeps [hasConnection] up to date: a check now, on every network change,
  /// when the app comes back to the foreground and, with [periodicCheck],
  /// every [periodicCheckInterval] while it is in the foreground. Later calls
  /// do nothing.
  void start({
    bool periodicCheck = true,
    Duration periodicCheckInterval = const Duration(seconds: 10),
  }) {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    Connectivity().onConnectivityChanged.listen((_) => checkConnection());
    checkConnection();
    if (periodicCheck) {
      Timer.periodic(periodicCheckInterval, (_) {
        if (_isAppInForeground) checkConnection();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppInForeground = state == AppLifecycleState.resumed;
    if (_isAppInForeground) checkConnection();
  }

  /// Asks the internet now, with one small request to Google's public DNS
  /// service; it allows any origin, so the web can ask too. Its answers may
  /// be cached for 5 minutes, and a cached answer would say yes while
  /// offline, so every check sends a value of its own (`random_padding`,
  /// which the service ignores). No answer within 5 seconds is a no.
  Future<bool> checkConnection() async {
    final client = http.Client();
    bool answer;
    try {
      final response = await client
          .get(Uri.https('dns.google', '/resolve', {
            'name': 'google.com',
            'random_padding': '${DateTime.now().microsecondsSinceEpoch}',
          }))
          .timeout(const Duration(seconds: 5));
      answer = response.statusCode == 200;
    } catch (_) {
      answer = false;
    } finally {
      // Also ends a request still waiting after the timeout.
      client.close();
    }
    if (answer != _hasConnection) {
      _hasConnection = answer;
      _changes.add(answer);
    }
    return answer;
  }
}
