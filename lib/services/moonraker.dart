import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../data/models.dart';

/// A failure talking to Moonraker, with a message fit for a snackbar.
class MoonrakerException implements Exception {
  const MoonrakerException(this.message, {this.isRefusal = false});

  final String message;

  /// True when the printer answered but would not authorise us, so trying
  /// another port would be pointless.
  final bool isRefusal;

  @override
  String toString() => message;
}

/// What `/server/info` says about itself.
class MoonrakerInfo {
  const MoonrakerInfo({
    required this.apiVersion,
    required this.moonrakerVersion,
    required this.klippyState,
    required this.klippyConnected,
  });

  final String apiVersion;

  /// Creality's build reports `?` here rather than a real version.
  final String moonrakerVersion;
  final String klippyState;
  final bool klippyConnected;

  bool get ready => klippyConnected && klippyState == 'ready';
}

/// The lifetime figures from `/server/history/totals`.
class MoonrakerTotals {
  const MoonrakerTotals({
    required this.jobs,
    required this.printSeconds,
    required this.filamentUsed,
  });

  final int jobs;
  final double printSeconds;

  /// Millimetres, as Klipper counts it.
  final double filamentUsed;

  double get hours => printSeconds / 3600;
}

/// One row of `/server/history/list`.
class MoonrakerJob {
  const MoonrakerJob({
    required this.jobId,
    required this.filename,
    required this.status,
    this.startedAt,
    this.endedAt,
    this.printSeconds = 0,
    this.totalSeconds = 0,
    this.filamentUsed = 0,
  });

  final String jobId;
  final String filename;
  final String status;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final double printSeconds;
  final double totalSeconds;
  final double filamentUsed;

  PrintJob toPrintJob(int printerId, DateTime syncedAt) => PrintJob(
        printerId: printerId,
        jobId: jobId,
        filename: filename,
        status: status,
        startedAt: startedAt,
        endedAt: endedAt,
        printDuration: printSeconds,
        totalDuration: totalSeconds,
        filamentUsed: filamentUsed,
        syncedAt: syncedAt,
      );
}

/// The identity `/printer/info` reports, shown when connecting.
class MoonrakerPrinterInfo {
  const MoonrakerPrinterInfo({
    required this.hostname,
    required this.klipperVersion,
    required this.state,
  });

  final String hostname;
  final String klipperVersion;
  final String state;
}

/// A minimal Moonraker HTTP client: only the handful of read-only endpoints a
/// maintenance tracker needs. No writes, no websocket.
class MoonrakerClient {
  MoonrakerClient(this.base, {this.apiKey});

  /// The URL that answered, with whatever port it was actually reachable on.
  final Uri base;

  /// Sent as `X-Api-Key`; null for the usual trusted-LAN Moonraker.
  final String? apiKey;

  static const Duration defaultTimeout = Duration(seconds: 6);
  static const int defaultPort = 7125;

  /// Fluidd's nginx proxies Moonraker too, so a printer whose 7125 is closed
  /// usually still answers here.
  static const int fluiddPort = 4408;

  /// Turns what a user types into the URLs worth trying, in order: an explicit
  /// port is used as given, otherwise Moonraker's own port and then Fluidd's.
  static List<Uri> addressCandidates(String input) {
    var text = input.trim();
    if (text.isEmpty) return const <Uri>[];
    if (!text.contains('://')) text = 'http://$text';

    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return const <Uri>[];
    if (uri.scheme != 'http' && uri.scheme != 'https') return const <Uri>[];

    final root = uri.path.replaceAll(RegExp(r'/+$'), '');
    final ports = uri.hasPort
        ? <int>[uri.port]
        : <int>[defaultPort, fluiddPort];
    return <Uri>[
      for (final port in ports) uri.replace(port: port, path: root),
    ];
  }

  /// Tries each candidate and returns the first that answers like Moonraker.
  /// Throws [MoonrakerException] carrying the last failure when none do.
  static Future<MoonrakerClient> connect(
    String input, {
    String? apiKey,
    Duration timeout = defaultTimeout,
  }) async {
    final candidates = addressCandidates(input);
    if (candidates.isEmpty) {
      throw const MoonrakerException(
        'That does not look like a printer address. Try something like '
        '"192.168.1.50".',
      );
    }

    MoonrakerException? last;
    for (final candidate in candidates) {
      final client = MoonrakerClient(candidate, apiKey: apiKey);
      try {
        await client.info(timeout: timeout);
        return client;
      } on MoonrakerException catch (error) {
        last = error;
        // A refusal is not a wrong port: trying the other one would only fail
        // the same way, and the message is the useful thing to show.
        if (error.isRefusal) rethrow;
      }
    }
    throw last ?? const MoonrakerException('Could not reach the printer.');
  }

  Uri _endpoint(String path) {
    // The history call carries a query string; `path` in a Uri is percent-
    // encoded, so it has to be split out rather than appended.
    final parts = path.split('?');
    return base.replace(
      path: '${base.path}${parts.first}',
      query: parts.length > 1 ? parts.sublist(1).join('?') : null,
    );
  }

  Future<Map<String, Object?>> _get(
    String path, {
    Duration timeout = defaultTimeout,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(_endpoint(path));
      request.headers.set(HttpHeaders.userAgentHeader, 'PrintTender');
      final key = apiKey?.trim() ?? '';
      if (key.isNotEmpty) {
        request.headers.set('X-Api-Key', key);
      }
      final response = await request.close().timeout(timeout);
      final body =
          await response.transform(utf8.decoder).join().timeout(timeout);

      if (response.statusCode == 401) {
        throw MoonrakerException(
          key.isEmpty
              ? 'This printer needs an API key. Add one in the connection '
                  'settings and try again.'
              : 'The printer refused that API key (HTTP 401).',
          isRefusal: true,
        );
      }
      if (response.statusCode == 403) {
        throw const MoonrakerException(
          'The printer refused this device (HTTP 403). Check Moonraker\'s '
          'trusted clients, or add an API key.',
          isRefusal: true,
        );
      }
      if (response.statusCode != 200) {
        throw MoonrakerException(
          'The printer answered HTTP ${response.statusCode}.',
        );
      }

      final decoded = jsonDecode(body);
      final result = decoded is Map ? decoded['result'] : null;
      if (result is! Map) {
        throw const MoonrakerException('That answer was not Moonraker.');
      }
      return result.cast<String, Object?>();
    } on MoonrakerException {
      rethrow;
    } on TimeoutException {
      throw const MoonrakerException('The printer did not answer in time.');
    } catch (error) {
      throw MoonrakerException('Could not reach the printer ($error).');
    } finally {
      client.close(force: true);
    }
  }

  Future<MoonrakerInfo> info({Duration timeout = defaultTimeout}) async {
    final result = await _get('/server/info', timeout: timeout);
    return MoonrakerInfo(
      apiVersion: (result['api_version_string'] as String?) ?? '',
      moonrakerVersion: (result['moonraker_version'] as String?) ?? '',
      klippyState: (result['klippy_state'] as String?) ?? 'unknown',
      klippyConnected: result['klippy_connected'] == true,
    );
  }

  Future<MoonrakerPrinterInfo> printerInfo({
    Duration timeout = defaultTimeout,
  }) async {
    final result = await _get('/printer/info', timeout: timeout);
    return MoonrakerPrinterInfo(
      hostname: (result['hostname'] as String?) ?? '',
      klipperVersion: (result['software_version'] as String?) ?? '',
      state: (result['state'] as String?) ?? 'unknown',
    );
  }

  Future<MoonrakerTotals> totals({Duration timeout = defaultTimeout}) async {
    final result = await _get('/server/history/totals', timeout: timeout);
    final totals = result['job_totals'];
    final map = totals is Map ? totals.cast<String, Object?>() : <String, Object?>{};
    return MoonrakerTotals(
      jobs: (map['total_jobs'] as num?)?.toInt() ?? 0,
      printSeconds: (map['total_print_time'] as num?)?.toDouble() ?? 0,
      filamentUsed: (map['total_filament_used'] as num?)?.toDouble() ?? 0,
    );
  }

  /// The printer's own history, newest first.
  Future<List<MoonrakerJob>> history({
    int limit = 50,
    Duration timeout = defaultTimeout,
  }) async {
    final result = await _get(
      '/server/history/list?limit=$limit&order=desc',
      timeout: timeout,
    );
    final rows = result['jobs'];
    if (rows is! List) return const <MoonrakerJob>[];

    return rows.whereType<Map>().map((row) {
      final job = row.cast<String, Object?>();
      return MoonrakerJob(
        jobId: (job['job_id'] ?? '').toString(),
        filename: (job['filename'] as String?) ?? '',
        status: (job['status'] as String?) ?? 'unknown',
        startedAt: _epoch(job['start_time']),
        endedAt: _epoch(job['end_time']),
        printSeconds: (job['print_duration'] as num?)?.toDouble() ?? 0,
        totalSeconds: (job['total_duration'] as num?)?.toDouble() ?? 0,
        filamentUsed: (job['filament_used'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  }

  /// Moonraker reports timestamps as seconds since the epoch, floats included.
  static DateTime? _epoch(Object? value) {
    if (value is! num || value <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch((value * 1000).round());
  }
}
