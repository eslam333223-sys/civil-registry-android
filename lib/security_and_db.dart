import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

const String kOwnerLine1 = 'المالك والمصمم: محمد عطا الله عبد العال';
const String kOwnerLine2 = 'واتساب: 00972598883277  |  البريد الإلكتروني: eslam333223@gmail.com';
const String kSecretMasterKey = 'MA_CIVIL_REGISTRY_2026_PRIVATE_SECRET_KEY_#9988';
const String kHeaderMagic = 'SQLite format 3\x00';
const String kLockMagic = 'MA_LOCKED_DB_V1\x00';
const String kXorKey = 'M_ABDELAL_8883277_SECRET_KEY_2026';

String sha256Hex(String input) {
  return sha256.convert(utf8.encode(input)).toString();
}

String hmacSha256Upper(String key, String message) {
  final hmac = Hmac(sha256, utf8.encode(key));
  return hmac.convert(utf8.encode(message)).toString().toUpperCase();
}

Future<String> getDeviceMachineCode() async {
  final parts = <String>[];
  try {
    final deviceInfo = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final info = await deviceInfo.androidInfo;
      if (info.id.isNotEmpty) parts.add(info.id);
      if (info.fingerprint.isNotEmpty) parts.add(info.fingerprint);
      if (info.model.isNotEmpty) parts.add(info.model);
    }
  } catch (_) {}
  if (parts.isEmpty) {
    parts.add('ANDROID_FALLBACK_DEVICE_2026');
  }
  final digest = sha256.convert(utf8.encode(parts.join('|'))).toString().toUpperCase();
  return 'MA-${digest.substring(0, 4)}-${digest.substring(4, 8)}-${digest.substring(8, 12)}';
}

String signLicense(String machineCode, String expiryStr) {
  final payload = '${machineCode.trim().toUpperCase()}|${expiryStr.trim()}';
  final sig = hmacSha256Upper(kSecretMasterKey, payload);
  return '${expiryStr.trim()}:${sig.substring(0, 16)}';
}

Future<bool> checkAndUpdateClockGuard(String machineCode) async {
  final prefs = await SharedPreferences.getInstance();
  final now = DateTime.now();
  final todayStr = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final saved = prefs.getString('ma_cr_sys_state') ?? '';
  String maxSeen = todayStr;

  if (saved.contains('|')) {
    final idx = saved.indexOf('|');
    final dStr = saved.substring(0, idx);
    final sig = saved.substring(idx + 1);
    final expected = hmacSha256Upper(kSecretMasterKey, 'CLK|$machineCode|$dStr').substring(0, 16);
    if (sig != expected) return false;
    if (todayStr.compareTo(dStr) < 0) return false;
    if (dStr.compareTo(maxSeen) > 0) maxSeen = dStr;
  }

  final newSig = hmacSha256Upper(kSecretMasterKey, 'CLK|$machineCode|$maxSeen').substring(0, 16);
  await prefs.setString('ma_cr_sys_state', '$maxSeen|$newSig');
  return true;
}

Future<(bool, String)> verifyLicenseKey(String machineCode, String licenseKey) async {
  try {
    final parts = licenseKey.trim().split(':');
    if (parts.length != 2) {
      return (false, 'صيغة مفتاح التفعيل غير صحيحة.');
    }
    final expiryStr = parts[0].trim();
    final sig = parts[1].trim().toUpperCase();
    final expected = signLicense(machineCode, expiryStr);
    if ('$expiryStr:$sig' != expected) {
      return (false, 'مفتاح التفعيل غير صالح أو مخصص لجهاز آخر.');
    }
    if (expiryStr != 'PERM') {
      final clockOk = await checkAndUpdateClockGuard(machineCode);
      if (!clockOk) {
        return (false, 'تم اكتشاف تلاعب في تاريخ الجهاز! يرجى ضبط الساعة.');
      }
      final expDate = DateTime.parse(expiryStr);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      if (today.isAfter(expDate)) {
        return (false, 'انتهت صلاحية الترخيص بتاريخ $expiryStr.');
      }
    }
    return (true, expiryStr);
  } catch (_) {
    return (false, 'حدث خطأ أثناء التحقق من المفتاح.');
  }
}

class SecurityManager {
  static Future<bool> isDbLocked(String dbPath) async {
    final f = File(dbPath);
    if (!await f.exists()) return false;
    final raf = await f.open(mode: FileMode.read);
    try {
      final head = await raf.read(16);
      if (head.length < 16) return false;
      return ascii.decode(head, allowInvalid: true) == kLockMagic;
    } finally {
      await raf.close();
    }
  }

  static Future<bool> toggleDbLock(String dbPath, {required bool lock}) async {
    final f = File(dbPath);
    if (!await f.exists()) return false;
    final len = await f.length();
    if (len < 4096) return false;
    final raf = await f.open(mode: FileMode.append);
    try {
      await raf.setPosition(0);
      final head = await raf.read(4096);
      if (head.length < 4096) return false;
      final magic = ascii.decode(head.sublist(0, 16), allowInvalid: true);
      final keyBytes = utf8.encode(kXorKey);
      final out = Uint8List.fromList(head);

      if (lock && magic == kHeaderMagic) {
        final lockBytes = ascii.encode(kLockMagic);
        for (int i = 0; i < 16; i++) {
          out[i] = lockBytes[i];
        }
        for (int i = 16; i < 4096; i++) {
          out[i] = head[i] ^ keyBytes[(i - 16) % keyBytes.length];
        }
      } else if (!lock && magic == kLockMagic) {
        final hdrBytes = ascii.encode(kHeaderMagic);
        for (int i = 0; i < 16; i++) {
          out[i] = hdrBytes[i];
        }
        for (int i = 16; i < 4096; i++) {
          out[i] = head[i] ^ keyBytes[(i - 16) % keyBytes.length];
        }
      } else {
        return false;
      }

      await raf.setPosition(0);
      await raf.writeFrom(out);
      await raf.flush();
      return true;
    } finally {
      await raf.close();
    }
  }
}

class ActivityLogger {
  static Future<void> initTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS activity_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL,
        display_name TEXT NOT NULL,
        action_type TEXT NOT NULL,
        details TEXT,
        results_count INTEGER DEFAULT 0,
        machine_code TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_logs_time ON activity_logs(created_at DESC);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_logs_user ON activity_logs(username);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_logs_type ON activity_logs(action_type);');
  }
