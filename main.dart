// Self Discipline Friend - كل التطبيق في ملف واحد.
//
// تشغيل:
//   flutter run --dart-define=GEMINI_API_KEY=ضع_مفتاحك_هنا
//
// (اختياري) لو عايز تغيّر موديل Gemini:
//   --dart-define=GEMINI_MODEL=اسم_الموديل

import 'dart:async';
import 'dart:io';

import 'package:ai_image_validator/ai_image_validator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:zo_app_blocker/zo_app_blocker.dart';

// ───────────────────────── الإعدادات ─────────────────────────

const String kGeminiApiKey = String.fromEnvironment(
  'GEMINI_API_KEY',
  defaultValue: 'YOUR_GEMINI_API_KEY',
);
const String kGeminiModel = String.fromEnvironment(
  'GEMINI_MODEL',
  defaultValue: 'gemini-2.0-flash',
);

/// كل مهمة بتخلص (بصورة متحقق منها) بتديك كام دقيقة ترفيه.
const int kMinutesPerTask = 15;

/// أقل نسبة ثقة عشان Gemini يقبل الصورة.
const double kMinConfidence = 0.6;

/// التطبيقات الترفيهية اللي هتتقفل (package names). زوّد أو امسح براحتك.
const Map<String, String> kEntertainmentApps = {
  'com.instagram.android': 'Instagram',
  'com.facebook.katana': 'Facebook',
  'com.zhiliaoapp.musically': 'TikTok',
  'com.google.android.youtube': 'YouTube',
  'com.twitter.android': 'X',
  'com.snapchat.android': 'Snapchat',
  'com.netflix.mediaclient': 'Netflix',
  'com.reddit.frontpage': 'Reddit',
};

// ───────────────────────── شاشة القفل (Overlay) ─────────────────────────

/// لازم تكون top-level وعليها @pragma عشان الـ service بيشغّلها في isolate لوحدها.
@pragma('vm:entry-point')
void onBlockScreenRequested() {
  ZoBlockScreenRunner.run(
    builder: (context) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF102A43),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (context.appIcon != null)
                    Image.memory(context.appIcon!, width: 96, height: 96),
                  const SizedBox(height: 24),
                  Text(
                    '${context.appName ?? 'التطبيق'} مقفول 🔒',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'خلّص مهامك الأول وبعدين ارتاح يا بطل 💪',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(height: 32),
                  ElevatedButton(
                    onPressed: context.onDismiss,
                    child: const Text('تمام، همشي'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ───────────────────────── الداتا (sqflite) ─────────────────────────

class Task {
  const Task({required this.id, required this.title, required this.done});

  final int id;
  final String title;
  final bool done;

  factory Task.fromMap(Map<String, Object?> m) => Task(
        id: m['id'] as int,
        title: m['title'] as String,
        done: (m['done'] as int) == 1,
      );
}

String dayKey([DateTime? d]) {
  final n = d ?? DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

class AppDb {
  AppDb._();
  static final AppDb instance = AppDb._();

  Database? _db;
  Future<Database> get db async => _db ??= await _open();

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'self_discipline.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (d, v) async {
        await d.execute(
          'CREATE TABLE tasks('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'title TEXT NOT NULL, '
          'day TEXT NOT NULL, '
          'done INTEGER NOT NULL DEFAULT 0)',
        );
        await d.execute(
          'CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT NOT NULL)',
        );
      },
    );
  }

  Future<List<Task>> tasksFor(String day) async {
    final d = await db;
    final rows = await d.query(
      'tasks',
      where: 'day = ?',
      whereArgs: [day],
      orderBy: 'id ASC',
    );
    return rows.map(Task.fromMap).toList();
  }

  Future<void> addTask(String title, String day) async {
    final d = await db;
    await d.insert('tasks', {'title': title, 'day': day, 'done': 0});
  }

  Future<void> markDone(int id) async {
    final d = await db;
    await d.update('tasks', {'done': 1}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteTask(int id) async {
    final d = await db;
    await d.delete('tasks', where: 'id = ?', whereArgs: [id]);
  }

  Future<String?> getSetting(String key) async {
    final d = await db;
    final rows = await d.query(
      'settings',
      where: 'k = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  /// قيمة null بتمسح الإعداد.
  Future<void> setSetting(String key, String? value) async {
    final d = await db;
    if (value == null) {
      await d.delete('settings', where: 'k = ?', whereArgs: [key]);
    } else {
      await d.insert(
        'settings',
        {'k': key, 'v': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }
}

// ───────────────────────── التطبيق ─────────────────────────

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AiImageValidator.initialize(apiKey: kGeminiApiKey, model: kGeminiModel);
  ZoAppBlocker.instance.initialize(blockScreenCallback: onBlockScreenRequested);

  runApp(const SelfDisciplineApp());
}

class SelfDisciplineApp extends StatelessWidget {
  const SelfDisciplineApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Self Discipline Friend',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final AppDb _db = AppDb.instance;
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _controller = TextEditingController();

  List<Task> _tasks = [];
  bool _busy = false;
  bool _autoLocking = false;

  /// التطبيقات مقفولة حالياً؟
  bool _locked = false;

  /// وقت ما فتحت التطبيقات (epoch ms)، أو null لو العدّاد مش شغّال.
  int? _unlockStartMs;

  /// الثواني اللي استهلكتها النهارده في الترفيه.
  int _usedSeconds = 0;

  Timer? _ticker;

  // ───── حسابات ─────

  int get _doneCount => _tasks.where((t) => t.done).length;
  bool get _allDone => _tasks.isNotEmpty && _doneCount == _tasks.length;
  int get _earnedSeconds => _doneCount * kMinutesPerTask * 60;

  int get _remainingSeconds {
    final running = _unlockStartMs == null
        ? 0
        : (DateTime.now().millisecondsSinceEpoch - _unlockStartMs!) ~/ 1000;
    final r = _earnedSeconds - _usedSeconds - running;
    return r < 0 ? 0 : r;
  }

  String _fmt(int s) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
  }

  // ───── دورة الحياة ─────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initTts();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _controller.dispose();
    _tts.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _onTick() async {
    if (!mounted) return;
    if (_unlockStartMs != null) {
      if (_remainingSeconds <= 0 && !_autoLocking) {
        _autoLocking = true;
        try {
          await _lockApps(auto: true);
        } finally {
          _autoLocking = false;
        }
      } else {
        setState(() {});
      }
    }
  }

  // ───── TTS ─────

  Future<void> _initTts() async {
    try {
      final available = await _tts.isLanguageAvailable('ar-EG');
      await _tts.setLanguage(available == true ? 'ar-EG' : 'ar');
      await _tts.setSpeechRate(0.45);
    } catch (_) {}
  }

  Future<void> _speak(String text) async {
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> _speakStatus() async {
    if (_tasks.isEmpty) {
      await _speak('اكتب مهامك الأول');
    } else {
      await _speak(_allDone ? 'برافو' : 'لسه فيه مهام');
    }
  }

  // ───── تحميل الحالة ─────

  Future<void> _load() async {
    final day = dayKey();
    final tasks = await _db.tasksFor(day);
    final locked = (await _db.getSetting('locked')) == '1';
    final start = int.tryParse(await _db.getSetting('unlockStart') ?? '');
    final used = int.tryParse(await _db.getSetting('used_$day') ?? '') ?? 0;
    if (!mounted) return;
    setState(() {
      _tasks = tasks;
      _locked = locked;
      _unlockStartMs = start;
      _usedSeconds = used;
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ───── المهام ─────

  Future<void> _addTask() async {
    final title = _controller.text.trim();
    if (title.isEmpty) return;
    await _db.addTask(title, dayKey());
    _controller.clear();
    await _load();
  }

  Future<void> _deleteTask(Task t) async {
    await _db.deleteTask(t.id);
    await _load();
  }

  Future<Task?> _pickTask(List<Task> pending) {
    return showDialog<Task>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('صوّرت إنجاز أنهي مهمة؟'),
        children: [
          for (final t in pending)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Text(t.title, style: const TextStyle(fontSize: 16)),
            ),
        ],
      ),
    );
  }

  // ───── صوّر إنجاز ─────

  Future<void> _captureAchievement() async {
    if (_busy) return;

    final pending = _tasks.where((t) => !t.done).toList();
    if (pending.isEmpty) {
      _toast(_tasks.isEmpty
          ? 'اكتب مهام اليوم الأول ✍️'
          : 'كل مهامك خلصت 👏 استمتع بوقتك');
      return;
    }
    if (kGeminiApiKey == 'YOUR_GEMINI_API_KEY') {
      _toast('حط مفتاح Gemini: --dart-define=GEMINI_API_KEY=...');
      return;
    }

    final task = pending.length == 1 ? pending.first : await _pickTask(pending);
    if (task == null) return;

    setState(() => _busy = true);
    try {
      final File? image = await AiImageValidator.pickImage(ImageSource.camera);
      if (image == null) return;

      // بنقول لـ Gemini إن الصورة المقبولة هي اللي بتثبت المهمة دي.
      final result = await AiImageValidator.validateImage(
        imageFile: image,
        allowedClasses: [task.title],
        minConfidence: kMinConfidence,
      );

      if (result.isAllowed) {
        await _db.markDone(task.id);
        await _load();
        _toast('تمام ✅ "${task.title}" اتحسبت (+$kMinutesPerTask دقيقة ترفيه)');
        await _speak(_allDone ? 'برافو' : 'لسه فيه مهام');
      } else {
        _toast('الصورة مش مقنعة إنها "${task.title}" '
            '(اتعرّفت كـ: ${result.detectedClass}). جرّب تاني.');
        await _speak('لسه فيه مهام');
      }
    } catch (e) {
      _toast('حصل خطأ في التحقق: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───── قفل / فتح التطبيقات ─────

  Future<bool> _ensurePermissions() async {
    final blocker = ZoAppBlocker.instance;

    if (await blocker.checkNotificationPermission() != 'granted') {
      await blocker.requestNotificationPermission();
    }
    if (await blocker.checkUsageStatsPermission() == 'denied') {
      await blocker.requestUsageStatsPermission();
      _toast('فعّل "Usage Access" للتطبيق وارجع اضغط تاني');
      return false;
    }
    if (await blocker.checkOverlayPermission() == 'denied') {
      await blocker.requestOverlayPermission();
      _toast('فعّل "Display over other apps" للتطبيق وارجع اضغط تاني');
      return false;
    }
    return true;
  }

  /// بترجّع بس التطبيقات الترفيهية المتسطبة على الموبايل.
  Future<List<String>> _installedEntertainment() async {
    try {
      final dynamic apps = await ZoAppBlocker.instance.getApps();
      final installed = <String>{};
      for (final a in apps as List) {
        final pkg = (a as Map)['packageName']?.toString();
        if (pkg != null) installed.add(pkg);
      }
      return kEntertainmentApps.keys.where(installed.contains).toList();
    } catch (_) {
      return kEntertainmentApps.keys.toList();
    }
  }

  Future<void> _lockApps({bool auto = false}) async {
    if (!auto) {
      if (_busy) return;
      setState(() => _busy = true);
    }
    try {
      if (!auto && !await _ensurePermissions()) return;

      final blocker = ZoAppBlocker.instance;
      final toBlock = await _installedEntertainment();
      if (toBlock.isEmpty) {
        _toast('مفيش تطبيقات ترفيهية من القايمة متسطبة عندك');
        return;
      }

      await blocker.setNotificationConfig(
        notificationBannerTitle: 'Self Discipline Friend',
        notificationBannerDescription: 'التطبيقات الترفيهية مقفولة 🔒',
      );
      await blocker.blockApps(toBlock);

      // سجّل الوقت اللي اتستهلك وإحنا مفتوحين.
      final start = _unlockStartMs;
      if (start != null) {
        final elapsed =
            (DateTime.now().millisecondsSinceEpoch - start) ~/ 1000;
        await _db.setSetting('used_${dayKey()}', '${_usedSeconds + elapsed}');
        await _db.setSetting('unlockStart', null);
      }
      await _db.setSetting('locked', '1');
      await _load();

      if (auto) {
        _toast('وقت الترفيه خلص ⏰ التطبيقات اتقفلت');
        await _speak('لسه فيه مهام');
      } else {
        _toast('التطبيقات الترفيهية اتقفلت 🔒');
      }
    } catch (e) {
      _toast('معرفتش أقفل التطبيقات: $e');
    } finally {
      if (!auto && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlockApps() async {
    if (_busy) return;
    if (_remainingSeconds <= 0) {
      _toast('مفيش وقت ترفيه متاح. خلّص مهمة وصوّر إنجاز الأول 💪');
      return;
    }
    setState(() => _busy = true);
    try {
      await ZoAppBlocker.instance.unblockAll();
      await _db.setSetting(
        'unlockStart',
        '${DateTime.now().millisecondsSinceEpoch}',
      );
      await _db.setSetting('locked', '0');
      await _load();
      _toast('التطبيقات اتفتحت والعدّاد شغّال ⏱️');
    } catch (e) {
      _toast('معرفتش أفتح التطبيقات: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───── الواجهة ─────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = _locked
        ? 'التطبيقات مقفولة 🔒'
        : (_unlockStartMs != null
            ? 'التطبيقات مفتوحة والعدّاد شغّال ⏱️'
            : 'التطبيقات لسه مش مقفولة');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Self Discipline Friend'),
        actions: [
          IconButton(
            tooltip: 'صاحبك بيقولك',
            icon: const Icon(Icons.record_voice_over),
            onPressed: _speakStatus,
          ),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          // وقت الترفيه المتبقي
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text('وقت الترفيه المتبقي',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    _fmt(_remainingSeconds),
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'خلّصت $_doneCount من ${_tasks.length} مهام '
                    '• كل مهمة = $kMinutesPerTask دقيقة',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: _tasks.isEmpty ? 0 : _doneCount / _tasks.length,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 12),
                  Chip(
                    avatar: Icon(_locked ? Icons.lock : Icons.lock_open),
                    label: Text(status),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // إضافة مهمة
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addTask(),
                  decoration: const InputDecoration(
                    labelText: 'مهمة جديدة لليوم',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _addTask,
                icon: const Icon(Icons.add),
                tooltip: 'إضافة',
              ),
            ],
          ),
          const SizedBox(height: 16),

          // مهام اليوم
          Text('مهام اليوم', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_tasks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('لسه مفيش مهام. اكتب أول مهمة 👆')),
            )
          else
            for (final t in _tasks)
              Card(
                child: ListTile(
                  leading: Icon(
                    t.done ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: t.done ? Colors.green : null,
                  ),
                  title: Text(
                    t.title,
                    style: TextStyle(
                      decoration: t.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  trailing: t.done
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteTask(t),
                        ),
                ),
              ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _captureAchievement,
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('صوّر إنجاز'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _busy
                      ? null
                      : (_locked ? _unlockApps : () => _lockApps()),
                  icon: Icon(_locked ? Icons.lock_open : Icons.lock),
                  label: Text(
                    _locked
                        ? 'افتح التطبيقات الترفيهية'
                        : 'اقفل التطبيقات الترفيهية',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
