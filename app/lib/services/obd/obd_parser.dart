// Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/services/obd/obd_parser.dart. PulseDrive additions: decoding for PIDs 03, 2F,
// 42, 45, 46 and 4C, support bitmaps above 0x20, and the ATRV voltage reply.
import '../../models/obd.dart';
import 'elm327_client.dart';

class PidResponse {
  final String source;
  final List<int> bytes;
  const PidResponse(this.source, this.bytes);
}

class ObdParser {
  static List<PidResponse> responses(String raw, int pid, int count) {
    final pidHex = pid.toRadixString(16).padLeft(2, '0').toUpperCase();
    final pattern = RegExp('41$pidHex([0-9A-F]{${count * 2}})');
    final results = <PidResponse>[];
    for (final original in raw.toUpperCase().split(RegExp(r'[\r\n]+'))) {
      final line = original.replaceFirst(RegExp(r'^\s*\d+:\s*'), '').trim();
      if (!RegExp(r'^[0-9A-F\s]+$').hasMatch(line)) continue;
      final compact = line.replaceAll(RegExp(r'\s+'), '');
      final match = pattern.firstMatch(compact);
      if (match == null) continue;
      final prefix = compact.substring(0, match.start);
      final first = line.split(RegExp(r'\s+')).first;
      // Exclude CAN length bytes from the source identity; retain ISO header bytes.
      final source = prefix.isEmpty
          ? 'default'
          : first.length == 3 || prefix.length == 5
          ? prefix.substring(0, 3)
          : first.length == 8 || prefix.length == 10
          ? prefix.substring(0, 8)
          : prefix.length >= 6
          ? prefix.substring(0, 6)
          : prefix;
      final hex = match.group(1)!;
      results.add(
        PidResponse(source, [
          for (var i = 0; i < hex.length; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ]),
      );
    }
    return results;
  }

  static PidResponse select(List<PidResponse> replies, {String? source}) {
    final candidates = source == null
        ? replies
        : replies.where((r) => r.source == source).toList();
    if (candidates.isEmpty) {
      throw const ElmException('No matching ECU response.');
    }
    final chosen = source == null
        ? candidates.firstWhere(
            (r) => r.source == '7E8',
            orElse: () => candidates.first,
          )
        : candidates.first;
    if (candidates
        .where((r) => r.source == chosen.source)
        .any((r) => r.bytes.join(',') != chosen.bytes.join(','))) {
      throw const ElmException('Conflicting replies from the selected ECU.');
    }
    return chosen;
  }

  /// Decodes a 4-byte support bitmap. [base] is the PID that was asked
  /// (0x00, 0x20, 0x40), so the bitmap covers base+1 to base+32.
  static Set<int> supported(List<int> bytes, {int base = 0}) {
    if (bytes.length != 4) {
      throw const ElmException('Invalid supported-PID bitmap.');
    }
    final mask =
        (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    return {
      for (var bit = 0; bit < 32; bit++)
        if ((mask & (1 << (31 - bit))) != 0) base + bit + 1,
    };
  }

  static final _vinPattern = RegExp(r'^[A-HJ-NPR-Z0-9]{17}$');

  /// Reads the VIN from a 0902 reply, or null when the car does not give one.
  /// Handles CAN (ISO-TP frames with 11-bit headers) and ISO 9141 / KWP lines.
  /// Reply lines of hex bytes (headers on), one token list per line.
  static List<List<String>> _hexLines(String raw) => [
    for (final line in raw.toUpperCase().split(RegExp(r'[\r\n]+')))
      if (RegExp(r'^[0-9A-F]{2,3}( [0-9A-F]{2})+$').hasMatch(line.trim()))
        line.trim().split(' '),
  ];

  /// Joins the ISO-TP frames of one ECU (7E8 preferred) into one payload,
  /// cut to the length a first frame announces.
  static List<int> _canPayload(List<List<String>> lines) {
    final byHeader = <String, List<List<String>>>{};
    for (final tokens in lines) {
      if (tokens.first.length != 3) continue;
      byHeader.putIfAbsent(tokens.first, () => []).add(tokens.sublist(1));
    }
    if (byHeader.isEmpty) return const [];
    final frames = byHeader['7E8'] ?? byHeader.values.first;
    final payload = <int>[];
    int? announced;
    for (final frame in frames) {
      final bytes = [for (final t in frame) int.parse(t, radix: 16)];
      if (bytes.isEmpty) continue;
      switch (bytes.first >> 4) {
        case 0:
          payload.addAll(bytes.skip(1).take(bytes.first & 0x0F));
        case 1:
          if (bytes.length > 1) announced = ((bytes[0] & 0x0F) << 8) | bytes[1];
          payload.addAll(bytes.skip(2));
        case 2:
          payload.addAll(bytes.skip(1));
      }
    }
    if (announced != null && payload.length > announced) {
      return payload.sublist(0, announced);
    }
    return payload;
  }

  /// Mode 01 PID 01: bit 7 of A is the engine light (MIL), bits 0-6 the number
  /// of stored trouble codes.
  static MilStatus? milStatus(String raw) {
    try {
      final a = select(responses(raw, 0x01, 4)).bytes.first;
      return MilStatus(milOn: a & 0x80 != 0, dtcCount: a & 0x7F);
    } on ElmException {
      return null;
    }
  }

  /// Trouble codes from mode 03 (service 0x43, stored) or 07 (0x47, pending).
  /// [] when the car has none (or says NO DATA); null when the reply is unreadable.
  static List<String>? dtcs(String raw, {required int service}) {
    if (raw.toUpperCase().contains('NO DATA')) return const [];
    final lines = _hexLines(raw);
    if (lines.isEmpty) return null;
    final pairs = <(int, int)>[];
    if (lines.first.first.length == 3) {
      final payload = _canPayload(lines);
      final at = payload.indexOf(service);
      if (at < 0 || at + 1 >= payload.length) return null;
      final count = payload[at + 1];
      for (
        var i = at + 2;
        i + 1 < payload.length && pairs.length < count;
        i += 2
      ) {
        pairs.add((payload[i], payload[i + 1]));
      }
    } else {
      var found = false;
      for (final tokens in lines) {
        final bytes = [for (final t in tokens) int.parse(t, radix: 16)];
        final at = bytes.indexOf(service);
        if (at < 0) continue;
        found = true;
        // Three pairs follow the service byte; the last byte is a checksum.
        final data = bytes.sublist(at + 1, bytes.length - 1);
        for (var i = 0; i + 1 < data.length; i += 2) {
          pairs.add((data[i], data[i + 1]));
        }
      }
      if (!found) return null;
    }
    const letters = 'PCBU';
    String hex(int v, int width) =>
        v.toRadixString(16).padLeft(width, '0').toUpperCase();
    return [
      for (final (a, b) in pairs)
        if (a != 0 || b != 0)
          '${letters[a >> 6]}${(a >> 4) & 0x3}${hex(a & 0xF, 1)}${hex(b, 2)}',
    ];
  }

  static String? vin(String raw) {
    final lines = _hexLines(raw);
    if (lines.isEmpty) return null;
    final text = lines.first.first.length == 3
        ? _canVin(lines)
        : _isoVin(lines);
    if (text == null) return null;
    return _vinPattern.hasMatch(text) ? text : null;
  }

  static String? _canVin(List<List<String>> lines) {
    final payload = _canPayload(lines);
    for (var i = 0; i + 1 < payload.length; i++) {
      if (payload[i] == 0x49 && payload[i + 1] == 0x02) {
        final chars = payload.skip(i + 3).take(17).toList();
        return chars.length == 17 ? String.fromCharCodes(chars) : null;
      }
    }
    return null;
  }

  static String? _isoVin(List<List<String>> lines) {
    final messages = <int, List<int>>{};
    for (final tokens in lines) {
      final bytes = [for (final t in tokens) int.parse(t, radix: 16)];
      for (var i = 0; i + 3 < bytes.length; i++) {
        if (bytes[i] == 0x49 && bytes[i + 1] == 0x02) {
          // Data bytes follow the message number; the last byte is a checksum.
          messages[bytes[i + 2]] = bytes.sublist(i + 3, bytes.length - 1);
          break;
        }
      }
    }
    if (messages.isEmpty) return null;
    final keys = messages.keys.toList()..sort();
    final data = [for (final k in keys) ...messages[k]!];
    final chars = data.skipWhile((b) => b == 0).toList();
    if (chars.length < 17) return null;
    return String.fromCharCodes(chars.sublist(chars.length - 17));
  }

  /// Reads the adapter's battery voltage reply to ATRV, for example "12.6V".
  static double voltage(String raw) {
    final match = RegExp(r'(\d{1,2}(?:\.\d{1,2})?)\s*V').firstMatch(raw);
    if (match == null) throw const ElmException('Invalid voltage reply.');
    return double.parse(match.group(1)!);
  }

  static double decode(ObdParameter parameter, List<int> bytes) {
    if (bytes.length != parameter.byteCount) {
      throw const ElmException('Invalid PID payload length.');
    }
    final a = bytes[0];
    return switch (parameter) {
      ObdParameter.rpm => (256 * a + bytes[1]) / 4,
      ObdParameter.speed || ObdParameter.map => a.toDouble(),
      ObdParameter.coolant ||
      ObdParameter.intake ||
      ObdParameter.ambient => a - 40.0,
      ObdParameter.load ||
      ObdParameter.throttle ||
      ObdParameter.relativeThrottle ||
      ObdParameter.commandedThrottle ||
      ObdParameter.fuelLevel => a * 100 / 255,
      ObdParameter.maf => (256 * a + bytes[1]) / 100,
      ObdParameter.shortTrim || ObdParameter.longTrim => (a - 128) * 100 / 128,
      ObdParameter.moduleVoltage => (256 * a + bytes[1]) / 1000,
      // Byte A is the bank-1 status code; byte B (bank 2) is unused here.
      ObdParameter.fuelSystem => a.toDouble(),
      ObdParameter.batteryVoltage => throw const ElmException(
        'Battery voltage comes from ATRV, not a PID.',
      ),
    };
  }
}
