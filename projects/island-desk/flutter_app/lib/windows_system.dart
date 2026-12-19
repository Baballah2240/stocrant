import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Windows system services for the island. Each one reuses the PowerShell helpers from the
/// desktop app (bundled under assets/windows), runs without a console window and degrades to
/// "unavailable" instead of failing.
class MediaState {
  final bool active, playing;
  final String title, artist, app;
  final int positionMs, durationMs, updatedAt;
  final Uint8List? art;
  const MediaState({
    this.active = false,
    this.playing = false,
    this.title = '',
    this.artist = '',
    this.app = '',
    this.positionMs = 0,
    this.durationMs = 0,
    this.updatedAt = 0,
    this.art,
  });
  int position(int now) {
    final p = positionMs + (playing ? now - updatedAt : 0);
    return durationMs > 0 ? p.clamp(0, durationMs) : p;
  }
}

class Stats {
  final int cpu, ramUsed, ramTotal;
  final int? disk, gpu, up, down;
  const Stats(this.cpu, this.ramUsed, this.ramTotal, this.disk, this.gpu, this.up, this.down);
}

class Battery {
  final int level;
  final bool charging, onAC;
  const Battery(this.level, this.charging, this.onAC);
}

class Weather {
  final int temp, code;
  final bool isDay;
  final String city;
  const Weather(this.temp, this.code, this.isDay, this.city);
  String get icon => code == 0
      ? (isDay ? '☀' : '☾')
      : code <= 3
      ? '⛅'
      : code <= 48
      ? '🌫'
      : code <= 67 || (code >= 80 && code <= 82)
      ? '🌧'
      : code <= 77 || code == 85 || code == 86
      ? '❄'
      : '⛈';
}

Future<String> _script(String name) async {
  final base = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
  final file = File('$base\\Island Desk Flutter\\scripts\\$name');
  final bytes = (await rootBundle.load('assets/windows/$name')).buffer.asUint8List();
  if (!await file.exists() || await file.length() != bytes.length) {
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }
  return file.path;
}

Future<String> _ps(String command, {Duration timeout = const Duration(seconds: 8)}) async {
  final result = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', command])
      .timeout(timeout);
  if (result.exitCode != 0) throw ProcessException('powershell.exe', [], '${result.stderr}', result.exitCode);
  return '${result.stdout}'.trim();
}

/// A helper that runs for a while and prints one JSON object per line.
class _Helper {
  Process? process;
  StreamSubscription<String>? lines;
  bool stopped = false;
  int failures = 0;
  Future<void> start(String script, void Function(Map<String, dynamic>) onLine, {void Function()? onExit}) async {
    if (process != null || stopped) return;
    final started = DateTime.now();
    try {
      process = await Process.start('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', await _script(script)]);
    } catch (_) {
      return;
    }
    lines = process!.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      if (!line.trimLeft().startsWith('{')) return;
      try {
        onLine(Map<String, dynamic>.from(jsonDecode(line) as Map));
      } catch (_) {}
    });
    unawaited(process!.stderr.drain<void>());
    unawaited(process!.exitCode.then((_) {
      process = null;
      onExit?.call();
      if (stopped) return;
      failures = DateTime.now().difference(started).inSeconds > 30 ? 0 : failures + 1;
      if (failures < 6) Timer(Duration(seconds: 1 << failures), () => start(script, onLine, onExit: onExit));
    }));
  }

  void send(String line) => process?.stdin.writeln(line);
  void stop() {
    stopped = true;
    lines?.cancel();
    process?.kill();
    process = null;
  }

  void pause() {
    lines?.cancel();
    process?.kill();
    process = null;
  }
}

class WindowsSystem {
  final _media = _Helper(), _gpu = _Helper();
  final mediaChanges = StreamController<MediaState>.broadcast();
  MediaState media = const MediaState();
  Timer? _statsTimer;
  Map<String, int?> _extra = {};
  ({int idle, int total})? _cpu;

  void startMedia() {
    if (!Platform.isWindows) return;
    _media.start('media.ps1', (raw) {
      final title = '${raw['title'] ?? ''}';
      if (raw['active'] != true || title.isEmpty) {
        media = const MediaState();
      } else {
        final art = '${raw['art'] ?? ''}';
        final match = RegExp(r'^data:image/[a-z]+;base64,([A-Za-z0-9+/=]+)$').firstMatch(art);
        media = MediaState(
          active: true,
          playing: raw['playing'] == true,
          title: title,
          artist: '${raw['artist'] ?? ''}',
          app: friendlyApp('${raw['app'] ?? ''}'),
          positionMs: (raw['positionMs'] as num?)?.toInt() ?? 0,
          durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
          updatedAt: (raw['updatedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
          art: match == null ? null : base64Decode(match.group(1)!),
        );
      }
      mediaChanges.add(media);
    }, onExit: () {
      if (media.active) {
        media = const MediaState();
        mediaChanges.add(media);
      }
    });
  }

  void mediaCommand(String command) {
    if (['toggle', 'next', 'previous'].contains(command)) _media.send(command);
  }

  static String friendlyApp(String id) {
    final lower = id.toLowerCase();
    if (lower.contains('spotify')) return 'Spotify';
    if (lower.contains('chrome')) return 'Chrome';
    if (lower.contains('msedge')) return 'Edge';
    if (lower.contains('firefox')) return 'Firefox';
    if (lower.contains('zunemusic') || lower.contains('media')) return 'Media Player';
    final parts = id.replaceAll(RegExp(r'\.exe$', caseSensitive: false), '').split(RegExp(r'[!\\.]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Music' : parts.last;
  }

  /// Hardware monitor: runs only while it is on screen.
  void watchStats(bool on, void Function(Stats) emit) {
    if (on && _statsTimer == null) {
      _gpu.stopped = false;
      _gpu.start('stats.ps1', (raw) => _extra = {
        'gpu': (raw['gpu'] as num?)?.toInt(),
        'up': (raw['up'] as num?)?.toInt(),
        'down': (raw['down'] as num?)?.toInt(),
      });
      Future<void> sample() async {
        try {
          final raw = jsonDecode(await _ps(
            r'''$c=Get-CimInstance Win32_PerfRawData_PerfOS_Processor -Filter "Name='_Total'"; $o=Get-CimInstance Win32_OperatingSystem; $d=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"; @{idle=[uint64]$c.PercentProcessorTime; total=[uint64]$c.Timestamp_Sys100NS; free=[uint64]$o.FreePhysicalMemory; ram=[uint64]$o.TotalVisibleMemorySize; dfree=[uint64]$d.FreeSpace; dsize=[uint64]$d.Size} | ConvertTo-Json -Compress''',
          )) as Map;
          final idle = (raw['idle'] as num).toInt(), total = (raw['total'] as num).toInt();
          final previous = _cpu;
          _cpu = (idle: idle, total: total);
          var cpu = 0;
          if (previous != null && total > previous.total) {
            cpu = (100 - (idle - previous.idle) * 100 ~/ (total - previous.total)).clamp(0, 100);
          }
          final ram = (raw['ram'] as num).toInt() * 1024, free = (raw['free'] as num).toInt() * 1024;
          final size = (raw['dsize'] as num).toInt();
          final disk = size > 0 ? 100 - (raw['dfree'] as num).toInt() * 100 ~/ size : null;
          if (_statsTimer != null) emit(Stats(cpu, ram - free, ram, disk, _extra['gpu'], _extra['up'], _extra['down']));
        } catch (_) {}
      }

      unawaited(sample());
      _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) => sample());
    } else if (!on && _statsTimer != null) {
      _statsTimer?.cancel();
      _statsTimer = null;
      _cpu = null;
      _gpu.pause();
      _gpu.stopped = true;
    }
  }

  Future<Battery?> battery() async {
    try {
      final raw = jsonDecode(await _ps(
        r'Add-Type -AssemblyName System.Windows.Forms; $p=[System.Windows.Forms.SystemInformation]::PowerStatus; @{level=[double]$p.BatteryLifePercent; flags=[int]$p.BatteryChargeStatus; ac=[int]$p.PowerLineStatus} | ConvertTo-Json -Compress',
      )) as Map;
      final flags = (raw['flags'] as num).toInt(), level = (raw['level'] as num).toDouble();
      if (flags == 255 || flags & 128 != 0 || level < 0 || level > 1) return null;
      return Battery((level * 100).round(), flags & 8 != 0, raw['ac'] == 1);
    } catch (_) {
      return null;
    }
  }

  /// Speaker volume 0–100 (0 when muted). Uses the app's native Core Audio call, which is
  /// instant; falls back to the PowerShell script outside the desktop runner.
  Future<int?> volume([int? level, bool? mute]) async {
    try {
      final state = await const MethodChannel('islanddesk/platform').invokeMapMethod<String, Object?>('volume', {
        'level': ?level,
        'mute': ?mute,
      });
      if (state != null) return state['muted'] == true ? 0 : (state['level'] as num?)?.round();
    } catch (_) {}
    try {
      final args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', await _script('volume.ps1')];
      if (level != null) args.addAll(['-Level', '${level.clamp(0, 100)}']);
      final result = await Process.run('powershell.exe', args).timeout(const Duration(seconds: 8));
      return int.tryParse('${result.stdout}'.trim());
    } catch (_) {
      return null;
    }
  }

  Future<int?> brightness() async {
    try {
      return int.tryParse(await _ps(
        '(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness -ErrorAction Stop | Select-Object -First 1).CurrentBrightness',
      ));
    } catch (_) {
      return null;
    }
  }

  Future<void> setBrightness(int level) async {
    try {
      await _ps(
        'Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods -ErrorAction Stop | Invoke-CimMethod -MethodName WmiSetBrightness -Arguments @{Timeout=0;Brightness=${level.clamp(0, 100)}} | Out-Null',
      );
    } catch (_) {
      throw Exception("This screen doesn't support software brightness. External monitors usually need their own buttons.");
    }
  }

  static const _nightKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\CloudStore\Store\DefaultAccount\Current\default$windows.data.bluelightreduction.bluelightreductionstate\windows.data.bluelightreduction.bluelightreductionstate';

  Future<List<int>?> _readNight() async {
    try {
      final result = await Process.run('reg.exe', ['query', _nightKey, '/v', 'Data']);
      final hex = RegExp(r'REG_BINARY\s+([0-9A-F]+)', caseSensitive: false).firstMatch('${result.stdout}')?.group(1);
      if (hex == null) return null;
      return [for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
    } catch (_) {
      return null;
    }
  }

  Future<bool?> nightLight() async {
    final data = await _readNight();
    return data == null || data.length < 25 ? null : data[18] == 0x15;
  }

  /// Night Light uses an undocumented per-user registry blob, the same way the desktop app does.
  Future<void> setNightLight(bool on) async {
    final data = await _readNight();
    if (data == null || data.length < 25 || ![0x13, 0x15].contains(data[18])) {
      throw Exception("Night Light couldn't be changed here. Open Windows Settings > Display > Night light once, then try again.");
    }
    if ((data[18] == 0x15) == on) return;
    final next = on ? [...data.sublist(0, 23), 0x10, 0x00, ...data.sublist(23)] : [...data.sublist(0, 23), ...data.sublist(25)];
    next[18] = on ? 0x15 : 0x13;
    for (var i = 10; i < 15; i++) {
      if (next[i] != 0xff) {
        next[i]++;
        break;
      }
    }
    final hex = next.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await Process.run('reg.exe', ['add', _nightKey, '/v', 'Data', '/t', 'REG_BINARY', '/d', hex, '/f']);
  }

  /// Current weather from Open-Meteo (no account or key). Only the city name is sent.
  final _places = <String, ({double lat, double lon, String name})>{};
  Future<Weather?> weather(String cityInput) async {
    final city = (cityInput.trim().isEmpty ? guessCity() : cityInput.trim());
    if (city.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    Future<Map> getJson(Uri uri) async {
      final response = await (await client.getUrl(uri)).close().timeout(const Duration(seconds: 8));
      return jsonDecode(await response.transform(utf8.decoder).join()) as Map;
    }

    try {
      var place = _places[city.toLowerCase()];
      if (place == null) {
        final found = await getJson(Uri.https('geocoding-api.open-meteo.com', '/v1/search', {'count': '1', 'language': 'en', 'name': city}));
        final first = (found['results'] as List?)?.firstOrNull as Map?;
        if (first == null) return null;
        place = (lat: (first['latitude'] as num).toDouble(), lon: (first['longitude'] as num).toDouble(), name: '${first['name']}');
        _places[city.toLowerCase()] = place;
      }
      final data = await getJson(Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '${place.lat}',
        'longitude': '${place.lon}',
        'current': 'temperature_2m,weather_code,is_day',
        'timezone': 'auto',
      }));
      final current = data['current'] as Map?;
      if (current == null) return null;
      return Weather((current['temperature_2m'] as num).round(), (current['weather_code'] as num).toInt(), current['is_day'] == 1, place.name);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static String guessCity() {
    final zone = DateTime.now().timeZoneName;
    const byOffset = {180: 'Doha', 240: 'Dubai', 120: 'Cairo', 0: 'London'};
    return byOffset[DateTime.now().timeZoneOffset.inMinutes] ?? (zone.contains('/') ? zone.split('/').last : '');
  }

  void dispose() {
    _media.stop();
    _gpu.stop();
    _statsTimer?.cancel();
  }
}
