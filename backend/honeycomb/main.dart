import 'dart:async';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:honeycomb/runtime.dart';

Future<void> init(InternetAddress ip, int port) async {
  startUpstreamImports();
}

Future<HttpServer> run(Handler handler, InternetAddress ip, int port) async {
  final server = await serve(handler, ip, port);
  Future<void> shutdown(ProcessSignal _) async {
    await server.close();
    await stopUpstreamImports();
    exit(0);
  }

  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().take(1).listen((s) => unawaited(shutdown(s)));
  }
  return server;
}
