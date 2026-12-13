import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'dialogs.dart';
import 'face_service.dart';
import 'security_and_db.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CivilRegistryAndroidApp());
}

class CivilRegistryAndroidApp extends StatelessWidget {
  const CivilRegistryAndroidApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'استعلام سجل مدني',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        primaryColor: const Color(0xFF38BDF8),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0F172A),
          elevation: 2,
          centerTitle: true,
        ),
      ),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const LicenseGatePage(child: LoginScreen()),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _cfg = AppConfigManager();
  final _userCtrl = TextEditingController(text: 'admin');
  final _passCtrl = TextEditingController();
  String _err = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    applyScreenSecurity(false);
    _init();
  }

  Future<void> _init() async {
    await _cfg.load();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _doLogin() async {
    final u = _userCtrl.text.trim();
    final p = _passCtrl.text.trim();
    final users = Map<String, dynamic>.from(_cfg.data['users'] ?? {});
    if (users.containsKey(u) && users[u]['password'] == sha256Hex(p)) {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HomeScreen(
            cfg: _cfg,
            username: u,
            userInfo: Map<String, dynamic>.from(users[u]),
          ),
        ),
      );
    } else {
      setState(() => _err = 'اسم المستخدم أو كلمة المرور غير صحيحة!');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.verified_user, size: 68, color: Color(0xFF38BDF8)),
              const SizedBox(height: 10),
              const Text(
                'نظام الاستعلام والمطابقة - السجل المدني',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8)),
              ),
              const SizedBox(height: 8),
              const Text(
                kOwnerLine1,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24)),
              ),
              const SizedBox(height: 4),
              const Text(
                kOwnerLine2,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _userCtrl,
                decoration: InputDecoration(
                  labelText: 'اسم المستخدم',
                  filled: true,
                  fillColor: const Color(0xFF1E293B),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                onSubmitted: (_) => _doLogin(),
                decoration: InputDecoration(
                  labelText: 'كلمة المرور',
                  filled: true,
                  fillColor: const Color(0xFF1E293B),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _doLogin,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('دخول النظام', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              if (_err.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_err, style: const TextStyle(color: Colors.redAccent)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final AppConfigManager cfg;
  final String username;
  final Map<String, dynamic> userInfo;
  const HomeScreen({super.key, required this.cfg, required this.username, required this.userInfo});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Database? _db;
  String _dbPath = '';
  bool _busy = false;
  final _faceService = OfflineFaceService();

  final _fnameCtrl = TextEditingController();
  final _snameCtrl = TextEditingController();
  final _tnameCtrl = TextEditingController();
  final _lnameCtrl = TextEditingController();
  final _birthCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _ageFromCtrl = TextEditingController();
  final _ageToCtrl = TextEditingController();

  String _selectedGov = '';
  String _selectedStatusFilter = 'ALL';
  String _selectedAgeGroup = 'كل الأعمار';

  List<Map<String, dynamic>> _masterRows = [];
  List<Map<String, dynamic>> _visibleRows = [];

  bool get isAdmin => widget.userInfo['role'] == 'admin' || widget.username == 'admin';
  Map<String, dynamic> get perms {
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final liveObj = Map<String, dynamic>.from(users[widget.username] ?? widget.userInfo);
    return Map<String, dynamic>.from(liveObj['perms'] ?? {});
  }
  final Map<String, String> _govs = const {
    'كل المحافظات': '',
    'شمال غزة': 'شمال غزة',
    'غزة': 'غزة',
    'الوسطى': 'الوسطى',
    'خانيونس': 'خانيونس',
    'رفح': 'رفح',
  };

  final Map<String, (int, int)> _ageGroups = const {
    'كل الأعمار': (0, 200),
    'أقل من سنة': (0, 0),
    'من 1 إلى 5 سنوات': (1, 5),
    'من 6 إلى 12 سنة': (6, 12),
    'من 13 إلى 17 سنة': (13, 17),
    'من 18 إلى 25 سنة': (18, 25),
    'من 26 إلى 35 سنة': (26, 35),
    'من 36 إلى 45 سنة': (36, 45),
    'من 46 إلى 55 سنة': (46, 55),
    'من 56 إلى 65 سنة': (56, 65),
    'من 66 إلى 100 سنة': (66, 100),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncUserScreenSecurity();
    _autoConnectDb();
  }

  Future<void> _syncUserScreenSecurity() async {
    final blockShot = !isAdmin && (perms['prevent_screenshot'] == true);
    await applyScreenSecurity(blockShot);
  }
  Future<bool> _checkAndConsumeQueryQuota() async {
    if (isAdmin) return true;
    final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
    final uObj = Map<String, dynamic>.from(users[widget.username] ?? {});
    final limit = (uObj['query_limit'] as int?) ?? 0;

    final now = DateTime.now();
    final todayStr = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final lastDate = (uObj['last_query_date'] ?? '').toString();
    final lastElapsed = (uObj['last_query_elapsed_ms'] as int?) ?? 0;
    final currentElapsed = await getDeviceElapsedMs();

    int used = (uObj['queries_used'] as int?) ?? 0;

    if (lastDate.isNotEmpty && todayStr.compareTo(lastDate) < 0) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Text('تلاعب بتاريخ الجهاز', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            content: const Text('تم اكتشاف تأخير في تاريخ الجهاز! يرجى ضبط الساعة والتاريخ الصحيح للمتابعة.'),
            actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('موافق'))],
          ),
        );
      }
      return false;
    }

    if (lastDate != todayStr) {
      bool allowReset = true;
      if (lastDate.isNotEmpty && limit > 0 && used >= limit && currentElapsed > 0 && lastElapsed > 0) {
        final diffMs = currentElapsed - lastElapsed;
        if (diffMs >= 0 && diffMs < 18 * 3600 * 1000) {
          allowReset = false;
        }
      }

      if (!allowReset) {
        if (mounted) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: const Color(0xFF1E293B),
              title: const Text('محاولة تقديم تاريخ الجهاز', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
              content: const Text('تم اكتشاف تقديم في تاريخ الهاتف لتجاوز الحد اليومي!\nلن تتجدد الحصة إلا بعد مرور 24 ساعة حقيقية أو تصفيرها من المدير.'),
              actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('موافق'))],
            ),
          );
        }
        return false;
      }

      used = 0;
      uObj['last_query_date'] = todayStr;
      uObj['queries_used'] = 0;
    }

    if (limit > 0 && used >= limit) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E293B),
            title: const Text('انتهت الحصة اليومية للاستعلامات', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            content: Text('لقد استنفدت الحد اليومي المسموح به من الاستعلامات ($used من $limit).\nسيتم تجديد الحصة تلقائياً بعد مرور يوم كامل، أو يمكنك مراجعة المدير.'),
            actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('موافق'))],
          ),
        );
      }
      return false;
    }

    uObj['queries_used'] = used + 1;
    uObj['last_query_date'] = todayStr;
    if (currentElapsed > 0) {
      uObj['last_query_elapsed_ms'] = currentElapsed;
    }
    users[widget.username] = uObj;
    widget.cfg.data['users'] = users;
    await widget.cfg.save();
    return true;
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _closeAndLockDb();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _closeAndLockDb();
    } else if (state == AppLifecycleState.resumed) {
      _syncUserScreenSecurity();
      if ((_db == null || !_db!.isOpen) && _dbPath.isNotEmpty) {
        _openDbFile(_dbPath, logEntry: false);
      }
    }
  }

  Future<bool> _ensureDbReady() async {
    if (_db != null && _db!.isOpen) return true;
    String path = _dbPath.isNotEmpty ? _dbPath : (widget.cfg.data['db_path'] ?? '').toString();
    if (path.isNotEmpty && await File(path).exists()) {
      await _openDbFile(path, logEntry: false);
    }
    return _db != null && _db!.isOpen;
  }

  Future<void> _recordActivity(String action, String details, int count) async {
    await ActivityLogger.log(
      db: _db,
      username: widget.username,
      displayName: (widget.userInfo['display_name'] ?? widget.username).toString(),
      actionType: action,
      details: details,
      resultsCount: count,
    );
  }

  Future<void> _requestStoragePermissions() async {
    if (Platform.isAndroid) {
      await Permission.storage.request();
      await Permission.manageExternalStorage.request();
      await Permission.camera.request();
    }
  }

  Future<String?> _scanStorageForFile(String targetFileName) async {
    final roots = <Directory>[
      Directory('/storage/emulated/0'),
    ];
    try {
      final storageDir = Directory('/storage');
      if (await storageDir.exists()) {
        await for (final entity in storageDir.list()) {
          if (entity is Directory && !entity.path.contains('emulated') && !entity.path.contains('self')) {
            roots.add(entity);
          }
        }
      }
    } catch (_) {}

    for (final root in roots) {
      if (!await root.exists()) continue;
      final direct = File('${root.path}/$targetFileName');
      if (await direct.exists()) return direct.path;

      try {
        await for (final sub in root.list()) {
          if (sub is Directory) {
            final name = sub.path.split('/').last;
            if (name.startsWith('.') || name == 'Android') continue;
            final f1 = File('${sub.path}/$targetFileName');
            if (await f1.exists()) return f1.path;
            try {
              await for (final sub2 in sub.list()) {
                if (sub2 is Directory) {
                  final f2 = File('${sub2.path}/$targetFileName');
                  if (await f2.exists()) return f2.path;
                }
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _autoConnectDb() async {
    await _requestStoragePermissions();
    String savedPath = (widget.cfg.data['db_path'] ?? '').toString();
    if (savedPath.isEmpty || !await File(savedPath).exists()) {
      final found = await _scanStorageForFile('aids.db');
      if (found != null) {
        savedPath = found;
        widget.cfg.data['db_path'] = found;
        await widget.cfg.save();
      }
    }
    if (savedPath.isNotEmpty && await File(savedPath).exists()) {
      await _openDbFile(savedPath, logEntry: true);
    }
  }

  Future<void> _openDbFile(String path, {bool logEntry = true}) async {
    try {
      if (await SecurityManager.isDbLocked(path)) {
        await SecurityManager.toggleDbLock(path, lock: false);
      }
      final db = await openDatabase(path);
      await ActivityLogger.initTable(db);
      db.execute('CREATE INDEX IF NOT EXISTS idx_img_uid ON user_images(user_id);').catchError((_) {});
      db.execute('CREATE INDEX IF NOT EXISTS idx_rel_1 ON relations(id_1);').catchError((_) {});
      if (!mounted) return;
      setState(() {
        _db = db;
        _dbPath = path;
      });
      if (logEntry) {
        await _recordActivity('تسجيل دخول', 'دخول ناجح إلى النظام (${widget.userInfo['display_name']})', 1);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر فتح قاعدة البيانات: $e')));
    }
  }
  Future<void> _closeAndLockDb() async {
    if (_db != null && _db!.isOpen) {
      await _recordActivity('خروج من النظام', 'إغلاق التطبيق نهائياً', 0);
      await _db!.close();
      _db = null;
    }
    if (widget.cfg.data['db_encrypted'] == true && _dbPath.isNotEmpty && await File(_dbPath).exists()) {
      await SecurityManager.toggleDbLock(_dbPath, lock: true);
    }
  }

  Future<void> _pickDbFile() async {
    await _requestStoragePermissions();
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res != null && res.files.single.path != null) {
      final p = res.files.single.path!;
      widget.cfg.data['db_path'] = p;
      await widget.cfg.save();
      await _openDbFile(p, logEntry: false);
      await _recordActivity('تسريع/تشفير القاعدة', 'تحديد مسار قاعدة البيانات: $p', 1);
    }
  }

  Future<void> _pickFaceIndexDir() async {
    await _requestStoragePermissions();
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: 'اختر مجلد face_index_data');
    if (dir == null) return;
    final okIdx = await File('$dir/faces.index').exists();
    final okIds = await File('$dir/faces_ids.npy').exists();
    if (!okIdx || !okIds) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('المجلد لا يحتوي على faces.index و faces_ids.npy!')));
      return;
    }
    widget.cfg.data['face_index_dir'] = dir;
    await widget.cfg.save();
    await _recordActivity('تسريع/تشفير القاعدة', 'تحديد مجلد فهرس الوجوه: $dir', 1);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم ربط مجلد فهرس الوجوه: $dir')));
  }

  Future<void> _optimizeDb() async {
    if (!await _ensureDbReady()) return;
    setState(() => _busy = true);
    try {
      await _db!.execute('PRAGMA case_sensitive_like = ON;');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_u_names ON users(f_name, sec_name, third_name, l_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_u_fn ON users(f_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_u_sn ON users(sec_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_u_tn ON users(third_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_u_ln ON users(l_name);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_u_gov ON users(governorate);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_img_uid ON user_images(user_id);');
      await _db!.execute('CREATE INDEX IF NOT EXISTS idx_rel_1 ON relations(id_1);');
      await _db!.execute('ANALYZE;');
      await _recordActivity('تسريع/تشفير القاعدة', 'إنشاء فهارس البحث الفوري وتحسين القاعدة', 1);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إنشاء فهارس البحث الفوري بنجاح!')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleEncryption() async {
    final next = !(widget.cfg.data['db_encrypted'] == true);
    widget.cfg.data['db_encrypted'] = next;
    await widget.cfg.save();
    await _recordActivity('تسريع/تشفير القاعدة', next ? 'تفعيل تشفير القاعدة عند الإغلاق' : 'إلغاء تشفير القاعدة', 1);
    setState(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(next ? 'تم تفعيل تشفير وحماية ملف القاعدة تلقائياً عند الإغلاق.' : 'تم إلغاء قفل التشفير عن الملف.')),
    );
  }

  int? _calcAgeYears(dynamic birthVal, [dynamic deadVal]) {
    DateTime? parseDt(dynamic v) {
      if (v == null) return null;
      var s = v.toString().trim();
      if (s.isEmpty || s == '-' || s == 'None' || s == 'null') return null;
      s = s.split(' ').first.split('T').first.replaceAll('/', '-').replaceAll('.', '-');
      final parts = s.split('-');
      if (parts.length == 3) {
        final p0 = int.tryParse(parts[0]);
        final p1 = int.tryParse(parts[1]);
        final p2 = int.tryParse(parts[2]);
        if (p0 != null && p1 != null && p2 != null) {
          return parts[0].length == 4 ? DateTime(p0, p1, p2) : DateTime(p2, p1, p0);
        }
      }
      return null;
    }

    final b = parseDt(birthVal);
    if (b == null) return null;
    final end = parseDt(deadVal) ?? DateTime.now();
    int years = end.year - b.year;
    if (end.month < b.month || (end.month == b.month && end.day < b.day)) years--;
    return years;
  }

  void _applyFilters() {
    final (gMin, gMax) = _ageGroups[_selectedAgeGroup] ?? (0, 200);
    final minA = int.tryParse(_ageFromCtrl.text.trim()) ?? gMin;
    final maxA = int.tryParse(_ageToCtrl.text.trim()) ?? gMax;

    final out = <Map<String, dynamic>>[];
    for (final r in _masterRows) {
      final fullName = [r['f_name'], r['sec_name'], r['third_name'], r['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
      final bStr = (r['birth_date'] ?? '').toString();
      final isInvalid = bStr.contains('خاطئ') || bStr.contains('منقوص');

      if (_selectedStatusFilter == 'MATCHED' && fullName.isEmpty) continue;
      if (_selectedStatusFilter == 'REVIEW' && !isInvalid) continue;
      if (_selectedStatusFilter == 'NOT_FOUND' && (fullName.isNotEmpty || isInvalid)) continue;

      final ageY = _calcAgeYears(r['birth_date'], r['dead_date']);
      if (ageY != null) {
        if (ageY < minA || ageY > maxA) continue;
      } else if (_ageFromCtrl.text.trim().isNotEmpty || _ageToCtrl.text.trim().isNotEmpty || _selectedAgeGroup != 'كل الأعمار') {
        continue;
      }
      out.add(r);
    }
    setState(() => _visibleRows = out);
  }

  Future<void> _executeQuery(String whereSql, List<dynamic> params, {bool alertIfEmpty = false, String logAction = '', String logDetail = '', bool consumeQuota = true}) async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }
    if (consumeQuota && !await _checkAndConsumeQueryQuota()) return;
    setState(() => _busy = true);
    try {
      await _db!.execute('PRAGMA case_sensitive_like = ON;');
      final sql = RegistryQueries.buildUsersSelectSql(whereSql, limitClause: 'LIMIT 5000');
      final rows = await _db!.rawQuery(sql, params);
      if (logAction.isNotEmpty) {
        await _recordActivity(logAction, logDetail, rows.length);
      }
      if (alertIfEmpty && rows.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(whereSql.contains('u.id') ? 'رقم الهوية المدخل غير مسجل في قاعدة البيانات.' : 'البيانات المدخلة غير مسجلة في قاعدة البيانات.')));
      }
      _masterRows = rows.map((e) => Map<String, dynamic>.from(e)).toList();
      _applyFilters();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchById() async {
    final uid = _idCtrl.text.trim();
    if (uid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى إدخال رقم الهوية أولاً.')));
      return;
    }
    if (uid.length != 9 || int.tryParse(uid) == null) {
      await _recordActivity('بحث بالهوية', 'محاولة بحث برقم هوية غير مكتمل/خاطئ: $uid', 0);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رقم الهوية يجب أن يتكون من 9 أرقام صحيحة فقط!')));
      return;
    }
    if (!RegistryQueries.isValidPalestinianId(uid)) {
      await _recordActivity('بحث بالهوية', 'محاولة بحث برقم هوية غير صحيح رياضياً: $uid', 0);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('رقم الهوية ($uid) غير صحيح رياضياً!')));
      return;
    }
    await _executeQuery('u.id = ?', [uid], alertIfEmpty: true, logAction: 'بحث بالهوية', logDetail: 'استعلام برقم الهوية: $uid');
  }
  Future<void> _searchByName() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }
    final conds = <String>[];
    final params = <dynamic>[];
    final fields = [
      (_fnameCtrl.text.trim(), 'u.f_name'),
      (_snameCtrl.text.trim(), 'u.sec_name'),
      (_tnameCtrl.text.trim(), 'u.third_name'),
      (_lnameCtrl.text.trim(), 'u.l_name'),
    ];
    for (final (val, col) in fields) {
      if (val.isNotEmpty) {
        final variants = RegistryQueries.nameVariants(val);
        final noSp = val.replaceAll(' ', '');
        final sub = <String>[];
        for (final v in variants) {
          sub.add('$col LIKE ?');
          params.add('$v%');
        }
        sub.add("REPLACE($col, ' ', '') LIKE ?");
        params.add('$noSp%');
        conds.add('(${sub.join(' OR ')})');
      }
    }
    if (_selectedGov.isNotEmpty) {
      conds.add('u.governorate = ?');
      params.add(_selectedGov);
    }
    final bVal = _birthCtrl.text.trim();
    if (bVal.isNotEmpty) {
      conds.add('u.birth_date LIKE ?');
      params.add('%$bVal%');
    }

    final nameParts = [_fnameCtrl.text.trim(), _snameCtrl.text.trim(), _tnameCtrl.text.trim(), _lnameCtrl.text.trim()].where((e) => e.isNotEmpty).toList();
    if (nameParts.isEmpty && bVal.isEmpty) {
      if (!await _checkAndConsumeQueryQuota()) return;
      final res = _selectedGov.isNotEmpty
          ? await _db!.rawQuery('SELECT COUNT(*) AS c FROM users WHERE governorate = ?', [_selectedGov])
          : await _db!.rawQuery('SELECT COUNT(*) AS c FROM users');
      final totalPop = (res.first['c'] as int?) ?? 0;
      final titleLbl = _selectedGov.isNotEmpty ? 'إجمالي السكان المسجلين في محافظة ($_selectedGov)' : 'إجمالي السكان المسجلين في قاعدة البيانات (كل المحافظات)';
      await _recordActivity('بحث بالاسم', 'إحصاء السكان: $titleLbl', totalPop);
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إحصائية عدد السكان'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(titleLbl, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text('$totalPop', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
            ],
          ),
          actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        ),
      );
      return;
    }

    final details = <String>[];
    if (nameParts.isNotEmpty) details.add('الاسم: ${nameParts.join(' ')}');
    if (_selectedGov.isNotEmpty) details.add('المحافظة: $_selectedGov');
    if (bVal.isNotEmpty) details.add('الميلاد: $bVal');
    await _executeQuery(conds.join(' AND '), params, alertIfEmpty: true, logAction: 'بحث بالاسم', logDetail: details.join(' | '));
  }

  Future<void> _matchIdsList(List<String> rawIds, {String sourceLabel = 'مطابقة قائمة', String actionName = 'مطابقة جماعية'}) async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota()) return;
    setState(() => _busy = true);
    try {
      final validIds = rawIds.where(RegistryQueries.isValidPalestinianId).toList();
      final dbMap = <String, Map<String, dynamic>>{};
      for (int i = 0; i < validIds.length; i += 500) {
        final chunk = validIds.sublist(i, i + 500 > validIds.length ? validIds.length : i + 500);
        final ph = List.filled(chunk.length, '?').join(',');
        final sql = RegistryQueries.buildUsersSelectSql('u.id IN ($ph)');
        final rows = await _db!.rawQuery(sql, chunk);
        for (final r in rows) {
          dbMap[(r['id'] ?? '').toString().trim()] = Map<String, dynamic>.from(r);
        }
      }

      final out = <Map<String, dynamic>>[];
      for (final uid in rawIds) {
        if (!RegistryQueries.isValidPalestinianId(uid)) {
          out.add({'id': uid, 'f_name': '', 'sec_name': '', 'third_name': '', 'l_name': '', 'birth_date': 'رقم هوية خاطئ', 'CI_MOTHER_ARB': '', 'governorate': '', 'fam_cnt': 0, 'marital_status': '', 'dead_date': ''});
        } else if (dbMap.containsKey(uid)) {
          out.add(dbMap[uid]!);
        } else {
          out.add({'id': uid, 'f_name': '', 'sec_name': '', 'third_name': '', 'l_name': '', 'birth_date': 'غير موجود', 'CI_MOTHER_ARB': '', 'governorate': '', 'fam_cnt': 0, 'marital_status': '', 'dead_date': ''});
        }
      }
      await _recordActivity(actionName, '$sourceLabel | إجمالي المدخلات: ${rawIds.length} | مطابق: ${dbMap.length}', dbMap.length);
      _masterRows = out;
      _applyFilters();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startFaceSearch() async {
    if (!await _ensureDbReady()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى تحديد ملف قاعدة البيانات أولاً.')));
      return;
    }
    if (!await _checkAndConsumeQueryQuota()) return;
    final faceDir = await OfflineFaceService.locateFaceDataDir(_dbPath, (widget.cfg.data['face_index_dir'] ?? '').toString());
    if (faceDir == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على مجلد face_index_data! حدده من القائمة العلوية.')));
      return;
    }

    if (!mounted) return;
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: const Color(0xFF1E293B),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(leading: const Icon(Icons.photo_library, color: Color(0xFF38BDF8)), title: const Text('اختيار صورة من المعرض'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
            ListTile(leading: const Icon(Icons.camera_alt, color: Color(0xFF4ADE80)), title: const Text('التقاط صورة بالكاميرا'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
          ],
        ),
      ),
    );
    if (src == null) return;

    final picked = await ImagePicker().pickImage(source: src);
    if (picked == null) return;

    setState(() => _busy = true);
    try {
      final faces = await _faceService.detectAndExtractFaces(picked.path, faceDir);
      if (faces.isEmpty) {
        await _recordActivity('بحث بالصورة (وجه)', 'صورة من الهاتف | لم يتم اكتشاف أي وجه', 0);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم اكتشاف أي وجه واضح في الصورة.')));
        return;
      }

      List<DetectedFaceItem> chosen = faces;
      if (faces.length > 1 && mounted) {
        final pickRes = await showDialog<List<DetectedFaceItem>>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('تم اكتشاف ${faces.length} وجوه'),
            content: SizedBox(
              width: double.maxFinite,
              height: 150,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: faces.length,
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => Navigator.pop(ctx, [faces[i]]),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      children: [
                        ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(faces[i].cropPng, width: 85, height: 95, fit: BoxFit.cover)),
                        Text('وجه #${faces[i].faceNum}', style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx, faces), child: const Text('بحث الكل'))],
          ),
        );
        if (pickRes == null) return;
        chosen = pickRes;
      }

      final allMatches = <(DetectedFaceItem, List<FaceMatchResult>)>[];
      int totalIndexed = 0;
      for (final f in chosen) {
        final (matches, tot) = await _faceService.searchInFaissFiles(queryVec: f.embedding, faceDataDir: faceDir, topK: chosen.length == 1 ? 15 : 5);
        totalIndexed = tot;
        allMatches.add((f, matches));
      }

      final foundCnt = allMatches.fold<int>(0, (s, e) => s + e.$2.length);
      await _recordActivity('بحث بالصورة (وجه)', 'هاتف أندرويد | وجوه: ${chosen.length}', foundCnt);
      if (!mounted) return;
      if (foundCnt == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم يتم العثور على مطابقات فوق 26%.')));
        return;
      }
      await _showFaceMatchesSheet(allMatches, totalIndexed);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ التعرف على الوجه: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _showFaceMatchesSheet(List<(DetectedFaceItem, List<FaceMatchResult>)> allMatches, int totalIndexed) async {
    if (!await _ensureDbReady()) return;
    final canPhoto = perms['view_photo'] == true;
    final enriched = <Map<String, dynamic>>[];

    for (final (faceItem, matches) in allMatches) {
      for (final m in matches) {
        final uidNoZero = '${m.uid}';
        final uidPad9 = uidNoZero.padLeft(9, '0');
        final uRows = await _db!.rawQuery(
          'SELECT id, f_name, sec_name, third_name, l_name, birth_date, governorate FROM users WHERE id IN (?, ?, ?)',
          [m.uid, uidPad9, uidNoZero],
        );
        final u = uRows.isNotEmpty ? uRows.first : <String, dynamic>{};
        final fullName = [u['f_name'], u['sec_name'], u['third_name'], u['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
        Uint8List? dbPhoto;
        if (canPhoto) {
          final iRows = await _db!.rawQuery(
            'SELECT image FROM user_images WHERE user_id IN (?, ?, ?) AND length(image) > 100 ORDER BY length(image) DESC LIMIT 1',
            [m.uid, uidPad9, uidNoZero],
          );
          if (iRows.isNotEmpty) {
            dbPhoto = OfflineFaceService.normalizeDbImageBytes(iRows.first['image']);
          }
        }
        enriched.add({
          'faceNum': faceItem.faceNum,
          'qCrop': faceItem.cropPng,
          'uid': u['id'] ?? uidPad9,
          'pct': m.similarityPct,
          'name': fullName.isEmpty ? 'غير مسجل بالأسماء' : fullName,
          'birth': (u['birth_date'] ?? '').toString(),
          'gov': (u['governorate'] ?? '').toString(),
          'photo': dbPhoto,
        });
      }
    }

    if (!mounted) return;
    final grouped = <int, List<Map<String, dynamic>>>{};
    for (final item in enriched) {
      final fNum = item['faceNum'] as int;
      grouped.putIfAbsent(fNum, () => []).add(item);
    }

    final listWidgets = <Widget>[
      Text(
        'نتائج التعرف على الوجه (${enriched.length} مطابقة من أصل $totalIndexed)',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8)),
      ),
      const SizedBox(height: 8),
    ];

    for (final entry in grouped.entries) {
      final fNum = entry.key;
      final list = entry.value;
      final qCrop = list.first['qCrop'] as Uint8List;

      listWidgets.add(
        Container(
          margin: const EdgeInsets.only(top: 10, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0284C7),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: Colors.white,
                child: Text('$fNum', style: const TextStyle(color: Color(0xFF0284C7), fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.memory(qCrop, width: 36, height: 42, fit: BoxFit.cover),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'الصورة رقم $fNum  (${list.length} نتائج مطابقة)',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      );

      for (final item in list) {
        final pct = item['pct'] as double;
        final color = pct >= 60 ? Colors.greenAccent : (pct >= 45 ? Colors.amberAccent : Colors.white70);
        listWidgets.add(
          Card(
            color: const Color(0xFF1E293B),
            margin: const EdgeInsets.symmetric(vertical: 3),
            child: ListTile(
              leading: item['photo'] != null
                  ? ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.memory(item['photo'] as Uint8List, width: 48, height: 58, fit: BoxFit.cover))
                  : ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.memory(item['qCrop'] as Uint8List, width: 48, height: 58, fit: BoxFit.cover)),
              title: Text(item['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              subtitle: Text('صورة #$fNum | هوية: ${item['uid']}\nميلاد: ${item['birth']} | ${item['gov']}', style: const TextStyle(fontSize: 11)),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('${pct.toStringAsFixed(1)}%', style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14)),
                  InkWell(
                    onTap: () {
                      Navigator.pop(context);
                      _executeQuery('u.id = ?', ['${item['uid']}'], logAction: 'بحث بالهوية', logDetail: 'عرض نتيجة الوجه: ${item['uid']}', consumeQuota: false);
                    },
                    child: const Text('فتح', style: TextStyle(color: Color(0xFF38BDF8), decoration: TextDecoration.underline, fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.all(12),
          children: listWidgets,
        ),
      ),
    );
  }

  Future<void> _importExcelIds() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'xls']);
    if (res == null || res.files.single.path == null) return;
    final bytes = await File(res.files.single.path!).readAsBytes();
    final excel = xl.Excel.decodeBytes(bytes);
    final rawIds = <String>[];
    for (final table in excel.tables.keys) {
      for (final row in excel.tables[table]!.rows) {
        if (row.isNotEmpty && row.first?.value != null) {
          final v = row.first!.value.toString().trim();
          if (v.isNotEmpty) rawIds.add(v);
        }
      }
      break;
    }
    if (rawIds.isNotEmpty) {
      await _matchIdsList(rawIds, sourceLabel: 'ملف: ${res.files.single.name}', actionName: 'استيراد كشف Excel');
    }
  }

  Future<void> _pasteIdsDialog() async {
    final ctrl = TextEditingController();
    final ids = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('لصق أرقام هوية للمطابقة'),
        content: TextField(controller: ctrl, maxLines: 8, decoration: const InputDecoration(hintText: 'ألصق أرقام الهوية هنا (كل رقم في سطر)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              final list = ctrl.text.split(RegExp(r'[\s,;]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
              Navigator.pop(ctx, list);
            },
            child: const Text('مطابقة الآن'),
          ),
        ],
      ),
    );
    if (ids != null && ids.isNotEmpty) {
      await _matchIdsList(ids, sourceLabel: 'لصق مباشر لأرقام الهوية');
    }
  }

  Future<void> _exportExcel() async {
    if (_visibleRows.isEmpty) return;
    final excel = xl.Excel.createExcel();
    final sheet = excel['النتائج'];
    excel.delete('Sheet1');
    final canDetails = isAdmin || perms['view_details'] == true;
    sheet.appendRow([
      xl.TextCellValue('#'),
      xl.TextCellValue('الهوية'),
      xl.TextCellValue('الحالة'),
      xl.TextCellValue('اسم الشخص'),
      xl.TextCellValue('تاريخ الميلاد'),
      xl.TextCellValue('العمر'),
      xl.TextCellValue('اسم الأم'),
      xl.TextCellValue('الحالة الاجتماعية'),
      xl.TextCellValue('أفراد الأسرة'),
      xl.TextCellValue('المحافظة'),
    ]);
    for (int i = 0; i < _visibleRows.length; i++) {
      final r = _visibleRows[i];
      final fullName = [r['f_name'], r['sec_name'], r['third_name'], r['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
      final bStr = (r['birth_date'] ?? '').toString();
      final status = fullName.isNotEmpty ? 'تمت المطابقة' : (bStr.contains('خاطئ') ? bStr : 'غير موجود');
      final ageY = _calcAgeYears(r['birth_date'], r['dead_date'])?.toString() ?? '';
      sheet.appendRow([
        xl.TextCellValue('${i + 1}'),
        xl.TextCellValue((r['id'] ?? '').toString()),
        xl.TextCellValue(status),
        xl.TextCellValue(fullName),
        xl.TextCellValue(canDetails ? bStr : '***'),
        xl.TextCellValue(canDetails ? ageY : '***'),
        xl.TextCellValue(canDetails ? (r['CI_MOTHER_ARB'] ?? '').toString() : '***'),
        xl.TextCellValue(canDetails ? (r['marital_status'] ?? '').toString() : '***'),
        xl.TextCellValue(canDetails ? (r['fam_cnt'] ?? 0).toString() : '***'),
        xl.TextCellValue(canDetails ? (r['governorate'] ?? '').toString() : '***'),
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/registry_export_${DateTime.now().millisecondsSinceEpoch}.xlsx');
    await f.writeAsBytes(bytes, flush: true);
    await _recordActivity('تصدير Excel', 'تصدير (${_visibleRows.length}) سجل إلى Excel', _visibleRows.length);
    await Share.shareXFiles([XFile(f.path)], text: 'نتائج استعلام السجل المدني');
  }
    void _copyField(String label, String val) {
    if (val.isEmpty || val == '-') return;
    Clipboard.setData(ClipboardData(text: val));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم نسخ $label: $val'), duration: const Duration(seconds: 1)));
  }

  Future<void> _showFamilySheet(String uid, String fullName) async {
    if (!await _ensureDbReady()) return;
    final rels = await _db!.rawQuery('''
      SELECT r.type, u2.id, u2.f_name, u2.sec_name, u2.third_name, u2.l_name, u2.birth_date, u2.marital_status, u2.dead_date
      FROM relations r LEFT JOIN users u2 ON u2.id = r.id_2
      WHERE r.id_1 = ? AND r.id_2 != ? LIMIT 50
    ''', [uid, uid]);
    await _recordActivity('عرض أفراد العائلة', 'عرض شجرة عائلة: $fullName (هوية: $uid)', rels.length);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.all(14),
          children: [
            Text('أفراد الأسرة لـ: $fullName ($uid)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
            const Divider(),
            if (rels.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لا توجد علاقات عائلية مسجلة.')),
            ...rels.map((m) {
              final rName = [m['f_name'], m['sec_name'], m['third_name'], m['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
              final rid = (m['id'] ?? '').toString();
              return Card(
                color: const Color(0xFF1E293B),
                child: ListTile(
                  title: Text('${m['type'] ?? 'قريب'}: $rName'),
                  subtitle: Text('الهوية: $rid  |  الميلاد: ${m['birth_date'] ?? '-'}'),
                  trailing: rid.isNotEmpty
                      ? ElevatedButton(
                          onPressed: () {
                            Navigator.pop(context);
                            _executeQuery('u.id = ?', [rid], logAction: 'بحث بالهوية', logDetail: 'فتح فرد من العائلة: $rid', consumeQuota: false);
                          },
                          child: const Text('فتح'),
                        )
                      : null,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _showPersonDetails(Map<String, dynamic> r) async {
    final uid = (r['id'] ?? '').toString();
    final fullName = [r['f_name'], r['sec_name'], r['third_name'], r['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
    final bDate = (r['birth_date'] ?? '').toString();
    Uint8List? photoBytes;
    if ((isAdmin || perms['view_photo'] == true) && await _ensureDbReady() && uid.isNotEmpty) {
      final uidRaw = uid.trim();
      final uidInt = int.tryParse(uidRaw) ?? -1;
      final uidPad9 = uidRaw.padLeft(9, '0');
      final uidNoZero = uidInt > 0 ? '$uidInt' : uidRaw;
      final imgs = await _db!.rawQuery(
        'SELECT image FROM user_images WHERE user_id IN (?, ?, ?) AND length(image) > 100 ORDER BY length(image) DESC LIMIT 1',
        [uidInt, uidPad9, uidNoZero],
      );
      if (imgs.isNotEmpty) {
        photoBytes = OfflineFaceService.normalizeDbImageBytes(imgs.first['image']);
      }
    }
    if (!mounted) return;
    final canDetails = isAdmin || perms['view_details'] == true;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E293B),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photoBytes != null) ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(photoBytes, width: 130, height: 160, fit: BoxFit.cover)),
            const SizedBox(height: 10),
            Text(fullName.isEmpty ? 'غير مسجل' : fullName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
            Text('الهوية: $uid', style: const TextStyle(fontSize: 15, color: Color(0xFFFBBF24))),
            if (canDetails) ...[
              const SizedBox(height: 8),
              Text('الميلاد: ${bDate.isEmpty ? '-' : bDate}  |  العمر: ${_calcAgeYears(r['birth_date'], r['dead_date']) ?? '-'} سنة'),
              Text('اسم الأم: ${r['CI_MOTHER_ARB'] ?? '-'}  |  المحافظة: ${r['governorate'] ?? '-'}'),
              Text('الحالة: ${r['marital_status'] ?? '-'}  |  أفراد الأسرة: ${r['fam_cnt'] ?? 0}'),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                if (fullName.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Icons.copy, size: 15),
                    label: const Text('نسخ الاسم', style: TextStyle(fontSize: 12)),
                    onPressed: () => _copyField('الاسم', fullName),
                  ),
                if (uid.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Icons.copy, size: 15),
                    label: const Text('نسخ الهوية', style: TextStyle(fontSize: 12)),
                    onPressed: () => _copyField('رقم الهوية', uid),
                  ),
                if (bDate.isNotEmpty && bDate != '-')
                  ActionChip(
                    avatar: const Icon(Icons.copy, size: 15),
                    label: const Text('نسخ الميلاد', style: TextStyle(fontSize: 12)),
                    onPressed: () => _copyField('تاريخ الميلاد', bDate),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.share, size: 15, color: Colors.greenAccent),
                  label: const Text('مشاركة', style: TextStyle(fontSize: 12)),
                  onPressed: () {
                    final buf = StringBuffer()
                      ..writeln('الاسم: ${fullName.isEmpty ? '-' : fullName}')
                      ..writeln('رقم الهوية: $uid')
                      ..writeln('تاريخ الميلاد: ${bDate.isEmpty ? '-' : bDate}');
                    if (canDetails) {
                      buf
                        ..writeln('اسم الأم: ${r['CI_MOTHER_ARB'] ?? '-'}')
                        ..writeln('المحافظة: ${r['governorate'] ?? '-'}')
                        ..writeln('الحالة الاجتماعية: ${r['marital_status'] ?? '-'}');
                    }
                    Share.share(buf.toString().trim());
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            if ((isAdmin || perms['view_relations'] == true) && fullName.isNotEmpty)
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _showFamilySheet(uid, fullName);
                },
                icon: const Icon(Icons.family_restroom),
                label: const Text('عرض أفراد العائلة'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C3AED), foregroundColor: Colors.white),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAndExit() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('تأكيد الخروج', style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold)),
        content: const Text('هل تريد الخروج من البرنامج وإغلاق قاعدة البيانات بأمان؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            child: const Text('نعم، خروج'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await _closeAndLockDb();
      exit(0);
    }
  }
  
  @override
  Widget build(BuildContext context) {
    int matched = 0, review = 0, notFound = 0;
    for (final r in _masterRows) {
      final fn = [r['f_name'], r['sec_name'], r['third_name'], r['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
      final bs = (r['birth_date'] ?? '').toString();
      if (fn.isNotEmpty) {
        matched++;
      } else if (bs.contains('خاطئ') || bs.contains('منقوص')) {
        review++;
      } else {
        notFound++;
      }
    }

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) {
          _confirmAndExit();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('استعلام سجل مدني', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              icon: const Icon(Icons.exit_to_app, color: Colors.redAccent),
              tooltip: 'خروج من البرنامج',
              onPressed: _confirmAndExit,
            ),
            if (isAdmin || perms['view_logs'] == true)
              IconButton(
                icon: const Icon(Icons.history, color: Color(0xFF38BDF8)),
                tooltip: 'سجل الحركات',
                onPressed: () {
                  if (_db != null) {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityLogsPage(db: _db!, isAdmin: isAdmin)));
                  }
                },
              ),
            if (isAdmin)
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'perms') {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => PermissionsPage(cfg: widget.cfg, onLog: _recordActivity)));
                    _syncUserScreenSecurity();
                    if (mounted) setState(() {});
                  }
                  if (v == 'db') _pickDbFile();
                  if (v == 'face_dir') _pickFaceIndexDir();
                  if (v == 'opt') _optimizeDb();
                  if (v == 'enc') _toggleEncryption();
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'perms', child: Text('إدارة الصلاحيات وكلمات السر')),
                  const PopupMenuItem(value: 'db', child: Text('تحديد قاعدة البيانات (aids.db)')),
                  const PopupMenuItem(value: 'face_dir', child: Text('تحديد مجلد فهرس الوجوه (face_index_data)')),
                  const PopupMenuItem(value: 'opt', child: Text('تسريع القاعدة (فهرسة)')),
                  PopupMenuItem(value: 'enc', child: Text(widget.cfg.data['db_encrypted'] == true ? 'فك تشفير الملف' : 'تشفير وحماية الملف')),
                ],
              ),
          ],
        ),
        body: Column(
          children: [
            Container(
            Builder(
              builder: (context) {
                final users = Map<String, dynamic>.from(widget.cfg.data['users'] ?? {});
                final uObj = Map<String, dynamic>.from(users[widget.username] ?? {});
                final now = DateTime.now();
                final todayStr = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
                final lastDate = (uObj['last_query_date'] ?? '').toString();
                final used = (lastDate == todayStr) ? ((uObj['queries_used'] as int?) ?? 0) : 0;
                final limit = (uObj['query_limit'] as int?) ?? 0;

                String quotaText = '';
                if (!isAdmin) {
                  quotaText = limit == 0
                      ? 'الاستعلامات اليوم: $used (غير محدود)'
                      : 'الاستعلامات اليوم: $used / $limit (المتبقي: ${(limit - used).clamp(0, limit)})';
                }

                return Container(
                  width: double.infinity,
                  color: _db != null ? const Color(0xFF064E3B) : const Color(0xFF7F1D1D),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _db != null ? 'متصل: $_dbPath' : 'غير متصل بقاعدة البيانات (اختر aids.db)',
                          style: const TextStyle(fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (quotaText.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black38,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            quotaText,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFFBBF24)),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            ExpansionTile(
              title: const Text('أدوات البحث والمطابقة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF38BDF8))),
              initiallyExpanded: true,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _idCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'رقم الهوية', isDense: true))),
                          const SizedBox(width: 6),
                          ElevatedButton(onPressed: _searchById, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.white), child: const Text('بحث بالهوية')),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _fnameCtrl, decoration: const InputDecoration(labelText: 'الأول', isDense: true))),
                          const SizedBox(width: 4),
                          Expanded(child: TextField(controller: _snameCtrl, decoration: const InputDecoration(labelText: 'الأب', isDense: true))),
                          const SizedBox(width: 4),
                          Expanded(child: TextField(controller: _tnameCtrl, decoration: const InputDecoration(labelText: 'الجد', isDense: true))),
                          const SizedBox(width: 4),
                          Expanded(child: TextField(controller: _lnameCtrl, decoration: const InputDecoration(labelText: 'العائلة', isDense: true))),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _birthCtrl, decoration: const InputDecoration(labelText: 'الميلاد', isDense: true))),
                          const SizedBox(width: 6),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: _selectedGov,
                              decoration: const InputDecoration(isDense: true),
                              items: _govs.entries.map((e) => DropdownMenuItem(value: e.value, child: Text(e.key, style: const TextStyle(fontSize: 12)))).toList(),
                              onChanged: (v) => setState(() => _selectedGov = v ?? ''),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton(onPressed: _searchByName, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.white), child: const Text('بحث')),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (isAdmin || perms['face_search'] == true)
                            ActionChip(
                              avatar: const Icon(Icons.face, size: 16, color: Colors.white),
                              backgroundColor: const Color(0xFF9333EA),
                              label: const Text('بحث بالصورة (وجه)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                              onPressed: _startFaceSearch,
                            ),
                          if (isAdmin || perms['bulk_search'] == true) ...[
                            ActionChip(label: const Text('كشف Excel'), onPressed: _importExcelIds),
                            ActionChip(label: const Text('لصق أرقام'), onPressed: _pasteIdsDialog),
                          ],
                          if (isAdmin || perms['export_data'] == true) ActionChip(label: const Text('تصدير Excel'), onPressed: _exportExcel),
                          ActionChip(
                            label: const Text('مسح'),
                            onPressed: () {
                              for (final c in [_fnameCtrl, _snameCtrl, _tnameCtrl, _lnameCtrl, _birthCtrl, _idCtrl]) {
                                c.clear();
                              }
                              setState(() {
                                _masterRows = [];
                                _visibleRows = [];
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statChip('الكل: ${_masterRows.length}', 'ALL', Colors.lightBlueAccent),
                  _statChip('مطابق: $matched', 'MATCHED', Colors.greenAccent),
                  _statChip('خاطئ: $review', 'REVIEW', Colors.amberAccent),
                  _statChip('غير موجود: $notFound', 'NOT_FOUND', Colors.redAccent),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                itemCount: _visibleRows.length,
                itemBuilder: (_, i) {
                  final r = _visibleRows[i];
                  final fullName = [r['f_name'], r['sec_name'], r['third_name'], r['l_name']].where((e) => e != null && e.toString().isNotEmpty).join(' ');
                  final bStr = (r['birth_date'] ?? '').toString();
                  final ok = fullName.isNotEmpty;
                  return Card(
                    color: const Color(0xFF1E293B),
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    child: ListTile(
                      onTap: () => _showPersonDetails(r),
                      leading: CircleAvatar(backgroundColor: ok ? Colors.green : Colors.red, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12))),
                      title: Text(ok ? fullName : bStr, style: TextStyle(fontWeight: FontWeight.bold, color: ok ? Colors.white : Colors.amberAccent)),
                      subtitle: Text('الهوية: ${r['id']}  |  ${(isAdmin || perms['view_details'] == true) ? "الميلاد: $bStr | ${r['governorate'] ?? ''}" : "***"}'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statChip(String label, String code, Color color) {
    final active = _selectedStatusFilter == code;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: active ? Colors.black : color)),
      selected: active,
      selectedColor: color,
      onSelected: (_) {
        _selectedStatusFilter = code;
        _applyFilters();
      },
    );
  }
}
