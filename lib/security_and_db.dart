import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

const String kOwnerLine1 = 'المالك والمصمم: Anas';
const String kOwnerLine2 = ' وحدة الأمن التقني والفحص الفني _ لواء الشمال  ';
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

Future<void> applyScreenSecurity(bool preventScreenshot) async {
  if (!Platform.isAndroid) return;
  try {
    const channel = MethodChannel('com.abdelal.civilregistry/security');
    await channel.invokeMethod('setSecureScreen', {'enable': preventScreenshot});
  } catch (_) {}
}

Future<int> getDeviceElapsedMs() async {
  if (!Platform.isAndroid) return 0;
  try {
    const channel = MethodChannel('com.abdelal.civilregistry/security');
    final ms = await channel.invokeMethod<int>('getUptimeMs');
    return ms ?? 0;
  } catch (_) {
    return 0;
  }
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
class MobileDirectoryManager {
  static String normalizeId(dynamic rawId) {
    String s = (rawId ?? '').toString().replaceAll(RegExp(r'\D'), '');
    if (s.length == 10 && s.startsWith('0')) {
      s = s.substring(1);
    }
    if (s.isNotEmpty && s.length < 9) {
      s = s.padLeft(9, '0');
    }
    return s;
  }

  static String normalizePhone(dynamic rawPhone) {
    String s = (rawPhone ?? '').toString().replaceAll(RegExp(r'\D'), '');
    if (s.startsWith('00970') || s.startsWith('00972')) {
      s = '0${s.substring(5)}';
    } else if (s.startsWith('970') || s.startsWith('972')) {
      s = '0${s.substring(3)}';
    } else if (s.length == 9 && s.startsWith('5')) {
      s = '0$s';
    }
    return s;
  }

  static Future<void> initTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mobile_directory (
        row_id INTEGER PRIMARY KEY AUTOINCREMENT,
        id_num TEXT NOT NULL,
        full_name TEXT,
        mobile TEXT,
        governorate TEXT,
        city TEXT,
        neighborhood TEXT,
        UNIQUE(id_num, mobile, city, neighborhood)
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_mob_id ON mobile_directory(id_num);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_mob_phone ON mobile_directory(mobile);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_mob_name ON mobile_directory(full_name);');
  }

  static List<String> _parseCsvLine(String line) {
    final List<String> result = [];
    final StringBuffer current = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(char);
      }
    }
    result.add(current.toString());
    return result;
  }

  static String _cleanCell(dynamic val) {
    final s = (val ?? '').toString().trim();
    final low = s.toLowerCase();
    return (low == 'nan' || low == 'none' || low == 'null') ? '' : s;
  }

  static Future<int> importFile(Database db, String filePath, {void Function(int count)? onProgress}) async {
    await initTable(db);
    final List<List<String>> records = [];
    final bytes = await File(filePath).readAsBytes();
    if (bytes.isEmpty) return 0;

    // فحص التوقيع الحقيقي للملف: ملفات xlsx الحقيقية تبدأ بـ PK (0x50, 0x4B)
    final bool isRealXlsx = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;

    if (!isRealXlsx) {
      String content;
      try {
        content = utf8.decode(bytes);
      } catch (_) {
        content = latin1.decode(bytes);
      }
      if (content.startsWith('\uFEFF')) {
        content = content.substring(1);
      }
      final lines = const LineSplitter().convert(content);
      for (int i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        final row = _parseCsvLine(line);
        if (row.length >= 3) {
          final idV = normalizeId(row[0]);
          final nameV = _cleanCell(row[1]).replaceAll(RegExp(r'\s+'), ' ');
          final mobV = normalizePhone(row[2]);
          final govV = row.length > 3 ? _cleanCell(row[3]) : '';
          final cityV = row.length > 4 ? _cleanCell(row[4]) : '';
          final neighV = row.length > 5 ? _cleanCell(row[5]) : '';
          if (idV.isNotEmpty || mobV.isNotEmpty) {
            records.add([idV, nameV, mobV, govV, cityV, neighV]);
          }
        }
      }
    } else {
      final excel = xl.Excel.decodeBytes(bytes);
      for (final table in excel.tables.keys) {
        final sheet = excel.tables[table];
        if (sheet == null) continue;
        final rowsList = sheet.rows;
        for (int i = 1; i < rowsList.length; i++) {
          final row = rowsList[i];
          if (row.length < 3) continue;
          final idV = normalizeId(row[0]?.value);
          final nameV = _cleanCell(row[1]?.value).replaceAll(RegExp(r'\s+'), ' ');
          final mobV = normalizePhone(row[2]?.value);
          final govV = row.length > 3 ? _cleanCell(row[3]?.value) : '';
          final cityV = row.length > 4 ? _cleanCell(row[4]?.value) : '';
          final neighV = row.length > 5 ? _cleanCell(row[5]?.value) : '';
          if (idV.isNotEmpty || mobV.isNotEmpty) {
            records.add([idV, nameV, mobV, govV, cityV, neighV]);
          }
        }
        break;
      }
    }

    if (records.isEmpty) return 0;

    int processed = 0;
    const int batchSize = 500;
    for (int i = 0; i < records.length; i += batchSize) {
      final end = (i + batchSize < records.length) ? i + batchSize : records.length;
      final batch = db.batch();
      for (int j = i; j < end; j++) {
        final r = records[j];
        batch.rawInsert(
          'INSERT OR IGNORE INTO mobile_directory (id_num, full_name, mobile, governorate, city, neighborhood) VALUES (?, ?, ?, ?, ?, ?)',
          r,
        );
      }
      await batch.commit(noResult: true);
      processed = end;
      if (onProgress != null) onProgress(processed);
    }

    return records.length;
  }

  static Future<Map<String, List<Map<String, dynamic>>>> lookupByIds(Database db, List<dynamic> idList) async {
    final Map<String, List<Map<String, dynamic>>> resultMap = {};
    if (idList.isEmpty) return resultMap;
    try {
      await initTable(db);
      final Set<String> cleanIds = {};
      for (final item in idList) {
        final n = normalizeId(item);
        if (n.isNotEmpty) {
          cleanIds.add(n);
          cleanIds.add('0$n');
        }
      }
      if (cleanIds.isEmpty) return resultMap;
      final listIds = cleanIds.toList();
      const int chunkSize = 900;
      for (int i = 0; i < listIds.length; i += chunkSize) {
        final end = (i + chunkSize < listIds.length) ? i + chunkSize : listIds.length;
        final chunk = listIds.sublist(i, end);
        final placeholders = List.filled(chunk.length, '?').join(',');
        final rows = await db.rawQuery(
          'SELECT id_num, full_name, mobile, governorate, city, neighborhood FROM mobile_directory WHERE id_num IN ($placeholders)',
          chunk,
        );
        for (final r in rows) {
          final uid = normalizeId(r['id_num']);
          resultMap.putIfAbsent(uid, () => []).add(Map<String, dynamic>.from(r));
        }
      }
    } catch (_) {}
    return resultMap;
  }

  static Future<List<Map<String, dynamic>>> searchByPhone(Database db, String phoneQ) async {
    final cleanQ = phoneQ.trim();
    if (cleanQ.isEmpty) return [];
    try {
      await initTable(db);
      final normP = normalizePhone(cleanQ);
      final digitsOnly = cleanQ.replaceAll(RegExp(r'\D'), '');
      final rows = await db.rawQuery(
        '''
        SELECT id_num, full_name, mobile, governorate, city, neighborhood
        FROM mobile_directory
        WHERE mobile LIKE ? OR mobile LIKE ? OR mobile LIKE ?
        LIMIT 2000
        ''',
        ['%$cleanQ%', '%$normP%', digitsOnly.isNotEmpty ? '%$digitsOnly%' : '%$cleanQ%'],
      );
      return rows.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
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

  static Future<void> log({
    required Database? db,
    required String username,
    required String displayName,
    required String actionType,
    String details = '',
    int resultsCount = 0,
  }) async {
    if (db == null || !db.isOpen) return;
    try {
      await initTable(db);
      final now = DateTime.now();
      final nowStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
      final mCode = await getDeviceMachineCode();
      await db.insert('activity_logs', {
        'username': username,
        'display_name': displayName,
        'action_type': actionType,
        'details': details,
        'results_count': resultsCount,
        'machine_code': mCode,
        'created_at': nowStr,
      });
    } catch (_) {}
  }
}

class AppConfigManager {
  static const String _cfgKey = 'system_config_v1';
  Map<String, dynamic> data = {};

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cfgKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        data = Map<String, dynamic>.from(jsonDecode(raw));
        final users = Map<String, dynamic>.from(data['users'] ?? {});
        for (final entry in users.entries) {
          final uObj = Map<String, dynamic>.from(entry.value ?? {});
          final uPerms = Map<String, dynamic>.from(uObj['perms'] ?? {});
          uPerms.putIfAbsent('video_search', () => entry.key == 'admin');
          uPerms.putIfAbsent('view_mobile', () => entry.key == 'admin');
          uObj['perms'] = uPerms;
          users[entry.key] = uObj;
        }
        if (users.containsKey('admin')) {
          final adminPerms = Map<String, dynamic>.from(users['admin']['perms'] ?? {});
          adminPerms['view_logs'] = true;
          adminPerms['video_search'] = true;
          adminPerms['view_mobile'] = true;
          adminPerms['prevent_screenshot'] = false;
          users['admin']['perms'] = adminPerms;
          users['admin']['query_limit'] = 0;
          users['admin']['queries_used'] = users['admin']['queries_used'] ?? 0;
        }
        data['users'] = users;
        return;
      } catch (_) {}
    }

    data = {
      'db_path': '',
      'db_encrypted': false,
      'face_index_dir': '',
      'users': {
        'admin': {
          'password': sha256Hex('8883277'),
          'role': 'admin',
          'display_name': 'المدير العام (المالك)',
          'query_limit': 0,
          'queries_used': 0,
          'perms': {
            'view_photo': true,
            'view_details': true,
            'view_mobile': true,
            'view_relations': true,
            'bulk_search': true,
            'export_data': true,
            'face_search': true,
            'video_search': true,
            'view_logs': true,
            'prevent_screenshot': false,
          },
        },
        'user1': {
          'password': sha256Hex('1234'),
          'role': 'user',
          'display_name': 'موظف استعلامات',
          'query_limit': 100,
          'queries_used': 0,
          'perms': {
            'view_photo': false,
            'view_details': false,
            'view_mobile': false,
            'view_relations': false,
            'bulk_search': false,
            'export_data': false,
            'face_search': false,
            'video_search': false,
            'view_logs': false,
            'prevent_screenshot': true,
          },
        },
      },
    };
    await save();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cfgKey, jsonEncode(data));
  }
}

class RegistryQueries {
  static List<String> nameVariants(String rawVal) {
    final clean = rawVal.trim().replaceAll(RegExp(r'\s+'), ' ');
    final noSpace = clean.replaceAll(' ', '');
    final variants = <String>{clean, noSpace};
    const prefixes = [
      'عبد', 'عطا', 'أبو', 'ابو', 'آل', 'ال', 'نور', 'صلاح', 'علاء',
      'بهاء', 'ضياء', 'حسام', 'عماد', 'سيف', 'نصر', 'فتح', 'خير', 'تاج', 'زين', 'محيي', 'محي'
    ];
    for (final p in prefixes) {
      if (noSpace.startsWith(p) && noSpace.length > p.length) {
        variants.add('$p ${noSpace.substring(p.length)}');
      }
    }
    return variants.where((e) => e.isNotEmpty).toList();
  }

  static bool isValidPalestinianId(String uid) {
    if (uid.length != 9 || int.tryParse(uid) == null) return false;
    int total = 0;
    for (int i = 0; i < 9; i++) {
      final d = int.parse(uid[i]);
      final num = d * (i % 2 == 0 ? 1 : 2);
      total += num < 10 ? num : (num ~/ 10 + num % 10);
    }
    return total % 10 == 0;
  }

  static String buildUsersSelectSql(String whereClause, {String limitClause = ''}) {
    return '''
      SELECT u.id, u.f_name, u.sec_name, u.third_name, u.l_name, u.birth_date, u.CI_MOTHER_ARB, u.governorate,
        CASE
          WHEN COALESCE(u.marital_status, '') LIKE '%متزوج%'
            OR COALESCE(u.marital_status, '') LIKE '%ارمل%'
            OR COALESCE(u.marital_status, '') LIKE '%أرمل%'
            OR COALESCE(u.marital_status, '') LIKE '%مطلق%'
          THEN 1 + (
            SELECT COUNT(*) FROM relations r LEFT JOIN users u2 ON u2.id = r.id_2
            WHERE r.id_1 = u.id AND (
              COALESCE(r.type, '') LIKE '%زوج%' OR (
                (COALESCE(r.type, '') LIKE '%ابن%' OR COALESCE(r.type, '') LIKE '%بنت%' OR COALESCE(r.type, '') LIKE '%ولد%')
                AND COALESCE(u2.marital_status, '') NOT LIKE '%متزوج%'
                AND COALESCE(u2.marital_status, '') NOT LIKE '%ارمل%'
                AND COALESCE(u2.marital_status, '') NOT LIKE '%أرمل%'
                AND COALESCE(u2.marital_status, '') NOT LIKE '%مطلق%'
              )
            )
          )
          ELSE 1 + (SELECT COUNT(*) FROM relations r WHERE r.id_1 = u.id)
        END AS fam_cnt,
        u.marital_status, u.dead_date
      FROM users u WHERE $whereClause $limitClause
    ''';
  }
}

